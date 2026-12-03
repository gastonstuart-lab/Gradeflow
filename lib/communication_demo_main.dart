import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/communication_centre_view.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/config/instructos_design.dart';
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
import 'package:gradeflow/theme.dart';

/// Compiled Flutter Web Interactive Demo for Communication Centre Slices B1–D
/// implementing the approved A3 InstructOS visual design.
///
/// Renders the EXACT same shared [CommunicationCentreView] and InstructOS
/// [lightTheme] / [darkTheme] used by production `CommunicationHubScreen`,
/// wrapped only in a compact InstructOS shell bar and default-collapsed
/// `Review controls` drawer for zero-Firebase interactive QA.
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
    displayName: 'Ms. Claire Lin',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'science-dept', 'class-7b'],
    canPublishAudiences: [],
  );
  static const _mei = NoticeAccessGrant(
    uid: 'uid_mei',
    schoolKey: 'school-a',
    displayName: 'Ms. Mei Lin',
    role: NoticeStaffRole.deptLead,
    audienceIds: ['all-staff', 'science-dept', 'class-7b'],
    canPublishAudiences: ['science-dept'],
  );
  static const _grace = NoticeAccessGrant(
    uid: 'uid_grace',
    schoolKey: 'school-a',
    displayName: 'Principal Grace Wu',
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
  String _initialTab = 'messages';
  bool _meiRevoked = false;
  bool _darkMode = false;
  bool _reviewControlsOpen = false;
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
          displayName: 'Ms. Claire Lin',
          roleLabel: 'Teacher',
          department: 'Science',
        ),
        StaffDirectoryMember(
          uid: 'uid_mei',
          schoolKey: 'school-a',
          displayName: 'Ms. Mei Lin',
          roleLabel: 'Science Dept Lead',
          department: 'Science',
        ),
        StaffDirectoryMember(
          uid: 'uid_grace',
          schoolKey: 'school-a',
          displayName: 'Principal Grace Wu',
          roleLabel: 'Principal & Attendance Office',
          department: 'Administration',
        ),
      ],
    };

    final claireMeiThreadId =
        canonicalDirectThreadId(_claire.uid, _mei.uid);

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
          description: 'Science Department (7) · Lab planning & rubrics',
          lastMessagePreview:
              'Ms. Mei Lin: All 18 slide trays and bilingual vocabulary sheets are staged.',
          lastMessageAt: now.subtract(const Duration(minutes: 14)),
          lastSenderUid: 'uid_mei',
        ),
        StaffSpace(
          spaceId: 'class-7b',
          schoolKey: 'school-a',
          kind: StaffSpaceKind.classSpace,
          name: 'Grade 7 Science · 7B',
          audienceId: 'class-7b',
          classId: '7b-sci',
          description: '7B Science staff (3) · Shared class coordination',
          lastMessagePreview:
              'Ms. Claire Lin: Station 4 microscope lamp replaced before Period 3.',
          lastMessageAt: now.subtract(const Duration(minutes: 28)),
          lastSenderUid: 'uid_claire',
        ),
      ],
      documents: [
        CanonicalStaffDocument(
          docId: 'doc_term2_practical_v1',
          schoolKey: 'school-a',
          displayTitle: 'Term 2 Practical Assessment Instructions',
          rawFileName: 'Science_Term2_Assessment_Instructions.pdf',
          versionLabel: 'v1',
          pageCount: 2,
          audienceIds: const ['science-dept'],
          spaceIds: const ['science-dept'],
          classIds: const [],
          noticeIds: const ['ntc_2026_045'],
          uploadedByName: 'Ms. Mei Lin',
          updatedAt: now.subtract(const Duration(minutes: 35)),
          storagePath:
              'schools/school-a/sharedDocuments/doc_term2_practical_v1/Science_Term2_Assessment_Instructions.pdf',
          fileSizeBytes: 552960,
          summaryText:
              'Standardized Term 2 practical assessment instructions, lab timing, and moderation rubric for Grade 7–9 Science.',
          previewPages: const [
            'Part A (15 min): Independent microscope setup and slide focusing check (standard rubric).\nPart B (25 min): Structured observation log — bilingual vocabulary sheet permitted at bench.\nSafety: Goggles and lab coats required before unlocking specimen trays.',
            'Moderation checklist:\n- Complete paper moderation before Friday 16:00.\n- Individual student scores stay strictly inside private teacher gradebooks.',
          ],
        ),
        CanonicalStaffDocument(
          docId: 'doc_lab3_rubric_v2',
          schoolKey: 'school-a',
          displayTitle: '7B Lab 3 Safety & Rubric',
          rawFileName: '7B_Lab3_Safety_and_Rubric_v2.pdf',
          versionLabel: 'v2',
          pageCount: 2,
          audienceIds: const ['science-dept', 'class-7b'],
          spaceIds: const ['science-dept', 'class-7b'],
          classIds: const ['7b-sci'],
          threadIds: [claireMeiThreadId],
          uploadedByName: 'Ms. Mei Lin',
          updatedAt: now.subtract(const Duration(minutes: 18)),
          storagePath:
              'schools/school-a/sharedDocuments/doc_lab3_rubric_v2/7B_Lab3_Safety_and_Rubric_v2.pdf',
          fileSizeBytes: 428032,
          summaryText:
              'Updated bench safety checklist and Criteria A–D rubric for Grade 7B Lab 3.',
          previewPages: const [
            'Page 1 — Bench Safety Protocol:\n- Safety goggles required for all bench stations.\n- Station 4 lamp verified with low-heat LED module.',
            'Page 2 — Criteria A–D Practical Rubric:\n- Criterion A: Apparatus setup accuracy (0–4)\n- Criterion B: Observation clarity and units (0–4)\n- Criterion C: Safe cleanup and tray return (0–2)',
          ],
        ),
        CanonicalStaffDocument(
          docId: 'doc_friday_pd_v1',
          schoolKey: 'school-a',
          displayTitle: 'Friday Staff PD & Term 2 Dates',
          rawFileName: 'DemoAcademy_Friday_PD_Term2_Dates.pdf',
          versionLabel: 'v1',
          pageCount: 1,
          audienceIds: const ['all-staff'],
          spaceIds: const [],
          classIds: const [],
          noticeIds: const ['ntc_2026_044'],
          uploadedByName: 'Principal Grace Wu',
          updatedAt: now.subtract(const Duration(minutes: 55)),
          storagePath:
              'schools/school-a/sharedDocuments/doc_friday_pd_v1/DemoAcademy_Friday_PD_Term2_Dates.pdf',
          fileSizeBytes: 312400,
          summaryText:
              'Department workshop room assignments and key Term 2 assessment moderation dates.',
          previewPages: const [
            'Friday 15:30 Department Workshops:\n- Science Department: Lab B\n- Humanities Department: Room 204\n- Mathematics Department: Room 108\nAll rooms open at 15:15 with refreshments in the staff lounge.',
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
    // 1. Seed Notices (ordinary, department, urgent with confirmation)
    await _noticeRepo.publishNotice(
      grant: _grace,
      draft: const NoticePublishDraft(
        clientNoticeId: 'ntc_2026_046',
        title: 'Thursday timetable shift — Period 4 starts 10:40',
        body:
            'Due to the whole-school fire drill at 10:15, Period 4 begins at 10:40 across all Grade 7–9 classes. Please confirm you have noted the adjusted bell times.',
        audienceId: 'all-staff',
        requiresAck: true,
        urgent: true,
        urgencyReason: 'Bell time shift affects all Period 4 classes tomorrow.',
      ),
    );
    await _noticeRepo.publishNotice(
      grant: _mei,
      draft: const NoticePublishDraft(
        clientNoticeId: 'ntc_2026_045',
        title: 'Science Dept: Term 2 practical assessment instructions published',
        body:
            'The standardized Term 2 practical assessment instructions and bench safety notes are now available in Science Department resources and Shared Documents.',
        audienceId: 'science-dept',
        requiresAck: false,
      ),
    );
    await _noticeRepo.publishNotice(
      grant: _grace,
      draft: const NoticePublishDraft(
        clientNoticeId: 'ntc_2026_044',
        title: 'Friday staff PD rooms & Term 2 calendar reminder',
        body:
            'Department workshops start at 15:30 this Friday. Science meets in Lab B; Humanities meets in Room 204.\n\nThis is an ordinary informational notice — no confirmation click is required. Full room schedule is attached below.',
        audienceId: 'all-staff',
        requiresAck: false,
      ),
    );

    // 2. Seed 1:1 Colleague + Confidential Admin threads
    final claireMei = await _dmRepo.ensureDirectThread(
      senderGrant: _claire,
      colleague: const StaffDirectoryMember(
        uid: 'uid_mei',
        schoolKey: 'school-a',
        displayName: 'Ms. Mei Lin',
        roleLabel: 'Science Dept Lead',
        department: 'Science',
      ),
    );
    await _dmRepo.sendMessage(
      senderGrant: _mei,
      threadId: claireMei.threadId,
      body:
          'Hi Claire — quick follow-up for Period 3 7B: did Station 4 get the replacement microscope lamp before lab starts? Also attached the updated 7B safety rubric PDF.',
      clientMessageId: 'seed_dm_mei_001',
    );

    final claireGrace = await _dmRepo.ensureDirectThread(
      senderGrant: _grace,
      colleague: const StaffDirectoryMember(
        uid: 'uid_claire',
        schoolKey: 'school-a',
        displayName: 'Ms. Claire Lin',
        roleLabel: 'Teacher',
        department: 'Science',
      ),
    );
    await _dmRepo.sendMessage(
      senderGrant: _grace,
      threadId: claireGrace.threadId,
      body:
          'Hi Claire — confidential note: would you be available for a 10-minute check-in on Thursday at 14:15 regarding Term 2 lab mentoring?',
      clientMessageId: 'seed_dm_grace_001',
    );

    // 3. Seed Department & Class space discussion notes
    await _spaceRepo.sendMessage(
      senderGrant: _mei,
      spaceId: 'science-dept',
      body:
          'All 18 slide trays and bilingual vocabulary sheets are staged in Lab B for next week\'s practicals.',
      clientMessageId: 'seed_space_sci_001',
    );
    await _spaceRepo.sendMessage(
      senderGrant: _claire,
      spaceId: 'class-7b',
      body:
          'Station 4 microscope lamp is replaced and all 6 bench kits are checked for Period 3.',
      clientMessageId: 'seed_space_7b_001',
    );

    // 4. Seed Restricted Attendance Follow-Up records + Teacher<->Office replies + private note
    final recChloe = await _attRepo.upsertAttendanceRecord(
      teacherGrant: _claire,
      classId: '7b-sci',
      className: 'Grade 7 Science · 7B',
      dateIso: '2026-12-03',
      period: 'P1',
      studentCode: 'STU-7B-02',
      studentDisplayName: 'Chloe Tsai (Fictional)',
      status: LessonAttendanceStatus.absent,
    );
    await _attRepo.savePrivateNote(
      ownerUid: _claire.uid,
      recordKey: recChloe.recordKey,
      note: 'Private teacher reminder: set aside Lab 3 handout for Chloe.',
    );
    await _attRepo.sendFollowUpMessage(
      senderGrant: _claire,
      recordKey: recChloe.recordKey,
      body:
          'Absent at Period 1 Science roll call; no prior absence note on file.',
      clientMessageId: 'seed_att_msg_001',
    );
    await _attRepo.markRecordHandled(
      officeGrant: _grace,
      recordKey: recChloe.recordKey,
    );

    final recEthan = await _attRepo.upsertAttendanceRecord(
      teacherGrant: _claire,
      classId: '7b-sci',
      className: 'Grade 7 Science · 7B',
      dateIso: '2026-12-03',
      period: 'P1',
      studentCode: 'STU-7B-09',
      studentDisplayName: 'Ethan Park (Fictional)',
      status: LessonAttendanceStatus.late,
    );
    await _attRepo.sendFollowUpMessage(
      senderGrant: _claire,
      recordKey: recEthan.recordKey,
      body: 'Arrived 12 minutes late to Period 1 Science without a late slip.',
      clientMessageId: 'seed_att_msg_002',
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

  void _openNotificationsModal(BuildContext context) {
    final teachMode = _osCtrl.activeSurface == OSSurface.teach;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final p = CommPalette.of(dialogContext);
        final myUid = _dmSvc.grant?.uid ?? '';
        final unreadThreads = _dmSvc.hasAccess
            ? _dmSvc.threads
                .where((t) => _dmSvc.isThreadUnread(t.threadId))
                .toList()
            : const <DirectMessageThread>[];
        final attentionNotices = _noticeSvc.isProvisioned
            ? _noticeSvc.notices
                .where(
                  (n) =>
                      _noticeSvc.isUnread(n) ||
                      _noticeSvc.needsConfirmation(n),
                )
                .toList()
            : const <SchoolNotice>[];
        final openAtt = _attSvc.hasAccess ? _attSvc.openFollowUpCount : 0;

        return Dialog(
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 540),
            child: CommSurfacePanel(
              radius: 18,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.notifications_outlined,
                          size: 20, color: p.teal),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Notifications (Redacted)',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: p.text,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: Icon(Icons.close_rounded, color: p.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    teachMode
                        ? 'Teach Mode active — sender names, message bodies, filenames, and student details are redacted.'
                        : 'Message bodies, filenames, and student details are never shown in OS notification previews.',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final n in attentionNotices) ...[
                          _notificationTile(
                            p,
                            icon: Icons.campaign_outlined,
                            title: teachMode ? 'School notice update' : n.title,
                            subtitle: teachMode
                                ? 'Details hidden in Teach Mode'
                                : (_noticeSvc.needsConfirmation(n)
                                    ? 'Needs confirmation'
                                    : 'Unread school notice'),
                            onTap: () {
                              Navigator.of(dialogContext).pop();
                              setState(() => _initialTab = 'notices');
                            },
                          ),
                          const SizedBox(height: 8),
                        ],
                        for (final t in unreadThreads) ...[
                          _notificationTile(
                            p,
                            icon: Icons.mark_chat_unread_outlined,
                            title: teachMode
                                ? 'New staff message'
                                : 'Message from ${t.otherParticipantName(myUid)}',
                            subtitle: teachMode
                                ? 'Details hidden in Teach Mode'
                                : 'Private 1:1 · Staff only',
                            onTap: () {
                              Navigator.of(dialogContext).pop();
                              _dmSvc.selectThread(t.threadId);
                              setState(() => _initialTab = 'messages');
                            },
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (openAtt > 0)
                          _notificationTile(
                            p,
                            icon: Icons.assignment_turned_in_outlined,
                            title: teachMode
                                ? 'Attendance follow-up update'
                                : 'Attendance follow-up update (7B)',
                            subtitle: teachMode
                                ? 'Details hidden in Teach Mode'
                                : '$openAtt open · Restricted view',
                            onTap: () {
                              Navigator.of(dialogContext).pop();
                              setState(() => _initialTab = 'attendance');
                            },
                          ),
                        if (attentionNotices.isEmpty &&
                            unreadThreads.isEmpty &&
                            openAtt == 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Text(
                              'You are all caught up.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.textMuted),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _notificationTile(
    CommPalette p, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return CommSelectableCard(
      selected: false,
      leftAccentColor: p.teal,
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 18, color: p.teal),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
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
        title: 'GradeFlow / InstructOS — Communication Centre (Compiled B1–D)',
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
        home: Builder(
          builder: (appContext) {
            final p = CommPalette.of(appContext);
            return AnimatedBuilder(
              animation: Listenable.merge(
                [_noticeSvc, _dmSvc, _spaceSvc, _attSvc, _osCtrl],
              ),
              builder: (context, _) {
                final totalNotifs = _noticeSvc.totalAttentionCount +
                    _dmSvc.totalUnreadCount +
                    (_attSvc.hasAccess ? _attSvc.openFollowUpCount : 0);
                final isOffice = _attSvc.canAccessOfficeView;
                final teachMode = _osCtrl.activeSurface == OSSurface.teach;

                return Scaffold(
                  backgroundColor: Colors.transparent,
                  body: DecoratedBox(
                    decoration: BoxDecoration(gradient: p.backdrop),
                    child: SafeArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Compact InstructOS Shell Top Bar (matching A3)
                          Container(
                            decoration: BoxDecoration(
                              color: p.surface,
                              border: Border(
                                bottom: BorderSide(color: p.line),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: p.shadowColor,
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 1400),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  child: LayoutBuilder(
                                    builder: (context, constraints) {
                                      final narrowBar =
                                          constraints.maxWidth < 680;
                                      final brand = Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const InstructOSBrandMark(size: 34),
                                          const SizedBox(width: 10),
                                          Flexible(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'GradeFlow',
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: p.text,
                                                  ),
                                                ),
                                                if (!narrowBar)
                                                  Text(
                                                    'Compiled B1–D · Demo Academy (Fictional)',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: p.textMuted,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      );
                                      final actions = Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          _ShellActionButton(
                                            key: const ValueKey(
                                              'demo-notifications-btn',
                                            ),
                                            onTap: () =>
                                                _openNotificationsModal(
                                                    context),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.notifications_rounded,
                                                  size: 15,
                                                  color: p.warn,
                                                ),
                                                if (!narrowBar) ...[
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    'Notifications',
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: p.text,
                                                    ),
                                                  ),
                                                ],
                                                if (totalNotifs > 0) ...[
                                                  const SizedBox(width: 6),
                                                  CommCountBadge(
                                                    count: totalNotifs,
                                                    background: p.danger,
                                                    foreground: Colors.white,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          _ShellActionButton(
                                            key: const ValueKey(
                                              'demo-theme-toggle',
                                            ),
                                            onTap: () => setState(
                                              () => _darkMode = !_darkMode,
                                            ),
                                            child: Text(
                                              _darkMode ? 'Light' : 'Dark',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: p.text,
                                              ),
                                            ),
                                          ),
                                          _ShellActionButton(
                                            key: const ValueKey(
                                              'demo-review-controls-btn',
                                            ),
                                            highlighted: _reviewControlsOpen,
                                            onTap: () => setState(
                                              () => _reviewControlsOpen =
                                                  !_reviewControlsOpen,
                                            ),
                                            child: Text(
                                              _reviewControlsOpen
                                                  ? 'Hide review controls'
                                                  : 'Review controls',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: _reviewControlsOpen
                                                    ? p.tealOnSoft
                                                    : p.text,
                                              ),
                                            ),
                                          ),
                                        ],
                                      );

                                      if (narrowBar) {
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            brand,
                                            const SizedBox(height: 8),
                                            actions,
                                          ],
                                        );
                                      }
                                      return Row(
                                        children: [
                                          Expanded(child: brand),
                                          const SizedBox(width: 12),
                                          actions,
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Default-collapsed Review Controls Bar (matching A3)
                          if (_reviewControlsOpen)
                            Container(
                              decoration: BoxDecoration(
                                color: p.surfaceMuted,
                                border: Border(
                                  bottom: BorderSide(color: p.line),
                                ),
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 1400),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          'Persona:',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: p.textMuted,
                                          ),
                                        ),
                                        CommFilterPill(
                                          label: 'Ms. Claire Lin (Teacher)',
                                          selected: _activeUid == 'uid_claire',
                                          onTap: () =>
                                              unawaited(_bindPersona('uid_claire')),
                                        ),
                                        CommFilterPill(
                                          label: _meiRevoked
                                              ? 'Ms. Mei Lin (Revoked)'
                                              : 'Ms. Mei Lin (Dept Lead)',
                                          selected: _activeUid == 'uid_mei',
                                          onTap: () =>
                                              unawaited(_bindPersona('uid_mei')),
                                        ),
                                        CommFilterPill(
                                          label: 'Principal Grace Wu (Office)',
                                          selected: _activeUid == 'uid_grace',
                                          onTap: () =>
                                              unawaited(_bindPersona('uid_grace')),
                                        ),
                                        const SizedBox(width: 8),
                                        CommFilterPill(
                                          label: _meiRevoked
                                              ? 'Restore Mei access'
                                              : 'Revoke Mei access',
                                          selected: _meiRevoked,
                                          onTap: () {
                                            setState(
                                              () => _meiRevoked = !_meiRevoked,
                                            );
                                            if (_activeUid == 'uid_mei') {
                                              unawaited(_bindPersona('uid_mei'));
                                            }
                                          },
                                        ),
                                        CommFilterPill(
                                          label: teachMode
                                              ? 'Teach Mode: ON'
                                              : 'Teach Mode: OFF',
                                          selected: teachMode,
                                          onTap: () {
                                            _osCtrl.setSurface(
                                              teachMode
                                                  ? OSSurface.home
                                                  : OSSurface.teach,
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // Shared Production CommunicationCentreView
                          Expanded(
                            child: !_ready
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : Center(
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 1400),
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          16,
                                          14,
                                          16,
                                          10,
                                        ),
                                        child: CommunicationCentreView(
                                          initialTab: _initialTab,
                                          onTabChanged: (tab) {
                                            if (_initialTab != tab) {
                                              setState(() => _initialTab = tab);
                                            }
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                          ),

                          // Compact floating InstructOS Dock preview (matching A3)
                          if (!teachMode)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: 12,
                                left: 16,
                                right: 16,
                              ),
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    color: p.surface.withValues(alpha: 0.94),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: p.line),
                                    boxShadow: [
                                      BoxShadow(
                                        color: p.shadowColor,
                                        blurRadius: 20,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _DockPillItem(
                                        label: 'Home',
                                        active: false,
                                        onTap: () {},
                                      ),
                                      if (!isOffice) ...[
                                        _DockPillItem(
                                          label: 'Planner',
                                          active: false,
                                          onTap: () {},
                                        ),
                                        _DockPillItem(
                                          label: 'Classes',
                                          active: false,
                                          onTap: () {},
                                        ),
                                      ],
                                      _DockPillItem(
                                        label: 'Communication',
                                        active: _initialTab != 'attendance',
                                        onTap: () => setState(
                                          () => _initialTab = 'messages',
                                        ),
                                      ),
                                      if (isOffice)
                                        _DockPillItem(
                                          label: 'Office',
                                          active: _initialTab == 'attendance',
                                          onTap: () => setState(
                                            () => _initialTab = 'attendance',
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _ShellActionButton extends StatelessWidget {
  const _ShellActionButton({
    super.key,
    required this.onTap,
    required this.child,
    this.highlighted = false,
  });

  final VoidCallback onTap;
  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Material(
      color: highlighted ? p.tealSoft : p.surface,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        hoverColor: p.surfaceHover,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: highlighted ? p.teal : p.lineStrong,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _DockPillItem extends StatelessWidget {
  const _DockPillItem({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            gradient: active ? p.headerGrad : null,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: active ? Colors.white : p.text,
            ),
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
      audienceLabel: SchoolNotice.audienceLabelFor(draft.audienceId),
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
