import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/attendance_office_workspace.dart';
import 'package:gradeflow/components/direct_messages_workspace.dart';
import 'package:gradeflow/components/school_notices_workspace.dart';
import 'package:gradeflow/components/staff_spaces_documents_workspace.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/repositories/direct_message_repository.dart';
import 'package:gradeflow/repositories/school_notice_repository.dart';
import 'package:gradeflow/repositories/staff_space_repository.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/direct_message_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';
import 'package:gradeflow/services/staff_space_service.dart';

/// Compiled Flutter Web Interactive Demo for Communication Centre Slices B1–D.
///
/// Uses the real Flutter services and widgets (NOT the frozen A3 HTML mockup)
/// with fictional staff accounts on isolated in-memory repositories so Stuart
/// and Dave can inspect two-teacher 1:1 messaging, unread indicators,
/// mid-conversation revocation, reconnect retry, Spaces & Canonical PDFs,
/// Office View, and Teach Mode across Desktop, Surface, and Mobile viewports.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    RendererBinding.instance.ensureSemantics();
  }
  runApp(const CommunicationSlicesDemoApp());
}

class CommunicationSlicesDemoApp extends StatefulWidget {
  const CommunicationSlicesDemoApp({super.key});

  @override
  State<CommunicationSlicesDemoApp> createState() =>
      _CommunicationSlicesDemoAppState();
}

