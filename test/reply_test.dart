import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/models.dart';
import 'package:study_app/prompt.dart';
import 'package:study_app/reply.dart';

const q1 = '{"text":"س1","options":["أ1","ب1","ج1","د1"],"answer":2,"explanation":"لأن","page":"3"}';
const q2 = '{"text":"س2","options":["أ2","ب2","ج2","د2"],"answer":4,"explanation":"","page":""}';
String right(Question q) => q.options[q.answer];

void main() {
  test('reads a fenced reply with words around it and keeps the right answer after mixing', () {
    for (var seed = 0; seed < 20; seed++) {
      final r = readReply('تفضل:\n```json\n{"title":"درس","questions":[$q1,$q2]}\n```\nبالتوفيق', random: Random(seed));
      expect(r.set.title, 'درس');
      expect([for (final q in r.set.questions) right(q)], ['ب1', 'د2']);
      expect(r.set.questions.first.page, '3');
      expect(r.set.questions.last.page, isNull);
      expect((r.skipped, r.truncated), (0, false));
    }
  });

  test('a reply cut half-way keeps the complete questions only', () {
    final full = '{"title":"درس","questions":[$q1,$q2]}';
    final cut = readReply(full.substring(0, full.indexOf('ج2')));
    expect(cut.set.questions.map(right), ['ب1']);
    expect(cut.truncated, isTrue);
  });

  test('cut inside a later list keeps the lists before it', () {
    final r = readReply('{"title":"درس","questions":[$q1],"cards":[{"front":"ف","back":"ب"},{"front":"نا');
    expect((r.set.questions.length, r.set.cards.length), (1, 1));
  });

  test('forgives trailing commas, curly quotes, raw quotes and LaTeX backslashes', () {
    final r = readReply(
      '{“title”: “درس”, "questions": [{"text": "معنى "الخلية" هو \\alpha", "options": ["أ1", "ب1",], "answer": 1,},],}',
    );
    expect(r.set.questions.single.text, 'معنى "الخلية" هو \\alpha');
    expect(right(r.set.questions.single), 'أ1');
  });

  test('accepts the answer as a letter, text or Arabic digit, and drops impossible ones', () {
    String q(String a, [String o = '"س","ص","ع"']) => '{"text":"؟","options":[$o],"answer":$a}';
    final r = readReply(
      '{"questions":[${q('"ب"')},${q('"C"')},${q('"ع"')},${q('"٢"')},${q('9')},${q('0')},${q('1', '"س","س"')}]}',
    );
    expect(r.set.questions.map(right), ['ص', 'ع', 'ع', 'ص']);
    expect(r.skipped, 3);
  });

  test('options that point to other options stay in place', () {
    for (var seed = 0; seed < 10; seed++) {
      final r = readReply(
        '{"questions":[{"text":"؟","options":["س","ص","ع","جميع ما سبق"],"answer":4}]}',
        random: Random(seed),
      );
      expect(r.set.questions.single.options, ['س', 'ص', 'ع', 'جميع ما سبق']);
    }
  });

  test('reads the map and says clearly when there is nothing', () {
    final r = readReply('{"map":{"label":"الخلية","children":[{"label":"النواة","note":"","children":[]}]}}');
    expect((r.set.title, r.set.map!.count, r.set.map!.children.single.note), ('الخلية', 2, null));
    for (final bad in ['', 'مرحباً', '{}', '{"questions":[]}', '{{{', '{"a":']) {
      expect(() => readReply(bad), throwsA(isA<ReplyError>()), reason: bad);
    }
  });

  test('the prompt asks only for what was chosen, and its example can be read', () {
    final p = buildPrompt(const PromptOptions(questions: false, map: false), material: 'نص الدرس');
    expect(p, contains('"cards"'));
    expect(p, isNot(contains('"questions"')));
    expect(p, endsWith('نص الدرس'));
    final r = readReply(buildPrompt(const PromptOptions()).split('الشكل بالضبط:').last);
    expect(r.set.cards.length, 1);
    expect(r.set.map, isNotNull);
  });

  test('instructions number the pages of a cut file as in the original', () {
    expect(buildPrompt(const PromptOptions(), firstPage: 41), contains('أول صفحة في الملف المرفق رقمها 41'));
    expect(buildPrompt(const PromptOptions()), isNot(contains('الملف المرفق رقمها')));
  });
}
