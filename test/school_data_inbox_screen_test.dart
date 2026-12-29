import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/screens/school_data_inbox_screen.dart';
import 'package:gradeflow/services/file_import_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/google_auth_service.dart';
import 'package:gradeflow/services/google_drive_service.dart';
import 'package:gradeflow/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });


  test('file inspection detects distinct calendar, roster and grade files', () {
    Uint8List bytes(String csv) => Uint8List.fromList(utf8.encode(csv));
    final reader = FileImportService();
    final calendar = reader.detectFileType(
      bytes('Date,Event,Notes\n2026-11-20,Assembly,Auditorium\n'),
      filename: 'school-events.csv',
    );
    final roster = reader.detectFileType(
      bytes('Student ID,Name,Class\n2001,Test Student,J1FG\n'),
      filename: 'roster.csv',
    );
    final grades = reader.detectFileType(
      bytes('Student ID,Student Name,Exam Score\n2001,Test Student,98\n'),
      filename: 'midterm-results.csv',
    );
    expect(calendar.type, ImportFileType.calendar);
    expect(roster.type, ImportFileType.roster);
    expect(grades.type, ImportFileType.examResults);
  });

  test('school calendar parser reads dated CSV events', () {
    final bytes = Uint8List.fromList(utf8.encode(
      'Date,Event,Notes\n'
      '2026-05-20,Assembly,Auditorium\n'
      '2026-05-21,Exam week starts,Block schedule\n',
    ));

    final result = parseSchoolCalendarInboxImport(
      bytes,
      filename: '2026-school-calendar.csv',
    );

    expect(result.events, hasLength(2));
    expect(result.events.first.title, 'Assembly');
    expect(result.events.first.date, DateTime(2026, 5, 20));
    expect(result.events.first.details, 'Auditorium');
  });

  test('school calendar parser handles Taiwan and UK-style dates safely', () {
    final bytes = Uint8List.fromList(utf8.encode(
      'Date,Event\n'
      '2026-05-20,ISO event\n'
      '20/05/2026,Slash day-month event\n'
      '20-05-2026,Dash day-month event\n'
      '05/06/2026,Ambiguous day-month event\n'
      '31/02/2026,Impossible event\n'
      '20/20/2026,Overflow event\n',
    ));

    final result = parseSchoolCalendarInboxImport(
      bytes,
      filename: '2026-school-calendar.csv',
    );

    expect(
      result.events.map((event) => event.title),
      containsAll([
        'ISO event',
        'Slash day-month event',
        'Dash day-month event',
        'Ambiguous day-month event',
      ]),
    );
    expect(
      result.events.firstWhere((event) => event.title == 'ISO event').date,
      DateTime(2026, 5, 20),
    );
    expect(
      result.events
          .firstWhere((event) => event.title == 'Slash day-month event')
          .date,
      DateTime(2026, 5, 20),
    );
    expect(
      result.events
          .firstWhere((event) => event.title == 'Dash day-month event')
          .date,
      DateTime(2026, 5, 20),
    );
    expect(
      result.events
          .firstWhere((event) => event.title == 'Ambiguous day-month event')
          .date,
      DateTime(2026, 6, 5),
    );
    expect(
      result.events.map((event) => event.title),
      isNot(contains('Impossible event')),
    );
    expect(
      result.events.map((event) => event.title),
      isNot(contains('Overflow event')),
    );
  });


  test('reimporting a calendar skips identical events and keeps done flags', () {
    final assembly = SchoolCalendarInboxEvent(
      title: 'Assembly',
      date: DateTime(2026, 11, 18, 9),
    );
    final existing = [
      {
        'text': ' Assembly ',
        'timestamp': DateTime(2026, 11, 18, 9).toIso8601String(),
        'done': true,
        'classIds': <String>[],
      },
      {
        'text': 'Class worksheet reminder',
        'timestamp': DateTime(2026, 11, 18, 10).toIso8601String(),
        'done': false,
        'classIds': ['class-id'],
      },
    ];
    final merged = mergeSchoolCalendarReminders(
      existing: existing,
      events: [
        assembly,
        assembly,
        SchoolCalendarInboxEvent(
          title: 'Science assessment',
          date: DateTime(2026, 11, 19, 10),
        ),
      ],
    );
    expect(merged.added, 1);
    expect(merged.skipped, 2);
    expect(merged.items, hasLength(3));
    expect((merged.items.first as Map)['done'], isTrue);
    expect((merged.items.last as Map)['text'], 'Science assessment');
  });

  test('school events at different times and class-scoped reminders stay distinct', () {
    final start = DateTime(2026, 11, 20, 9);
    final existing = [
      {
        'text': 'Conference',
        'timestamp': start.toIso8601String(),
        'done': false,
        'classIds': ['class-a'],
      },
      {
        'text': 'Conference',
        'timestamp': start.toIso8601String(),
        'done': true,
        'classIds': <String>[],
      },
    ];
    final merged = mergeSchoolCalendarReminders(
      existing: existing,
      events: [
        SchoolCalendarInboxEvent(title: 'conference', date: start),
        SchoolCalendarInboxEvent(
          title: 'Conference',
          date: DateTime(2026, 11, 20, 14),
        ),
      ],
    );
    expect(merged.skipped, 1);
    expect(merged.added, 1);
    expect(merged.items.length, 3);
  });

  testWidgets('SchoolDataInboxScreen renders School Knowledge Hub layout',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final auth = AuthService();
    await auth.initialize();
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<GoogleAuthService>(create: (_) => GoogleAuthService()),
          Provider<GoogleDriveService>(
            create: (_) => GoogleDriveService(),
          ),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ClassService>(create: (_) => ClassService()),
          ChangeNotifierProvider<ThemeModeNotifier>(
            create: (_) => ThemeModeNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: darkTheme,
          home: const SchoolDataInboxScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('School Knowledge Hub'), findsOneWidget);
    expect(
      find.text(
        'Upload and connect school data to power smarter insights, planning, and support.',
      ),
      findsOneWidget,
    );
    expect(find.text('Review before import'), findsOneWidget);
    expect(find.text('Add school data'), findsOneWidget);
    expect(
      find.text(
        'Choose a source to get started. InstructOS will detect what it likely is, show a preview, and you confirm before anything is imported.',
      ),
      findsOneWidget,
    );
    expect(find.text('Upload from computer'), findsOneWidget);
    expect(find.text('Choose from Google Drive'), findsOneWidget);
    expect(find.text('Drag & drop files'), findsOneWidget);
    expect(find.text('Choose file'), findsOneWidget);
    expect(find.text('Choose from Drive'), findsOneWidget);
    expect(find.text('Browse files'), findsOneWidget);
    expect(
      find.text(
        'Upload CSV, Excel, Word, or ICS files up to 250 MB.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Browse and select files from your Drive.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Drag CSV, Excel, Word, or ICS files onto this page.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        "We'll detect what it is, show a preview, and you confirm what to import.",
      ),
      findsOneWidget,
    );
    expect(find.text('Preview'), findsOneWidget);
    expect(
      find.text('See a quick preview before you confirm.'),
      findsOneWidget,
    );
    expect(find.text('Choose a file to preview'), findsOneWidget);
    expect(
      find.text(
        'A preview of your data will appear here.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Nothing is saved until you review and confirm.'),
      findsWidgets,
    );
    expect(find.text('School shared folder'), findsOneWidget);
    expect(find.text('Coming soon'), findsNothing);
    expect(
      find.text(
        'Access approved shared resources like calendars, policies, worksheets, and teaching docs.',
      ),
      findsOneWidget,
    );
    expect(find.text('Calendars'), findsOneWidget);
    expect(find.text('Quizzes'), findsOneWidget);
    expect(find.text('Worksheets'), findsOneWidget);
    expect(find.text('Rosters'), findsOneWidget);
    expect(find.text('Teaching docs'), findsOneWidget);
    expect(
      find.text(
        'Visible after school staff provisioning (/communicationAccess).',
      ),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.text(
        'Ask InstructOS can later search approved school folders — only with permission.',
      ),
      360,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Ask InstructOS can later search approved school folders — only with permission.',
      ),
      findsOneWidget,
    );
    expect(find.text('Learn more'), findsOneWidget);
    expect(find.text('School Data Inbox'), findsNothing);
    expect(find.text('Import destination'), findsNothing);
    expect(find.text('Class schedule'), findsNothing);
    expect(find.text('School calendar'), findsNothing);
    expect(find.text('Teacher timetable'), findsNothing);
    expect(find.text('Roster'), findsNothing);
    expect(find.text('Scores'), findsNothing);
    expect(find.text('Recent imports'), findsNothing);
    expect(find.text('Ask InstructOS over approved folders'), findsNothing);
    expect(find.text('Detected type'), findsNothing);
    expect(find.text('Items found'), findsNothing);
    expect(find.text('Warnings'), findsNothing);
    expect(find.text('Action before saving'), findsNothing);

    // The first action is now to select a file. The platform picker itself
    // cannot be opened in a pure widget test without native FilePicker setup.
    await tester.scrollUntilVisible(
      find.text('Choose file'),
      260,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Choose file'), findsOneWidget);
    expect(find.text('What are you importing?'), findsNothing);
    expect(find.byKey(const ValueKey('kh-dest-timetable')), findsOneWidget);
    expect(find.byKey(const ValueKey('kh-dest-events')), findsOneWidget);
    expect(find.byKey(const ValueKey('kh-dest-pupils')), findsOneWidget);
    expect(find.byKey(const ValueKey('kh-dest-marks')), findsOneWidget);
  });

  test('Knowledge Hub weekly timetable inspection detects periods cleanly and class route helpers match', () {
    final csvBytes = Uint8List.fromList(utf8.encode(
      'Time,Monday,Tuesday,Wednesday,Thursday,Friday\n'
      '08:20-09:05,J1A English,,,,\n'
      '09:15-10:00,,J2B Homeroom,,,\n',
    ));
    final inspection = HomeWeeklyTimetableService.inspectDraftBytes(
      filename: 'teacher-weekly-timetable.csv',
      bytes: csvBytes,
    );
    expect(inspection.draft.entries, hasLength(2));
    expect(AppRoutes.osClassStudents('cls-1'), '/os/class/cls-1/students');
    expect(AppRoutes.osClassExams('cls-1'), '/os/class/cls-1/exams');
    expect(AppRoutes.osPlanner, '/os/planner');
  });

  testWidgets('Knowledge Hub Learn more and Grading cycle dates dialogs open cleanly',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final auth = _FakeKnowledgeHubAuth();
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<GoogleAuthService>(create: (_) => GoogleAuthService()),
          Provider<GoogleDriveService>(create: (_) => GoogleDriveService()),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ClassService>(create: (_) => ClassService()),
          ChangeNotifierProvider<ThemeModeNotifier>(
            create: (_) => ThemeModeNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: darkTheme,
          home: const SchoolDataInboxScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final calBtn = find.byKey(const ValueKey('knowledge-hub-calendar-btn'));
    await Scrollable.ensureVisible(
      tester.element(calBtn),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(calBtn);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Cancel').first);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Learn more'),
      360,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Learn more'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });
}

class _FakeKnowledgeHubAuth extends AuthService {
  final User _user = User(
    userId: 'kh-teacher',
    email: 'kh@school.edu.tw',
    fullName: 'Knowledge Teacher',
    createdAt: DateTime(2026, 12, 8),
    updatedAt: DateTime(2026, 12, 8),
  );

  @override
  bool get isInitialized => true;

  @override
  bool get isLoading => false;

  @override
  bool get isAuthenticated => true;

  @override
  User? get currentUser => _user;
}
