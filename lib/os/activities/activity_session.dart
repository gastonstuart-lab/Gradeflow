import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/student.dart';

enum ActivityNames { english, chinese, both, numbers }
enum ActivityAppearance { followApp, light, dark }

/// Lesson-local state. IDs are never presented as student labels.
class ActivitySession extends ChangeNotifier {
  ActivitySession(List<Student> roster, {Random? random})
      : _random = random ?? Random(), students = List.unmodifiable(roster);
  final Random _random;
  final List<Student> students;
  ActivityNames names = ActivityNames.english;
  ActivityAppearance appearance = ActivityAppearance.followApp;
  bool soundEnabled = false;
  double soundVolume = .5;
  final Set<String> excluded = {};
  final Set<String> picked = {};
  bool avoidRepeats = true;
  List<List<String>> teams = [];
  List<String> order = [];
  List<int> scores = [];
  String? lastPick;

  List<String> get eligible => [
    for (final s in students) if (!excluded.contains(s.studentId)) s.studentId,
  ];
  List<String> get candidates => [
    for (final id in eligible) if (!avoidRepeats || !picked.contains(id)) id,
  ];

  String label(String id) {
    final index = students.indexWhere((s) => s.studentId == id);
    if (index < 0) return 'Student';
    final s = students[index];
    final en = s.englishFullName.trim();
    final zh = s.chineseName.trim();
    final number = 'Student ${s.seatNo?.trim().isNotEmpty == true ? s.seatNo!.trim() : index + 1}';
    final value = switch (names) {
      ActivityNames.english => en.isNotEmpty ? en : zh,
      ActivityNames.chinese => zh.isNotEmpty ? zh : en,
      ActivityNames.both => [en, zh].where((x) => x.isNotEmpty).join(' · '),
      ActivityNames.numbers => number,
    };
    return value.isEmpty ? number : value;
  }

  void setNames(ActivityNames value) { names = value; notifyListeners(); }
  void setAppearance(ActivityAppearance value) {
    if (appearance == value) return;
    appearance = value;
    notifyListeners();
  }
  void setSoundEnabled(bool value) { soundEnabled = value; notifyListeners(); }
  void setSoundVolume(double value) {
    soundVolume = value.clamp(0.0,1.0).toDouble();
    notifyListeners();
  }
  void setAvoidRepeats(bool value) { avoidRepeats = value; notifyListeners(); }
  void toggleIncluded(String id) {
    if (!students.any((s) => s.studentId == id)) return;
    if (!excluded.add(id)) excluded.remove(id);
    // Changed participants invalidate old teams and speaking order.
    teams = []; scores = []; order = []; lastPick = null;
    picked.remove(id);
    notifyListeners();
  }
  void resetPicks() { picked.clear(); lastPick = null; notifyListeners(); }
  String? chooseCandidate() {
    final pool = candidates;
    return pool.isEmpty ? null : pool[_random.nextInt(pool.length)];
  }
  bool recordPick(String id) {
    if (!candidates.contains(id)) return false;
    lastPick = id;
    picked.add(id);
    notifyListeners();
    return true;
  }
  String? draw() {
    final id = chooseCandidate();
    return id != null && recordPick(id) ? id : null;
  }
  void makeTeams(int size, {bool byCount = false}) {
    final ids = eligible..shuffle(_random);
    if (ids.isEmpty) return;
    final count = (byCount ? size : (ids.length / size.clamp(1, ids.length)).ceil())
        .clamp(1, ids.length).toInt();
    teams = List.generate(count, (_) => <String>[]);
    for (var i = 0; i < ids.length; i++) { teams[i % count].add(ids[i]); }
    scores = List.filled(count, 0);
    notifyListeners();
  }
  // An odd roster has one trio rather than an isolated student.
  void makePairs() => makeTeams(max(1, eligible.length ~/ 2), byCount: true);
  void makeOrder() { order = eligible..shuffle(_random); notifyListeners(); }
  void nextSpeaker() {
    if (order.isNotEmpty) { order = [...order.skip(1), order.first]; notifyListeners(); }
  }
  void score(int index, int delta) {
    if (index < 0 || index >= scores.length) return;
    scores[index] = (scores[index] + delta).clamp(0, 9999).toInt();
    notifyListeners();
  }
  void resetScores() { scores = List.filled(teams.length, 0); notifyListeners(); }
}
