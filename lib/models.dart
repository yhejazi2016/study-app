import 'dart:math';

final _random = Random();

/// Short id for sets, questions and cards.
String newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36) + _random.nextInt(1 << 30).toRadixString(36);

class Question {
  final String id, text;
  final List<String> options;

  /// Position of the correct option, from 0.
  final int answer;
  final String? explanation;

  /// Page of the student's material the question comes from.
  final String? page;
  const Question({
    required this.id,
    required this.text,
    required this.options,
    required this.answer,
    this.explanation,
    this.page,
  });

  factory Question.fromJson(Map<String, dynamic> j) => Question(
    id: j['id'] as String,
    text: j['text'] as String,
    options: [for (final o in j['options'] as List) o as String],
    answer: j['answer'] as int,
    explanation: j['explanation'] as String?,
    page: j['page'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'options': options,
    'answer': answer,
    'explanation': ?explanation,
    'page': ?page,
  };
}

class Flashcard {
  final String id, front, back;
  final String? page;

  /// The idea it branches from, for a card made from the map. Not saved.
  final String? under;
  const Flashcard({required this.id, required this.front, required this.back, this.page, this.under});

  factory Flashcard.fromJson(Map<String, dynamic> j) => Flashcard(
    id: j['id'] as String,
    front: j['front'] as String,
    back: j['back'] as String,
    page: j['page'] as String?,
  );

  Map<String, dynamic> toJson() => {'id': id, 'front': front, 'back': back, 'page': ?page};
}

/// One idea on a mind map, with the ideas that branch from it.
class MindNode {
  final String label;
  final String? note;
  final List<MindNode> children;
  const MindNode(this.label, {this.note, this.children = const []});

  factory MindNode.fromJson(Map<String, dynamic> j) => MindNode(
    j['label'] as String,
    note: j['note'] as String?,
    children: [for (final c in j['children'] as List? ?? const []) MindNode.fromJson(c as Map<String, dynamic>)],
  );

  Map<String, dynamic> toJson() => {
    'label': label,
    'note': ?note,
    if (children.isNotEmpty) 'children': [for (final c in children) c.toJson()],
  };

  int get count => 1 + children.fold(0, (n, c) => n + c.count);
}

/// The map as flashcards, one list for the whole map and then one per main
/// branch: an idea on the front, its note and what branches from it on the
/// back. Made from the map itself, so they cost nothing and older lessons have
/// them too. An idea with nothing to recall appears only on its parent's card.
List<List<Flashcard>> mapCards(StudySet set) {
  final root = set.map;
  if (root == null) return const [];
  // The map never changes, so a place in it names the card for good.
  List<Flashcard> walk(MindNode n, String place, String? under) => [
    if (n.note != null || n.children.isNotEmpty)
      Flashcard(
        id: '${set.id}/$place',
        front: n.label,
        back: [?n.note, for (final c in n.children) '• ${c.label}'].join('\n'),
        under: under,
      ),
    for (final (i, c) in n.children.indexed) ...walk(c, '$place.$i', n.label),
  ];
  return [
    walk(
      MindNode(root.label, note: root.note, children: [for (final c in root.children) MindNode(c.label)]),
      'map',
      null,
    ),
    for (final (i, c) in root.children.indexed) walk(c, 'map.$i', root.label),
  ];
}

/// Everything made from one lesson: questions, cards and a mind map.
class StudySet {
  final String id, title, subject;
  final DateTime createdAt;
  final List<Question> questions;
  final List<Flashcard> cards;
  final MindNode? map;
  const StudySet({
    required this.id,
    required this.title,
    required this.createdAt,
    this.subject = '',
    this.questions = const [],
    this.cards = const [],
    this.map,
  });

  bool get isEmpty => questions.isEmpty && cards.isEmpty && map == null;

  StudySet copyWith({String? title, String? subject, List<Question>? questions, List<Flashcard>? cards}) => StudySet(
    id: id,
    title: title ?? this.title,
    subject: subject ?? this.subject,
    createdAt: createdAt,
    questions: questions ?? this.questions,
    cards: cards ?? this.cards,
    map: map,
  );

  factory StudySet.fromJson(Map<String, dynamic> j) => StudySet(
    id: j['id'] as String,
    title: j['title'] as String,
    subject: j['subject'] as String? ?? '',
    createdAt: DateTime.parse(j['createdAt'] as String),
    questions: [for (final q in j['questions'] as List) Question.fromJson(q as Map<String, dynamic>)],
    cards: [for (final c in j['cards'] as List) Flashcard.fromJson(c as Map<String, dynamic>)],
    map: j['map'] == null ? null : MindNode.fromJson(j['map'] as Map<String, dynamic>),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subject': subject,
    'createdAt': createdAt.toIso8601String(),
    'questions': [for (final q in questions) q.toJson()],
    'cards': [for (final c in cards) c.toJson()],
    'map': ?map?.toJson(),
  };
}

/// What the student has done with one question or card.
class Progress {
  int right, wrong;

  /// Correct answers in a row since the last mistake.
  int streak;

  /// When a card should come back; null for questions.
  DateTime? due;
  Progress({this.right = 0, this.wrong = 0, this.streak = 0, this.due});

  /// A mistake leaves the notebook after this many correct answers in a row.
  static const mastered = 2;
  bool get inNotebook => wrong > 0 && streak < mastered;

  /// Days until a card returns, by how many times in a row it was known.
  static const intervals = [1, 3, 7, 16, 35, 90];

  void record(bool correct, {required bool card, required DateTime now}) {
    if (correct) {
      right++;
      streak++;
    } else {
      wrong++;
      streak = 0;
    }
    if (card) {
      due = correct ? now.add(Duration(days: intervals[min(streak, intervals.length) - 1])) : now;
    }
  }

  factory Progress.fromJson(Map<String, dynamic> j) => Progress(
    right: j['r'] as int? ?? 0,
    wrong: j['w'] as int? ?? 0,
    streak: j['s'] as int? ?? 0,
    due: j['d'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['d'] as int),
  );

  Map<String, dynamic> toJson() => {'r': right, 'w': wrong, 's': streak, 'd': ?due?.millisecondsSinceEpoch};
}
