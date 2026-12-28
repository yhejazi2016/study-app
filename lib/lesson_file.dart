import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

/// Pages in one request beyond which a free assistant tends to skim.
const maxGoodPages = 20;

/// A PDF the student opened. It is read and cut on their own device; nothing
/// is uploaded.
class LessonFile {
  final String name;
  final PdfDocument document;
  final Uint8List _bytes;
  (int, int)? _cutRange;
  Uint8List? _cut;

  LessonFile._(this.name, this.document, this._bytes);

  static Future<LessonFile> open(String name, Uint8List bytes) async {
    await pdfrxFlutterInitialize();
    final document = await PdfDocument.openData(bytes, sourceName: name);
    if (document.pages.isEmpty) {
      await document.dispose();
      throw const FormatException('no pages');
    }
    return LessonFile._(name, document, bytes);
  }

  int get pageCount => document.pages.length;

  /// Whether [pages] can be had without waiting.
  bool isReady(int from, int to) => (from == 1 && to == pageCount) || _cutRange == (from, to);

  /// A PDF of pages [from] to [to] only, counted from 1.
  Future<Uint8List> pages(int from, int to) async {
    if (from == 1 && to == pageCount) return _bytes;
    if (_cutRange == (from, to)) return _cut!;
    final part = await PdfDocument.createNew(sourceName: '$name-$from-$to');
    try {
      part.pages = document.pages.sublist(from - 1, to);
      // An exact copy: sharing on the web sends the whole buffer behind the list.
      final cut = Uint8List.fromList(await part.encodePdf());
      _cutRange = (from, to);
      return _cut = cut;
    } finally {
      await part.dispose();
    }
  }

  String fileName(int from, int to) {
    final base = name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
    return from == 1 && to == pageCount ? '$base.pdf' : '$base ($from-$to).pdf';
  }

  Future<void> dispose() => document.dispose();
}