class _CommunicationSlicesDemoAppState
    extends State<CommunicationSlicesDemoApp> {
  static const _claire = NoticeAccessGrant(
    uid: 'uid_claire',
    schoolKey: 'school-a',
    displayName: 'Claire Lin',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'science-dept', 'class-7b'],
    canPublishAudiences: [],
  );
  static const _mei = NoticeAccessGrant(
    uid: 'uid_mei',
    schoolKey: 'school-a',
    displayName: 'Mei Chen',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'science-dept', 'class-7b'],
    canPublishAudiences: [],
  );
  static const _grace = NoticeAccessGrant(
    uid: 'uid_grace',
    schoolKey: 'school-a',
    displayName: 'Grace Office',
    role: NoticeStaffRole.admin,
    audienceIds: ['all-staff', 'attendance-office', 'science-dept'],
    canPublishAudiences: ['all-staff', 'science-dept'],
  );

  late final _DemoSchoolNoticeRepository _noticeRepo;
  late final InMemoryDirectMessageRepository _dmRepo;
  late final InMemoryStaffSpaceRepository _spaceRepo;
  late final InMemoryAttendanceFollowUpRepository _attRepo;

  late final SchoolNoticeService _noticeSvc;
  late final DirectMessageService _dmSvc;
  late final StaffSpaceService _spaceSvc;
  late final AttendanceFollowUpService _attSvc;
  late final GradeFlowOSController _osCtrl;

  String _activeUid = 'uid_claire';
  String _activeTab = 'messages';
  bool _meiRevoked = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final grants = {
      'uid_claire': _claire,
      'uid_mei': _mei,
      'uid_grace': _grace,
    };
    final directory = {
      'school-a': const [
        StaffDirectoryMember(
          uid: 'uid_claire',
          schoolKey: 'school-a',
          displayName: 'Claire Lin',
          roleLabel: 'Teacher',
          department: 'Science',
        ),
        StaffDirectoryMember(
          uid: 'uid_mei',
          schoolKey: 'school-a',
          displayName: 'Mei Chen',
          roleLabel: 'Teacher',
          department: 'Science',
        ),
        StaffDirectoryMember(
          uid: 'uid_grace',
          schoolKey: 'school-a',
          displayName: 'Grace Office',
          roleLabel: 'Attendance Office & Admin',
          department: 'Office',
        ),
      ],
    };

    _noticeRepo = _DemoSchoolNoticeRepository(grants: grants);
    _dmRepo = InMemoryDirectMessageRepository(
      grants: grants,
      directories: directory,
    );
    _spaceRepo = InMemoryStaffSpaceRepository(
      grants: grants,
      spaces: [
        StaffSpace(
          spaceId: 'science-dept',
          schoolKey: 'school-a',
          kind: StaffSpaceKind.department,
          name: 'Science Department',
          audienceId: 'science-dept',
          description: 'Lab planning & shared rubrics',
          lastMessagePreview: 'Lab 3 goggles checked.',
          lastMessageAt: now,
          lastSenderUid: 'uid_mei',
        ),
        StaffSpace(
          spaceId: 'class-7b',
          schoolKey: 'school-a',
          kind: StaffSpaceKind.classSpace,
          name: '7B Science Staff',
          audienceId: 'class-7b',
          classId: '7b-sci',
          description: '7B teaching team',
          lastMessagePreview: 'Period 2 lab stations ready.',
          lastMessageAt: now,
          lastSenderUid: 'uid_claire',
        ),
      ],
      documents: [
        CanonicalStaffDocument(
          docId: 'doc_lab3_rubric_v2',
          schoolKey: 'school-a',
          displayTitle: 'Lab 3 Safety & Rubric (v2)',
          rawFileName: '7B_Lab3_Safety_and_Rubric_v2.pdf',
          versionLabel: 'v2',
          pageCount: 2,
          audienceIds: const ['science-dept', 'class-7b'],
          spaceIds: const ['science-dept', 'class-7b'],
          classIds: const ['7b-sci'],
          uploadedByName: 'Mei Chen',
          updatedAt: now,
          summaryText: 'Updated goggles checklist and grading rubric.',
          previewPages: const [
            'Page 1: Safety goggles required for all bench stations.',
            'Page 2: Rubric criteria A-D for Lab 3.',
          ],
        ),
      ],
    );
    _attRepo = InMemoryAttendanceFollowUpRepository(grants: grants);

    _noticeSvc = SchoolNoticeService(repository: _noticeRepo);
    _dmSvc = DirectMessageService(repository: _dmRepo, useCloudBackend: true);
    _spaceSvc = StaffSpaceService(repository: _spaceRepo, useCloudBackend: true);
    _attSvc =
        AttendanceFollowUpService(repository: _attRepo, useCloudBackend: true);
    _osCtrl = GradeFlowOSController();

    unawaited(_seedAndBind());
  }

  Future<void> _seedAndBind() async {
    await _noticeRepo.publishNotice(
      grant: _grace,
      draft: const NoticePublishDraft(
        clientNoticeId: 'notice_demo_1',
        title: 'Friday Assembly Schedule Update',
        body: 'Period 3 starts 10 minutes later for all Grade 7 classes.',
        audienceId: 'all-staff',
        requiresAck: true,
      ),
    );
    final thread = await _dmRepo.ensureDirectThread(
      senderGrant: _claire,
      colleague: const StaffDirectoryMember(
        uid: 'uid_mei',
        schoolKey: 'school-a',
        displayName: 'Mei Chen',
        roleLabel: 'Teacher',
        department: 'Science',
      ),
    );
    await _dmRepo.sendMessage(
      senderGrant: _claire,
      threadId: thread.threadId,
      body: 'Hi Mei, can we swap Lab 3 period tomorrow?',
      clientMessageId: 'seed_msg_001',
    );
    await _attRepo.upsertAttendanceRecord(
      teacherGrant: _claire,
      classId: '7b-sci',
      className: '7B Science',
      dateIso: '2026-12-02',
      period: 'P2',
      studentCode: 'STU07',
      studentDisplayName: 'Maya Lin',
      status: LessonAttendanceStatus.late,
    );
    await _bindPersona(_activeUid);
    if (mounted) setState(() => _ready = true);
  }

  Future<void> _bindPersona(String uid) async {
    _activeUid = uid;
    final effectiveUid = (uid == 'uid_mei' && _meiRevoked) ? 'uid_revoked' : uid;
    await Future.wait([
      _noticeSvc.bindForUid(effectiveUid),
      _dmSvc.bindForUid(effectiveUid),
      _spaceSvc.bindForUid(effectiveUid),
      _attSvc.bindForUid(effectiveUid),
    ]);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _noticeSvc.dispose();
    _dmSvc.dispose();
    _spaceSvc.dispose();
    _attSvc.dispose();
    _osCtrl.dispose();
    _dmRepo.dispose();
    _spaceRepo.dispose();
    _attRepo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SchoolNoticeService>.value(value: _noticeSvc),
        ChangeNotifierProvider<DirectMessageService>.value(value: _dmSvc),
        ChangeNotifierProvider<StaffSpaceService>.value(value: _spaceSvc),
        ChangeNotifierProvider<AttendanceFollowUpService>.value(value: _attSvc),
        ChangeNotifierProvider<GradeFlowOSController>.value(value: _osCtrl),
      ],
      child: MaterialApp(
        title: 'GradeFlow Communication Centre — Compiled B1–D Demo',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFF2563EB),
          useMaterial3: true,
        ),
        home: Scaffold(
          appBar: AppBar(
            title: const Text('Communication Centre (Compiled B1–D)'),
            actions: [
              PopupMenuButton<String>(
                key: const ValueKey('demo-persona-menu'),
                tooltip: 'Switch demo persona',
                onSelected: (uid) => unawaited(_bindPersona(uid)),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'uid_claire', child: Text('Claire (Teacher)')),
                  PopupMenuItem(value: 'uid_mei', child: Text('Mei (Teacher)')),
                  PopupMenuItem(value: 'uid_grace', child: Text('Grace (Office/Admin)')),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Chip(
                    label: Text(
                      _activeUid == 'uid_claire'
                          ? 'Claire'
                          : (_activeUid == 'uid_mei'
                              ? (_meiRevoked ? 'Mei (Revoked)' : 'Mei')
                              : 'Grace (Office)'),
                    ),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('demo-revoke-mei-btn'),
                tooltip: _meiRevoked ? 'Restore Mei access' : 'Revoke Mei access',
                icon: Icon(
                  _meiRevoked ? Icons.lock_open_rounded : Icons.block_rounded,
                ),
                onPressed: () {
                  setState(() => _meiRevoked = !_meiRevoked);
                  if (_activeUid == 'uid_mei') {
                    unawaited(_bindPersona('uid_mei'));
                  }
                },
              ),
              IconButton(
                key: const ValueKey('demo-teach-mode-btn'),
                tooltip: 'Toggle Teach Mode',
                icon: Icon(
                  _osCtrl.activeSurface == OSSurface.teach
                      ? Icons.visibility_off_rounded
                      : Icons.cast_for_education_outlined,
                ),
                onPressed: () {
                  setState(() {
                    _osCtrl.setSurface(
                      _osCtrl.activeSurface == OSSurface.teach
                          ? OSSurface.home
                          : OSSurface.teach,
                    );
                  });
                },
              ),
            ],
          ),
          body: !_ready
              ? const Center(child: CircularProgressIndicator())
              : AnimatedBuilder(
                  animation: Listenable.merge(
                    [_noticeSvc, _dmSvc, _spaceSvc, _attSvc, _osCtrl],
                  ),
                  builder: (context, _) {
                    final showOffice = _attSvc.canAccessOfficeView;
                    final effectiveTab =
                        (_activeTab == 'office' && !showOffice)
                            ? 'messages'
                            : _activeTab;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SegmentedButton<String>(
                              segments: [
                                ButtonSegment(
                                  value: 'notices',
                                  label: Text(
                                    _noticeSvc.totalAttentionCount > 0
                                        ? 'Notices (${_noticeSvc.totalAttentionCount})'
                                        : 'Notices',
                                  ),
                                ),
                                ButtonSegment(
                                  value: 'messages',
                                  label: Text(
                                    _dmSvc.totalUnreadCount > 0
                                        ? 'Messages (${_dmSvc.totalUnreadCount})'
                                        : 'Messages',
                                  ),
                                ),
                                const ButtonSegment(
                                  value: 'spaces',
                                  label: Text('Spaces'),
                                ),
                                const ButtonSegment(
                                  value: 'documents',
                                  label: Text('Documents'),
                                ),
                                if (showOffice)
                                  ButtonSegment(
                                    value: 'office',
                                    label: Text(
                                      _attSvc.openFollowUpCount > 0
                                          ? 'Office (${_attSvc.openFollowUpCount})'
                                          : 'Office',
                                    ),
                                  ),
                              ],
                              selected: {effectiveTab},
                              onSelectionChanged: (sel) {
                                if (sel.isNotEmpty) {
                                  setState(() => _activeTab = sel.first);
                                }
                              },
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                        Expanded(
                          child: switch (effectiveTab) {
                            'notices' => const SchoolNoticesWorkspace(),
                            'messages' => const DirectMessagesWorkspace(),
                            'spaces' => const StaffSpacesWorkspace(),
                            'documents' => const StaffDocumentsWorkspace(),
                            'office' => const AttendanceOfficeWorkspace(),
                            _ => const DirectMessagesWorkspace(),
                          },
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _DemoSchoolNoticeRepository implements SchoolNoticeRepository {
  _DemoSchoolNoticeRepository({required Map<String, NoticeAccessGrant> grants})
      : _grants = Map<String, NoticeAccessGrant>.from(grants);

  final Map<String, NoticeAccessGrant> _grants;
  final List<SchoolNotice> _notices = [];
  final Map<String, Map<String, NoticeReceipt>> _receiptsByUid = {};

  @override
  Future<NoticeAccessGrant?> loadAccessGrant({required String uid}) async =>
      _grants[uid];

  @override
  Future<List<SchoolNotice>> loadNotices({
    required NoticeAccessGrant grant,
  }) async {
    return _notices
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
    final mine = _receiptsByUid[grant.uid] ?? const {};
    return {
      for (final id in noticeIds)
        if (mine.containsKey(id)) id: mine[id]!,
    };
  }

  @override
  Future<NoticeReceipt> markNoticeRead({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  }) async {
    final now = DateTime.now();
    final updated = NoticeReceipt(
      uid: grant.uid,
      readVersion: notice.version,
      readAt: now,
      ackedVersion: existingReceipt?.ackedVersion ?? 0,
      ackedAt: existingReceipt?.ackedAt,
      priorAckVersions: existingReceipt?.priorAckVersions ?? const [],
    );
    _receiptsByUid.putIfAbsent(grant.uid, () => {})[notice.noticeId] = updated;
    return updated;
  }

  @override
  Future<NoticeReceipt> confirmNoticeVersion({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  }) async {
    final now = DateTime.now();
    final updated = NoticeReceipt(
      uid: grant.uid,
      readVersion: notice.version,
      readAt: existingReceipt?.readAt ?? now,
      ackedVersion: notice.version,
      ackedAt: now,
      priorAckVersions: existingReceipt?.priorAckVersions ?? const [],
    );
    _receiptsByUid.putIfAbsent(grant.uid, () => {})[notice.noticeId] = updated;
    return updated;
  }

  @override
  Future<SchoolNotice> publishNotice({
    required NoticeAccessGrant grant,
    required NoticePublishDraft draft,
  }) async {
    final now = DateTime.now();
    final notice = SchoolNotice(
      noticeId: draft.clientNoticeId,
      schoolKey: grant.schoolKey,
      version: 1,
      status: SchoolNoticeStatus.active,
      title: draft.title,
      body: draft.body,
      audienceId: draft.audienceId,
      audienceLabel: draft.audienceId,
      requiresAck: draft.requiresAck,
      urgent: draft.urgent,
      urgencyReason: draft.urgencyReason,
      publishedByUid: grant.uid,
      publishedByName: grant.displayName,
      publishedAt: now,
      updatedAt: now,
    );
    _notices.insert(0, notice);
    return notice;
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
    final now = DateTime.now();
    final updated = SchoolNotice(
      noticeId: existing.noticeId,
      schoolKey: existing.schoolKey,
      version: existing.version + 1,
      status: existing.status,
      title: updatedTitle,
      body: updatedBody,
      audienceId: existing.audienceId,
      audienceLabel: existing.audienceLabel,
      requiresAck: requestFreshAck,
      urgent: existing.urgent,
      urgencyReason: existing.urgencyReason,
      publishedByUid: grant.uid,
      publishedByName: grant.displayName,
      publishedAt: existing.publishedAt,
      updatedAt: now,
      changeSummary: changeSummary,
    );
    _notices.removeWhere((n) => n.noticeId == existing.noticeId);
    _notices.insert(0, updated);
    return updated;
  }

  @override
  Future<NoticeAckTally> loadPublisherTally({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
  }) async {
    var read = 0;
    var ack = 0;
    for (final map in _receiptsByUid.values) {
      final r = map[notice.noticeId];
      if (r != null && r.isReadFor(notice.version)) read++;
      if (r != null && r.isConfirmedFor(notice.version)) ack++;
    }
    return NoticeAckTally(
      noticeId: notice.noticeId,
      version: notice.version,
      readCount: read,
      confirmedCount: ack,
    );
  }
}
