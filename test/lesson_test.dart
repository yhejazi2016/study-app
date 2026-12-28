import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/lesson.dart';
import 'package:study_app/models.dart';

const q1 = '{"text":"س1","options":["أ1","ب1","ج1","د1"],"answer":2,"explanation":"لأن","page":"3"}';
const q2 = '{"text":"س2","options":["أ2","ب2","ج2","د2"],"answer":4,"explanation":"","page":""}';
String right(Question q) => q.options[q.answer];

void main() {
  test('keeps the right answer after mixing the options', () {
    for (var seed = 0; seed < 20; seed++) {
      final s = readLesson('{"title":"درس","questions":[$q1,$q2]}', subject: ' أحياء ', random: Random(seed));
      expect((s.title, s.subject), ('درس', 'أحياء'));
      expect([for (final q in s.questions) right(q)], ['ب1', 'د2']);
      expect([for (final q in s.questions) q.page], ['3', null]);
    }
  });

  test('options that point to other options stay in place', () {
    for (var seed = 0; seed < 10; seed++) {
      final s = readLesson(
        '{"questions":[{"text":"؟","options":["س","ص","ع","جميع ما سبق"],"answer":4}]}',
        random: Random(seed),
      );
      expect(s.questions.single.options, ['س', 'ص', 'ع', 'جميع ما سبق']);
    }
  });

  test('drops questions without a valid answer and half-empty cards', () {
    final s = readLesson(
      '{"questions":[$q1,{"text":"؟","options":["س","ص"],"answer":3},{"text":"؟","options":["س","س"],"answer":1}],'
      '"cards":[{"front":"ف","back":"ب"},{"front":"ف","back":""}]}',
    );
    expect((s.questions.length, s.cards.length), (1, 1));
  });

  test('a map alone names the lesson, and nothing at all is an error', () {
    expect(readLesson('{"map":{"label":"الخلية","children":[{"label":"النواة"}]}}').title, 'الخلية');
    expect(() => readLesson('{"title":"س","questions":[],"map":{"label":"س"}}'), throwsFormatException);
    expect(() => readLesson('<html>'), throwsFormatException);
  });
}
