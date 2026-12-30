import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:study_app/models.dart';
import 'package:study_app/screens/quiz_screen.dart';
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

  test('the map gives cards in reading order, and keeps its explanations', () {
    const leaf = MindNode('الكروموسومات', note: 'تحمل الجينات');
    const taught = MindNode('النوية', explain: 'تصنع الرايبوسومات التي تبني البروتين.');
    const nucleus = MindNode('النواة', note: 'مركز التحكم', children: [leaf, taught]);
    const root = MindNode(
      'الخلية',
      children: [
        nucleus,
        MindNode('الغشاء', note: 'يحيط بالخلية'),
      ],
    );
    final cards = mapCards(root);
    expect([for (final c in cards) c.node.label], ['الخلية', 'النواة', 'النوية', 'الغشاء']);
    expect([for (final c in cards) c.branch], [-1, 0, 0, 1]);
    expect(cards[2].under, nucleus);
    final set = StudySet(id: 'x', title: 'الخلية', createdAt: DateTime(2026), map: root);
    expect(decodeLink(shareLink(set))!.map!.children.first.children.last.explain, taught.explain);
  });

  test('lessons put under one subject are studied together, oldest first', () async {
    final store = Store.instance, first = sample(), second = sample(), other = sample();
    for (final s in [first, second, other]) {
      await store.add(s.copyWith(subject: ''));
    }
    await store.record(first.questions.first.id, false);
    await store.group([second, first], 'علوم');
    await store.init();
    final sets = store.lessonsOf('علوم');
    expect([for (final s in sets) s.id], [first.id, second.id]);
    expect(store.lessonsOf('').single.id, other.id);
    // The record of a lesson survives, and its mistake comes first.
    final quiz = quizFor('علوم', sets, limit: 3).items;
    expect(quiz, hasLength(3));
    expect(quiz.first.question.id, first.questions.first.id);
    expect(quizFor('علوم', sets).items, hasLength(4));

    await store.record(first.cards.single.id, true, card: true);
    expect([for (final c in store.cardsOf(sets)) c.set.id], [second.id, first.id]);
    expect(joinMaps('علوم', sets)!.children, hasLength(2));
    expect(joinMaps('علوم', const []), isNull);
  });
}
