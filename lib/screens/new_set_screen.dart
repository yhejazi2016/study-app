import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, Uint8List, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart' show PdfPageView, PdfPasswordException;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../lesson_file.dart';
import '../prompt.dart';
import '../reply.dart';
import '../share.dart';
import '../store.dart';
import '../ui.dart';
import 'set_screen.dart';
import 'shared_screen.dart';

const _assistants = [
  ('Gemini', 'https://gemini.google.com/app'),
  ('ChatGPT', 'https://chatgpt.com/'),
  ('Claude', 'https://claude.ai/new'),
];

enum _Source { pdf, text, other }

/// Three steps with no server and no cost, one on the screen at a time: the
/// lesson, a free assistant that writes the questions, and its reply.
class NewSetScreen extends StatefulWidget {
  const NewSetScreen({super.key});
  @override
  State<NewSetScreen> createState() => _NewSetScreenState();
}

class _NewSetScreenState extends State<NewSetScreen> {
  final _subject = TextEditingController(), _material = TextEditingController(), _reply = TextEditingController();
  final _what = {'questions', 'cards', 'map'};
  int _count = 15;
  Difficulty _difficulty = Difficulty.mixed;
  _Source _source = _Source.pdf;
  LessonFile? _file;
  final _from = TextEditingController(), _to = TextEditingController();

  /// 0 the lesson, 1 the assistant, 2 its reply.
  int _step = 0;
  int _assistant = 0;

  /// The student has been sent to the assistant, by hand or by the share menu.
  bool _sent = false;
  bool _byHand = false, _busy = false;

  /// Phones hand the file straight to an app. A computer's share menu rarely
  /// lists an assistant.
  bool get _canShareFile =>
      _source == _Source.pdf &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
  String? _error;

  @override
  void dispose() {
    _subject.dispose();
    _material.dispose();
    _reply.dispose();
    _from.dispose();
    _to.dispose();
    _file?.dispose();
    super.dispose();
  }

  /// The chosen pages, or null while they make no sense.
  (int, int)? get _range {
    final from = int.tryParse(_from.text), to = int.tryParse(_to.text);
    if (_file == null || from == null || to == null || from < 1 || to < from || to > _file!.pageCount) return null;
    return (from, to);
  }

