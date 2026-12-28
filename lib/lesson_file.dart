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

/// Why a PDF could not be opened, in words for the student.
class FileError implements Exception {
  final String message;
  const FileError(this.message);
}

/// What is wrong with [bytes] before any reader is needed, or null.
FileError? fileProblem(Uint8List bytes) {
  if (bytes.isEmpty) {
    return const FileError('الملف وصل فارغاً. إن كان محفوظاً على الإنترنت فنزّله إلى جهازك أولاً ثم اختره');
  }
  if (!isPdf(bytes)) {
    return const FileError('هذا ليس ملف PDF، حتى لو كان اسمه ينتهي بـ pdf. افتحه في برنامجه واحفظه بصيغة PDF');
  }
  return null;
}

/// A PDF the student opened. It is read and cut on their own device, so only
/// the pages they chose ever leave it.
class LessonFile {
  final String name;
  final PdfDocument document;
  final Uint8List _bytes;

  LessonFile._(this.name, this.document, this._bytes);

  /// Throws a [FileError] that names the cause.
  static Future<LessonFile> open(String name, Uint8List bytes) async {
    final problem = fileProblem(bytes);
    if (problem != null) throw problem;
    try {
      await pdfrxFlutterInitialize();
      // Downloads the reader the first time.
      await PdfrxEntryFunctions.instance.init();
    } catch (_) {
      // After a failed download the reader starts again only on a fresh page.
      throw const FileError('لم يكتمل تحميل قارئ الملفات، والملف نفسه قد يكون سليماً. تأكد من الإنترنت ثم حدّث الصفحة');
    }
    final PdfDocument document;
    try {
      document = await PdfDocument.openData(bytes, sourceName: name);
    } on PdfPasswordException {
      throw const FileError('هذا الملف محمي بكلمة مرور، فلا يمكن فتحه');
    } catch (e) {
      // The reader's own error code tells a damaged file from a full memory.
      if ('$e'.contains('FPDF_ERR')) throw const FileError('الملف تالف أو لم يكتمل تنزيله. نزّله من جديد ثم اختره');
      throw const FileError('لم يستطع المتصفح فتح هذا الملف، وقد يكون كبيراً على ذاكرة الجهاز. جرّب ملفاً أصغر');
    }
    if (document.pages.isEmpty) {
      await document.dispose();
      throw const FileError('لا توجد صفحات في هذا الملف');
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
