import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models.dart';
import '../ui.dart';
import 'mindmap_summary.dart';

const branchColors = [
  Color(0xFF1E88E5),
  Color(0xFFE53935),
  Color(0xFF43A047),
  Color(0xFFFB8C00),
  Color(0xFF8E24AA),
  Color(0xFF00897B),
  Color(0xFFD81B60),
  Color(0xFF6D4C41),
];

class MapOutline extends StatelessWidget {
  final MindNode root;
  final void Function(MindNode, Color) onTap;
  const MapOutline(this.root, {super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    void walk(MindNode n, int depth, Color color) {
      rows.add(
        InkWell(
          onTap: () => onTap(n, color),
          child: Padding(
            padding: EdgeInsetsDirectional.only(start: 20.0 * depth, top: 6, bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Icon(
                    depth == 0 ? Icons.circle : Icons.circle_outlined,
                    size: depth == 0 ? 12 : 10,
                    color: color,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: studyProse(n.label, like: root.label),
                          style: TextStyle(fontWeight: depth == 0 ? FontWeight.bold : FontWeight.w600, color: color),
                        ),
                        if (n.note != null)
                          TextSpan(
                            text: '\n${studyProse(n.note!, like: root.label)}',
                            style: const TextStyle(height: 1.5),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      for (final c in n.children) {
        walk(c, depth + 1, color);
      }
    }

    rows.add(StudyText(root.label, style: Theme.of(context).textTheme.titleLarge));
    for (var i = 0; i < root.children.length; i++) {
      walk(root.children[i], 0, branchColors[i % branchColors.length]);
    }
    return Directionality(
      textDirection: textDirectionOf(root.label),
      child: ListView(padding: const EdgeInsets.all(16), children: rows),
    );
  }
}

// ---------------------------------------------------------------- drawing

class _Box {
  final MindNode node;
  final int depth;
  final Color color;
  final _Box? parent;
  final TextPainter label;
  final TextPainter? note;
  final Size size;
  Offset center = Offset.zero;
  double side = 0; // 1 = right of the centre, -1 = left, 0 = the centre itself
  final children = <_Box>[];

  _Box(this.node, this.depth, this.color, this.parent, this.label, this.note, this.size);

  Rect get rect => Rect.fromCenter(center: center, width: size.width, height: size.height);
}

const _padH = 14.0, _padV = 9.0, _gapH = 48.0, _gapV = 14.0;

/// Lays the map out like a hand-drawn mind map: the topic in the middle,
/// main branches split between right (first, as Arabic is read) and left.
class _Layout {
  final List<_Box> boxes = [];
  late final Size size;

  /// [noteLines] cuts long notes; null shows them in full.
  _Layout(MindNode root, TextScaler scaler, Color primary, {int? noteLines = 4}) {
    _Box make(MindNode n, int depth, Color color, _Box? parent) {
      final maxW = depth == 0
          ? 220.0
          : depth == 1
          ? 190.0
          : 170.0;
      final label = TextPainter(
        text: TextSpan(
          text: studyProse(n.label, like: root.label),
          style: TextStyle(
            fontFamily: appFont,
            fontSize: depth == 0
                ? 19
                : depth == 1
                ? 16
                : 14,
            fontWeight: depth <= 1 ? FontWeight.bold : FontWeight.w600,
            color: depth <= 1 ? Colors.white : const Color(0xFF212121),
            height: 1.3,
          ),
        ),
        textDirection: textDirectionOf(n.label, like: root.label),
        textAlign: TextAlign.center,
        textScaler: scaler,
      )..layout(maxWidth: maxW);
      final note = n.note == null
          ? null
          : (TextPainter(
              text: TextSpan(
                text: studyProse(n.note!, like: root.label),
                style: TextStyle(
                  fontFamily: appFont,
                  fontSize: 12,
                  color: depth <= 1 ? Colors.white.withValues(alpha: .9) : const Color(0xFF616161),
                  height: 1.35,
                ),
              ),
              textDirection: textDirectionOf(n.note!, like: root.label),
              textAlign: TextAlign.center,
              textScaler: scaler,
              maxLines: noteLines,
              ellipsis: noteLines == null ? null : '…',
            )..layout(maxWidth: maxW));
      final w = math.max(label.width, note?.width ?? 0) + 2 * _padH;
      final h = label.height + (note == null ? 0 : note.height + 4) + 2 * _padV;
      final box = _Box(n, depth, color, parent, label, note, Size(w, h));
      boxes.add(box);
      for (var i = 0; i < n.children.length; i++) {
        final c = depth == 0 ? branchColors[i % branchColors.length] : color;
        box.children.add(make(n.children[i], depth + 1, c, box));
      }
      return box;
    }

    final centre = make(root, 0, primary, null);

    final heights = <_Box, double>{};
    double height(_Box b) => heights[b] ??= math.max(
      b.size.height,
      b.children.isEmpty ? 0 : b.children.map(height).reduce((a, c) => a + c) + _gapV * (b.children.length - 1),
    );

    // Split main branches, in order, where both sides come out closest in height.
    final hs = [for (final b in centre.children) height(b)];
    final total = hs.fold(0.0, (s, h) => s + h);
    var split = hs.length, best = double.infinity, acc = 0.0;
    for (var i = 1; i <= hs.length; i++) {
      acc += hs[i - 1];
      final diff = (total - 2 * acc).abs();
      if (diff < best) {
        best = diff;
        split = i;
      }
    }
    final right = centre.children.sublist(0, split), left = centre.children.sublist(split);

    // Column widths per side and depth, so each level lines up.
    final colW = <(double, int), double>{};
    void measure(_Box b, double side) {
      b.side = side;
      colW[(side, b.depth)] = math.max(colW[(side, b.depth)] ?? 0, b.size.width);
      for (final c in b.children) {
        measure(c, side);
      }
    }

    for (final b in right) {
      measure(b, 1);
    }
    for (final b in left) {
      measure(b, -1);
    }

    double innerEdge(double side, int depth) {
      var x = centre.size.width / 2 + _gapH;
      for (var d = 1; d < depth; d++) {
        x += (colW[(side, d)] ?? 0) + _gapH;
      }
      return x * side;
    }

    // Places a subtree in the band starting at [top]; returns the node's centre y.
    double place(_Box b, double top) {
      final h = height(b);
      double cy;
      if (b.children.isEmpty) {
        cy = top + h / 2;
      } else {
        final kids = b.children.map(height).reduce((a, c) => a + c) + _gapV * (b.children.length - 1);
        var y = top + (h - kids) / 2;
        final ys = <double>[];
        for (final c in b.children) {
          ys.add(place(c, y));
          y += height(c) + _gapV;
        }
        cy = (ys.first + ys.last) / 2;
      }
      final inner = innerEdge(b.side, b.depth);
      b.center = Offset(inner + b.side * b.size.width / 2, cy);
      return cy;
    }

    for (final group in [right, left]) {
      if (group.isEmpty) continue;
      final h = group.map(height).reduce((a, c) => a + c) + _gapV * 2 * (group.length - 1);
      var y = -h / 2;
      for (final b in group) {
        place(b, y);
        y += height(b) + _gapV * 2;
      }
    }

    var bounds = centre.rect;
    for (final b in boxes) {
      bounds = bounds.expandToInclude(b.rect);
    }
    const margin = 32.0;
    final shift = Offset(margin - bounds.left, margin - bounds.top);
    for (final b in boxes) {
      b.center += shift;
    }
    size = Size(bounds.width + 2 * margin, bounds.height + 2 * margin);
  }

  _Box? hit(Offset p) {
    for (final b in boxes) {
      if (b.rect.inflate(4).contains(p)) return b;
    }
    return null;
  }
}

class _MapPainter extends CustomPainter {
  final _Layout layout;
  _MapPainter(this.layout);

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in layout.boxes) {
      final p = b.parent;
      if (p == null) continue;
      final start = p.depth == 0 ? p.center : Offset(p.center.dx + b.side * p.size.width / 2, p.center.dy);
      final end = Offset(b.center.dx - b.side * b.size.width / 2, b.center.dy);
      final mid = (start.dx + end.dx) / 2;
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(mid, start.dy, mid, end.dy, end.dx, end.dy);
      canvas.drawPath(
        path,
        Paint()
          ..color = b.color.withValues(alpha: b.depth == 1 ? .9 : .7)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = b.depth == 1
              ? 5
              : b.depth == 2
              ? 3
              : 2,
      );
    }
    for (final b in layout.boxes) {
      final r = RRect.fromRectAndRadius(b.rect, Radius.circular(b.depth == 0 ? 24 : 14));
      if (b.depth <= 1) {
        canvas.drawRRect(r.shift(const Offset(0, 2)), Paint()..color = Colors.black.withValues(alpha: .12));
        canvas.drawRRect(r, Paint()..color = b.color);
      } else {
        canvas.drawRRect(r, Paint()..color = Colors.white);
        canvas.drawRRect(
          r,
          Paint()
            ..color = b.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }
      final top = b.rect.top + _padV;
      b.label.paint(canvas, Offset(b.center.dx - b.label.width / 2, top));
      b.note?.paint(canvas, Offset(b.center.dx - b.note!.width / 2, top + b.label.height + 4));
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => old.layout != layout;
}

/// The drawn map, which the student can pan and zoom. Tapping an idea opens it.
class MindMapView extends StatefulWidget {
  final StudySet map;
  final void Function(MindNode, Color) onTap;
  const MindMapView({super.key, required this.map, required this.onTap});

  @override
  State<MindMapView> createState() => _MindMapViewState();
}

class _MindMapViewState extends State<MindMapView> {
  final _transform = TransformationController();
  _Layout? _layout;
  Size? _fittedTo;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final primary = Theme.of(context).colorScheme.primary;
    final layout = _layout ??= _Layout(widget.map.map!, scaler, primary);
    return LayoutBuilder(
      builder: (context, c) {
        final view = c.biggest;
        if (_fittedTo != view) {
          // Start with the whole map in view (unless it would be unreadably small), centred.
          _fittedTo = view;
          final s = math.max(
            .35,
            math.min(1.0, math.min(view.width / layout.size.width, view.height / layout.size.height) * .96),
          );
          final mid = layout.boxes.first.center.dy * s;
          _transform.value = Matrix4.identity()
            ..translateByDouble((view.width - layout.size.width * s) / 2, view.height / 2 - mid, 0, 1)
            ..scaleByDouble(s, s, 1, 1);
        }
        return ColoredBox(
          color: const Color(0xFFF7F9FC),
          child: InteractiveViewer(
            transformationController: _transform,
            constrained: false,
            boundaryMargin: EdgeInsets.all(math.max(view.width, view.height)),
            minScale: .2,
            maxScale: 3,
            child: GestureDetector(
              onTapUp: (d) {
                final b = layout.hit(d.localPosition);
                if (b != null) widget.onTap(b.node, b.color);
              },
              child: CustomPaint(size: layout.size, painter: _MapPainter(layout)),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- picture

/// A file name made from the title, without characters that file systems refuse.
String safeFileName(String title) {
  final name = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F\u200E\u200F\u202A-\u202E]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  // Android allows 255 bytes, and an Arabic letter takes two.
  final short = String.fromCharCodes(name.runes.take(60)).trim();
  return short.isEmpty ? 'درس' : short;
}

/// The whole map as a PNG, with its title above and the app's name below.
/// Notes are written in full, because a picture cannot be tapped to read more.
/// [summary] draws the coloured summary instead of the tree.
Future<Uint8List> renderMindMap(StudySet map, {String? subject, required Color primary, bool summary = false}) async {
  final Size body;
  final void Function(Canvas) paintBody;
  if (summary) {
    final layout = SummaryColumns(map.map!);
    body = layout.size;
    paintBody = layout.paint;
  } else {
    final layout = _Layout(map.map!, TextScaler.noScaling, primary, noteLines: null);
    body = layout.size;
    paintBody = (canvas) => _MapPainter(layout).paint(canvas, layout.size);
  }
  final width = math.max(body.width, 480.0);

  TextPainter text(String s, double size, Color color, [FontWeight weight = FontWeight.normal]) => TextPainter(
    text: TextSpan(
      text: studyProse(s),
      style: TextStyle(fontFamily: appFont, fontSize: size, color: color, fontWeight: weight, height: 1.35),
    ),
    textDirection: textDirectionOf(s),
    textAlign: TextAlign.center,
  )..layout(maxWidth: width - 48);

  final title = text(map.title, 26, primary, FontWeight.bold);
  final under = subject == null ? null : text(subject, 16, const Color(0xFF616161));
  // The tree shows this note in its centre.
  final intro = summary && map.map!.note != null ? text(map.map!.note!, 15, const Color(0xFF616161)) : null;
  final brand = text('$appName · $appTagline', 15, primary, FontWeight.bold);
  final note = text(
    summary
        ? 'أُعدّ هذا الملخص بالذكاء الاصطناعي، فراجعه مع مادتك'
        : 'أُعدّت هذه الخريطة بالذكاء الاصطناعي، فراجعها مع مادتك',
    12,
    const Color(0xFF616161),
  );

  final header = 24 + title.height + (under?.height ?? 0) + (intro?.height ?? 0);
  final footer = 12 + brand.height + note.height + 20;
  final size = Size(width, header + body.height + footer);
  // Sharp enough to zoom into, within what older phones can draw in one piece.
  final scale = math.min(3.0, 4096 / size.longestSide);

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
  void centred(TextPainter t, double y) => t.paint(canvas, Offset((width - t.width) / 2, y));
  centred(title, 24);
  if (under != null) centred(under, 24 + title.height);
  if (intro != null) centred(intro, header - intro.height);
  canvas
    ..save()
    ..translate((width - body.width) / 2, header);
  paintBody(canvas);
  canvas.restore();
  final bottom = header + body.height + 12;
  centred(brand, bottom);
  centred(note, bottom + brand.height);

  final picture = recorder.endRecording();
  final image = await picture.toImage((size.width * scale).floor(), (size.height * scale).floor());
  picture.dispose();
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return Uint8List.fromList(data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  } finally {
    image.dispose();
  }
}