  Future<void> _pickPdf() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf']);
      if (f == null || !mounted) return;
      await _loadPdf(f.name, await f.readAsBytes());
    } catch (_) {
      if (mounted) showMessage(context, 'تعذّر فتح الملف');
    }
  }

  Future<void> _loadPdf(String name, Uint8List bytes) async {
    try {
      if (!mounted) return;
      setState(() => _busy = true);
      final file = await LessonFile.open(name, bytes);
      if (!mounted) {
        await file.dispose();
        return;
      }
      final old = _file;
      setState(() {
        _source = _Source.pdf;
        _file = file;
        _sent = false;
        _step = 0;
        _from.text = '1';
        _to.text = '${file.pageCount < maxGoodPages ? file.pageCount : maxGoodPages}';
      });
      await old?.dispose();
    } on PdfPasswordException {
      if (mounted) showMessage(context, 'هذا الملف محمي بكلمة مرور، فلا يمكن فتحه');
    } catch (_) {
      if (mounted) showMessage(context, 'تعذّر فتح الملف. تأكد أنه ملف PDF سليم');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Hands the chosen pages to an app on the device. The instructions go with
  /// them and are copied too, because some apps take the file and drop the text.
  Future<void> _sendPages() async {
    final range = _range;
    if (range == null) return;
    final file = _file!;
    final (from, to) = range;
    final wasReady = file.isReady(from, to);
    setState(() => _busy = true);
    try {
      final prompt = _prompt();
      await Clipboard.setData(ClipboardData(text: prompt));
      final bytes = await file.pages(from, to);
      final name = file.fileName(from, to);
      await SharePlus.instance.share(
        ShareParams(
          text: prompt,
          files: [XFile.fromData(bytes, name: name, mimeType: 'application/pdf')],
          fileNameOverrides: [name],
          downloadFallbackEnabled: false,
        ),
      );
      if (mounted) setState(() => _sent = true);
    } catch (_) {
      if (!mounted) return;
      // A browser allows sharing only shortly after a tap, and cutting a big
      // file can take longer. The pages are kept, so a second tap is quick.
      if (!wasReady && file.isReady(from, to)) {
        showMessage(context, 'الصفحات جاهزة، اضغط الزر مرة أخرى لإرسالها');
      } else {
        setState(() => _byHand = true);
        showMessage(context, 'المشاركة غير متاحة هنا، فاتبع هذه الخطوات بدلاً منها');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePages() async {
    final (from, to) = _range!;
    await FilePicker.saveFile(
      fileName: _file!.fileName(from, to),
      bytes: await _file!.pages(from, to),
      mimeType: 'application/pdf',
    );
  }

  /// Everything the student needs before leaving for the assistant's site, in
  /// one tap: the instructions copied, the file saved, the site opened.
  Future<void> _startByHand() async {
    setState(() => _busy = true);
    try {
      await Clipboard.setData(ClipboardData(text: _prompt()));
      if (_source == _Source.pdf) await _savePages();
      if (mounted) setState(() => _sent = true);
      await _openAssistant();
    } catch (_) {
      if (mounted) showMessage(context, 'لم يكتمل التجهيز. حاول مجدداً');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAssistant() =>
      launchUrl(Uri.parse(_assistants[_assistant].$2), mode: LaunchMode.externalApplication);

  /// Moves on from the lesson. The pages are cut now, so that the next tap can
  /// share or save them at once.
  Future<void> _toAssistant() async {
    if (_source == _Source.text && _material.text.trim().length < 40) {
      showMessage(context, 'الصق نص الدرس أولاً');
      return;
    }
    if (_source == _Source.pdf) {
      final (from, to) = _range!;
      setState(() => _busy = true);
      try {
        await _file!.pages(from, to);
      } catch (_) {
        if (mounted) showMessage(context, 'تعذّر تجهيز هذه الصفحات. جرّب صفحات أخرى');
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    if (mounted) _go(1);
  }

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _error = null;
    });
  }

  String _prompt() {
    final range = _source == _Source.pdf ? _range : null;
    return buildPrompt(
      PromptOptions(
        questions: _what.contains('questions'),
        cards: _what.contains('cards'),
        map: _what.contains('map'),
        count: _count,
        difficulty: _difficulty,
      ),
      material: _source == _Source.text ? _material.text : '',
      firstPage: range?.$1,
    );
  }

  Future<void> _copyAgain() async {
    await Clipboard.setData(ClipboardData(text: _prompt()));
    if (mounted) showMessage(context, 'نُسخت التعليمات');
  }

  Future<void> _paste() async {
    try {
      final d = await Clipboard.getData(Clipboard.kTextPlain);
      if (d?.text case final t? when t.trim().isNotEmpty) {
        _reply.text = t;
        await _create();
        return;
      }
    } catch (_) {}
    if (mounted) showMessage(context, 'اضغط داخل المربع والصق الرد بنفسك');
  }

  /// Opens a lesson a classmate saved as a file. Students also pick their own
  /// PDF here, so that goes to the step made for it.
  Future<void> _openShared() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['txt', 'json']);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      if (isPdf(bytes)) {
        await _loadPdf(f.name, bytes);
        if (_file != null && mounted) showMessage(context, 'هذا ملف درس، فحدد صفحاته ثم اضغط «التالي»');
        return;
      }
      final text = readText(bytes);
      if (text == null) {
        showMessage(context, 'هذا ليس درساً من زميل. ملف الزميل ينتهي بـ txt');
        return;
      }
      _reply.text = text;
      await _create();
    } catch (_) {
      if (mounted) showMessage(context, 'تعذّر فتح الملف');
    }
  }

  Future<void> _create() async {
    final text = _reply.text;
    final shared = decodeLink(text);
    if (shared != null) {
      await Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => SharedScreen(set: shared)));
      return;
    }
    try {
      if (text.trimLeft().startsWith('%PDF-')) {
        _reply.clear();
        throw const ReplyError('هذا محتوى ملف PDF، لا رد المساعد. ارجع إلى الخطوة الأولى واختر الملف منها');
      }
      if (text.contains('أنت معلّم خبير')) {
        _reply.clear();
        throw const ReplyError('هذه هي التعليمات التي نسختها، لا رد المساعد. انسخ الرد من صفحة المساعد ثم الصقه هنا');
      }
      final r = readReply(text, subject: _subject.text);
      await Store.instance.add(r.set);
      if (!mounted) return;
      if (r.truncated || r.skipped > 0) {
        showMessage(
          context,
          r.truncated ? 'كان الرد ناقصاً، فحفظت الأجزاء المكتملة منه' : 'تركت ${r.skipped} من العناصر لأنها غير مكتملة',
        );
      }
      await Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => SetScreen(id: r.set.id)));
    } on ReplyError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Widget _pageField(String label, TextEditingController c) {
    final page = int.tryParse(c.text);
    final shown = page != null && page >= 1 && page <= _file!.pageCount;
    return Expanded(
      child: Column(
        children: [
          TextField(
            controller: c,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() => _sent = false),
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
          ),
          const SizedBox(height: 8),
          // Printed page numbers rarely match the file, so show the page itself.
          SizedBox(
            height: 170,
            child: shown
                ? Semantics(
                    label: 'معاينة الصفحة $page',
                    child: PdfPageView(
                      key: ValueKey((_file, page)),
                      document: _file!.document,
                      pageNumber: page,
                      maximumDpi: 100,
                    ),
                  )
                : const Center(child: Text('لا توجد صفحة بهذا الرقم', textAlign: TextAlign.center)),
          ),
        ],
      ),
    );
  }

  static const _spinner = SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));

  Widget _mainButton(String label, IconData icon, VoidCallback? onPressed, {String? busy}) => FilledButton.icon(
    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
    onPressed: _busy ? null : onPressed,
    icon: _busy ? _spinner : Icon(icon),
    label: Text(_busy ? busy ?? 'لحظة…' : label),
  );

  // Step 1: the lesson.

  List<Widget> _lesson(ThemeData theme) {
    final file = _file, range = _range;
    final body = theme.textTheme.bodyMedium?.copyWith(height: 1.6);
    final ready = _source != _Source.pdf || range != null;
    return [
      SegmentedButton<_Source>(
        segments: const [
          ButtonSegment(value: _Source.pdf, label: Text('ملف PDF')),
          ButtonSegment(value: _Source.text, label: Text('نص')),
          ButtonSegment(value: _Source.other, label: Text('صور')),
        ],
        selected: {_source},
        showSelectedIcon: false,
        onSelectionChanged: (s) => setState(() {
          _source = s.single;
          _sent = false;
        }),
      ),
      const SizedBox(height: 16),
      if (_source == _Source.text)
        TextField(
          controller: _material,
          minLines: 6,
          maxLines: 12,
          decoration: const InputDecoration(hintText: 'الصق نص الدرس هنا', border: OutlineInputBorder()),
        )
      else if (_source == _Source.other)
        Text('جهّز صور الدرس على جهازك. سترفقها بنفسك في الخطوة التالية.', style: body)
      else if (file == null)
        _mainButton('اختر ملف PDF', Icons.picture_as_pdf, _pickPdf, busy: 'جارٍ فتح الملف…')
      else ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.picture_as_pdf),
          title: Text(file.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('عدد الصفحات: ${file.pageCount}'),
          trailing: TextButton(onPressed: _busy ? null : _pickPdf, child: const Text('تغيير')),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [_pageField('من صفحة', _from), const SizedBox(width: 12), _pageField('إلى صفحة', _to)],
        ),
        const SizedBox(height: 8),
        if (range == null)
          Text(
            'اكتب أرقاماً من 1 إلى ${file.pageCount}، والأول أصغر من الثاني.',
            style: body?.copyWith(color: theme.colorScheme.error),
          )
        else if (range.$2 - range.$1 >= maxGoodPages)
          Text(
            'اخترت ${range.$2 - range.$1 + 1} صفحة. الأفضل $maxGoodPages صفحة أو أقل في كل درس، حتى لا يتجاوز المساعد أجزاءً منها.',
            style: body,
          ),
      ],
      const SizedBox(height: 16),
      _options(theme),
      if (_source != _Source.pdf || file != null) ...[
        const SizedBox(height: 16),
        _mainButton('التالي', Icons.arrow_forward, ready ? _toAssistant : null, busy: 'جارٍ تجهيز الصفحات…'),
      ],
      const SizedBox(height: 8),
      TextButton(onPressed: () => _go(2), child: const Text('معي رد المساعد، أريد لصقه')),
    ];
  }

  Widget _options(ThemeData theme) {
    final subjects = Store.instance.subjects;
    final asked = [
      if (_what.contains('questions')) questionsCount(_count),
      if (_what.contains('cards')) cardsCount(_count),
      if (_what.contains('map')) 'خريطة ذهنية',
    ].join('، ');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        title: const Text('ماذا تريد من الدرس؟'),
        subtitle: Text(asked),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (key, label) in const [
                ('questions', 'أسئلة اختيار'),
                ('cards', 'بطاقات'),
                ('map', 'خريطة ذهنية'),
              ])
                FilterChip(
                  label: Text(label),
                  selected: _what.contains(key),
                  // At least one stays chosen.
                  onSelected: (on) =>
                      setState(() => on ? _what.add(key) : (_what.length > 1 ? _what.remove(key) : null)),
                ),
            ],
          ),
          if (_what.any((w) => w != 'map')) ...[
            const SizedBox(height: 14),
            const Text('العدد'),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: [
                for (final n in [10, 15, 25]) ButtonSegment(value: n, label: Text('$n')),
              ],
              selected: {_count},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _count = s.single),
            ),
          ],
          if (_what.contains('questions')) ...[
            const SizedBox(height: 14),
            const Text('صعوبة الأسئلة'),
            const SizedBox(height: 6),
            SegmentedButton<Difficulty>(
              segments: [for (final d in Difficulty.values) ButtonSegment(value: d, label: Text(d.label))],
              selected: {_difficulty},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _difficulty = s.single),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _subject,
            decoration: const InputDecoration(
              labelText: 'اسم المادة (اختياري)',
              hintText: 'مثلاً: تشريح، محاسبة 1، تاريخ',
              border: OutlineInputBorder(),
            ),
          ),
          if (subjects.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final s in subjects)
                  ActionChip(label: Text(s), onPressed: () => setState(() => _subject.text = s)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // Step 2: the assistant.

  List<Widget> _assistantStep(ThemeData theme) {
    final body = theme.textTheme.bodyLarge?.copyWith(height: 1.7);
    final name = _assistants[_assistant].$1;
    final share = _canShareFile && !_byHand;
    final (from, to) = _range ?? (1, 1);
    return [
      Text(
        'لا يكتب هذا التطبيق الأسئلة بنفسه. يكتبها مساعد ذكاء اصطناعي مجاني مثل Gemini: ترسل إليه الدرس، ثم تنسخ رده إلى هنا.',
        style: body,
      ),
      const SizedBox(height: 20),
      if (share) ...[
        _mainButton('أرسل الدرس إلى المساعد', Icons.send, _sendPages),
        const SizedBox(height: 16),
        _todo(theme, [
          'اختر تطبيق المساعد من القائمة التي تظهر.',
          'إذا لم تظهر التعليمات بجانب الملف، فالصقها هناك. هي منسوخة.',
          'أرسل الرسالة وانتظر الرد، ثم انسخه كاملاً.',
          'ارجع إلى هنا واضغط «نسخت الرد».',
        ]),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() => _byHand = true),
          child: const Text('ليس عندي تطبيق مساعد، أريد استخدام المتصفح'),
        ),
      ] else ...[
        SegmentedButton<int>(
          segments: [for (final (i, a) in _assistants.indexed) ButtonSegment(value: i, label: Text(a.$1))],
          selected: {_assistant},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _assistant = s.single),
        ),
        const SizedBox(height: 12),
        if (!_sent) ...[
          _mainButton('ابدأ مع $name', Icons.open_in_new, _startByHand),
          const SizedBox(height: 12),
          Text(
            _source == _Source.pdf
                ? 'ننسخ لك التعليمات، ونحفظ صفحاتك في ملف على جهازك، ونفتح $name في صفحة جديدة.'
                : 'ننسخ لك التعليمات، ونفتح $name في صفحة جديدة.',
            style: body,
          ),
        ] else ...[
          _todo(theme, [
            'في صفحة $name، الصق التعليمات في مربع الكتابة. هي منسوخة.',
            if (_source == _Source.pdf) 'أرفق ملف «${_file!.fileName(from, to)}» من مجلد التنزيلات.',
            if (_source == _Source.other) 'أرفق صور الدرس.',
            'أرسل الرسالة وانتظر الرد، ثم انسخه كاملاً.',
            'ارجع إلى هنا واضغط «نسخت الرد».',
          ]),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              TextButton(onPressed: _openAssistant, child: Text('افتح $name')),
              TextButton(onPressed: _copyAgain, child: const Text('انسخ التعليمات مجدداً')),
              if (_source == _Source.pdf)
                TextButton(
                  onPressed: () async {
                    try {
                      await _savePages();
                    } catch (_) {
                      if (mounted) showMessage(context, 'تعذّر حفظ الصفحات');
                    }
                  },
                  child: const Text('احفظ الملف مجدداً'),
                ),
            ],
          ),
        ],
      ],
      if (_sent) ...[const SizedBox(height: 16), _mainButton('نسخت الرد', Icons.check, () => _go(2))],
    ];
  }

  Widget _todo(ThemeData theme, List<String> items) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, text) in items.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(radius: 13, child: Text('${i + 1}', style: theme.textTheme.labelLarge)),
                const SizedBox(width: 10),
                Expanded(child: Text(bidiProse(text), style: theme.textTheme.bodyLarge?.copyWith(height: 1.6))),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  // Step 3: the reply.

  List<Widget> _replyStep(ThemeData theme) {
    final empty = _reply.text.trim().isEmpty;
    return [
      Text(
        'انسخ رد المساعد كاملاً كما هو، حتى لو بدا رموزاً غير مفهومة، ثم اضغط الزر.',
        style: theme.textTheme.bodyLarge?.copyWith(height: 1.7),
      ),
      const SizedBox(height: 16),
      _mainButton(
        empty ? 'الصق الرد وأنشئ الدرس' : 'أنشئ الدرس',
        empty ? Icons.content_paste : Icons.auto_awesome,
        empty ? _paste : _create,
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(_error!, style: TextStyle(color: theme.colorScheme.error, height: 1.5)),
      ],
      const SizedBox(height: 16),
      TextField(
        controller: _reply,
        minLines: 4,
        maxLines: 8,
        onChanged: (_) => setState(() => _error = null),
        decoration: const InputDecoration(hintText: 'أو الصق الرد هنا بنفسك', border: OutlineInputBorder()),
      ),
      const SizedBox(height: 16),
      Text(
        'قد يخطئ المساعد الذكي، فراجع الأسئلة مع مادتك. تستطيع تعديل أي سؤال أو حذفه.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const titles = ['اختر الدرس', 'اطلب الأسئلة من مساعد مجاني', 'الصق رد المساعد'];
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (popped, _) {
        // Whoever came straight to the last step goes back to the first.
        if (!popped) _go(_step == 2 && _sent ? 1 : 0);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('درس جديد'),
          actions: [
            PopupMenuButton<void>(
              itemBuilder: (_) => [
                PopupMenuItem(onTap: _openShared, child: const Text('فتح درس أرسله زميل (ملف txt)')),
              ],
            ),
          ],
        ),
        body: PageList(
          key: ValueKey(_step),
          children: [
            Text('الخطوة ${_step + 1} من 3', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(titles[_step], style: theme.textTheme.headlineSmall),
            const SizedBox(height: 20),
            ...switch (_step) {
              0 => _lesson(theme),
              1 => _assistantStep(theme),
              _ => _replyStep(theme),
            },
          ],
        ),
      ),
    );
  }
}
