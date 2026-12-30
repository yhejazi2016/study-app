import 'dart:convert';
import 'dart:math';

import 'models.dart';

/// What the student wants made from their material.
class LessonOptions {
  final bool questions, cards, map;
  final int count;
  final Difficulty difficulty;
  const LessonOptions({
    this.questions = true,
    this.cards = true,
    this.map = true,
    this.count = 15,
    this.difficulty = Difficulty.mixed,
  });
}

/// The names are what the server expects.
enum Difficulty {
  easy('سهلة'),
  mixed('متنوعة'),
  hard('صعبة');

  final String label;
  const Difficulty(this.label);
}

/// Turns the server's JSON into a study set. Incomplete items are left out, and
/// nothing usable at all is a [FormatException].
StudySet readLesson(String json, {String subject = '', Random? random}) {
  final value = jsonDecode(json);
  if (value is! Map<String, dynamic>) throw const FormatException('not a lesson');
  final rnd = random ?? Random();
  final map = _node(value['map'], 0);
  final title = _text(value, 'title');
  final set = StudySet(
    id: newId(),
    title: title.isEmpty ? (map?.label ?? 'درس جديد') : title,
    subject: subject.trim(),
    createdAt: DateTime.now(),
    questions: [for (final raw in _list(value['questions'])) ?_question(raw, rnd)],
    cards: [
      for (final raw in _list(value['cards']))
        if (_text(raw, 'front').isNotEmpty && _text(raw, 'back').isNotEmpty)
          Flashcard(id: newId(), front: _text(raw, 'front'), back: _text(raw, 'back'), page: _page(raw)),
    ],
    map: map == null || map.children.isEmpty ? null : map,
  );
  if (set.isEmpty) throw const FormatException('empty lesson');
  return set;
}

List<Object?> _list(Object? v) => v is List ? v : const [];

String _text(Object? from, String key) {
  final v = from is Map ? from[key] : null;
  return v is String || v is num ? '$v'.trim() : '';
}

String? _page(Object? from) {
  final p = _text(from, 'page');
  return p.isEmpty ? null : p;
}

MindNode? _node(Object? raw, int depth) {
  final label = _text(raw, 'label');
  if (label.isEmpty) return null;
  final note = _text(raw, 'note');
  final explain = _text(raw, 'explain');
  return MindNode(
    label,
    note: note.isEmpty || note == label ? null : note,
    explain: explain.isEmpty ? null : explain,
    children: depth >= 5 ? const [] : [for (final c in _list((raw as Map)['children'])) ?_node(c, depth + 1)],
  );
}

/// "All of the above" and "a and b" only make sense where they were written.
final _positional = RegExp(r'(ما سبق|ما ذُ?كر|مما سبق|أ\s*و\s*ب|ب\s*و\s*ج|of the above|both a)', caseSensitive: false);

Question? _question(Object? raw, Random rnd) {
  final text = _text(raw, 'text');
  if (text.isEmpty) return null;
  final options = [
    for (final o in _list((raw as Map)['options']))
      if (o is String || o is num) '$o'.trim(),
  ];
  if (options.length < 2 || options.any((o) => o.isEmpty) || options.toSet().length != options.length) return null;
  final answer = raw['answer'] is int ? (raw['answer'] as int) - 1 : -1;
  if (answer < 0 || answer >= options.length) return null;

  // Models tend to put the right answer in the same place, so mix them.
  final order = [for (var i = 0; i < options.length; i++) i];
  if (!options.any(_positional.hasMatch)) order.shuffle(rnd);
  final explanation = _text(raw, 'explanation');
  return Question(
    id: newId(),
    text: text,
    options: [for (final i in order) options[i]],
    answer: order.indexOf(answer),
    explanation: explanation.isEmpty ? null : explanation,
    page: _page(raw),
  );
}
