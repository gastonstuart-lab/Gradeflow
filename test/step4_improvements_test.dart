import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/communication/unified_messages_workspace.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/behaviour_policy_preferences.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';
import 'package:gradeflow/services/direct_message_service.dart';
import 'package:gradeflow/services/lesson_participation_ledger.dart';
import 'package:gradeflow/services/planner_quick_add_service.dart';
import 'package:gradeflow/services/staff_space_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDirectMessageService extends DirectMessageService {
  _FakeDirectMessageService(this._grant, this._threads, this._messages);

  final NoticeAccessGrant _grant;
  final List<DirectMessageThread> _threads;
  final List<DirectMessageItem> _messages;

  @override
  NoticeAccessGrant? get grant => _grant;

  @override
  bool get hasAccess => true;

  @override
  List<DirectMessageThread> get threads => _threads;

  @override
  String? get selectedThreadId => _threads.first.threadId;

  @override
  DirectMessageThread? get selectedThread => _threads.first;

  @override
  List<DirectMessageItem> get selectedMessages => _messages;

  @override
  bool get isLoading => false;

  @override
  Future<void> selectThread(String threadId, {bool autoMarkRead = true}) async {}
}

class _FakeStaffSpaceService extends StaffSpaceService {
  @override
  NoticeAccessGrant? get grant => null;

  @override
  List<StaffSpace> get spaces => const [];

  @override
  List<StaffSpaceMessage> get selectedMessages => const [];

  @override
  List<CanonicalStaffDocument> get documents => const [];

