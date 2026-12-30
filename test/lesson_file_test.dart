import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/lesson_file.dart';

void main() {
  test('a PDF is known by its contents, not its name', () {
    expect(isPdf(utf8.encode('%PDF-1.7\n...')), isTrue);
    expect(isPdf(Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('%PDF-1.4')])), isTrue);
    expect(isPdf(utf8.encode('جرّب «الخلية» على ذاكِر\n#s=abc')), isFalse);
    expect(isPdf(Uint8List(0)), isFalse);
  });

  test('an empty file and a file of another kind are told apart', () {
    expect(fileProblem(Uint8List(0))!.message, contains('فارغاً'));
    expect(fileProblem(Uint8List.fromList([0x50, 0x4B, 3, 4]))!.message, contains('ليس ملف PDF'));
    expect(fileProblem(utf8.encode('%PDF-1.7\n...')), isNull);
  });

  test('pages before the first lesson of a book are known by their words', () {
    PageSkip? at(String text, {int page = 3, int of = 120}) => skipByText(text, page: page, pageCount: of);
    expect(at('المُحْتَوَيات\nالوحدة الأولى'), PageSkip.contents);
    expect(at('Cells ........ 4\n' * 8, page: 118), PageSkip.contents);
    expect(at('الوحدة الأولى: البناء الإلكتروني للذرة\nالوحدة الثانية\nاحملتويات'), PageSkip.contents);
    expect(at('مــقــدمــة\nالحمد لله الذي علم بالقلم'), PageSkip.preface);
    expect(at('قررت وزارة التربية والتعليم تدريس هذا الكتاب', page: 2), PageSkip.credits);
    expect(at('الكيمياء\nفريق التأليف', page: 1), PageSkip.cover);
    expect(at('مقدمة في الخلية', of: 12), isNull, reason: 'a short file opens with its own lesson');
    expect(at('مقدمة في الخلية', page: 60), isNull);
    expect(at('الدرس الأول: المناخ وعناصره'), isNull);
    expect(at(''), isNull, reason: 'a scanned page has no text');
  });

  test('a frame around nothing is a blank page, and a faint scan is not', () {
    Uint8List page(int Function(int x, int y) grey) => Uint8List.fromList([
      for (var y = 0; y < 80; y++)
        for (var x = 0; x < 60; x++) ...List.filled(4, grey(x, y)),
    ]);
    expect(isBlankPicture(page((x, y) => x == 3 || y == 3 ? 0 : 255), 60, 80), isTrue);
    expect(isBlankPicture(page((x, y) => y == 40 && x > 20 && x < 30 ? 190 : 245), 60, 80), isFalse);
  });

  test('only text is read as text', () {
    expect(readText(utf8.encode('درس الخلية')), 'درس الخلية');
    expect(readText(Uint8List.fromList([0x50, 0x4B, 3, 4, 0, 0])), isNull);
    expect(readText(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), isNull);
  });
}
