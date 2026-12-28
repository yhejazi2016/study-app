import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../ui.dart';
import 'cards_screen.dart';
import 'quiz_screen.dart';
import 'share_sheet.dart';

/// Every question and card the student got wrong, from all lessons.
class MistakesView extends StatefulWidget {
  const MistakesView({super.key});
  @override
  State<MistakesView> createState() => _MistakesViewState();
}

class _MistakesViewState extends State<MistakesView> {
  /// Null shows every subject.
  String? _subject;

  @override
  Widget build(BuildContext context) {
    final store = Store.instance;
    final all = store.mistakes, allCards = store.cardMistakes;
    if (all.isEmpty && allCards.isEmpty) {
      return const EmptyState(
        Icons.task_alt,
        'لا أخطاء هنا الآن. كل سؤال أو بطاقة تخطئ فيها تُحفظ في هذا الدفتر، وتخرج منه بعد إجابتين صحيحتين متتاليتين.',
      );
    }
    final subjects = {for (final m in all) m.set.subject, for (final m in allCards) m.set.subject};
    final subject = subjects.contains(_subject) ? _subject : null;
    final questions = [
      for (final m in all)
        if (subject == null || m.set.subject == subject) m,
    ];
    final cards = [
      for (final m in allCards)
        if (subject == null || m.set.subject == subject) m,
    ];
    final theme = Theme.of(context);
    void go(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

    return PageList(
      children: [
        if (subjects.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('الكل'),
                selected: subject == null,
                onSelected: (_) => setState(() => _subject = null),
              ),
              for (final s in subjects)
                ChoiceChip(
                  label: Text(s.isEmpty ? 'بدون مادة' : s),
                  selected: subject == s,
                  onSelected: (_) => setState(() => _subject = s),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (questions.isNotEmpty)
          FilledButton.icon(
            onPressed: () => go(QuizScreen(title: 'مراجعة الأخطاء', items: questions)),
            icon: const Icon(Icons.replay),
            label: Text('أعد الأسئلة (${questions.length})'),
          ),
        if (cards.isNotEmpty) ...[
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () => go(CardsScreen(title: 'بطاقات أخطأت فيها', items: cards)),
            icon: const Icon(Icons.style),
            label: Text('راجع البطاقات (${cards.length})'),
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => shareSet(
            context,
            StudySet(
              id: newId(),
              title: subject == null || subject.isEmpty ? 'أسئلة أخطأت فيها' : 'أسئلة أخطأت فيها في $subject',
              subject: subject ?? '',
              createdAt: DateTime.now(),
              questions: [for (final m in questions) m.question],
              cards: [for (final m in cards) m.card],
            ),
          ),
          icon: const Icon(Icons.share_outlined),
          label: const Text('شارك أخطائي كاختبار'),
        ),
        const SizedBox(height: 20),
        for (final m in questions)
          _Entry(m.question.text, m.set.title, store.progress[m.question.id]!, Icons.quiz_outlined, theme),
        for (final m in cards)
          _Entry(m.card.front, m.set.title, store.progress[m.card.id]!, Icons.style_outlined, theme),
      ],
    );
  }
}

class _Entry extends StatelessWidget {
  final String text, from;
  final Progress progress;
  final IconData icon;
  final ThemeData theme;
  const _Entry(this.text, this.from, this.progress, this.icon, this.theme);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      child: ListTile(
        leading: Icon(icon, color: theme.colorScheme.error),
        title: StudyText(text, align: TextAlign.right),
        subtitle: Text([bidiProse(from), if (progress.streak > 0) 'بقيت إجابة صحيحة واحدة ليخرج'].join(' · ')),
      ),
    ),
  );
}
