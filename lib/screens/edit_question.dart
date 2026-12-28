import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../ui.dart';

/// Lets the student correct a question the model got wrong.
Future<void> editQuestion(BuildContext context, StudySet set, Question q) =>
    showDialog<void>(context: context, builder: (_) => _EditQuestion(set, q));

class _EditQuestion extends StatefulWidget {
  final StudySet set;
  final Question question;
  const _EditQuestion(this.set, this.question);
  @override
  State<_EditQuestion> createState() => _EditQuestionState();
}

class _EditQuestionState extends State<_EditQuestion> {
  late final _text = TextEditingController(text: widget.question.text);
  late final _explanation = TextEditingController(text: widget.question.explanation);
  late final _options = [for (final o in widget.question.options) TextEditingController(text: o)];
  late int _answer = widget.question.answer;

  @override
  void dispose() {
    for (final c in [_text, _explanation, ..._options]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Each field follows the language typed in it, and an empty one the question.
  TextDirection _direction(TextEditingController c) =>
      textDirectionOf(c.text.trim().isEmpty ? _text.text : c.text, like: _text.text);

  bool get _valid => [_text, ..._options].every((c) => c.text.trim().isNotEmpty);

  Future<void> _save() async {
    final old = widget.question;
    final explanation = _explanation.text.trim();
    final edited = Question(
      // A different right answer makes the old record meaningless.
      id: _answer == old.answer ? old.id : newId(),
      text: _text.text.trim(),
      options: [for (final o in _options) o.text.trim()],
      answer: _answer,
      explanation: explanation.isEmpty ? null : explanation,
      page: old.page,
    );
    Navigator.pop(context);
    await Store.instance.update(
      widget.set.copyWith(questions: [for (final q in widget.set.questions) q.id == old.id ? edited : q]),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('تعديل السؤال'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: RadioGroup<int>(
          groupValue: _answer,
          onChanged: (v) => setState(() => _answer = v!),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _text,
                textDirection: _direction(_text),
                maxLines: null,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'السؤال'),
              ),
              const SizedBox(height: 16),
              const Text('اختر الدائرة بجانب الإجابة الصحيحة'),
              for (final (i, c) in _options.indexed)
                Row(
                  children: [
                    Radio<int>(value: i),
                    Expanded(
                      child: TextField(
                        controller: c,
                        textDirection: _direction(c),
                        maxLines: null,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _explanation,
                textDirection: _direction(_explanation),
                maxLines: null,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'الشرح'),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
      FilledButton(onPressed: _valid ? _save : null, child: const Text('حفظ')),
    ],
  );
}
