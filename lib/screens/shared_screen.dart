import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../ui.dart';
import 'quiz_screen.dart';
import 'set_screen.dart';

/// What someone sees when they open a shared link: they can try it at once,
/// or keep it with their own lessons.
class SharedScreen extends StatelessWidget {
  final StudySet set;
  const SharedScreen({super.key, required this.set});

  Future<void> _save(BuildContext context) async {
    await Store.instance.add(set);
    if (!context.mounted) return;
    await Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => SetScreen(id: set.id)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('درس مشترك')),
    body: EmptyState(
      Icons.group_outlined,
      [
        'أرسل لك زميل: ${set.title}',
        [
          if (set.questions.isNotEmpty) questionsCount(set.questions.length),
          if (set.cards.isNotEmpty) cardsCount(set.cards.length),
          if (set.map != null) 'خريطة ذهنية',
        ].join(' · '),
      ].join('\n'),
      action: Column(
        children: [
          FilledButton.icon(
            onPressed: () => _save(context),
            icon: const Icon(Icons.bookmark_add_outlined),
            label: const Text('أضفه إلى دروسي'),
          ),
          if (set.questions.isNotEmpty) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => QuizScreen(
                    title: set.title,
                    items: [for (final q in set.questions) (set: set, question: q)],
                    keep: false,
                  ),
                ),
              ),
              icon: const Icon(Icons.play_arrow),
              label: const Text('جرّب الأسئلة دون حفظ'),
            ),
          ],
        ],
      ),
    ),
  );
}
