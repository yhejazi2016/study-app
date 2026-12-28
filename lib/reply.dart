import 'dart:convert';
import 'dart:math';

import 'models.dart';

/// Why a pasted reply could not be used, in words for the student.
class ReplyError implements Exception {
  final String message;
  const ReplyError(this.message);
}

class ReplyResult {
  final StudySet set;

  /// Items left out because they were incomplete or had no valid answer.
  final int skipped;

  /// The reply ended early, so only its complete items were kept.
  final bool truncated;
  const ReplyResult(this.set, {this.skipped = 0, this.truncated = false});
}

/// Turns an assistant's reply into a study set. Free assistants add words
/// around the JSON, use curly quotes, leave trailing commas or stop half-way,
/// so this keeps every complete item it can find.
ReplyResult readReply(String reply, {String subject = '', Random? random}) {
  final start = reply.indexOf('{');
  if (start < 0) {
    throw const ReplyError(
      'لم أجد أسئلة أو بطاقات في النص الملصوق. انسخ رد المساعد كاملاً، من أول قوس { إلى آخر قوس }',
    );
  }
  final (value, complete) = _LooseJson(reply.substring(start)).read();
  if (value is! Map<String, dynamic>) {
    throw const ReplyError('تعذّرت قراءة الرد. اطلب من المساعد إعادة الكتابة بصيغة JSON');
  }

  final rnd = random ?? Random();
  var skipped = 0;
  final questions = <Question>[];
  final cards = <Flashcard>[];
  for (final raw in _list(value['questions'])) {
    final q = _question(raw, rnd);
    q == null ? skipped++ : questions.add(q);
  }
  for (final raw in _list(value['cards'])) {
    final front = _text(raw, 'front'), back = _text(raw, 'back');
    if (front.isEmpty || back.isEmpty) {
      skipped++;
    } else {
      cards.add(Flashcard(id: newId(), front: front, back: back, page: _page(raw)));
    }
  }
  final map = _node(value['map'], 0);
  final set = StudySet(
    id: newId(),
    title: _text(value, 'title').isEmpty ? (map?.label ?? 'درس جديد') : _text(value, 'title'),
    subject: subject.trim(),
    createdAt: DateTime.now(),
    questions: questions,
    cards: cards,
    map: map == null || map.children.isEmpty ? null : map,
  );
  if (set.isEmpty) {
    throw const ReplyError('الرد لا يحتوي على أسئلة أو بطاقات كاملة. انسخ التعليمات من جديد وأرسلها مع المادة');
  }
  return ReplyResult(set, skipped: skipped, truncated: !complete);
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
  return MindNode(
    label,
    note: note.isEmpty || note == label ? null : note,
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
  final answer = _answer(raw['answer'], options);
  if (answer == null) return null;

  // Assistants tend to put the right answer in the same place, so mix them.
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

/// The prompt asks for a number from 1; some assistants write the option's
/// letter or its text instead.
int? _answer(Object? raw, List<String> options) {
  final s = raw is num
      ? '${raw.toInt()}'
      : raw is String
      ? raw.trim()
      : '';
  if (s.isEmpty) return null;
  if (raw is String) {
    final same = options.indexOf(s);
    if (same >= 0) return same;
  }
  final latin = s.replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x0660}');
  final n = int.tryParse(latin);
  int? i;
  if (n != null) {
    i = n - 1;
  } else if (s.length == 1) {
    final ar = 'أبجد'.indexOf(s), en = 'abcd'.indexOf(s.toLowerCase());
    i = ar >= 0 ? ar : (en >= 0 ? en : null);
  }
  return i != null && i >= 0 && i < options.length ? i : null;
}

/// A forgiving JSON reader. When the text stops early or breaks, it returns
/// what was complete until then: a half-written question or card is dropped,
/// and the ones before it are kept.
class _LooseJson {
  final String s;
  int i = 0;
  bool broken = false;
  _LooseJson(this.s);

  (Object?, bool) read() {
    // Valid JSON needs no guessing.
    final end = s.lastIndexOf('}');
    if (end > 0) {
      try {
        return (jsonDecode(s.substring(0, end + 1)), true);
      } catch (_) {}
    }
    final v = _value();
    return (v, !broken);
  }

  static final _space = RegExp(r'[\s\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]');

  void _skip() {
    while (i < s.length && _space.hasMatch(s[i])) {
      i++;
    }
  }

  /// null stands both for JSON null and for a value cut short ([broken]).
  Object? _value() {
    _skip();
    if (i >= s.length) {
      broken = true;
      return null;
    }
    final c = s[i];
    if (c == '{') return _object();
    if (c == '[') return _array();
    if (_isQuote(c)) return _string();
    final m = RegExp(r'[^,\]}\s]+').matchAsPrefix(s, i);
    if (m == null) {
      broken = true;
      return null;
    }
    i = m.end;
    return num.tryParse(m[0]!) ?? (m[0] == 'null' ? null : m[0]);
  }

  Map<String, dynamic>? _object() {
    i++;
    final out = <String, dynamic>{};
    while (true) {
      _skip();
      if (i >= s.length) return _cut(out);
      if (s[i] == '}') {
        i++;
        return out;
      }
      if (s[i] == ',' || s[i] == '،') {
        i++;
        continue;
      }
      if (!_isQuote(s[i])) return _cut(out);
      final key = _string();
      _skip();
      if (broken || i >= s.length || s[i] != ':') return _cut(out);
      i++;
      final v = _value();
      if (v != null) out[key] = v;
      if (broken) return _cut(out);
    }
  }

  /// A cut object is kept only when it holds the lists, not when it is an item.
  Map<String, dynamic>? _cut(Map<String, dynamic> out) {
    broken = true;
    return out.values.any((v) => v is List && v.isNotEmpty && v.first is Map || v is Map) ? out : null;
  }

  List<Object?> _array() {
    i++;
    final out = <Object?>[];
    while (true) {
      _skip();
      if (i >= s.length) {
        broken = true;
        return out;
      }
      if (s[i] == ']') {
        i++;
        return out;
      }
      if (s[i] == ',' || s[i] == '،') {
        i++;
        continue;
      }
      final v = _value();
      if (v != null) out.add(v);
      if (broken) return out;
    }
  }

  static bool _isQuote(String c) => c == '"' || c == '“' || c == '”';

  /// Reads a string. A quote inside the text that nobody escaped is part of
  /// it unless what follows looks like the end of a JSON value.
  String _string() {
    i++;
    final out = StringBuffer();
    while (i < s.length) {
      final c = s[i];
      if (c == r'\' && i + 1 < s.length) {
        final n = s[i + 1];
        i += 2;
        switch (n) {
          case 'n':
            out.write('\n');
          case 't':
            out.write(' ');
          case 'u' when i + 4 <= s.length && int.tryParse(s.substring(i, i + 4), radix: 16) != null:
            out.writeCharCode(int.parse(s.substring(i, i + 4), radix: 16));
            i += 4;
          case '"' || r'\' || '/':
            out.write(n);
          default:
            out.write('\\$n');
        }
        continue;
      }
      if (_isQuote(c) && RegExp(r'\s*([,،:\]}]|$)').matchAsPrefix(s, i + 1) != null) {
        i++;
        return out.toString();
      }
      out.write(c);
      i++;
    }
    broken = true;
    return out.toString();
  }
}
