import 'package:material_ui/material_ui.dart';

import '../celebrate.dart';
import '../store.dart';
import '../ui.dart';

/// Flashcards: read the front, recall, turn it over, say whether you knew it.
/// Cards not known come back at the end of the same session.
class CardsScreen extends StatefulWidget {
  final String title;
  final List<CardItem> items;
  const CardsScreen({super.key, required this.title, required this.items});
  @override
  State<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends State<CardsScreen> {
  late final _queue = [...widget.items];
  final _missed = <String>{};
  int _seen = 0;
  bool _open = false;

  void _answer(bool knew) {
    final item = _queue.removeAt(0);
    final id = item.card.id;
    // Only the first try in a session counts; repeats are practice.
    if (!_missed.contains(id)) {
      Store.instance.record(id, knew, card: true);
      _seen++;
    }
    if (!knew) {
      _missed.add(id);
      _queue.add(item);
    }
    setState(() => _open = false);
    if (_queue.isEmpty) celebrate(context, big: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = widget.items.length;
    if (_queue.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: StudyText(widget.title)),
        body: EmptyState(
          Icons.celebration_outlined,
          'أنهيت البطاقات كلها ($total)\nعرفت ${total - _missed.length} من أول مرة. '
          '${_missed.isEmpty ? 'ستعود البطاقات في موعد مراجعتها.' : 'البقية في دفتر أخطائك.'}',
          action: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
        ),
      );
    }
    final card = _queue.first.card;
    return Scaffold(
      appBar: AppBar(
        title: StudyText(widget.title),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: LinearProgressIndicator(value: _seen / total, minHeight: 4),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text(
                  _seen < total ? 'البطاقة ${_seen + 1} من $total' : 'إعادة ما لم تعرفه',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Card(
                    elevation: 2,
                    color: _open ? theme.colorScheme.secondaryContainer : theme.colorScheme.surface,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => setState(() => _open = !_open),
                      child: SizedBox.expand(
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(24),
                            child: AnimatedSwitcher(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              child: Column(
                                key: ValueKey((card.id, _open)),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (card.under != null) ...[
                                    StudyText(
                                      card.under!,
                                      like: card.front,
                                      align: TextAlign.center,
                                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                  StudyText(
                                    _open ? card.back : card.front,
                                    like: card.front,
                                    align: TextAlign.center,
                                    style: (_open ? theme.textTheme.titleLarge : theme.textTheme.headlineSmall)
                                        ?.copyWith(height: 1.6),
                                  ),
                                  const SizedBox(height: 20),
                                  Text(
                                    _open
                                        ? (card.page == null ? '' : 'ص ${card.page}')
                                        : 'تذكّر الإجابة ثم اضغط البطاقة',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (_open)
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _answer(true),
                          icon: const Icon(Icons.check),
                          label: const Text('عرفتها'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _answer(false),
                          icon: const Icon(Icons.close),
                          label: const Text('لم أعرفها'),
                        ),
                      ),
                    ],
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonal(
                      onPressed: () => setState(() => _open = true),
                      child: const Text('اعرض الإجابة'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
