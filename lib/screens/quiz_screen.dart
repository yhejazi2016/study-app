import 'package:material_ui/material_ui.dart';

import '../celebrate.dart';
import '../models.dart';
import '../store.dart';
import '../ui.dart';

/// Questions one at a time, with the answer and its explanation right after
/// each choice. Mistakes go to the notebook.
class QuizScreen extends StatefulWidget {
  final String title;
  final List<Item> items;

  /// False when trying a shared set that was not saved.
  final bool keep;
  const QuizScreen({super.key, required this.title, required this.items, this.keep = true});
  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  late List<Item> _items = widget.items;
  final _chosen = <int, int>{};
  int _index = 0, _streak = 0;
  bool _done = false;
  Offset? _touch;

  int get _correct => _chosen.entries.where((e) => e.value == _items[e.key].question.answer).length;

  void _choose(int option) {
    if (_chosen.containsKey(_index)) return;
    final q = _items[_index].question;
    final correct = option == q.answer;
    setState(() {
      _chosen[_index] = option;
      _streak = correct ? _streak + 1 : 0;
    });
    if (widget.keep) Store.instance.record(q.id, correct);
    if (correct) celebrate(context, origin: _touch, big: isStreakMilestone(_streak));
  }

  void _next() {
    setState(() => _index < _items.length - 1 ? _index++ : _done = true);
    if (_done && _correct * 100 >= _items.length * 80) celebrate(context, big: true);
  }

  void _restart(List<Item> items) => setState(() {
    _items = items;
    _chosen.clear();
    _index = 0;
    _streak = 0;
    _done = false;
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: _done ? StudyText(widget.title) : Text('السؤال ${_index + 1} من ${_items.length}'),
      bottom: _done
          ? null
          : PreferredSize(
              preferredSize: const Size.fromHeight(4),
              child: LinearProgressIndicator(value: (_index + 1) / _items.length, minHeight: 4),
            ),
    ),
    body: Listener(onPointerDown: (e) => _touch = e.position, child: _done ? _summary() : _question()),
    bottomNavigationBar: _done || !_chosen.containsKey(_index)
        ? null
        : SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CheerLine(
                    key: ValueKey(_index),
                    correct: _chosen[_index] == _items[_index].question.answer,
                    streak: _streak,
                    turn: _index,
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _next,
                    child: Text(_index < _items.length - 1 ? 'السؤال التالي' : 'عرض النتيجة'),
                  ),
                ],
              ),
            ),
          ),
  );

  Widget _question() {
    final q = _items[_index].question;
    final chosen = _chosen[_index];
    final theme = Theme.of(context);
    final right = chosen == q.answer;
    final direction = textDirectionOf(q.text);
    final letters = direction == TextDirection.rtl ? 'أبجدهو' : 'ABCDEF';
    return PageList(
      key: ValueKey(_index),
      children: [
        StudyText(q.text, style: theme.textTheme.titleLarge?.copyWith(height: 1.6)),
        const SizedBox(height: 20),
        for (var o = 0; o < q.options.length; o++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Directionality(
              textDirection: direction,
              child: _Option(
                letter: o < 6 ? letters[o] : '${o + 1}',
                text: q.options[o],
                question: q.text,
                state: chosen == null
                    ? _OptionState.open
                    : o == q.answer
                    ? _OptionState.right
                    : o == chosen
                    ? _OptionState.wrong
                    : _OptionState.idle,
                onTap: () => _choose(o),
              ),
            ),
          ),
        if (chosen != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: (right ? Colors.green : Colors.red).withValues(alpha: .07),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  right ? 'إجابة صحيحة' : 'إجابة خاطئة',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: right ? Colors.green.shade800 : Colors.red.shade800,
                  ),
                ),
                if (q.explanation != null) ...[
                  const SizedBox(height: 8),
                  StudyText(q.explanation!, like: q.text, style: const TextStyle(height: 1.6)),
                ],
                if (q.page != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    // A page number alone says little when several lessons are studied together.
                    'ص ${q.page} من ${_items.any((i) => i.set.id != _items[_index].set.id) ? studyProse('«${_items[_index].set.title}»') : 'مادتك'}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                if (!right && widget.keep) ...[
                  const SizedBox(height: 8),
                  Text('حُفظ السؤال في دفتر أخطائك.', style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _summary() {
    final total = _items.length;
    final percent = _correct * 100 / total;
    final wrong = [
      for (var i = 0; i < total; i++)
        if (_chosen[i] != _items[i].question.answer) _items[i],
    ];
    return PageList(
      children: [
        const SizedBox(height: 32),
        CountUp(
          value: percent,
          builder: (v) => Text(
            '${v.round()}%',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displayMedium
                ?.copyWith(color: gradeColor(percent), fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 8),
        Text('أجبت صحيحاً عن $_correct من $total', textAlign: TextAlign.center),
        const SizedBox(height: 32),
        if (wrong.isNotEmpty) ...[
          FilledButton.icon(
            onPressed: () => _restart(wrong),
            icon: const Icon(Icons.replay),
            label: Text('أعد ما أخطأت فيه (${wrong.length})'),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
      ],
    );
  }
}

enum _OptionState { open, idle, right, wrong }

class _Option extends StatelessWidget {
  final String letter, text, question;
  final _OptionState state;
  final VoidCallback onTap;
  const _Option({
    required this.letter,
    required this.text,
    required this.question,
    required this.state,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color? accent, IconData? icon) = switch (state) {
      _OptionState.right => (Colors.green.shade700, Icons.check),
      _OptionState.wrong => (Colors.red.shade700, Icons.close),
      _ => (null, null),
    };
    return Material(
      color: accent?.withValues(alpha: .12) ?? scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: accent ?? scheme.outlineVariant, width: accent == null ? 1 : 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: state == _OptionState.open ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: accent ?? scheme.surfaceContainerHighest,
                child: icon != null
                    ? Icon(icon, size: 18, color: Colors.white)
                    : Text(letter, style: TextStyle(color: scheme.onSurface)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StudyText(text, like: question, style: const TextStyle(fontSize: 17)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the questions of [sets], those not yet known first, or only the first [limit].
QuizScreen quizFor(String title, List<StudySet> sets, {int? limit}) {
  final progress = Store.instance.progress;
  int rank(Item i) => switch (progress[i.question.id]) {
    final p? when p.inNotebook => 0,
    null => 1,
    _ => 2,
  };
  final items = <Item>[
    for (final s in sets)
      for (final q in s.questions) (set: s, question: q),
  ]..shuffle();
  return QuizScreen(
    title: title,
    items: [
      for (var r = 0; r < 3; r++)
        for (final i in items)
          if (rank(i) == r) i,
    ].take(limit ?? items.length).toList(),
  );
}
