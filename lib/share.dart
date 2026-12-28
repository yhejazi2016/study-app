import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import 'models.dart';

/// Shared sets travel inside the link itself, after the #, so there is no
/// server and nothing is uploaded: whoever has the link has the set.
///
/// Only questions, cards and the map are in it, never the student's material,
/// answers or progress.
const _marker = 's=';

/// Longer links may be cut by messaging apps; past this the app offers a file.
const maxLinkLength = 8000;

String encodeSet(StudySet set) {
  final compact = {
    'v': 1,
    't': set.title,
    if (set.subject.isNotEmpty) 's': set.subject,
    'q': [
      for (final q in set.questions) [q.text, q.options, q.answer, q.explanation ?? '', q.page ?? ''],
    ],
    'c': [
      for (final c in set.cards) [c.front, c.back, c.page ?? ''],
    ],
    'm': ?set.map?.toJson(),
  };
  final bytes = GZipEncoder().encodeBytes(utf8.encode(jsonEncode(compact)), level: 9);
  return base64Url.encode(bytes).replaceAll('=', '');
}

/// The page people open; on a device it is given at build time.
const _site = String.fromEnvironment('SITE_URL');

String shareLink(StudySet set) {
  final base = _site.isNotEmpty || !kIsWeb ? _site : Uri.base.removeFragment().replace(query: '').toString();
  return '${base.replaceAll(RegExp(r'[?#]+$'), '')}#$_marker${encodeSet(set)}';
}

/// Reads a link, or the code in it. Null when [text] is not a shared set.
StudySet? decodeLink(String text) {
  final m = RegExp('#/?$_marker([A-Za-z0-9_-]+)').firstMatch(text);
  return m == null ? null : decodeSet(m[1]!);
}

StudySet? decodeSet(String code) {
  try {
    final bytes = GZipDecoder().decodeBytes(base64Url.decode(base64Url.normalize(code)));
    final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    String? opt(Object? v) => v is String && v.isNotEmpty ? v : null;
    final set = StudySet(
      id: newId(),
      title: j['t'] as String,
      subject: j['s'] as String? ?? '',
      createdAt: DateTime.now(),
      questions: [
        for (final q in j['q'] as List)
          Question(
            id: newId(),
            text: q[0] as String,
            options: [for (final o in q[1] as List) o as String],
            answer: q[2] as int,
            explanation: opt(q[3]),
            page: opt(q[4]),
          ),
      ],
      cards: [
        for (final c in j['c'] as List)
          Flashcard(id: newId(), front: c[0] as String, back: c[1] as String, page: opt(c[2])),
      ],
      map: j['m'] == null ? null : MindNode.fromJson(j['m'] as Map<String, dynamic>),
    );
    final valid = set.questions.every((q) => q.answer >= 0 && q.answer < q.options.length);
    return set.isEmpty || !valid ? null : set;
  } catch (_) {
    return null;
  }
}
