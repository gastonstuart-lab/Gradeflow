import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/activities_centre.dart';

void main() {
  testWidgets('hub opens teams and wheel, preserves teams, shows English labels', (tester) async {
    tester.view.physicalSize = const Size(1440,900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = ActivitySession(List.generate(8, (i) => Student(
      studentId: 'fictional-$i', chineseName: '測試$i',
      englishFirstName: 'Sample$i', englishLastName: '', classId: 'demo',
      createdAt: DateTime(2026), updatedAt: DateTime(2026))));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ActivitiesCentre(session: s))));
    await tester.tap(find.byKey(const ValueKey('activity-teams')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-generate-teams')));
    await tester.pumpAndSettle();
    expect(find.text('Sample0'), findsOneWidget);
    expect(s.teams.length, 2);
    await tester.tap(find.text('Activities'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-wheel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-start-selection')));
    await tester.pumpAndSettle();
    expect(s.picked.length, 1);
    expect(s.teams.length, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });
}
