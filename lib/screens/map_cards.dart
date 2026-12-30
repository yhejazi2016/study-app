import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../ui.dart';
import 'mindmap_view.dart' show branchColors;

/// A branch's colour, dark enough for white text.
Color _shade(BuildContext context, int branch) => branch < 0
    ? Theme.of(context).colorScheme.primary
    : Color.lerp(branchColors[branch % branchColors.length], Colors.black, .28)!;

/// Where to start reading: the whole map, or one of its branches.
class MapCardsMenu extends StatelessWidget {
  final StudySet set;
  const MapCardsMenu(this.set, {super.key});

  @override
  Widget build(BuildContext context) {
    final root = set.map!, cards = mapCards(root);
    void read(List<MapCard> some) => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MapCardsScreen(title: set.title, like: root.label, cards: some),
      ),
    );
    final branches = [
      for (final (i, b) in root.children.indexed)
        _Tile(
          label: b.label,
          like: root.label,
          count: cards.where((c) => c.branch == i).length,
          color: _shade(context, i),
          onTap: () => read([
            for (final c in cards)
              if (c.branch == i) c,
          ]),
        ),
    ];
    return PageList(
      children: [
        _Tile(
          label: 'اقرأ شرح الدرس كله',
          like: 'شرح',
          count: cards.length,
          color: _shade(context, -1),
          icon: Icons.auto_stories,
          onTap: () => read(cards),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < branches.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: branches[i]),
                  if (i + 1 < branches.length) ...[const SizedBox(width: 12), Expanded(child: branches[i + 1])],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  final String label, like;
  final int count;
  final Color color;
  final IconData? icon;
  final VoidCallback onTap;
  const _Tile({
    required this.label,
    required this.like,
    required this.count,
    required this.color,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 112),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (icon != null) ...[Icon(icon, color: Colors.white, size: 28), const SizedBox(height: 12)],
                StudyText(
                  label,
                  like: like,
                  align: TextAlign.start,
                  style: text.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.bold, height: 1.4),
                ),
                const SizedBox(height: 10),
                Text(cardsCount(count), style: text.bodySmall?.copyWith(color: Colors.white)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cards that explain the map's ideas. Nothing is hidden and nothing is marked:
/// the student reads and moves on.
class MapCardsScreen extends StatefulWidget {
  final String title, like;
  final List<MapCard> cards;
  const MapCardsScreen({super.key, required this.title, required this.like, required this.cards});
  @override
  State<MapCardsScreen> createState() => _MapCardsScreenState();
}

class _MapCardsScreenState extends State<MapCardsScreen> {
  // The next card shows at the edge, so it is clear that there is more.
  final _pages = PageController(viewportFraction: .9);
  int _at = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int to) => MediaQuery.disableAnimationsOf(context)
      ? _pages.jumpToPage(to)
      : _pages.animateToPage(to, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), cards = widget.cards;
    final color = _shade(context, cards[_at].branch), last = _at == cards.length - 1;
    return Scaffold(
      backgroundColor: Color.alphaBlend(color.withValues(alpha: .08), theme.colorScheme.surface),
      appBar: AppBar(
        title: StudyText(widget.title),
        backgroundColor: Colors.transparent,
        foregroundColor: theme.colorScheme.onSurface,
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: LinearProgressIndicator(
                    value: (_at + 1) / cards.length,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(3),
                    color: color,
                    backgroundColor: color.withValues(alpha: .18),
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: ScrollConfiguration(
                    // A mouse can drag the cards too.
                    behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                    child: PageView.builder(
                      controller: _pages,
                      // On a wide window the neighbours show whole, not cut.
                      clipBehavior: Clip.none,
                      itemCount: cards.length,
                      onPageChanged: (i) => setState(() => _at = i),
                      itemBuilder: (context, i) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: _Explained(
                          card: cards[i],
                          like: widget.like,
                          open: (n) {
                            final to = cards.indexWhere((c) => identical(c.node, n));
                            return to < 0 ? null : () => _go(to);
                          },
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 16, 28, 20),
                  child: Row(
                    children: [
                      IconButton.outlined(
                        tooltip: 'السابقة',
                        iconSize: 26,
                        color: color,
                        onPressed: _at == 0 ? null : () => _go(_at - 1),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      Expanded(
                        child: Text(
                          '${_at + 1} من ${cards.length}',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: color,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(120, 48),
                        ),
                        onPressed: last ? () => Navigator.pop(context) : () => _go(_at + 1),
                        iconAlignment: IconAlignment.end,
                        icon: Icon(last ? Icons.check : Icons.arrow_forward),
                        label: Text(last ? 'أنهيت' : 'التالية'),
                      ),
                    ],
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

/// One idea: its name on its branch's colour, what it means, and what branches
/// from it.
class _Explained extends StatelessWidget {
  final MapCard card;
  final String like;

  /// Goes to the card of an idea, or null when it has none here.
  final VoidCallback? Function(MindNode) open;
  const _Explained({required this.card, required this.like, required this.open});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), text = theme.textTheme, n = card.node;
    final color = _shade(context, card.branch);
    final meaning = n.explain ?? n.note;
    return Material(
      color: theme.colorScheme.surfaceContainerLowest,
      elevation: 3,
      shadowColor: color.withValues(alpha: .4),
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: Directionality(
        textDirection: textDirectionOf(like),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: color,
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (card.under != null) ...[
                      StudyText(
                        card.under!.label,
                        like: like,
                        style: text.bodyMedium?.copyWith(color: Colors.white),
                      ),
                      const SizedBox(height: 6),
                    ],
                    StudyText(
                      n.label,
                      like: like,
                      style: text.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (meaning != null) StudyText(meaning, like: like, style: text.titleMedium?.copyWith(height: 1.9)),
                    if (meaning != null && n.children.isNotEmpty) const SizedBox(height: 20),
                    for (final c in n.children)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _Child(c, like: like, color: color, onTap: open(c)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Child extends StatelessWidget {
  final MindNode node;
  final String like;
  final Color color;
  final VoidCallback? onTap;
  const _Child(this.node, {required this.like, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: color.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StudyText(
                      node.label,
                      like: like,
                      style: text.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    if (node.note != null) ...[
                      const SizedBox(height: 4),
                      StudyText(node.note!, like: like, style: text.bodyMedium?.copyWith(height: 1.6)),
                    ],
                  ],
                ),
              ),
              if (onTap != null) ...[const SizedBox(width: 8), Icon(Icons.chevron_right, color: color)],
            ],
          ),
        ),
      ),
    );
  }
}
