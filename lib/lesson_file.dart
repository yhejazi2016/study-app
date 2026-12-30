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

/// Why a page is left out of the lesson unless the student wants it.
enum PageSkip {
  blank('فارغة'),
  cover('غلاف'),
  credits('بيانات الكتاب'),
  preface('مقدمة'),
  contents('فهرس');

  final String label;
  const PageSkip(this.label);
}

final _notLetters = RegExp(r'[^a-z\u0621-\u063A\u0641-\u064A]');

/// Letters alone, so that stretched, vowelled and oddly spaced words compare.
String _letters(String text) =>
    text.toLowerCase().replaceAll(RegExp('[أإآٱ]'), 'ا').replaceAll('ة', 'ه').replaceAll(_notLetters, '');

/// A line of a table of contents: dots that lead to a page number.
final _leader = RegExp(r'(\.\s?){5,}\s*[\d٠-٩]+|[\d٠-٩]+\s*(\.\s?){5,}');

/// The heading, also as some files misplace its letters.
const _contents = ['المحتويات', 'احملتويات', 'املحتويات', 'الفهرس', 'فهرسالم'];

/// Pages before the first lesson of a book, known by their words. In a short
/// file a page called «مقدمة» is likely the lesson's own, so it stays.
PageSkip? skipByText(String text, {required int page, required int pageCount}) {
  final all = _letters(text), start = all.length > 40 ? all.substring(0, 40) : all;
  bool opens(List<String> words) => words.any((w) {
    final i = start.indexOf(w);
    return i >= 0 && i <= 12;
  });
  if (opens(const [..._contents, 'tableofcontents']) ||
      all.startsWith('contents') ||
      _leader.allMatches(text).length >= 6) {
    return PageSkip.contents;
  }
  if (pageCount < 40 || page > 15) return null;
  const credits = [
    'قررتوزاره',
    'حقوقالطبع',
    'جميعالحقوقمحفوظه',
    'لجنهالمناهج',
    'isbn',
    'allrightsreserved',
    'copyright',
  ];
  if (credits.any(all.contains)) return PageSkip.credits;
  if (page == 1 && all.isNotEmpty && all.length < 400) return PageSkip.cover;
  if (opens(const ['المقدمه', 'مقدمه', 'تقديم', 'تمهيد', 'شكروتقدير', 'اهداء', 'preface', 'foreword', 'acknowledg'])) {
    return PageSkip.preface;
  }
  // Some files give the page's heading after its rows.
  if (_contents.any(all.contains)) return PageSkip.contents;
  return null;
}

/// Whether a picture of a page ([width] by [height], four bytes a point) has
/// nothing inside its margins, where a frame or a page number may be.
bool isBlankPicture(Uint8List pixels, int width, int height) {
  var low = 255, high = 0;
  for (var y = height ~/ 8; y < height - height ~/ 8; y++) {
    for (var x = width ~/ 8; x < width - width ~/ 8; x++) {
      final green = pixels[(y * width + x) * 4 + 1];
      if (green < low) low = green;
      if (green > high) high = green;
    }
  }
  return high - low < 24;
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

  final _skips = <int, Future<PageSkip?>>{};

  /// Why [page], counted from 1, holds no lesson, or null when it may.
  Future<PageSkip?> skipOf(int page) => _skips[page] ??= _skipOf(page);

  Future<PageSkip?> _skipOf(int page) async {
    try {
      final p = document.pages[page - 1];
      final text = (await p.loadText())?.fullText ?? '';
      final skip = skipByText(text, page: page, pageCount: pageCount);
      // A scanned page has no text either, so look at the page itself.
      if (skip != null || _letters(text).length > 20) return skip;
      final width = 200, height = (200 * p.height / p.width).round();
      final image = await p.render(
        width: width,
        height: height,
        fullWidth: width.toDouble(),
        fullHeight: height.toDouble(),
        backgroundColor: 0xFFFFFFFF,
      );
      if (image == null) return null;
      try {
        return isBlankPicture(image.pixels, image.width, image.height) ? PageSkip.blank : null;
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null; // In doubt the page stays.
    }
  }

  /// A PDF of [chosen] pages only, counted from 1.
  Future<Uint8List> pages(List<int> chosen) async {
    if (chosen.length == pageCount) return _bytes;
    final part = await PdfDocument.createNew(sourceName: '$name-${chosen.first}-${chosen.last}');
    try {
      part.pages = [for (final page in chosen) document.pages[page - 1]];
      return await part.encodePdf();
    } finally {
      await part.dispose();
    }
  }

  Future<void> dispose() => document.dispose();
}