  @override
  bool get isLoading => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'P06 BehaviourPolicyPreferences persists custom points & labels safely without mutating history',
      () async {
    SharedPreferences.setMockInitialValues({});
    const prefs = BehaviourPolicyPreferences(ownerId: 'teacher-1');
    final defaults = await prefs.load();
    expect(defaults.policy.points[BehaviourReason.eating], 10);
    expect(defaults.labelFor(BehaviourReason.eating), 'Eating');

    final custom = BehaviourPolicyConfig(
      policy: BehaviourPolicy(overrides: {BehaviourReason.eating: 25}),
      customLabels: const {BehaviourReason.eating: 'Snack in lab'},
    );
    await prefs.save(custom);

    final reloaded = await prefs.load();
    expect(reloaded.policy.points[BehaviourReason.eating], 25);
    expect(reloaded.labelFor(BehaviourReason.eating), 'Snack in lab');

    // Old events snapshot their own points; new events use the updated policy.
    final LessonScope scope = (
      ownerId: 'teacher-1',
      classId: 'c1',
      periodId: 'p1',
      occurrenceId: 'l1',
      startsAt: DateTime.utc(2026, 12, 3),
    );
    final oldEvent = ParticipationEvent.deduction(
      scope: scope,
      operationId: 'op-old',
      studentId: 's1',
      at: DateTime.utc(2026, 12, 3, 1),
      reason: BehaviourReason.eating,
      policy: defaults.policy,
    );
    final newEvent = ParticipationEvent.deduction(
      scope: scope,
      operationId: 'op-new',
      studentId: 's1',
      at: DateTime.utc(2026, 12, 3, 2),
      reason: BehaviourReason.eating,
      policy: reloaded.policy,
    );
    expect(oldEvent.points, 10);
    expect(newEvent.points, 25);

    await prefs.reset();
    final afterReset = await prefs.load();
    expect(afterReset.policy.points[BehaviourReason.eating], 10);
    expect(afterReset.labelFor(BehaviourReason.eating), 'Eating');
  });

  test(
      'C08 PlannerQuickAddService writes scoped dashboard_reminders_v1 records compatible with Planner',
      () async {
    SharedPreferences.setMockInitialValues({});
    const quickAdd = PlannerQuickAddService();
    await quickAdd.addReminder(
      userId: 'teacher-1',
      text: 'Prepare Grade 8 lab safety quiz · [DM · Ms. Lin]',
      date: DateTime(2026, 12, 4),
      classIds: const ['class-8a'],
    );

    const prefs = DashboardPreferencesService();
    final saved = await prefs.readScopedJsonList(
      scopedKey: 'dashboard_reminders_v1:teacher-1',
    );
    expect(saved.length, 1);
    final entry = Map<String, dynamic>.from(saved.single as Map);
    expect(entry['text'], 'Prepare Grade 8 lab safety quiz · [DM · Ms. Lin]');
    expect(entry['kind'], 'task');
    expect(entry['done'], false);
    expect(entry['classIds'], ['class-8a']);
  });

  testWidgets(
      'C08 + C09 UnifiedMessagesWorkspace filters message bodies and adds tasks to Planner',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const grant = NoticeAccessGrant(
      uid: 'u-teacher',
      schoolKey: 'demo-school',
      displayName: 'Teacher Demo',
      role: NoticeStaffRole.teacher,
      audienceIds: ['school_all'],
      canPublishAudiences: [],
    );
    final now = DateTime.utc(2026, 12, 3, 9);
    final threads = [
      DirectMessageThread(
        threadId: 't-1',
        schoolKey: 'demo-school',
        participantUids: const ['u-teacher', 'u-colleague'],
        participantNames: const {
          'u-teacher': 'Teacher Demo',
          'u-colleague': 'Ms. Lin',
        },
        participantRoles: const {
          'u-teacher': 'teacher',
          'u-colleague': 'deptLead',
        },
        lastMessagePreview: 'Goggles update',
        lastMessageAt: now,
        lastSenderUid: 'u-colleague',
        createdAt: now,
        updatedAt: now,
      ),
    ];
    final messages = [
      DirectMessageItem(
        messageId: 'm-1',
        threadId: 't-1',
        schoolKey: 'demo-school',
        senderUid: 'u-colleague',
        senderName: 'Ms. Lin',
        body: 'Please verify beaker inventory before Friday.',
        clientMessageId: 'cm-1',
        createdAt: DateTime.utc(2026, 12, 3, 8),
      ),
      DirectMessageItem(
        messageId: 'm-2',
        threadId: 't-1',
        schoolKey: 'demo-school',
        senderUid: 'u-colleague',
        senderName: 'Ms. Lin',
        body: 'Lab coat rack organized.',
        clientMessageId: 'cm-2',
        createdAt: now,
      ),
    ];

    final dmSvc = _FakeDirectMessageService(grant, threads, messages);
    final spaceSvc = _FakeStaffSpaceService();
    final osCtrl = GradeFlowOSController();

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
          ChangeNotifierProvider<DirectMessageService>.value(value: dmSvc),
          ChangeNotifierProvider<StaffSpaceService>.value(value: spaceSvc),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: UnifiedMessagesWorkspace(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Please verify beaker inventory before Friday.'), findsOneWidget);
    expect(find.text('Lab coat rack organized.'), findsOneWidget);

    // C09: typing "beaker" filters the message stream down to the matching message body.
    await tester.enterText(find.byType(TextField).first, 'beaker');
    await tester.pumpAndSettle();
    expect(find.text('Please verify beaker inventory before Friday.'), findsOneWidget);
    expect(find.text('Lab coat rack organized.'), findsNothing);
    expect(find.byKey(const ValueKey('dm-search-matches-pill')), findsOneWidget);

    // Clear search and test C08 "To Planner" flow.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('dm-add-planner-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('comm-planner-title-field')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('comm-planner-save-btn')));
    await tester.pumpAndSettle();

    final raw = (await SharedPreferences.getInstance())
        .getString('dashboard_reminders_v1:u-teacher');
    expect(raw, isNotNull);
    final decoded = jsonDecode(raw!) as List<dynamic>;
    expect(decoded.length, 1);
    expect(
      (decoded.single as Map)['text'].toString(),
      contains('DM · Ms. Lin'),
    );
  });
}
