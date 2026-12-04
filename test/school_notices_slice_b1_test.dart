import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/school_notices_workspace.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/os/os_app_model.dart';
import 'package:gradeflow/repositories/school_notice_repository.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';

class _FakeNoticeRepo implements SchoolNoticeRepository {
  final Map<String, NoticeAccessGrant> grants = {};
  final List<SchoolNotice> storedNotices = [];
  final Map<String, Map<String, NoticeReceipt>> receipts = {};

  @override
  Future<NoticeAccessGrant?> loadAccessGrant({required String uid}) async =>
      grants[uid];

  @override
  Future<List<SchoolNotice>> loadNotices({
    required NoticeAccessGrant grant,
  }) async {
    return storedNotices
        .where(
          (n) =>
              n.schoolKey == grant.schoolKey &&
              grant.canReadAudience(n.audienceId),
        )
        .toList();
  }

  @override
  Future<Map<String, NoticeReceipt>> loadMyReceipts({
    required NoticeAccessGrant grant,
    required List<String> noticeIds,
  }) async {
    final out = <String, NoticeReceipt>{};
    for (final id in noticeIds) {
      final r = receipts[id]?[grant.uid];
      if (r != null) out[id] = r;
    }
    return out;
  }

  @override
  Future<NoticeReceipt> markNoticeRead({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  }) async {
    final next = NoticeReceipt(
      uid: grant.uid,
      readVersion: notice.version,
      readAt: DateTime.now(),
      ackedVersion: existingReceipt?.ackedVersion ?? 0,
      ackedAt: existingReceipt?.ackedAt,
      priorAckVersions: existingReceipt?.priorAckVersions ?? const [],
    );
    receipts.putIfAbsent(notice.noticeId, () => {})[grant.uid] = next;
    return next;
  }

  @override
  Future<NoticeReceipt> confirmNoticeVersion({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  }) async {
    final prior = <int>[
      ...?existingReceipt?.priorAckVersions,
      if (existingReceipt != null &&
          existingReceipt.ackedVersion > 0 &&
          existingReceipt.ackedVersion < notice.version)
        existingReceipt.ackedVersion,
    ];
    final next = NoticeReceipt(
      uid: grant.uid,
      readVersion: notice.version,
      readAt: DateTime.now(),
      ackedVersion: notice.version,
      ackedAt: DateTime.now(),
      priorAckVersions: prior,
    );
    receipts.putIfAbsent(notice.noticeId, () => {})[grant.uid] = next;
    return next;
  }

  @override
  Future<SchoolNotice> publishNotice({
    required NoticeAccessGrant grant,
    required NoticePublishDraft draft,
  }) async {
    if (!grant.canPublishTo(draft.audienceId)) {
      throw StateError('Denied: publisher authority required');
    }
    final existing = storedNotices.cast<SchoolNotice?>().firstWhere(
          (n) => n?.noticeId == draft.clientNoticeId,
          orElse: () => null,
        );
    if (existing != null) return existing;

    final created = SchoolNotice(
      noticeId: draft.clientNoticeId,
      schoolKey: grant.schoolKey,
      version: 1,
      status: SchoolNoticeStatus.active,
      audienceId: draft.audienceId,
      audienceLabel: SchoolNotice.audienceLabelFor(draft.audienceId),
      title: draft.title,
      body: draft.body,
      urgent: draft.urgent,
      urgencyReason: draft.urgencyReason,
      requiresAck: draft.requiresAck,
      publishedByUid: grant.uid,
      publishedByName: grant.displayName,
      publishedAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    storedNotices.insert(0, created);
    return created;
  }

  @override
  Future<SchoolNotice> issueSubstantiveCorrection({
    required NoticeAccessGrant grant,
    required SchoolNotice existing,
    required String updatedTitle,
    required String updatedBody,
    required String changeSummary,
    required bool requestFreshAck,
  }) async {
    final idx =
        storedNotices.indexWhere((n) => n.noticeId == existing.noticeId);
    final updated = SchoolNotice(
      noticeId: existing.noticeId,
      schoolKey: existing.schoolKey,
      version: existing.version + 1,
      status: existing.status,
      audienceId: existing.audienceId,
      audienceLabel: existing.audienceLabel,
      title: updatedTitle,
      body: updatedBody,
      urgent: existing.urgent,
      urgencyReason: existing.urgencyReason,
      requiresAck: requestFreshAck ? true : existing.requiresAck,
      publishedByUid: existing.publishedByUid,
      publishedByName: existing.publishedByName,
      publishedAt: existing.publishedAt,
      updatedAt: DateTime.now(),
      changeSummary: changeSummary,
    );
    storedNotices[idx] = updated;
    return updated;
  }

  @override
  Future<NoticeAckTally> loadPublisherTally({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
  }) async {
    final map = receipts[notice.noticeId] ?? const {};
    var confirmed = 0;
    var read = 0;
    for (final r in map.values) {
      if (r.isReadFor(notice.version)) read += 1;
      if (r.isConfirmedFor(notice.version)) confirmed += 1;
    }
    return NoticeAckTally(
      noticeId: notice.noticeId,
      version: notice.version,
      confirmedCount: confirmed,
      readCount: read,
    );
  }
}

class _FakeAuthService extends AuthService {
  User? _fakeUser;

