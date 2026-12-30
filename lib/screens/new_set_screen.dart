import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart' show PdfPageView;

import '../config.dart';
import '../server.dart';
import '../lesson_file.dart';
import '../lesson.dart';
import '../share.dart';
import '../store.dart';
import '../ui.dart';
import 'set_screen.dart';
import 'shared_screen.dart';

enum _Source { pdf, photos, text }

/// The student picks a file, photos or text and gets the lesson back as
/// questions, cards and a map.
class NewSetScreen extends StatefulWidget {
  const NewSetScreen({super.key});
  @override
  State<NewSetScreen> createState() => _NewSetScreenState();
}

class _NewSetScreenState extends State<NewSetScreen> {
  final _subject = TextEditingController(), _material = TextEditingController();
  final _what = {'questions', 'cards', 'map'};
  int _count = 15;
  Difficulty _difficulty = Difficulty.mixed;
  _Source _source = _Source.pdf;
  LessonFile? _file;
  final _from = TextEditingController(), _to = TextEditingController();

  final _photos = <Uint8List>[];

  bool _busy = false;
  String? _error;

  /// Why no lesson can be made now, if so.
  String? _over = apiUrl.isEmpty ? 'إنشاء الدروس غير متاح الآن.' : null;

  @override
  void initState() {
    super.initState();
    if (_over == null) {
      serverIsOpen().then((open) {
        if (!open && mounted && !_busy) setState(() => _over = budgetOver);
      });
    }
  }

