import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:study_app/models.dart';
import 'package:study_app/share.dart';
import 'package:study_app/store.dart';

StudySet sample({int questions = 2}) => StudySet(
  id: newId(),
  title: 'الخلية',
  subject: 'أحياء',
  createdAt: DateTime(2026),
  questions: [
    for (var i = 0; i < questions; i++)
      Question(
        id: newId(),
        text: 'ما وظيفة العضية رقم $i في الخلية الحية؟',
        options: ['إنتاج الطاقة $i', 'الهضم $i', 'النقل $i'],
        answer: i % 3,
        explanation: 'شرح $i',
        page: '$i',
      ),
  ],
  cards: [Flashcard(id: newId(), front: 'النواة', back: 'مركز التحكم')],
  map: const MindNode('الخلية', children: [MindNode('النواة', note: 'مركز')]),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
  });

  test('a shared set comes back the same, with new ids and no progress', () {
    final set = sample();
    final back = decodeLink('جرّب هذا\nhttps://example.com/app/#s=${encodeSet(set)}\nشكراً')!;
    expect(
      (back.title, back.subject, back.cards.single.back, back.map!.children.single.note),
      ('الخلية', 'أحياء', 'مركز التحكم', 'مركز'),
    );
    expect(
      [for (final q in back.questions) (q.text, q.options.join(), q.answer, q.explanation, q.page)],
      [for (final q in set.questions) (q.text, q.options.join(), q.answer, q.explanation, q.page)],
    );
    expect(back.questions.first.id, isNot(set.questions.first.id));
  });

  test('a broken link is refused', () {
    final code = encodeSet(sample());
    expect(decodeLink('#s=${code.substring(0, code.length ~/ 2)}'), isNull);
    expect(decodeLink('لا رابط هنا'), isNull);
  });

  test('a mistake enters the notebook, survives a restart and leaves after two right answers', () async {
    final set = sample(), id = set.questions.first.id;
    await Store.instance.add(set);
    await Store.instance.record(id, false);
    await Store.instance.init();
    expect(Store.instance.mistakes.single.question.id, id);
    await Store.instance.record(id, true);
    expect(Store.instance.mistakes, hasLength(1));
    await Store.instance.record(id, true);
    expect(Store.instance.mistakes, isEmpty);
  });

  test('a known card waits longer each time; a missed one is due now', () async {
    final set = sample(), id = set.cards.single.id, now = DateTime.now();
    await Store.instance.add(set);
    expect(Store.instance.dueCards(now), isEmpty);
    await Store.instance.record(id, true, card: true);
    expect(Store.instance.dueCards(now), isEmpty);
    expect(Store.instance.dueCards(now.add(const Duration(days: 1, minutes: 1))), hasLength(1));
    await Store.instance.record(id, true, card: true);
    expect(Store.instance.dueCards(now.add(const Duration(days: 2))), isEmpty);
    await Store.instance.record(id, false, card: true);
    expect(Store.instance.dueCards(DateTime.now()), hasLength(1));
  });

  test('deleting a set removes its mistakes', () async {
    final set = sample();
    await Store.instance.add(set);
    await Store.instance.record(set.questions.first.id, false);
    await Store.instance.remove(set);
    expect(Store.instance.sets, isEmpty);
    expect(Store.instance.progress, isEmpty);
  });

  test('the map gives flashcards that are remembered with the lesson', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    final set = StudySet(
      id: 'cell',
      title: 'الخلية',
      createdAt: DateTime(2026),
      map: const MindNode(
        'الخلية',
        children: [
          MindNode(
            'النواة',
            note: 'مركز التحكم',
            children: [
              MindNode('الكروموسومات'),
              MindNode('النوية', note: 'تصنع الرايبوسومات'),
            ],
          ),
          MindNode('الغشاء'),
        ],
      ),
    );
    final [whole, nucleus, membrane] = mapCards(set);
    expect(whole.single.back, '• النواة\n• الغشاء');
    expect([for (final c in nucleus) c.front], ['النواة', 'النوية'], reason: 'nothing to recall about the third');
    expect(nucleus.first.back, 'مركز التحكم\n• الكروموسومات\n• النوية');
    expect(nucleus.last.under, 'النواة');
    expect(membrane, isEmpty);
    expect({for (final c in whole.followedBy(nucleus)) c.id}, hasLength(3));

    await Store.instance.add(set);
    await Store.instance.record(nucleus.last.id, false, card: true);
    expect(Store.instance.cardMistakes.single.card.front, 'النوية');
    expect(Store.instance.dueCards(DateTime.now()).single.card.id, nucleus.last.id);
    await Store.instance.update(set.copyWith(title: 'الخلية الحية'));
    expect(Store.instance.cardMistakes, hasLength(1), reason: 'a new name keeps the record');
    await Store.instance.remove(set);
    expect(Store.instance.progress, isEmpty);
  });
}
