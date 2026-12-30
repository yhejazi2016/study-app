import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../ui.dart';
import 'cards_screen.dart';
import 'map_screen.dart';
import 'quiz_screen.dart';
import 'set_screen.dart';

/// Questions in the short quiz of a subject.
const _short = 20;

/// All lessons of one subject studied together. Nothing is copied: the lessons
/// stay as they are, and a new one joins by itself.
class SubjectScreen extends StatelessWidget {
  final String subject;
  const SubjectScreen({super.key, required this.subject});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Store.instance,
    builder: (context, _) {
      final store = Store.instance, sets = store.lessonsOf(subject);
      final theme = Theme.of(context);
      final questions = sets.fold(0, (n, s) => n + s.questions.length);
      final cards = sets.fold(0, (n, s) => n + s.cards.length);
      final map = joinMaps(subject, sets);
      final mistakes = [
        for (final m in store.mistakes)
          if (m.set.subject == subject) m,
      ];
      void go(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
      return Scaffold(
        appBar: AppBar(title: StudyText(subject)),
        body: PageList(
          children: [
            Text('ادرس المادة كلها', style: theme.textTheme.titleMedium),
            const SizedBox(height: 10),
            if (questions > _short)
              ModeTile(
                Icons.bolt,
                'اختبار قصير',
                '$_short سؤالاً من كل الدروس، يبدأ بما أخطأت فيه وما لم تره بعد',
                () => go(quizFor(subject, sets, limit: _short)),
                main: true,
              ),
            if (questions > 0)
              ModeTile(
                Icons.quiz,
                'اختبرني في كل الأسئلة',
                questionsCount(questions),
                () => go(quizFor(subject, sets)),
                main: questions <= _short,
              ),
            if (mistakes.isNotEmpty)
              ModeTile(
                Icons.replay,
                'أعد أخطاءك في هذه المادة',
                questionsCount(mistakes.length),
                () => go(QuizScreen(title: subject, items: mistakes)),
              ),
            if (cards > 0)
              ModeTile(
                Icons.style,
                'البطاقات',
                '${cardsCount(cards)}، تبدأ بما لم تحفظه بعد',
                () => go(CardsScreen(title: subject, items: store.cardsOf(sets))),
              ),
            if (map != null)
              ModeTile(
                Icons.account_tree,
                'الخريطة الذهنية',
                'خريطة واحدة، ولكل درس فرع فيها',
                () => go(
                  MapScreen(
                    set: StudySet(id: 'subject', title: subject, createdAt: DateTime.now(), map: map),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text('دروس المادة', style: theme.textTheme.titleMedium),
            for (final s in sets)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: StudyText(s.title, align: TextAlign.right),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => go(SetScreen(id: s.id)),
              ),
          ],
        ),
      );
    },
  );
}

/// Asks which of [sets] belong together and what to call them.
Future<void> groupLessons(BuildContext context, List<StudySet> sets) async {
  final name = TextEditingController(), chosen = <StudySet>{};
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('اجمع الدروس في مادة'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: name,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'اسم المادة'),
                ),
                if (Store.instance.subjects.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final s in Store.instance.subjects)
                        ActionChip(label: Text(s), onPressed: () => setState(() => name.text = s)),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                for (final s in sets)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: StudyText(s.title, align: TextAlign.right),
                    value: chosen.contains(s),
                    onChanged: (on) => setState(() => on! ? chosen.add(s) : chosen.remove(s)),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: chosen.isEmpty || name.text.trim().isEmpty ? null : () => Navigator.pop(context, true),
            child: const Text('اجمعها'),
          ),
        ],
      ),
    ),
  );
  if (ok == true) await Store.instance.group(chosen, name.text.trim());
}
