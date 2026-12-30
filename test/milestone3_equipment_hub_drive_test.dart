import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/school_calendar_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/school_timetable_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/repositories/staff_space_repository.dart';
import 'package:gradeflow/screens/admin_workspace_screen.dart';
import 'package:gradeflow/screens/school_data_inbox_screen.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/google_auth_service.dart';
import 'package:gradeflow/services/google_drive_service.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';
import 'package:gradeflow/services/staff_space_service.dart';
import 'package:gradeflow/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGoogleAuthService extends GoogleAuthService {
  @override
  Future<GoogleAuthResult> ensureAccessTokenDetailed({
    bool interactive = true,
  }) async {
    return GoogleAuthResult.test(accessToken: 'fake-drive-token');
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('formatEquipmentSchoolTime converts UTC to Asia/Taipei TST cleanly', () {
    final utc = DateTime.utc(2026, 12, 30, 1, 30);
    expect(
      formatEquipmentSchoolTime(utc, timeZone: 'Asia/Taipei'),
      '2026-12-30 09:30 TST',
    );
    expect(
      formatEquipmentSchoolTime(utc, timeZone: 'UTC'),
      '2026-12-30 01:30 UTC',
    );
  });

  test('IsolatedEquipmentBookingAdapter parses optional display names cleanly',
      () async {
    final adapter = IsolatedEquipmentBookingAdapter(
      schoolKey: 'demo-school',
      request: (cmd) async {
        if (cmd['action'] == 'adminDay') {
          return {
            'date': '2026-12-30',
            'schoolToday': '2026-12-30',
            'timeZone': 'Asia/Taipei',
            'bookingOpen': true,
            'categories': [
              {'id': 'ipad', 'label': 'iPad', 'icon': 'tablet'},
              {'id': 'laptop', 'label': 'Laptop', 'icon': 'laptop'},
            ],
            'slots': [
              for (var p = 1; p <= 8; p++)
                {
                  'period': p,
                  'remaining': {'ipad': 10, 'laptop': 5},
                },
            ],
            'bookings': [
              {
                'id': 'bk-1',
                'teacherId': 'u-teacher-a',
                'teacherName': 'Claire Lin',
                'classId': 'j2a-sci',
                'className': 'J2A Science',
                'periods': [3],
                'status': 'reserved',
                'quantities': {'ipad': 5, 'laptop': 0},
              },
            ],
            'outstanding': [
              {
                'deviceId': 'ipad-01',
                'teacherId': 'u-teacher-a',
                'teacherName': 'Claire Lin',
                'classId': 'j2a-sci',
                'className': 'J2A Science',
                'date': '2026-12-30',
                'dueAt': '2026-12-30T03:00:00.000Z',
                'overdue': true,
              },
            ],
          };
        }
        return {
          'deviceId': 'ipad-01',
          'currentCustody': {
            'teacherId': 'u-teacher-a',
            'teacherName': 'Claire Lin',
            'classId': 'j2a-sci',
            'className': 'J2A Science',
            'date': '2026-12-30',
            'periods': [3],
            'collectedAt': '2026-12-30T02:00:00.000Z',
            'dueAt': '2026-12-30T03:00:00.000Z',
            'overdue': true,
          },
          'events': [
            {
              'action': 'pickup',
              'actorRole': 'teacher',
              'actorId': 'u-teacher-a',
              'actorName': 'Claire Lin',
              'classId': 'j2a-sci',
              'className': 'J2A Science',
              'date': '2026-12-30',
              'periods': [3],
              'at': '2026-12-30T02:00:00.000Z',
            },
          ],
          'truncated': false,
        };
      },
    );

    final day = await adapter.loadAdminDay('2026-12-30');
    expect(day.bookings.single.displayTeacher, 'Claire Lin');
    expect(day.bookings.single.displayClass, 'J2A Science');
    expect(day.outstanding.single.displayTeacher, 'Claire Lin');
    expect(day.outstanding.single.displayClass, 'J2A Science');

    final hist = await adapter.loadItemHistory('ipad-01');
    expect(hist.currentCustody?.displayTeacher, 'Claire Lin');
    expect(hist.currentCustody?.displayClass, 'J2A Science');
    expect(hist.events.single.displayActor, 'Claire Lin');
  });

  test('PublishedSchoolTimetable & PublishedSchoolCalendar round-trip Drive metadata',
      () {
    final tt = PublishedSchoolTimetable(
      schoolKey: 'demo-school',
      semesterLabel: 'Fall 2026',
      sourceFileName: 'Master.xlsx',
      publishedByName: 'Alex Chen',
      publishedAt: DateTime.utc(2026, 12, 30),
      teachers: const ['Claire Lin'],
      lessons: const [],
      sourceDriveFileId: 'drive-tt-123',
      sourceDriveMimeType: GoogleDriveService.googleSheetMimeType,
    );
    final ttBack =
        PublishedSchoolTimetable.tryFromData('demo-school', tt.toMap());
    expect(ttBack?.sourceDriveFileId, 'drive-tt-123');
    expect(
      ttBack?.sourceDriveMimeType,
      GoogleDriveService.googleSheetMimeType,
    );

    final cal = PublishedSchoolCalendar(
      schoolKey: 'demo-school',
      sourceFileName: 'Calendar.xlsx',
      publishedByName: 'Alex Chen',
      publishedAt: DateTime.utc(2026, 12, 30),
      events: const [],
      sourceDriveFileId: 'drive-cal-456',
      sourceDriveMimeType: GoogleDriveService.exportXlsxMimeType,
    );
    final calBack =
        PublishedSchoolCalendar.tryFromData('demo-school', cal.toMap());
    expect(calBack?.sourceDriveFileId, 'drive-cal-456');
    expect(calBack?.sourceDriveMimeType, GoogleDriveService.exportXlsxMimeType);
  });

  test('GoogleDriveService exports Google Docs as .docx and lists Shared Drives',
      () async {
    final requestedUris = <Uri>[];
    final client = MockClient((req) async {
      requestedUris.add(req.url);
      if (req.url.path == '/drive/v3/drives') {
        return http.Response(
          jsonEncode({
            'drives': [
              {'id': 'drv-1', 'name': 'Science Department Drive'},
              {'id': 'drv-2', 'name': 'Admin Office Drive'},
            ],
          }),
          200,
        );
      }
      if (req.url.path.endsWith('/export')) {
        return http.Response.bytes(Uint8List.fromList([80, 75, 3, 4]), 200);
      }
      return http.Response('not found', 404);
    });

    final drive = GoogleDriveService(
      httpClient: client,
      authService: _FakeGoogleAuthService(),
    );

    final drives = await drive.listSharedDrives();
    expect(drives.map((d) => d.name).toList(), [
      'Admin Office Drive',
      'Science Department Drive',
    ]);

    final exported = await drive.downloadFileBytesFor(
      const DriveFile(
        id: 'gdoc-1',
        name: 'Term 1 Syllabus',
        mimeType: GoogleDriveService.googleDocMimeType,
      ),
    );
    expect(exported, [80, 75, 3, 4]);
    expect(
      requestedUris.last.queryParameters['mimeType'],
      GoogleDriveService.exportDocxMimeType,
    );
  });

  test('InMemoryStaffSpaceRepository.publishDocumentPdf enforces role and %PDF-',
      () async {
    const admin = NoticeAccessGrant(
      uid: 'u-admin',
      schoolKey: 'demo-school',
      displayName: 'Alex Chen',
      role: NoticeStaffRole.admin,
      audienceIds: ['all-staff'],
      canPublishAudiences: ['all-staff'],
    );
    const teacher = NoticeAccessGrant(
      uid: 'u-teacher',
      schoolKey: 'demo-school',
      displayName: 'Claire Lin',
      role: NoticeStaffRole.teacher,
      audienceIds: ['all-staff'],
      canPublishAudiences: [],
    );
    final repo = InMemoryStaffSpaceRepository(
      grants: {'u-admin': admin, 'u-teacher': teacher},
    );
    addTearDown(repo.dispose);

    final validPdf = Uint8List.fromList(utf8.encode('%PDF-1.4\n%%EOF\n'));
    final doc = await repo.publishDocumentPdf(
      grant: admin,
      docId: 'doc-1',
      title: 'Safety Guide',
      summary: 'Updated guide',
      fileName: 'safety.pdf',
      pdfBytes: validPdf,
      audienceIds: const ['all-staff'],
    );
    expect(doc.displayTitle, 'Safety Guide');

    await expectLater(
      repo.publishDocumentPdf(
        grant: teacher,
        docId: 'doc-2',
        title: 'Blocked',
        summary: '',
        fileName: 'blocked.pdf',
        pdfBytes: validPdf,
        audienceIds: const ['all-staff'],
      ),
      throwsA(isA<StateError>()),
    );

    await expectLater(
      repo.publishDocumentPdf(
        grant: admin,
        docId: 'doc-3',
        title: 'Not PDF',
        summary: '',
        fileName: 'fake.pdf',
        pdfBytes: Uint8List.fromList(utf8.encode('plain text')),
        audienceIds: const ['all-staff'],
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  testWidgets('Knowledge Hub renders live Shared Documents and Publish PDF for admin',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const admin = NoticeAccessGrant(
      uid: 'u-admin',
      schoolKey: 'demo-school',
      displayName: 'Alex Chen',
      role: NoticeStaffRole.admin,
      audienceIds: ['all-staff'],
      canPublishAudiences: ['all-staff'],
    );
    final doc = CanonicalStaffDocument(
      docId: 'doc-lab',
      schoolKey: 'demo-school',
      displayTitle: 'Term 1 Lab Safety Handbook',
      rawFileName: 'lab-safety-handbook.pdf',
      versionLabel: 'v1',
      pageCount: 2,
      audienceIds: const ['all-staff'],
      spaceIds: const [],
      classIds: const [],
      uploadedByName: 'Alex Chen',
      updatedAt: DateTime.utc(2026, 12, 30),
      summaryText: 'Mandatory lab safety procedures.',
    );
    final repo = InMemoryStaffSpaceRepository(
      grants: {'u-admin': admin},
      documents: [doc],
    );
    final staffSvc = StaffSpaceService(
      repository: repo,
      useCloudBackend: true,
    );
    await staffSvc.bindForUid('u-admin');
    addTearDown(() {
      staffSvc.dispose();
      repo.dispose();
    });

    final auth = AuthService();
    await auth.initialize();
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ClassService>(create: (_) => ClassService()),
          Provider<GoogleAuthService>.value(value: _FakeGoogleAuthService()),
          Provider<GoogleDriveService>(
            create: (ctx) => GoogleDriveService(
              authService: ctx.read<GoogleAuthService>(),
            ),
          ),
          ChangeNotifierProvider<StaffSpaceService>.value(value: staffSvc),
          ChangeNotifierProvider<ThemeModeNotifier>(
            create: (_) => ThemeModeNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const SchoolDataInboxScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('Term 1 Lab Safety Handbook'), findsOneWidget);
    expect(find.text('Open PDF'), findsOneWidget);
    expect(find.byKey(const ValueKey('kh-publish-pdf-btn')), findsOneWidget);
  });

  testWidgets('Admin V2 Equipment nav item opens dedicated Equipment tab (not Reports)',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const admin = NoticeAccessGrant(
      uid: 'u-admin',
      schoolKey: 'demo-school',
      displayName: 'Alex Chen',
      role: NoticeStaffRole.admin,
      audienceIds: ['all-staff'],
      canPublishAudiences: ['all-staff'],
    );
    final attRepo = InMemoryAttendanceFollowUpRepository(
      grants: {'u-admin': admin},
    );
    final attSvc = AttendanceFollowUpService(
      repository: attRepo,
      useCloudBackend: true,
    );
    await attSvc.bindForUid('u-admin');
    addTearDown(() {
      attSvc.dispose();
      attRepo.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>(create: (_) => AuthService()),
          ChangeNotifierProvider<AttendanceFollowUpService>.value(
            value: attSvc,
          ),
          ChangeNotifierProvider<ThemeModeNotifier>(
            create: (_) => ThemeModeNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const AdminWorkspaceScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('admin-nav-equipment')));
    await tester.pumpAndSettle();

    expect(find.text('Equipment Centre'), findsOneWidget);
    expect(find.text('Not enabled in Phase 1'), findsNothing);
  });
}
