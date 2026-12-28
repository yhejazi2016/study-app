import 'dart:convert';
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

/// Pages in one lesson beyond which the model tends to skim.
const maxGoodPages = 20;

/// Whether [bytes] are a PDF, whatever the file is called. Readers accept a
/// little junk before the header.
bool isPdf(Uint8List bytes) {
  final start = bytes.length < 1024 ? bytes : Uint8List.sublistView(bytes, 0, 1024);
  return latin1.decode(start).contains('%PDF-');
}

/// The text in [bytes], or null for a picture, a Word file and the like.
String? readText(Uint8List bytes) {
  if (bytes.contains(0)) return null;
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

/// A PDF the student opened. It is read and cut on their own device, so only
/// the pages they chose ever leave it.
class LessonFile {
  final String name;
  final PdfDocument document;
  final Uint8List _bytes;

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

  /// A PDF of pages [from] to [to] only, counted from 1.
  Future<Uint8List> pages(int from, int to) async {
    if (from == 1 && to == pageCount) return _bytes;
    final part = await PdfDocument.createNew(sourceName: '$name-$from-$to');
    try {
      part.pages = document.pages.sublist(from - 1, to);
      return await part.encodePdf();
    } finally {
      await part.dispose();
    }
  }

  Future<void> dispose() => document.dispose();
}
