import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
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

/// Three steps with no server and no cost: choose, copy the instructions to a
/// free assistant, paste its reply.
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
  final _pdfStep = GlobalKey();
  bool _copied = false, _busy = false;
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
        _copied = false;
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
      if (mounted) setState(() => _copied = true);
    } catch (_) {
      if (!mounted) return;
      // A browser allows sharing only shortly after a tap, and cutting a big
      // file can take longer. The pages are kept, so a second tap is quick.
      if (!wasReady && file.isReady(from, to)) {
        showMessage(context, 'الصفحات جاهزة، اضغط الزر مرة أخرى لإرسالها');
      } else {
        showMessage(context, 'المشاركة غير متاحة هنا. احفظ الصفحات كملف ثم أرفقها في المساعد');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePages() async {
    final range = _range;
    if (range == null) return;
    final (from, to) = range;
    setState(() => _busy = true);
    try {
      final saved = await FilePicker.saveFile(
        fileName: _file!.fileName(from, to),
        bytes: await _file!.pages(from, to),
        mimeType: 'application/pdf',
      );
      // A browser only starts a download, and returns nothing.
      if ((saved != null || kIsWeb) && mounted) showMessage(context, 'حُفظت الصفحات على جهازك');
    } catch (_) {
      if (mounted) showMessage(context, 'تعذّر حفظ الصفحات');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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

  Future<void> _copy() async {
    if (_source == _Source.text && _material.text.trim().length < 40) {
      showMessage(context, 'الصق نص الدرس أولاً، أو اختر «ملف PDF»');
      return;
    }
    await Clipboard.setData(ClipboardData(text: _prompt()));
    if (!mounted) return;
    setState(() => _copied = true);
    showMessage(context, 'نُسخت التعليمات');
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
    if (mounted) showMessage(context, 'اضغط مطولاً داخل المربع واختر «لصق»');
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
        final step = _pdfStep.currentContext;
        if (_file != null && step != null && step.mounted) {
          await Scrollable.ensureVisible(step, duration: const Duration(milliseconds: 300));
        }
        if (_file != null && mounted) showMessage(context, 'هذا ملف درس، فحدد صفحاته ثم أرسلها إلى المساعد');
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
        throw const ReplyError('هذا محتوى ملف PDF، لا رد المساعد. اختر الملف من الخطوة 2');
      }
      if (text.contains('أنت معلّم خبير')) {
        throw const ReplyError('هذه هي التعليمات نفسها. أرسلها إلى المساعد، ثم الصق رده هنا');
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
            onChanged: (_) => setState(() => _copied = false),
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

  List<Widget> _pdfPart(ThemeData theme) {
    final file = _file, range = _range;
    final body = theme.textTheme.bodyMedium?.copyWith(height: 1.6);
    if (file == null) {
      return [
        Text('اختر ملف الدرس من جهازك، ثم حدد الصفحات التي تريدها. يبقى الملف على جهازك حتى ترسله بنفسك.', style: body),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy ? null : _pickPdf,
          icon: _busy ? _spinner : const Icon(Icons.picture_as_pdf),
          label: Text(_busy ? 'جارٍ فتح الملف…' : 'اختر ملف PDF'),
        ),
      ];
    }
    final count = range == null ? 0 : range.$2 - range.$1 + 1;
    return [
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
      else if (count > maxGoodPages)
        Text(
          'اخترت $count صفحة. الأفضل $maxGoodPages صفحة أو أقل في كل درس، حتى لا يتجاوز المساعد أجزاءً منها.',
          style: body,
        ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _busy || range == null ? null : _sendPages,
        icon: _busy ? _spinner : const Icon(Icons.send),
        label: Text(_busy ? 'جارٍ تجهيز الصفحات…' : 'أرسل الصفحات إلى المساعد'),
      ),
      const SizedBox(height: 8),
      Text('اختر تطبيق المساعد من القائمة. إذا لم تظهر التعليمات بجانب الملف، فالصقها هناك، فهي منسوخة.', style: body),
      const Divider(height: 32),
      Text('أو أرسلها يدوياً: احفظ الصفحات، وانسخ التعليمات، ثم الصقها في أحد المساعدات وأرفق الملف.', style: body),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _busy || range == null ? null : _savePages,
        icon: const Icon(Icons.download_outlined),
        label: const Text('حفظ الصفحات كملف'),
      ),
    ];
  }

  static const _spinner = SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));

  Widget _step(int n, String title, List<Widget> children, {Key? key}) => Card(
    key: key,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(radius: 14, child: Text('$n')),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subjects = Store.instance.subjects;
    final copyIcon = Icon(_copied ? Icons.check : Icons.copy);
    final copyLabel = Text(_copied ? 'نُسخت، اضغط لنسخها من جديد' : 'نسخ التعليمات');
    return Scaffold(
      appBar: AppBar(
        title: const Text('درس جديد'),
        actions: [
          PopupMenuButton<void>(
            itemBuilder: (_) => [PopupMenuItem(onTap: _openShared, child: const Text('فتح درس أرسله زميل (ملف txt)'))],
          ),
        ],
      ),
      body: PageList(
        children: [
          _step(1, 'اختر ما تريد', [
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
          ]),
          const SizedBox(height: 12),
          _step(2, 'أرسل الدرس إلى مساعد ذكي', [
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
                _copied = false;
              }),
            ),
            const SizedBox(height: 12),
            if (_source == _Source.pdf)
              ..._pdfPart(theme)
            else if (_source == _Source.text)
              TextField(
                controller: _material,
                minLines: 5,
                maxLines: 10,
                onChanged: (_) => _copied ? setState(() => _copied = false) : null,
                decoration: const InputDecoration(hintText: 'الصق نص الدرس هنا', border: OutlineInputBorder()),
              )
            else
              Text(
                'انسخ التعليمات، ثم افتح أحد المساعدات والصقها هناك، وأرفق معها صور الدرس أو أي ملف آخر.',
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
              ),
            const SizedBox(height: 12),
            if (_source != _Source.pdf || _file != null) ...[
              if (_source == _Source.pdf)
                OutlinedButton.icon(onPressed: _range == null ? null : _copy, icon: copyIcon, label: copyLabel)
              else
                FilledButton.icon(onPressed: _copy, icon: copyIcon, label: copyLabel),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (name, url) in _assistants)
                    OutlinedButton.icon(
                      onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(name),
                    ),
                ],
              ),
            ],
          ], key: _pdfStep),
          const SizedBox(height: 12),
          _step(3, 'الصق رد المساعد', [
            TextField(
              controller: _reply,
              minLines: 4,
              maxLines: 8,
              onChanged: (_) => setState(() => _error = null),
              decoration: const InputDecoration(
                hintText: 'الصق الرد كاملاً هنا، أو رابط مجموعة شاركها زميل',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error, height: 1.5)),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _reply.text.trim().isEmpty ? _paste : _create,
              icon: Icon(_reply.text.trim().isEmpty ? Icons.content_paste : Icons.auto_awesome),
              label: Text(_reply.text.trim().isEmpty ? 'لصق الرد وإنشاء الدرس' : 'إنشاء الدرس'),
            ),
          ]),
          const SizedBox(height: 12),
          Text(
            'قد يخطئ المساعد الذكي، فراجع الأسئلة مع مادتك. تستطيع تعديل أي سؤال أو حذفه.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
          ),
        ],
      ),
    );
  }
}
