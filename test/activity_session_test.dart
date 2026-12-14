import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/os/activities/activity_session.dart';

void main() {
  final roster = List.generate(15, (i) => Student(studentId: 'id$i',
    chineseName: '測試$i', englishFirstName: i < 2 ? 'Alex' : 'Demo$i',
    englishLastName: '', seatNo: '${i + 1}', classId: 'fictional',
    createdAt: DateTime(2026), updatedAt: DateTime(2026)));
  test('English-first labels, duplicate names and balanced teams', () {
    final s = ActivitySession(roster, random: Random(3));
    expect(s.label('id0'), 'Alex');
    expect(s.label('id1'), 'Alex');
    s.makeTeams(4);
    expect(s.teams.map((t) => t.length), [4,4,4,3]);
    expect(s.teams.expand((t) => t).toSet().length, 15);
    s.score(0, 5);
    expect(s.scores.first, 5);
    s.setNames(ActivityNames.numbers);
    expect(s.label('id0'), 'Student 1');
    expect(s.scores.first, 5);
    s.dispose();
  });
  test('odd partner matching avoids singleton and cancelled animation does not consume a pick', () {
    final s = ActivitySession(roster, random: Random(5));
    s.makePairs();
    expect(s.teams.map((t) => t.length).toList(), [3,2,2,2,2,2,2]);
    final pending = s.chooseCandidate();
    expect(pending, isNotNull);
    expect(s.picked, isEmpty);
    expect(s.recordPick(pending!), isTrue);
    expect(s.recordPick(pending), isFalse);
    s.dispose();
  });
  test('selection without replacement, exclusions and speaking order', () {
    final s = ActivitySession(roster, random: Random(4));
    s.toggleIncluded('id0');
    final picked = List.generate(14, (_) => s.draw());
    expect(picked.toSet().length, 14);
    expect(picked, isNot(contains('id0')));
    expect(s.draw(), isNull);
    s.resetPicks();
    expect(s.candidates.length, 14);
    s.makeOrder();
    expect(s.order.toSet(), s.eligible.toSet());
    s.dispose();
  });
  test('custom wheel validation, fairness and history are separate from student draws', () {
    final s = ActivitySession(roster, random: Random(7));
    final student = s.draw();
    expect(s.setCustomEntries('  Story  \n\nQuestion\nStory\nTopic'), isTrue);
    expect(s.customEntries, ['Story','Question','Topic']);
    expect(s.setCustomEntries('One\nOne'), isFalse);
    expect(s.setCustomEntries(List.generate(25,(i)=>'Entry $i').join('\n')), isFalse);
    expect(s.setCustomEntries('Valid\n${List.filled(81,'x').join()}'), isFalse);
    final pending = s.chooseCustomEntry();
    expect(s.customPicked, isEmpty);
    expect(s.recordCustomPick(pending!), isTrue);
    expect(s.recordCustomPick(pending), isFalse);
    for (var i=0; i<2; i++) {
      expect(s.recordCustomPick(s.chooseCustomEntry()!), isTrue);
    }
    expect(s.chooseCustomEntry(), isNull);
    expect(s.picked, {student});
    s.resetCustomPicks();
    expect(s.customCandidates.length, 3);
    expect(s.picked, {student});
    s.dispose();
  });

}
