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

  test('only text is read as text', () {
    expect(readText(utf8.encode('درس الخلية')), 'درس الخلية');
    expect(readText(Uint8List.fromList([0x50, 0x4B, 3, 4, 0, 0])), isNull);
    expect(readText(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), isNull);
  });
}
