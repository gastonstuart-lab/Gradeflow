import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/components/timetable_import_dialog.dart';
import 'package:gradeflow/models/class.dart' as school;
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/services/timetable_import_plan.dart';

class _SyntheticAuth extends AuthService {
  String id = 'teacher-a';
  @override
  User get currentUser => User(
        userId: id,
        email: '$id@example.invalid',
        fullName: 'Synthetic Teacher',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
}

class _SyntheticClasses extends ClassService {
  final List<school.Class> _items;
  _SyntheticClasses(this._items);

  @override
  List<school.Class> get activeClasses => _items;
}

class _FlakyTimetablePreferences extends DashboardPreferencesService {
  int remainingFailures;
  _FlakyTimetablePreferences({this.remainingFailures = 1});

  @override
  Future<void> writeString({required String key, required String? value}) async {
    if (remainingFailures > 0) {
      remainingFailures--;
      throw StateError('Synthetic transient storage error');
    }
    return super.writeString(key: key, value: value);
  }
}

List<school.Class> _classes(String teacherId) => [
      school.Class(
        classId: 'cls-eep',
        className: 'EEP G1',
        subject: 'EEP',
        teacherId: teacherId,
        schoolYear: '2026-2027',
        term: 'Fall',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
      school.Class(
        classId: 'cls-sci',
        className: 'Science G2',
        subject: 'Science',
        teacherId: teacherId,
        schoolYear: '2026-2027',
        term: 'Fall',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
      school.Class(
        classId: 'cls-art',
        className: 'Art G3',
        subject: 'Art',
        teacherId: teacherId,
        schoolYear: '2026-2027',
        term: 'Fall',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    ];

Uint8List _xlsxFromSheets(Map<String, List<List<CellValue?>>> sheets) {
  final excel = Excel.createExcel();
  final firstKey = sheets.keys.first;
  if (firstKey != 'Sheet1') {
    excel.rename('Sheet1', firstKey);
  }
  for (final entry in sheets.entries) {
    final sheet = excel[entry.key];
    for (final row in entry.value) {
      sheet.appendRow(row);
    }
  }
  return Uint8List.fromList(excel.encode()!);
}

List<CellValue?> _headerRow() => [
      TextCellValue('Period'),
      TextCellValue('Time'),
      for (final day in TimetableImportPlan.weekdays) TextCellValue(day),
    ];

Uint8List _cleanXlsx({String className = 'EEP G1'}) => _xlsxFromSheets({
      'Sheet1': [
        [TextCellValue('Synthetic school timetable')],
        _headerRow(),
        [
          IntCellValue(1),
          TextCellValue('08:10 ~ 09:00'),
          TextCellValue(className),
        ],
      ],
    });

Uint8List _backwardsAndOverlapXlsx() => _xlsxFromSheets({
      'Sheet1': [
        [TextCellValue('Synthetic school timetable')],
        _headerRow(),
        [
          IntCellValue(1),
          TextCellValue('08:10 ~ 09:00'),
          TextCellValue('EEP G1'),
        ],
        [
          IntCellValue(2),
          TextCellValue('09:00 ~ 09:50'),
          TextCellValue('Science G2'),
        ],
        [
          IntCellValue(3),
          TextCellValue('09:30 ~ 10:20'),
          TextCellValue('Art G3'),
        ],
        [
          IntCellValue(7),
          TextCellValue('14:55 ~ 14:45'),
          TextCellValue('EEP G1'),
        ],
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('synthetic XLSX collects backwards, overlap, invalid, and missing time errors at once', () {
    final bytes = _xlsxFromSheets({
      'Sheet1': [
        [TextCellValue('Synthetic school timetable')],
        _headerRow(),
        [
          IntCellValue(1),
          TextCellValue('08:10 ~ 09:00'),
          TextCellValue('EEP G1'),
        ],
        [
          IntCellValue(2),
          TextCellValue('08:40 ~ 09:30'),
          TextCellValue('Science G2'),
        ],
        [
          IntCellValue(3),
          TextCellValue('25:10 ~ 26:00'),
          TextCellValue('Art G3'),
        ],
        [
          IntCellValue(4),
          TextCellValue('11:10'),
          TextCellValue('EEP G1'),
        ],
        [
          IntCellValue(7),
          TextCellValue('14:55 ~ 14:45'),
          TextCellValue('Science G2'),
        ],
      ],
    });

    final inspected = HomeWeeklyTimetableService.inspectDraftBytes(
      filename: 'multi-error.xlsx',
      bytes: bytes,
    );
    final draft = inspected.draft;
    expect(draft.entries, hasLength(5));
    expect(draft.isValid, isFalse);

    final kinds = draft.issues.map((i) => i.kind).toSet();
    expect(
      kinds,
      containsAll([
        TimetableTimeIssueKind.overlap,
        TimetableTimeIssueKind.invalidTime,
        TimetableTimeIssueKind.missingTime,
        TimetableTimeIssueKind.endBeforeOrAtStart,
      ]),
    );

    final backwards = draft.issues
        .singleWhere((i) => i.kind == TimetableTimeIssueKind.endBeforeOrAtStart);
    expect(backwards.periodLabel, '7');
    expect(backwards.dayOfWeek, 0);
    expect(backwards.title, 'Science G2');
    expect(backwards.originalTime, '14:55 ~ 14:45');
    expect(backwards.message, contains('Period 7'));
    expect(backwards.message, contains('Monday'));

    final overlaps = draft.issues
        .where((i) => i.kind == TimetableTimeIssueKind.overlap)
        .toList();
    expect(overlaps, hasLength(2));
    expect(overlaps.first.conflictingRange, isNotNull);
    expect(overlaps.first.conflictingTitle, isNotNull);

    // Strict toPlan() fails closed until errors are fixed.
    expect(() => draft.toPlan(), throwsFormatException);
  });

  test('synthetic XLSX treats legitimate adjacent periods and distinct teacher schedules as valid', () {
    final bytes = _xlsxFromSheets({
      'Teacher A': [
        _headerRow(),
        [IntCellValue(1), TextCellValue('08:10 ~ 09:00'), TextCellValue('EEP G1')],
        [IntCellValue(2), TextCellValue('09:00 ~ 09:50'), TextCellValue('Science G2')],
        [IntCellValue(3), TextCellValue('09:50 ~ 10:40'), TextCellValue('Art G3')],
      ],
      'Teacher B': [
        _headerRow(),
        [IntCellValue(1), TextCellValue('08:10 ~ 09:00'), TextCellValue('Science G2')],
        [IntCellValue(2), TextCellValue('09:00 ~ 09:50'), TextCellValue('EEP G1')],
      ],
    });

    expect(
      HomeWeeklyTimetableService.timetableSheetNames('distinct-teachers.xlsx', bytes),
      ['Teacher A', 'Teacher B'],
    );

    final draftA = HomeWeeklyTimetableService.inspectDraftBytes(
      filename: 'distinct-teachers.xlsx',
      bytes: bytes,
      sheetName: 'Teacher A',
    ).draft;
    final draftB = HomeWeeklyTimetableService.inspectDraftBytes(
      filename: 'distinct-teachers.xlsx',
      bytes: bytes,
      sheetName: 'Teacher B',
    ).draft;

    expect(draftA.isValid, isTrue);
    expect(draftA.issues, isEmpty);
    expect(draftA.toPlan().lessons, hasLength(3));
    expect(draftB.isValid, isTrue);
    expect(draftB.issues, isEmpty);
    expect(draftB.toPlan().lessons, hasLength(2));

    // Combined validation across distinct scheduleNames does not flag parallel teachers.
    final combinedIssues = TimetableImportPlan.validateDraftEntries([
      ...draftA.entries,
      ...draftB.entries,
    ]);
    expect(combinedIssues, isEmpty);
  });

  testWidgets(
    'inline correction of backwards and overlapping XLSX times revalidates immediately, saves, reloads, and leaves original bytes unchanged',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final auth = _SyntheticAuth();
      addTearDown(auth.dispose);
      final owned = _classes('teacher-a');
      const service = HomeWeeklyTimetableService();

      // Pre-seed an existing valid timetable that must remain untouched until confirm.
      await service.importForTeacher(
        userId: 'teacher-a',
        filename: 'existing.xlsx',
        bytes: _cleanXlsx(),
        classMatches: {'EEP G1': 'cls-eep'},
        availableClasses: owned,
      );

      final badBytes = _backwardsAndOverlapXlsx();
      final badBytesSnapshot = Uint8List.fromList(badBytes);
      HomeWeeklyTimetable? saved;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ClassService>(
              create: (_) => _SyntheticClasses(owned),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    saved = await confirmTimetableImport(
                      context,
                      filename: 'broken-school.xlsx',
                      bytes: badBytes,
                      timetableService: service,
                    );
                  },
                  child: const Text('Import'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();

      // Validation banner visible, confirm disabled, existing saved timetable untouched.
      expect(find.byKey(const ValueKey('timetable-validation-banner')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect((await service.loadSelected('teacher-a'))!.name, 'existing.xlsx');

      // Locate Period 7 (backwards) and Period 3 (overlap) inputs via inspected draft entry IDs.
      final draft = HomeWeeklyTimetableService.inspectDraftBytes(
        filename: 'broken-school.xlsx',
        bytes: badBytes,
      ).draft;
      final period7 = draft.entries.singleWhere((e) => e.periodLabel == '7');
      final period3 = draft.entries.singleWhere((e) => e.periodLabel == '3');

      // Fix backwards Period 7 end time: 14:45 -> 15:45.
      final p7End = find.byKey(ValueKey('timetable-end-${period7.entryId}'));
      await tester.ensureVisible(p7End);
      await tester.enterText(p7End, '15:45');
      await tester.pumpAndSettle();

      // Still blocked because Period 2 & Period 3 overlap.
      expect(find.byKey(const ValueKey('timetable-validation-banner')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );

      // Fix overlapping Period 3 to be legitimately adjacent: 09:50 - 10:40.
      final p3Start = find.byKey(ValueKey('timetable-start-${period3.entryId}'));
      final p3End = find.byKey(ValueKey('timetable-end-${period3.entryId}'));
      await tester.ensureVisible(p3Start);
      await tester.enterText(p3Start, '09:50');
      await tester.pumpAndSettle();
      await tester.ensureVisible(p3End);
      await tester.enterText(p3End, '10:40');
      await tester.pumpAndSettle();

      // Errors cleared immediately; corrected banner visible; confirm enabled.
      expect(find.byKey(const ValueKey('timetable-validation-banner')), findsNothing);
      expect(find.byKey(const ValueKey('timetable-corrected-banner')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );

      await tester.tap(find.text('Confirm and save locally'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.classes, hasLength(4));

      // Verify reload preserves corrected times & class links.
      final reloaded = await service.loadSelected('teacher-a');
      expect(reloaded, isNotNull);
      expect(reloaded!.name, 'broken-school.xlsx');
      expect(reloaded.classes, hasLength(4));
      final savedP3 = reloaded.classes.singleWhere((l) => l.title == 'Art G3');
      expect(savedP3.startMinutes, 9 * 60 + 50);
      expect(savedP3.endMinutes, 10 * 60 + 40);
      expect(savedP3.classId, 'cls-art');
      final savedP7 = reloaded.classes
          .where((l) => l.title == 'EEP G1' && l.startMinutes == 14 * 60 + 55)
          .single;
      expect(savedP7.endMinutes, 15 * 60 + 45);

      // Original workbook bytes were never mutated.
      expect(badBytes, badBytesSnapshot);
      final versions = await service.loadVersions('teacher-a');
      expect(base64Decode(versions.last['base64'] as String), badBytesSnapshot);
    },
  );

  testWidgets(
    'cancel on invalid XLSX and replace workbook preserve saved timetable cleanly',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final auth = _SyntheticAuth();
      addTearDown(auth.dispose);
      final owned = _classes('teacher-a');
      const service = HomeWeeklyTimetableService();

      await service.importForTeacher(
        userId: 'teacher-a',
        filename: 'existing.xlsx',
        bytes: _cleanXlsx(),
        classMatches: {'EEP G1': 'cls-eep'},
        availableClasses: owned,
      );

      HomeWeeklyTimetable? result;
      bool replaceWithClean = false;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ClassService>(
              create: (_) => _SyntheticClasses(owned),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    result = await confirmTimetableImport(
                      context,
                      filename: 'broken.xlsx',
                      bytes: _backwardsAndOverlapXlsx(),
                      timetableService: service,
                      onReplaceWorkbook: () async => replaceWithClean
                          ? (
                              filename: 'replacement.xlsx',
                              bytes: _cleanXlsx(className: 'Science G2'),
                            )
                          : null,
                    );
                  },
                  child: const Text('Import'),
                ),
              ),
            ),
          ),
        ),
      );

      // 1. Open broken workbook and cancel -> existing timetable untouched.
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timetable-validation-banner')), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(result, isNull);
      expect((await service.loadSelected('teacher-a'))!.name, 'existing.xlsx');
      expect(await service.loadVersions('teacher-a'), hasLength(1));

      // 2. Open broken workbook and replace it in place with a clean workbook.
      replaceWithClean = true;
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timetable-validation-banner')), findsOneWidget);

      await tester.tap(find.text('Replace workbook'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('timetable-validation-banner')), findsNothing);
      expect(find.text('Review 1 timetable periods'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );

      await tester.tap(find.text('Confirm and save locally'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.name, 'replacement.xlsx');
      expect((await service.loadSelected('teacher-a'))!.name, 'replacement.xlsx');
    },
  );

  testWidgets(
    'failed save keeps existing timetable intact, preserves inline edits, and succeeds on retry',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final auth = _SyntheticAuth();
      addTearDown(auth.dispose);
      final owned = _classes('teacher-a');
      const stableService = HomeWeeklyTimetableService();

      await stableService.importForTeacher(
        userId: 'teacher-a',
        filename: 'existing.xlsx',
        bytes: _cleanXlsx(),
        classMatches: {'EEP G1': 'cls-eep'},
        availableClasses: owned,
      );

      final flakyPrefs = _FlakyTimetablePreferences(remainingFailures: 1);
      final flakyService = HomeWeeklyTimetableService(preferences: flakyPrefs);
      final backwardsOnlyBytes = _xlsxFromSheets({
        'Sheet1': [
          _headerRow(),
          [IntCellValue(7), TextCellValue('14:55 ~ 14:45'), TextCellValue('Science G2')],
        ],
      });
      final entryId = HomeWeeklyTimetableService.inspectDraftBytes(
        filename: 'retry.xlsx',
        bytes: backwardsOnlyBytes,
      ).draft.entries.single.entryId;

      HomeWeeklyTimetable? saved;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ClassService>(
              create: (_) => _SyntheticClasses(owned),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    saved = await confirmTimetableImport(
                      context,
                      filename: 'retry.xlsx',
                      bytes: backwardsOnlyBytes,
                      timetableService: flakyService,
                    );
                  },
                  child: const Text('Import'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();

      // Fix backwards Period 7 end time to 15:45.
      final endField = find.byKey(ValueKey('timetable-end-$entryId'));
      await tester.ensureVisible(endField);
      await tester.enterText(endField, '15:45');
      await tester.pumpAndSettle();

      // First save attempt fails.
      await tester.tap(find.text('Confirm and save locally'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
      expect(find.byKey(const ValueKey('timetable-save-error')), findsOneWidget);
      // Existing saved timetable is still intact and selected.
      expect((await stableService.loadSelected('teacher-a'))!.name, 'existing.xlsx');
      expect(await stableService.loadVersions('teacher-a'), hasLength(1));

      // Retry without re-entering edits succeeds immediately.
      await tester.tap(find.text('Confirm and save locally'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.name, 'retry.xlsx');
      expect(saved!.classes.single.endMinutes, 15 * 60 + 45);
      expect((await stableService.loadSelected('teacher-a'))!.name, 'retry.xlsx');
    },
  );

  testWidgets(
    'multi-day bad period never auto-shifts siblings until teacher taps Apply to all Period',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final auth = _SyntheticAuth();
      addTearDown(auth.dispose);
      final owned = _classes('teacher-a');
      const service = HomeWeeklyTimetableService();

      final multiDayBadBytes = _xlsxFromSheets({
        'Sheet1': [
          _headerRow(),
          [
            IntCellValue(7),
            TextCellValue('14:55 ~ 14:45'),
            TextCellValue('EEP G1'),
            TextCellValue(''),
            TextCellValue('Science G2'),
          ],
        ],
      });
      final draft = HomeWeeklyTimetableService.inspectDraftBytes(
        filename: 'multi-day-period7.xlsx',
        bytes: multiDayBadBytes,
      ).draft;
      expect(draft.entries, hasLength(2));
      final mondayEntry = draft.entries.first;

      HomeWeeklyTimetable? saved;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ClassService>(
              create: (_) => _SyntheticClasses(owned),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    saved = await confirmTimetableImport(
                      context,
                      filename: 'multi-day-period7.xlsx',
                      bytes: multiDayBadBytes,
                      timetableService: service,
                    );
                  },
                  child: const Text('Import'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();

      // Fix Monday Period 7 only -> Wednesday stays invalid (no silent auto-shift).
      final monEnd = find.byKey(ValueKey('timetable-end-${mondayEntry.entryId}'));
      await tester.ensureVisible(monEnd);
      await tester.enterText(monEnd, '15:45');
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('timetable-validation-banner')), findsOneWidget);
      final applyAll =
          find.byKey(ValueKey('timetable-apply-group-${mondayEntry.entryId}'));
      expect(applyAll, findsOneWidget);

      // Teacher explicitly chooses Apply to all Period 7 -> both days now valid.
      await tester.ensureVisible(applyAll);
      await tester.tap(applyAll);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('timetable-validation-banner')), findsNothing);
      await tester.tap(find.text('Confirm and save locally'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.classes, hasLength(2));
      expect(
        saved!.classes.every((l) => l.startMinutes == 14 * 60 + 55 && l.endMinutes == 15 * 60 + 45),
        isTrue,
      );
    },
  );
}
