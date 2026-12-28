import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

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
  bool _typed = false, _copied = false;
  String? _error;

  @override
  void dispose() {
    _subject.dispose();
    _material.dispose();
    _reply.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    if (_typed && _material.text.trim().length < 40) {
      showMessage(context, 'الصق نص الدرس أولاً، أو اختر «سأرفق ملفاً»');
      return;
    }
    final prompt = buildPrompt(
      PromptOptions(
        questions: _what.contains('questions'),
        cards: _what.contains('cards'),
        map: _what.contains('map'),
        count: _count,
        difficulty: _difficulty,
      ),
      material: _typed ? _material.text : '',
    );
    await Clipboard.setData(ClipboardData(text: prompt));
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

  Future<void> _openFile() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['txt', 'json']);
      if (f == null) return;
      _reply.text = utf8.decode(await f.readAsBytes(), allowMalformed: true);
      await _create();
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر فتح الملف');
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

  Widget _step(int n, String title, List<Widget> children) => Card(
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
    return Scaffold(
      appBar: AppBar(title: const Text('درس جديد')),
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
          _step(2, 'أرسل التعليمات إلى مساعد ذكي', [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.attach_file), label: Text('سأرفق ملفاً')),
                ButtonSegment(value: true, icon: Icon(Icons.notes), label: Text('عندي نص')),
              ],
              selected: {_typed},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _typed = s.single),
            ),
            const SizedBox(height: 12),
            if (_typed)
              TextField(
                controller: _material,
                minLines: 5,
                maxLines: 10,
                decoration: const InputDecoration(hintText: 'الصق نص الدرس هنا', border: OutlineInputBorder()),
              )
            else
              Text(
                'انسخ التعليمات، ثم افتح أحد المساعدات والصقها هناك، وأرفق معها ملف الدرس أو صوره.',
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _copy,
              icon: Icon(_copied ? Icons.check : Icons.copy),
              label: Text(_copied ? 'نُسخت، اضغط لنسخها من جديد' : 'نسخ التعليمات'),
            ),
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
          ]),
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
            TextButton.icon(
              onPressed: _openFile,
              icon: const Icon(Icons.folder_open),
              label: const Text('أو افتح ملفاً شاركه زميل'),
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
