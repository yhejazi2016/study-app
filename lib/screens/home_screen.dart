import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models.dart';
import '../store.dart';
import '../ui.dart';
import 'about_screen.dart';
import 'cards_screen.dart';
import 'mistakes_view.dart';
import 'new_set_screen.dart';
import 'set_screen.dart';
import 'subject_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  void _new() => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NewSetScreen()));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Store.instance,
    builder: (context, _) {
      final store = Store.instance;
      final mistakes = store.mistakes.length + store.cardMistakes.length;
      return Scaffold(
        appBar: AppBar(
          title: Text(_tab == 0 ? appName : 'أخطائي'),
          actions: [
            IconButton(
              tooltip: 'عن التطبيق',
              icon: const Icon(Icons.info_outline),
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
            ),
          ],
        ),
        floatingActionButton: _tab == 0 && store.sets.isNotEmpty
            ? FloatingActionButton.extended(onPressed: _new, icon: const Icon(Icons.add), label: const Text('درس جديد'))
            : null,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.school_outlined),
              selectedIcon: Icon(Icons.school),
              label: 'دروسي',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: mistakes > 0,
                label: Text('$mistakes'),
                child: const Icon(Icons.assignment_late_outlined),
              ),
              label: 'أخطائي',
            ),
          ],
        ),
        body: _tab == 1
            ? const MistakesView()
            : store.sets.isEmpty
            ? EmptyState(
                Icons.auto_stories_outlined,
                'حوّل أي درس أو محاضرة إلى أسئلة اختيار وبطاقات وخريطة ذهنية، ثم راجع أخطاءك وشاركها مع زملائك.',
                action: FilledButton.icon(
                  onPressed: _new,
                  icon: const Icon(Icons.add),
                  label: const Text('أضف أول درس'),
                ),
              )
            : _Library(store),
      );
    },
  );
}

class _Library extends StatelessWidget {
  final Store store;
  const _Library(this.store);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final due = store.dueCards(DateTime.now());
    final groups = <String, List<StudySet>>{};
    for (final s in store.sets) {
      groups.putIfAbsent(s.subject, () => []).add(s);
    }
    return PageList(
      bottom: 96,
      children: [
        if (due.isNotEmpty) ...[
          Card(
            color: theme.colorScheme.secondaryContainer,
            child: ListTile(
              leading: const Icon(Icons.style),
              title: Text('بطاقات حان وقت مراجعتها: ${due.length}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => CardsScreen(title: 'مراجعة اليوم', items: due),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        for (final MapEntry(key: subject, value: sets) in groups.entries) ...[
          if (groups.length > 1 || subject.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 8),
              child: Text(subject.isEmpty ? 'بدون مادة' : subject, style: theme.textTheme.titleMedium),
            ),
          if (subject.isNotEmpty && sets.length > 1)
            ModeTile(
              Icons.library_books,
              'ادرس المادة كلها',
              'اختبار وبطاقات وخريطة من ${lessonsCount(sets.length)} معاً',
              () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SubjectScreen(subject: subject))),
              main: true,
            ),
          if (subject.isEmpty && store.sets.length > 1)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => groupLessons(context, sets),
                icon: const Icon(Icons.library_add_check_outlined),
                label: const Text('اجمع دروساً في مادة لتدرسها معاً'),
              ),
            ),
          for (final s in sets) Padding(padding: const EdgeInsets.only(bottom: 8), child: _SetTile(s, store)),
        ],
      ],
    );
  }
}

class _SetTile extends StatelessWidget {
  final StudySet set;
  final Store store;
  const _SetTile(this.set, this.store);

  @override
  Widget build(BuildContext context) {
    final ids = [for (final q in set.questions) q.id, for (final c in set.cards) c.id];
    final known = ids.where((id) => (store.progress[id]?.streak ?? 0) > 0).length;
    final contents = [
      if (set.questions.isNotEmpty) questionsCount(set.questions.length),
      if (set.cards.isNotEmpty) cardsCount(set.cards.length),
      if (set.map != null) 'خريطة ذهنية',
    ].join(' · ');
    void openSet() => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SetScreen(id: set.id)));
    return Semantics(
      button: true,
      label: [set.title, contents, if (ids.isNotEmpty) 'أتقنت $known من ${ids.length}'].join('، '),
      onTap: openSet,
      excludeSemantics: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: openSet,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudyText(set.title, align: TextAlign.right, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(contents, style: Theme.of(context).textTheme.bodySmall),
                if (ids.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ExcludeSemantics(
                    child: LinearProgressIndicator(
                      value: known / ids.length,
                      minHeight: 6,
                      // An empty bar must not look like a full one.
                      backgroundColor: Theme.of(context).colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