  @override
  void dispose() {
    _subject.dispose();
    _material.dispose();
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

  /// Pages found to hold no lesson, and those of them the student took back.
  Map<int, PageSkip> _skips = {};
  final _kept = <int>{};

  /// What goes into the lesson.
  List<int> get _pages => switch (_range) {
    null => const [],
    (final from, final to) => [
      for (var p = from; p <= to; p++)
        if (!_skips.containsKey(p) || _kept.contains(p)) p,
    ],
  };

  /// Looks through the chosen pages, so that blank pages and a book's cover and
  /// contents do not take a lesson's place. Beyond [_mostChecked] it takes too long.
  Future<void> _findSkips() async {
    final file = _file, range = _range;
    if (file == null || range == null) return;
    final skips = <int, PageSkip>{};
    for (var p = range.$1; p <= range.$2 && p < range.$1 + _mostChecked; p++) {
      if (await file.skipOf(p) case final skip?) skips[p] = skip;
      if (!mounted || _file != file || _range != range) return;
    }
    setState(() => _skips = skips);
  }

  static const _mostChecked = 60;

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
        _error = null;
        _from.text = '1';
        _to.text = '${file.pageCount < maxGoodPages ? file.pageCount : maxGoodPages}';
        _skips = {};
        _kept.clear();
      });
      _findSkips();
      await old?.dispose();
    } on FileError catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPhotos() async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.image);
      if (picked.isEmpty || !mounted) return;
      setState(() => _busy = true);
      for (final f in picked) {
        if (_photos.length >= maxPhotos) {
          if (mounted) showMessage(context, 'الحد $maxPhotos صور في الدرس الواحد');
          break;
        }
        _photos.add(await shrinkPhoto(await f.readAsBytes()));
      }
    } catch (_) {
      if (mounted) showMessage(context, 'تعذّر فتح الصورة. جرّب صورة أخرى');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _make() async {
    if (!_hasText()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_source == _Source.pdf) await _findSkips();
      final pages = _source == _Source.pdf ? _pages : const <int>[];
      if (_source == _Source.pdf && pages.isEmpty) return;
      final json = await makeLesson(
        device: Store.instance.deviceId,
        options: LessonOptions(
          questions: _what.contains('questions'),
          cards: _what.contains('cards'),
          map: _what.contains('map'),
          count: _count,
          difficulty: _difficulty,
        ),
        files: switch (_source) {
          _Source.pdf => [await _file!.pages(pages)],
          _Source.photos => _photos,
          _Source.text => const [],
        },
        text: _source == _Source.text ? _material.text.trim() : '',
        pages: pages,
      );
      final set = readLesson(json, subject: _subject.text);
      // Kept even if the student left meanwhile, because it is already paid for.
      await Store.instance.add(set);
      if (!mounted) return;
      await Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => SetScreen(id: set.id)));
    } on DirectError catch (e) {
      if (!mounted) return;
      setState(() => e.used ? _over = e.message : _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر إعداد الدرس من هذه الصفحات. جرّب صفحات أخرى');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _hasText() {
    if (_source != _Source.text || _material.text.trim().length >= 40) return true;
    showMessage(context, 'الصق نص الدرس أولاً');
    return false;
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
        if (_file != null && mounted) showMessage(context, 'هذا ملف درس، فحدد صفحاته ثم اضغط الزر أسفلها');
        return;
      }
      final text = readText(bytes);
      if (text == null) {
        showMessage(context, 'هذا ليس درساً من زميل. ملف الزميل ينتهي بـ txt');
        return;
      }
      final shared = decodeLink(text);
      if (shared == null) {
        showMessage(context, 'هذا ليس درساً من زميل');
        return;
      }
      await Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => SharedScreen(set: shared)));
    } catch (_) {
      if (mounted) showMessage(context, 'تعذّر فتح الملف');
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
            onChanged: (_) {
              setState(() => _error = null);
              _findSkips();
            },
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

  List<Widget> _lesson(ThemeData theme) {
    final file = _file, range = _range;
    final body = theme.textTheme.bodyMedium?.copyWith(height: 1.6);
    final small = theme.textTheme.bodySmall?.copyWith(height: 1.6);
    final chosen = switch (_source) {
      _Source.pdf => file != null,
      _Source.photos => _photos.isNotEmpty,
      _Source.text => true,
    };
    return [
      SegmentedButton<_Source>(
        segments: const [
          ButtonSegment(value: _Source.pdf, label: Text('ملف PDF')),
          ButtonSegment(value: _Source.photos, label: Text('صور')),
          ButtonSegment(value: _Source.text, label: Text('نص')),
        ],
        selected: {_source},
        showSelectedIcon: false,
        onSelectionChanged: _busy
            ? null
            : (s) => setState(() {
                _source = s.single;
                _error = null;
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
      else if (_source == _Source.photos)
        ..._photoPicker()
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
        else ...[
          if (_skips.keys.any((p) => p >= range.$1 && p <= range.$2)) ..._skipped(range, body),
          if (_pages.length > maxGoodPages)
            Text(
              'اخترت ${_pages.length} صفحة. الأفضل $maxGoodPages صفحة أو أقل في كل درس، حتى لا تسقط أجزاء منها.',
              style: body,
            ),
        ],
      ],
      const SizedBox(height: 16),
      _options(theme),
      if (chosen) ...[
        const SizedBox(height: 16),
        _mainButton(
          'أنشئ الدرس',
          Icons.auto_awesome,
          _over == null && (_source != _Source.pdf || _pages.isNotEmpty) ? _make : null,
          busy: 'نقرأ الدرس ونكتب الأسئلة…',
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: theme.colorScheme.error, height: 1.5)),
        ],
      ],
      const SizedBox(height: 12),
      Text(
        _busy && chosen ? 'قد يستغرق ذلك دقيقة أو أكثر. أبقِ هذه الصفحة مفتوحة.' : 'يُرسل ما تختاره إلى خادم التطبيق ليقرأه الذكاء الاصطناعي، ولا نحفظه على الخادم. قد يخطئ الذكاء الاصطناعي، فراجع الأسئلة مع مادتك.',
        textAlign: TextAlign.center,
        style: small,
      ),
    ];
  }

  /// The pages left out, each one tap away from coming back.
  List<Widget> _skipped((int, int) range, TextStyle? body) => [
    Text(
      _pages.isEmpty
          ? 'كل الصفحات التي اخترتها تبدو بلا درس. اختر صفحات أخرى، أو اضغط الصفحة التي تريدها.'
          : 'استبعدنا صفحات تبدو بلا درس. اضغط أي صفحة لتعيدها.',
      style: body,
    ),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final MapEntry(key: page, value: skip) in _skips.entries)
          if (page >= range.$1 && page <= range.$2)
            FilterChip(
              label: Text('ص $page: ${skip.label}'),
              selected: _kept.contains(page),
              onSelected: _busy ? null : (on) => setState(() => on ? _kept.add(page) : _kept.remove(page)),
            ),
      ],
    ),
    const SizedBox(height: 8),
  ];

  List<Widget> _photoPicker() => [
    if (_photos.isNotEmpty) ...[
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, photo) in _photos.indexed)
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    photo,
                    width: 96,
                    height: 128,
                    fit: BoxFit.cover,
                    semanticLabel: 'الصورة ${i + 1}',
                  ),
                ),
                PositionedDirectional(
                  top: 0,
                  end: 0,
                  child: IconButton.filledTonal(
                    iconSize: 18,
                    tooltip: 'احذف الصورة ${i + 1}',
                    onPressed: _busy ? null : () => setState(() => _photos.removeAt(i)),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
        ],
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _busy || _photos.length >= maxPhotos ? null : _pickPhotos,
        icon: const Icon(Icons.add_photo_alternate),
        label: const Text('أضف صوراً أخرى'),
      ),
    ] else
      _mainButton('اختر صور الدرس', Icons.photo_library, _pickPhotos, busy: 'جارٍ تجهيز الصور…'),
  ];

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
          Text('اختر الدرس', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 20),
          if (_over != null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '$_over\nدروسك المحفوظة تبقى معك، وتستطيع مراجعتها في أي وقت.',
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          ..._lesson(theme),
        ],
      ),
    );
  }
}
