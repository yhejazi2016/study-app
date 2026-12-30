import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../ui.dart';
import 'cards_screen.dart';
import 'edit_question.dart';
import 'map_screen.dart';
import 'quiz_screen.dart';
import 'share_sheet.dart';

/// One lesson: study it, check its questions, share it.
class SetScreen extends StatelessWidget {
  final String id;
  const SetScreen({super.key, required this.id});

  Future<void> _rename(BuildContext context, StudySet set) async {
    final title = TextEditingController(text: set.title), subject = TextEditingController(text: set.subject);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تعديل الاسم'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: title,
              decoration: const InputDecoration(labelText: 'عنوان الدرس'),
            ),
            TextField(
              controller: subject,
              decoration: const InputDecoration(labelText: 'المادة'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok == true && title.text.trim().isNotEmpty) {
      await Store.instance.update(set.copyWith(title: title.text.trim(), subject: subject.text.trim()));
    }
  }

  Future<void> _delete(BuildContext context, StudySet set) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الدرس؟'),
        content: const Text('تُحذف أسئلته وبطاقاته وأخطاؤك فيه من هذا الجهاز.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    Navigator.pop(context);
    await Store.instance.remove(set);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Store.instance,
    builder: (context, _) {
      final set = Store.instance.find(id);
      if (set == null) return const Scaffold(body: SizedBox());
      final theme = Theme.of(context);
      final mistakes = [
        for (final m in Store.instance.mistakes)
          if (m.set.id == set.id) m,
      ];
      void go(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
      return Scaffold(
        appBar: AppBar(
          title: StudyText(set.title),
          actions: [
            IconButton(
              tooltip: 'مشاركة',
              icon: const Icon(Icons.share_outlined),
              onPressed: () => shareSet(context, set),
            ),
            PopupMenuButton<void Function()>(
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(value: () => _rename(context, set), child: const Text('تعديل الاسم')),
                PopupMenuItem(value: () => _delete(context, set), child: const Text('حذف الدرس')),
              ],
            ),
          ],
        ),
        body: PageList(
          children: [
            if (set.questions.isNotEmpty) ...[
              Text('ابدأ المذاكرة', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              ModeTile(
                Icons.quiz,
                'اختبرني',
                '${questionsCount(set.questions.length)}. يظهر التصحيح والشرح بعد كل إجابة، وما تخطئ فيه يُحفظ لتعيده.',
                () => go(quizFor(set.title, [set])),
                main: true,
              ),
            ],
            if (mistakes.isNotEmpty)
              ModeTile(
                Icons.replay,
                'أعد أخطاءك في هذا الدرس',
                '${questionsCount(mistakes.length)}. يخرج السؤال من أخطائك بعد إجابتين صحيحتين متتاليتين.',
                () => go(QuizScreen(title: set.title, items: mistakes)),
              ),
            if (set.cards.isNotEmpty)
              ModeTile(
                Icons.style,
                'البطاقات',
                '${cardsCount(set.cards.length)} لحفظ المصطلحات والأفكار',
                () => go(CardsScreen(title: set.title, items: [for (final c in set.cards) (set: set, card: c)])),
              ),
            if (set.map != null)
              ModeTile(
                Icons.account_tree,
                'الخريطة الذهنية',
                'الدرس كله في نظرة واحدة، وبطاقات تشرح كل فرع',
                () => go(MapScreen(set: set)),
              ),
            if (set.questions.isNotEmpty)
              ExpansionTile(
                key: const PageStorageKey('review'),
                shape: const Border(),
                tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: const Icon(Icons.edit_note),
                title: const Text('الأسئلة وإجاباتها'),
                subtitle: const Text('للمراجعة أو لتعديل سؤال أو حذفه'),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      'هذه الأسئلة من إعداد الذكاء الاصطناعي، فعدّل ما تراه خطأ أو احذفه.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  for (final q in set.questions)
                    ExpansionTile(
                      key: PageStorageKey(q.id),
                      title: StudyText(q.text),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, o) in q.options.indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Directionality(
                              textDirection: textDirectionOf(q.text),
                              child: Row(
                                children: [
                                  Icon(
                                    i == q.answer ? Icons.check_circle : Icons.circle_outlined,
                                    size: 18,
                                    color: i == q.answer ? Colors.green.shade700 : theme.colorScheme.outline,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(child: StudyText(o, like: q.text)),
                                ],
                              ),
                            ),
                          ),
                        if (q.explanation != null) ...[
                          const SizedBox(height: 6),
                          StudyText(
                            q.explanation!,
                            like: q.text,
                            style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
                          ),
                        ],
                        Row(
                          children: [
                            TextButton.icon(
                              onPressed: () => editQuestion(context, set, q),
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('تعديل'),
                            ),
                            TextButton.icon(
                              onPressed: () => Store.instance.update(
                                set.copyWith(
                                  questions: [
                                    for (final x in set.questions)
                                      if (x.id != q.id) x,
                                  ],
                                ),
                              ),
                              icon: const Icon(Icons.delete_outline),
                              label: const Text('حذف'),
                            ),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
          ],
        ),
      );
    },
  );
}

/// One way to study, as a large row.
class ModeTile extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  /// The one to start with.
  final bool main;
  const ModeTile(this.icon, this.title, this.subtitle, this.onTap, {super.key, this.main = false});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Card(
      clipBehavior: Clip.antiAlias,
      color: main ? Theme.of(context).colorScheme.primary : null,
      child: ListTile(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: main ? 14 : 6),
        textColor: main ? Theme.of(context).colorScheme.onPrimary : null,
        iconColor: main ? Theme.of(context).colorScheme.onPrimary : null,
        titleTextStyle: main ? Theme.of(context).textTheme.titleLarge : null,
        leading: CircleAvatar(child: Icon(icon, color: Theme.of(context).colorScheme.onPrimaryContainer)),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    ),
  );
}
