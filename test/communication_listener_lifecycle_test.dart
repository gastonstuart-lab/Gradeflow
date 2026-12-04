import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/repositories/direct_message_repository.dart';
import 'package:gradeflow/services/direct_message_service.dart';

const _grant = NoticeAccessGrant(
    uid: 'teacher',
    schoolKey: 'school',
    displayName: 'Synthetic Teacher',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff'],
    canPublishAudiences: []);
const _colleague = StaffDirectoryMember(
    uid: 'office',
    schoolKey: 'school',
    displayName: 'Synthetic Office',
    roleLabel: 'Admin');

DirectMessageThread _thread() => DirectMessageThread(
    threadId: 'one',
    schoolKey: 'school',
    participantUids: ['teacher', 'office'],
    participantNames: {
      'teacher': 'Synthetic Teacher',
      'office': 'Synthetic Office'
    },
    participantRoles: {'teacher': 'Teacher', 'office': 'Admin'},
    lastMessagePreview: '',
    lastMessageAt: DateTime(2026),
    lastSenderUid: '',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026));
DirectMessageItem _message() => DirectMessageItem(
    messageId: 'msg',
    threadId: 'one',
    schoolKey: 'school',
    senderUid: 'teacher',
    senderName: 'Synthetic Teacher',
    body: 'Private old-account reply',
    clientMessageId: 'msg',
    createdAt: DateTime(2026));

class _DelayedRepository extends InMemoryDirectMessageRepository {
  _DelayedRepository() : super(grants: {'teacher': _grant});
  final creation = Completer<DirectMessageThread>();
  final send = Completer<DirectMessageItem>();
  @override
  Future<DirectMessageThread> ensureDirectThread(
          {required NoticeAccessGrant senderGrant,
          required StaffDirectoryMember colleague}) =>
      creation.future;
  @override
  Future<DirectMessageItem> sendMessage(
          {required NoticeAccessGrant senderGrant,
          required String threadId,
          required String body,
          required String clientMessageId}) =>
      send.future;
}

void main() {
  test('an old account thread creation cannot restore selection after sign-out',
      () async {
    final repo = _DelayedRepository();
    final service =
        DirectMessageService(repository: repo, useCloudBackend: true);
    await service.bindForUid('teacher');
    final request = service.openOrCreateDirectThread(_colleague);
    await service.bindForUid(null);
    repo.creation.complete(_thread());
    expect(await request, isNull);
    expect(service.selectedThreadId, isNull);
    service.dispose();
  });
  test('an old account send cannot report success in the replacement session',
      () async {
    final repo = _DelayedRepository();
    final service =
        DirectMessageService(repository: repo, useCloudBackend: true);
    await service.bindForUid('teacher');
    final request = service.sendMessage('Private old-account reply',
        threadId: 'one', clientMessageId: 'msg');
    await service.bindForUid(null);
    repo.send.complete(_message());
    expect(await request, isFalse);
    expect(service.pendingOutbox, isEmpty);
    service.dispose();
  });
  test(
      'an old account send error cannot populate the replacement session error',
      () async {
    final repo = _DelayedRepository();
    final service =
        DirectMessageService(repository: repo, useCloudBackend: true);
    await service.bindForUid('teacher');
    final request = service.sendMessage('Private old-account reply',
        threadId: 'one', clientMessageId: 'msg');
    await service.bindForUid(null);
    repo.send.completeError(StateError('Private previous-account detail'));
    expect(await request, isFalse);
    expect(service.error, isNull);
    service.dispose();
  });
}
