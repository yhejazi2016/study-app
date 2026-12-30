import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../config.dart';
import '../models.dart';
import '../ui.dart';
import 'cards_screen.dart';
import 'mindmap_summary.dart';
import 'mindmap_view.dart';

enum _Look {
  map('خريطة'),
  summary('ملخص'),
  outline('قائمة'),
  cards('بطاقات');

  final String label;
  const _Look(this.label);
}

/// The lesson's mind map: drawn, as coloured rows, as a list or as flashcards.
class MapScreen extends StatefulWidget {
  final StudySet set;
  const MapScreen({super.key, required this.set});
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  _Look _look = _Look.map;
  bool _busy = false;

  Future<void> _export({required bool share}) async {
    setState(() => _busy = true);
    try {
      final set = widget.set;
      final png = await renderMindMap(
        set,
        subject: set.subject.isEmpty ? null : set.subject,
        primary: Theme.of(context).colorScheme.primary,
        summary: _look == _Look.summary,
      );
      final name = '${safeFileName(set.title)}.png';
      if (share) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(png, mimeType: 'image/png')],
            fileNameOverrides: [name],
            text: '${set.title}\nمن تطبيق $appName',
          ),
        );
      } else {
        final saved = await FilePicker.saveFile(fileName: name, bytes: png, mimeType: 'image/png');
        if ((saved != null || kIsWeb) && mounted) showMessage(context, 'حُفظت الصورة على جهازك');
      }
    } catch (_) {
      if (mounted) showMessage(context, 'تعذّر تجهيز الصورة. حاول مجدداً');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showNode(MindNode n, Color color) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudyText(
              n.label,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color, fontWeight: FontWeight.bold),
            ),
            if (n.note != null) ...[
              const SizedBox(height: 8),
              StudyText(n.note!, like: n.label, style: const TextStyle(height: 1.6)),
            ],
            for (final c in n.children) StudyText('• ${c.label}', like: n.label, style: const TextStyle(height: 1.8)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: StudyText(widget.set.title),
      actions: [
        PopupMenuButton<bool>(
          tooltip: 'مشاركة أو حفظ كصورة',
          enabled: !_busy,
          icon: Icon(_busy ? Icons.hourglass_top : Icons.image_outlined),
          onSelected: (share) => _export(share: share),
          itemBuilder: (_) => const [
            PopupMenuItem(value: true, child: Text('مشاركة كصورة')),
            PopupMenuItem(value: false, child: Text('حفظ كصورة')),
          ],
        ),
      ],
    ),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SegmentedButton<_Look>(
            segments: [for (final l in _Look.values) ButtonSegment(value: l, label: Text(l.label))],
            selected: {_look},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _look = s.single),
          ),
        ),
        Expanded(
          child: switch (_look) {
            _Look.map => MindMapView(map: widget.set, onTap: _showNode),
            _Look.summary => SummaryView(map: widget.set, onTap: _showNode),
            _Look.outline => MapOutline(widget.set.map!, onTap: _showNode),
            _Look.cards => _MapCards(widget.set),
          },
        ),
      ],
    ),
  );
}

/// Flashcards from the map: all of it, or one branch at a time.
class _MapCards extends StatelessWidget {
  final StudySet set;
  const _MapCards(this.set);

  @override
  Widget build(BuildContext context) {
    final groups = mapCards(set), all = [for (final g in groups) ...g];
    final branches = set.map!.children;
    void study(String title, List<Flashcard> cards) => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CardsScreen(title: title, items: [for (final c in cards) (set: set, card: c)]),
      ),
    );
    return PageList(
      children: [
        const Text('على وجه البطاقة فكرة من الخريطة، وعلى ظهرها شرحها وما يتفرع منها.'),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => study(set.title, all),
          icon: const Icon(Icons.style),
          label: Text('ادرس الخريطة كلها (${cardsCount(all.length)})'),
        ),
        const SizedBox(height: 20),
        Text('أو اختر فرعاً', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        for (final (i, b) in branches.indexed)
          if (groups[i + 1].isNotEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.circle, size: 16, color: branchColors[i % branchColors.length]),
              title: StudyText(b.label, like: set.map!.label, align: TextAlign.right),
              subtitle: Text(cardsCount(groups[i + 1].length)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => study(b.label, groups[i + 1]),
            ),
      ],
    );
  }
}