  @override
  bool get isAuthenticated => _fakeUser != null;

  @override
  User? get currentUser => _fakeUser;

  void signInAs(String uid, String name) {
    _fakeUser = User(
      userId: uid,
      email: '$uid@demo.local',
      fullName: name,
      schoolName: 'Demo Academy',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );
    notifyListeners();
  }

  void signOutNow() {
    _fakeUser = null;
    notifyListeners();
  }
}

void main() {
  test('NoticeAccessGrant fails closed on inactive or invalid grants', () {
    expect(NoticeAccessGrant.tryFromData('u1', null), isNull);
    expect(
      NoticeAccessGrant.tryFromData('u1', {
        'active': false,
        'schoolKey': 'demo-academy',
        'displayName': 'Claire',
        'role': 'teacher',
        'audienceIds': ['all-staff'],
      }),
      isNull,
    );
    final valid = NoticeAccessGrant.tryFromData('u1', {
      'active': true,
      'schoolKey': 'demo-academy',
      'displayName': 'Principal Grace Wu',
      'role': 'admin',
      'audienceIds': ['all-staff', 'science-team'],
      'canPublishAudiences': ['all-staff'],
    });
    expect(valid, isNotNull);
    expect(valid!.isPublisher, isTrue);
    expect(valid.canPublishTo('all-staff'), isTrue);
    expect(valid.canPublishTo('science-team'), isFalse);
  });

  test('OSAppRegistry messages description is staff-only (not student)', () {
    final app = OSAppRegistry.findById(OSAppId.messages)!;
    expect((app.description ?? '').toLowerCase(), isNot(contains('student')));
    expect(app.hideInTeachMode, isTrue);
  });

  test(
      'Publisher -> Notice -> Recipient Read -> Version-specific Ack -> v2 correction & account-switch clearing',
      () async {
    final repo = _FakeNoticeRepo();
    repo.grants['grace'] = const NoticeAccessGrant(
      uid: 'grace',
      schoolKey: 'demo-academy',
      displayName: 'Principal Grace Wu',
      role: NoticeStaffRole.admin,
      audienceIds: ['all-staff', 'science-team'],
      canPublishAudiences: ['all-staff', 'science-team'],
    );
    repo.grants['claire'] = const NoticeAccessGrant(
      uid: 'claire',
      schoolKey: 'demo-academy',
      displayName: 'Ms. Claire Lin',
      role: NoticeStaffRole.teacher,
      audienceIds: ['all-staff', 'science-team'],
      canPublishAudiences: [],
    );

    final auth = _FakeAuthService();
    final service = SchoolNoticeService(repository: repo);

    // 1. Principal publishes ack-required notice (idempotent retry creates 1 notice)
    auth.signInAs('grace', 'Principal Grace Wu');
    service.syncAuth(auth);
    await service.load();
    final draft = const NoticePublishDraft(
      clientNoticeId: 'ntc-001',
      audienceId: 'science-team',
      title: 'Lab safety briefing',
      body: 'Please review goggles protocol before Period 3.',
      requiresAck: true,
    );
    await service.publishNotice(draft);
    await service.publishNotice(draft);
    expect(repo.storedNotices.length, 1);

    // 2. Switch to Claire: previous state cleared, notice loads unread & needs ack
    auth.signInAs('claire', 'Ms. Claire Lin');
    service.syncAuth(auth);
    expect(service.notices, isEmpty);
    await service.load();
    expect(service.notices.length, 1);
    expect(service.isPublisher, isFalse);
    expect(service.totalAttentionCount, 1); // deduplicated count

    // 3. Opening marks Read immediately while keeping Needs confirmation active
    await service.selectAndMarkRead('ntc-001');
    expect(service.isUnread(service.notices.first), isFalse);
    expect(service.needsConfirmation(service.notices.first), isTrue);
    expect(service.totalAttentionCount, 1);

    // 4. Confirming v1 clears attention count
    final ok = await service.confirmNotice('ntc-001');
    expect(ok, isTrue);
    expect(service.isConfirmedForCurrentVersion(service.notices.first), isTrue);
    expect(service.totalAttentionCount, 0);

    // 5. Principal issues v2 correction -> Claire must re-confirm v2 while v1 is preserved
    auth.signInAs('grace', 'Principal Grace Wu');
    service.syncAuth(auth);
    await service.load();
    await service.issueCorrection(
      existing: service.notices.first,
      updatedTitle: 'UPDATED: Lab safety briefing (Lab C)',
      updatedBody: 'Moved from Lab B to Lab C.',
      changeSummary: 'Room moved Lab B -> Lab C',
      requestFreshAck: true,
    );

    auth.signInAs('claire', 'Ms. Claire Lin');
    service.syncAuth(auth);
    await service.load();
    expect(service.notices.first.version, 2);
    expect(service.needsConfirmation(service.notices.first), isTrue);
    await service.confirmNotice('ntc-001');
    expect(service.receiptFor('ntc-001')?.ackedVersion, 2);
    expect(service.receiptFor('ntc-001')?.priorAckVersions, contains(1));
  });

  testWidgets(
      'SchoolNoticesWorkspace marks notice Read on load, confirms v1, and hides publisher actions from teachers',
      (tester) async {
    final repo = _FakeNoticeRepo();
    repo.grants['claire'] = const NoticeAccessGrant(
      uid: 'claire',
      schoolKey: 'demo-academy',
      displayName: 'Ms. Claire Lin',
      role: NoticeStaffRole.teacher,
      audienceIds: ['all-staff'],
      canPublishAudiences: [],
    );
    repo.storedNotices.add(
      SchoolNotice(
        noticeId: 'ntc-ui-1',
        schoolKey: 'demo-academy',
        version: 1,
        status: SchoolNoticeStatus.active,
        audienceId: 'all-staff',
        audienceLabel: 'All Demo Academy staff',
        title: 'Friday Staff Briefing',
        body: 'Meet in Lab B at 15:30.',
        urgent: false,
        urgencyReason: '',
        requiresAck: true,
        publishedByUid: 'grace',
        publishedByName: 'Principal Grace Wu',
        publishedAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    final auth = _FakeAuthService()..signInAs('claire', 'Ms. Claire Lin');
    final service = SchoolNoticeService(repository: repo)..syncAuth(auth);

    await tester.pumpWidget(
      ChangeNotifierProvider<SchoolNoticeService>.value(
        value: service,
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 700,
              child: SchoolNoticesWorkspace(initialNoticeId: 'ntc-ui-1'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Auto-loaded notice is immediately marked Read, while confirmation stays explicit
    expect(find.text('Read'), findsOneWidget);
    expect(find.text('Publish notice'), findsNothing);
    expect(find.text("Confirm I've read this"), findsOneWidget);

    await tester.tap(find.text("Confirm I've read this"));
    await tester.pumpAndSettle();
    expect(find.text('Confirmed (v1)'), findsOneWidget);
  });

  testWidgets('SchoolNoticesWorkspace shows Access unavailable for unprovisioned user',
      (tester) async {
    final repo = _FakeNoticeRepo();
    final auth = _FakeAuthService()..signInAs('outsider', 'Outsider');
    final service = SchoolNoticeService(repository: repo)..syncAuth(auth);

    await tester.pumpWidget(
      ChangeNotifierProvider<SchoolNoticeService>.value(
        value: service,
        child: const MaterialApp(
          home: Scaffold(body: SchoolNoticesWorkspace()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Access unavailable'), findsOneWidget);
  });
}
