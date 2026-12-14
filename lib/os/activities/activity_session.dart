import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/os/activities/activity_view_state.dart';
import 'package:gradeflow/os/activities/activity_library.dart';
import 'package:gradeflow/os/activities/quiz_session.dart';
import 'package:gradeflow/os/activities/team_identity.dart';

enum ActivityNames { english, chinese, both, numbers }
enum ActivityAppearance { followApp, light, dark }

/// Lesson-local state. IDs are never presented as student labels.
class ActivitySession extends ChangeNotifier {
  ActivitySession(List<Student> roster, {Random? random, ActivityLibrary? library})
      : _random = random ?? Random(), students = List.unmodifiable(roster),
        library = library ?? ActivityLibrary();
  final ActivityLibrary library;
  final QuizSession quiz = QuizSession();
  int teamGeneration = 0;
  @override void dispose() { quiz.dispose(); super.dispose(); }
  List<String>? mysteryEntries;
  final Random _random;
  final List<Student> students;
  ActivityNames names = ActivityNames.english;
  ActivityAppearance appearance = ActivityAppearance.followApp;
  bool soundEnabled = false;
  double soundVolume = .5;
  final Set<String> excluded = {};
  final Set<String> picked = {};
  bool avoidRepeats = true;
  bool customWheel = false;
  bool customAvoidRepeats = true;
  List<String> customEntries = const [];
  final Set<String> customPicked = {};
  List<List<String>> teams = [];
  List<String> order = [];
  List<int> scores = [];
  List<TeamIdentity> _identities = [];
  TeamIdentity teamIdentity(int index) => _identities[index];
  String teamName(int index) => teamIdentity(index).name;
  List<int> get rankedTeams => List.generate(teams.length,(i)=>i)..sort((a,b){
    final comparison=scores[b].compareTo(scores[a]);
    return comparison==0?a.compareTo(b):comparison;
  });
  int teamRank(int index) => 1+scores.where((score)=>score>scores[index]).length;
  bool updateTeamIdentity(int index,TeamIdentity value) {
    final name=value.name.trim();
    if(index<0||index>=teams.length||name.isEmpty||name.length>24||value.colorIndex<0||
        _identities.asMap().entries.any((entry)=>entry.key!=index&&entry.value.name.toLowerCase()==name.toLowerCase())) return false;
    _identities[index]=TeamIdentity(name:name,colorIndex:value.colorIndex,mascot:value.mascot);
    notifyListeners();return true;
  }
  String? lastPick;
  ActivityViewState viewState = const ActivityViewState();

  List<String> get eligible => [
    for (final s in students) if (!excluded.contains(s.studentId)) s.studentId,
  ];
  List<String> get candidates => [
    for (final id in eligible) if (!avoidRepeats || !picked.contains(id)) id,
  ];

  static const maxCustomEntries = 24;
  static const maxCustomEntryLength = 80;
  static List<String> parseWheelEntries(String source) =>
      source.split(RegExp(r'[\r\n]+')).map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty).toSet().toList();

  List<String> get customCandidates => [
    for (final entry in customEntries)
      if (!customAvoidRepeats || !customPicked.contains(entry)) entry,
  ];

  void setCustomWheel(bool value) { customWheel = value; notifyListeners(); }
  void setCustomAvoidRepeats(bool value) { customAvoidRepeats = value; notifyListeners(); }
  void resetCustomPicks() { customPicked.clear(); notifyListeners(); }
  bool setCustomEntries(String source) {
    final entries = parseWheelEntries(source);
    if (entries.length < 2 || entries.length > maxCustomEntries ||
        entries.any((entry) => entry.length > maxCustomEntryLength)) return false;
    customEntries = List.unmodifiable(entries);
    customPicked.clear();
    notifyListeners();
    return true;
  }
  String? chooseCustomEntry() {
    final pool = customCandidates;
    return pool.isEmpty ? null : pool[_random.nextInt(pool.length)];
  }
  bool recordCustomPick(String entry) {
    if (!customCandidates.contains(entry)) return false;
    customPicked.add(entry);
    notifyListeners();
    return true;
  }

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
    teamGeneration++;
    teams = []; scores = []; _identities = []; order = []; lastPick = null;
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
    teamGeneration++;
    teams = List.generate(count, (_) => <String>[]);
    for (var i = 0; i < ids.length; i++) { teams[i % count].add(ids[i]); }
    scores = List.filled(count, 0);
    _identities = List.generate(count, TeamIdentity.initial);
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
