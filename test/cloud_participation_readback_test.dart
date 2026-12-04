import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/services/grading_period_participation_store.dart';
import 'package:gradeflow/services/lesson_participation_ledger.dart';
import 'package:gradeflow/services/participation_ledger_repository.dart';
import 'package:gradeflow/services/participation_period_codec.dart';

void main() {
  const ownerId = 'teacher-synthetic-a';
  const classId = 'class-synthetic-1';
  const periodId = 'period-1';
  final createdAt = DateTime.utc(2026, 12, 2, 0, 0, 0);
  final startsAt = DateTime.utc(2026, 12, 2, 1, 0, 0);

  String findOccurrenceForMod3(int targetMod3) {
    for (var i = 1; i <= 20; i++) {
      final occurrence = 'lesson-${'x' * i}';
      final scopeJson = ParticipationLedgerCodec.scopeJson((
        ownerId: ownerId,
        classId: classId,
        periodId: periodId,
        occurrenceId: occurrence,
        startsAt: startsAt,
      ));
      if (utf8.encode(jsonEncode(scopeJson)).length % 3 == targetMod3) {
        return occurrence;
      }
    }
    throw StateError('Could not find occurrence for mod3=$targetMod3');
  }

  Map<String, dynamic> baseDatasetJson() {
    final createdIso = createdAt.toIso8601String();
    return {
      'schemaVersion': 1,
      'ownerId': ownerId,
      'classId': classId,
      'className': 'Synthetic Science 3A',
      'subject': 'Science',
      'schoolYear': '2026-2027',
      'term': 'Fall',
      'courseworkWeightPercent': 40,
      'students': [
        {
          'studentId': 's-1',
          'classId': classId,
          'chineseName': '學生甲',
          'englishFirstName': 'Alex',
          'englishLastName': 'Lin',
          'createdAt': createdIso,
          'updatedAt': createdIso,
        },
        {
          'studentId': 's-2',
          'classId': classId,
          'chineseName': '學生乙',
          'englishFirstName': 'Maya',
          'englishLastName': 'Chen',
          'createdAt': createdIso,
          'updatedAt': createdIso,
        },
      ],
      'categories': [
        {
          'categoryId': '$periodId:participation',
          'classId': classId,
          'name': 'Participation',
          'weightPercent': 25,
          'aggregationMethod': 'average',
          'aggregationParam': null,
          'isActive': true,
          'createdAt': createdIso,
          'updatedAt': createdIso,
        },
      ],
      'assessments': [
        for (var i = 1; i <= 6; i++)
          {
            'gradeItemId': '$periodId:participation:$i',
            'classId': classId,
            'categoryId': '$periodId:participation',
            'name': 'Participation $i',
            'maxScore': 100,
            'isActive': true,
            'createdAt': createdIso,
            'updatedAt': createdIso,
          },
      ],
      'scores': <Map<String, dynamic>>[],
      'exams': <Map<String, dynamic>>[],
    };
  }

  Map<String, dynamic> buildCloudFunctionDatasetJson({
    required List<({String occurrenceId, int mod3})> lessons,
    required bool stripPadding,
  }) {
    final base = baseDatasetJson();
    final startsIso = startsAt.toIso8601String();
    final deductIso = startsAt.add(const Duration(minutes: 5)).toIso8601String();
    final encodedLedgers = <String>[];
    final bindings = <Map<String, dynamic>>[];
    final scores = <Map<String, dynamic>>[];

    for (var idx = 0; idx < lessons.length; idx++) {
      final occurrenceId = lessons[idx].occurrenceId;
      final scope = {
        'owner': ownerId,
        'class': classId,
        'period': periodId,
        'occurrence': occurrenceId,
        'startsAt': startsIso,
      };
      final rawScope = jsonEncode(scope);
      expect(utf8.encode(rawScope).length % 3, lessons[idx].mod3);

      var b64 = base64Url.encode(utf8.encode(rawScope));
      if (stripPadding) {
        b64 = b64.replaceAll('=', '');
      }
      final lessonKey = 'participation-draft:v1:$b64';
      final assessmentId = '$periodId:participation:${idx + 1}';

      encodedLedgers.add(jsonEncode({
        'version': 1,
        'scope': scope,
        'students': ['s-1', 's-2'],
        'revision': 1,
        'events': [
          {
            'id': 'op-deduct-$occurrenceId',
            'student': 's-1',
            'at': deductIso,
            'kind': 'deduction',
            'reason': 'eating',
            'points': 10,
            'note': null,
            'target': null,
          },
        ],
      }));

      bindings.add({
        'lesson': lessonKey,
        'assessment': assessmentId,
        'revision': 1,
        'scores': {'s-1': 90, 's-2': 100},
      });

      scores.addAll([
        {
          'studentId': 's-1',
          'gradeItemId': assessmentId,
          'score': 90,
          'createdAt': deductIso,
          'updatedAt': deductIso,
        },
        {
          'studentId': 's-2',
          'gradeItemId': assessmentId,
          'score': 100,
          'createdAt': deductIso,
          'updatedAt': deductIso,
        },
      ]);
    }

    final participation = {
      'version': 1,
      'owner': ownerId,
      'class': classId,
      'period': periodId,
      'revision': lessons.length * 2,
      'category': '$periodId:participation',
      'reserved': [for (var i = 1; i <= 6; i++) '$periodId:participation:$i'],
      'lessons': encodedLedgers,
      'bindings': bindings,
    };

    return {
      ...base,
      'schemaVersion': 2,
      'participationJson': jsonEncode(participation),
      'scores': scores,
    };
  }

  test(
    'ParticipationPeriodCodec decodes Cloud Function payloads for all three Base64URL padding cases (mod 3 = 0, 1, 2)',
    () async {
      final lessons = [
        for (final mod3 in [0, 1, 2])
          (occurrenceId: findOccurrenceForMod3(mod3), mod3: mod3),
      ];
      final datasetJson = buildCloudFunctionDatasetJson(
        lessons: lessons,
        stripPadding: false,
      );
      final period = GradingPeriod.fromJson({
        'schemaVersion': 1,
        'ownerId': ownerId,
        'classId': classId,
        'periodId': periodId,
        'label': 'Period 1',
        'createdAt': createdAt.toIso8601String(),
        'sealedAt': null,
        'policyVersion': GradingPeriod.nativeCalculationVersion,
        'dataset': datasetJson,
        'results': null,
      });

      final repo = InMemoryGradingPeriodRepository(ownerId: ownerId);
      await repo.compareAndSet(
        GradingPeriodBook(
          ownerId: ownerId,
          classId: classId,
          revision: 0,
          activePeriodId: periodId,
          periods: [period],
        ),
        expectedRevision: null,
      );

      final store = GradingPeriodParticipationStore(
        repo,
        classId: classId,
        periodId: periodId,
        categoryId: '$periodId:participation',
        reservedDefaultIds: [
          for (var i = 1; i <= 6; i++) '$periodId:participation:$i',
        ],
      );

      final snapshot = await store.load();
      expect(snapshot.lessons, hasLength(3));
      expect(snapshot.bindings, hasLength(3));
      for (final lesson in snapshot.lessons) {
        expect(lesson.scoreFor('s-1'), 90);
        expect(lesson.scoreFor('s-2'), 100);
        expect(lesson.historyFor('s-1').single.reason, BehaviourReason.eating);
      }
    },
  );

  test(
    'ParticipationPeriodCodec rejects unpadded Base64URL binding keys for mod 3 = 1 and 2',
    () {
      for (final mod3 in [1, 2]) {
        final datasetJson = buildCloudFunctionDatasetJson(
          lessons: [(occurrenceId: findOccurrenceForMod3(mod3), mod3: mod3)],
          stripPadding: true,
        );
        expect(
          () => GradebookDataset.fromJson(datasetJson),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('Unknown participation lesson binding'),
            ),
          ),
          reason: 'Unpadded key for mod3=$mod3 must fail closed',
        );
      }
    },
  );

  test(
    'live compiled classroom_participation Cloud Function output decodes in Dart for mod 3 = 0, 1, 2',
    () {
      final compiledJs = File('functions/lib/classroom_participation.js');
      if (!compiledJs.existsSync()) {
        // Functions build output is not present in Dart-only CI environments.
        return;
      }

      final lessons = [
        for (final mod3 in [0, 1, 2])
          (occurrenceId: findOccurrenceForMod3(mod3), mod3: mod3),
      ];

      final script = '''
const cp = require('./functions/lib/classroom_participation.js');
const input = JSON.parse(process.argv[1]);
let dataset = input.dataset;
let rev = 0;
for (const occ of input.occurrences) {
  dataset = cp.applyParticipationTransition({
    owner: input.ownerId,
    dataset,
    payload: {
      kind: 'start',
      classId: input.classId,
      periodId: input.periodId,
      lessonId: occ,
      startsAt: input.startsAt,
      at: input.startsAt,
      expectedRevision: rev,
      operationId: 'start-' + occ,
    },
    nextRevision: ++rev,
  });
  dataset = cp.applyParticipationTransition({
    owner: input.ownerId,
    dataset,
    payload: {
      kind: 'deduct',
      classId: input.classId,
      periodId: input.periodId,
      lessonId: occ,
      startsAt: input.startsAt,
      at: input.deductAt,
      expectedRevision: rev,
      operationId: 'deduct-' + occ,
      studentId: 's-1',
      reason: 'eating',
    },
    nextRevision: ++rev,
  });
}
process.stdout.write(JSON.stringify({ revision: rev, dataset }));
''';

      final payload = jsonEncode({
        'ownerId': ownerId,
        'classId': classId,
        'periodId': periodId,
        'startsAt': startsAt.toIso8601String(),
        'deductAt': startsAt.add(const Duration(minutes: 5)).toIso8601String(),
        'occurrences': lessons.map((l) => l.occurrenceId).toList(),
        'dataset': baseDatasetJson(),
      });

      final proc = Process.runSync('node', ['-e', script, payload]);
      expect(proc.exitCode, 0, reason: 'node stderr: ${proc.stderr}');

      final out = jsonDecode(proc.stdout as String) as Map<String, dynamic>;
      final dataset = GradebookDataset.fromJson(
        Map<String, dynamic>.from(out['dataset'] as Map),
      );
      final snapshot = ParticipationPeriodCodec.decode(
        dataset.participationJson!,
        categories: dataset.categories,
        assessments: dataset.assessments,
        scores: dataset.scores,
        revision: out['revision'] as int,
      );

      expect(snapshot.lessons, hasLength(3));
      expect(snapshot.bindings, hasLength(3));
      for (final item in lessons) {
        final lesson = snapshot.lessons.singleWhere(
          (l) => l.scope.occurrenceId == item.occurrenceId,
        );
        expect(lesson.scoreFor('s-1'), 90, reason: 'mod3=${item.mod3}');
        expect(lesson.scoreFor('s-2'), 100, reason: 'mod3=${item.mod3}');
      }
    },
  );
}
