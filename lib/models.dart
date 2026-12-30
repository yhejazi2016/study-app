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
  const Flashcard({required this.id, required this.front, required this.back, this.page});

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

  /// A few words beside the label on the map.
  final String? note;

  /// A few sentences that teach the idea. The first lessons were made without.
  final String? explain;
  final List<MindNode> children;
  const MindNode(this.label, {this.note, this.explain, this.children = const []});

  factory MindNode.fromJson(Map<String, dynamic> j) => MindNode(
    j['label'] as String,
    note: j['note'] as String?,
    explain: j['explain'] as String?,
    children: [for (final c in j['children'] as List? ?? const []) MindNode.fromJson(c as Map<String, dynamic>)],
  );

  Map<String, dynamic> toJson() => {
    'label': label,
    'note': ?note,
    'explain': ?explain,
    if (children.isNotEmpty) 'children': [for (final c in children) c.toJson()],
  };

  int get count => 1 + children.fold(0, (n, c) => n + c.count);
}

/// One idea of the map as a card to read. [branch] is its main branch, or -1
/// for the topic itself, and [under] the idea it comes from.
typedef MapCard = ({MindNode node, MindNode? under, int branch});

/// The map as cards that explain it, in reading order. An idea with nothing of
/// its own to say is explained on its parent's card only.
List<MapCard> mapCards(MindNode root) {
  List<MapCard> walk(MindNode n, MindNode? under, int branch) => [
    if (n.explain != null || n.children.isNotEmpty || under == root) (node: n, under: under, branch: branch),
    for (final (i, c) in n.children.indexed) ...walk(c, n, under == null ? i : branch),
  ];
  return walk(root, null, -1);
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

/// The maps of [sets] as one, a main branch for each lesson. Null when none has a map.
MindNode? joinMaps(String label, List<StudySet> sets) {
  final maps = [for (final s in sets) ?s.map];
  return maps.isEmpty ? null : MindNode(label, children: maps);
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
