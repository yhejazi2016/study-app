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
      void go(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
      return Scaffold(
        appBar: AppBar(
          title: Text(bidiProse(set.title)),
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
            if (set.questions.isNotEmpty)
              _Mode(Icons.quiz, 'اختبرني', questionsCount(set.questions.length), () => go(quizFor(set))),
            if (set.cards.isNotEmpty)
              _Mode(
                Icons.style,
                'البطاقات',
                cardsCount(set.cards.length),
                () => go(CardsScreen(title: set.title, items: [for (final c in set.cards) (set: set, card: c)])),
              ),
            if (set.map != null)
              _Mode(Icons.account_tree, 'الخريطة الذهنية', '${set.map!.count - 1} فكرة', () => go(MapScreen(set: set))),
            if (set.questions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('راجع الأسئلة', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'هذه الأسئلة من إعداد الذكاء الاصطناعي، فعدّل ما تراه خطأ أو احذفه.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final q in set.questions)
                ExpansionTile(
                  key: PageStorageKey(q.id),
                  title: StudyText(q.text, align: TextAlign.right),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, o) in q.options.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Icon(
                              i == q.answer ? Icons.check_circle : Icons.circle_outlined,
                              size: 18,
                              color: i == q.answer ? Colors.green.shade700 : theme.colorScheme.outline,
                            ),
                            const SizedBox(width: 8),
                            Expanded(child: StudyText(o, align: TextAlign.right)),
                          ],
                        ),
                      ),
                    if (q.explanation != null) ...[
                      const SizedBox(height: 6),
                      StudyText(q.explanation!, style: theme.textTheme.bodySmall?.copyWith(height: 1.6)),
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
          ],
        ),
      );
    },
  );
}

class _Mode extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  const _Mode(this.icon, this.title, this.subtitle, this.onTap);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CircleAvatar(child: Icon(icon)),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    ),
  );
}
