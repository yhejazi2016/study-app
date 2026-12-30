import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// A question together with the set it belongs to.
typedef Item = ({StudySet set, Question question});
typedef CardItem = ({StudySet set, Flashcard card});

/// Everything the student has, kept on the device only.
class Store extends ChangeNotifier {
  Store._();
  static final instance = Store._();

  late SharedPreferences _p;
  List<StudySet> sets = [];

  /// By question or card id.
  Map<String, Progress> progress = {};

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    sets = [];
    for (final s in _p.getStringList('sets') ?? const <String>[]) {
      try {
        sets.add(StudySet.fromJson(jsonDecode(s) as Map<String, dynamic>));
      } catch (e) {
        debugPrint('A saved set could not be read: $e');
      }
    }
    progress = {
      for (final e in (jsonDecode(_p.getString('progress') ?? '{}') as Map<String, dynamic>).entries)
        e.key: Progress.fromJson(e.value as Map<String, dynamic>),
    };
  }

  /// A random name for this browser, so that the server can share its lessons
  /// out fairly. It says nothing about the student.
  String get deviceId {
    var id = _p.getString('device');
    if (id == null) {
      final r = Random.secure();
      id = [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
      _p.setString('device', id);
    }
    return id;
  }

  Future<void> _saveSets() async {
    notifyListeners();
    await _p.setStringList('sets', [for (final s in sets) jsonEncode(s.toJson())]);
  }

  Future<void> _saveProgress() async {
    notifyListeners();
    await _p.setString('progress', jsonEncode(progress.map((k, v) => MapEntry(k, v.toJson()))));
  }

  Future<void> add(StudySet set) {
    sets.insert(0, set);
    return _saveSets();
  }

  StudySet? find(String id) => sets.where((s) => s.id == id).firstOrNull;

  /// Replaces a set after an edit. An edited question is a new one to the
  /// student, so its record goes when its id is gone.
  Future<void> update(StudySet set) async {
    final i = sets.indexWhere((s) => s.id == set.id);
    if (i < 0) return;
    _forget(sets[i], keep: {for (final q in set.questions) q.id, for (final c in set.cards) c.id});
    sets[i] = set;
    await _saveSets();
    await _saveProgress();
  }

  Future<void> remove(StudySet set) async {
    _forget(set);
    sets.removeWhere((s) => s.id == set.id);
    await _saveSets();
    await _saveProgress();
  }

  void _forget(StudySet set, {Set<String> keep = const {}}) {
    for (final id in [for (final q in set.questions) q.id, for (final c in set.cards) c.id]) {
      if (!keep.contains(id)) progress.remove(id);
    }
  }

  Future<void> record(String id, bool correct, {bool card = false}) {
    progress.putIfAbsent(id, Progress.new).record(correct, card: card, now: DateTime.now());
    return _saveProgress();
  }

  List<String> get subjects => {
    for (final s in sets)
      if (s.subject.isNotEmpty) s.subject,
  }.toList();

  /// The lessons of [subject], in the order they were made.
  List<StudySet> lessonsOf(String subject) => [
    for (final s in sets.reversed)
      if (s.subject == subject) s,
  ];

  /// Puts [chosen] lessons under one subject, so that they can be studied together.
  Future<void> group(Iterable<StudySet> chosen, String subject) {
    final ids = {for (final s in chosen) s.id};
    sets = [for (final s in sets) ids.contains(s.id) ? s.copyWith(subject: subject) : s];
    return _saveSets();
  }

  /// The cards of [from], those not yet known or due again first.
  List<CardItem> cardsOf(List<StudySet> from) {
    final now = DateTime.now();
    bool waiting(CardItem i) => progress[i.card.id]?.due?.isAfter(now) ?? false;
    final all = <CardItem>[
      for (final s in from)
        for (final c in s.cards) (set: s, card: c),
    ];
    return [...all.where((i) => !waiting(i)), ...all.where(waiting)];
  }

  List<Item> get mistakes => [
    for (final s in sets)
      for (final q in s.questions)
        if (progress[q.id]?.inNotebook ?? false) (set: s, question: q),
  ];

  List<CardItem> get cardMistakes => [
    for (final s in sets)
      for (final c in s.cards)
        if (progress[c.id]?.inNotebook ?? false) (set: s, card: c),
  ];

  /// Cards already studied whose day has come.
  List<CardItem> dueCards(DateTime now) => [
    for (final s in sets)
      for (final c in s.cards)
        if (progress[c.id]?.due case final d? when !d.isAfter(now)) (set: s, card: c),
  ];
}
