import assert from "node:assert/strict";
import test from "node:test";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const cp = require("../lib/classroom_participation.js");

function makeSyntheticDataset(
  classId = "class-synthetic-1",
  periodId = "period-1",
  ownerId = "teacher-synthetic-a",
) {
  const createdAt = "2026-12-02T00:00:00.000Z";
  return {
    schemaVersion: 1,
    ownerId,
    classId,
    className: "Synthetic Science 3A",
    subject: "Science",
    schoolYear: "2026-2027",
    term: "Fall",
    courseworkWeightPercent: 40,
    students: [
      {
        studentId: "s-2",
        classId,
        chineseName: "學生乙",
        englishFirstName: "Maya",
        englishLastName: "Chen",
        createdAt,
        updatedAt: createdAt,
      },
      {
        studentId: "s-1",
        classId,
        chineseName: "學生甲",
        englishFirstName: "Alex",
        englishLastName: "Lin",
        createdAt,
        updatedAt: createdAt,
      },
    ],
    categories: [
      {
        categoryId: `${periodId}:participation`,
        classId,
        name: "Participation",
        weightPercent: 25,
        aggregationMethod: "average",
        aggregationParam: null,
        isActive: true,
        createdAt,
        updatedAt: createdAt,
      },
    ],
    assessments: Array.from({ length: 6 }, (_, i) => ({
      gradeItemId: `${periodId}:participation:${i + 1}`,
      classId,
      categoryId: `${periodId}:participation`,
      name: `Participation ${i + 1}`,
      maxScore: 100,
      isActive: true,
      createdAt,
      updatedAt: createdAt,
    })),
    scores: [],
    exams: [],
  };
}

function findOccurrenceForMod3(owner, classId, periodId, startsAt, targetMod3) {
  for (let i = 1; i <= 20; i++) {
    const occurrence = `lesson-${"x".repeat(i)}`;
    const scope = { owner, class: classId, period: periodId, occurrence, startsAt };
    if (Buffer.byteLength(JSON.stringify(scope), "utf8") % 3 === targetMod3) {
      return occurrence;
    }
  }
  throw new Error(`Could not find occurrence for mod3=${targetMod3}`);
}

test("scopeKey preserves Base64URL padding matching Dart base64Url.encode for mod 3 = 0, 1, 2", () => {
  const owner = "teacher-synthetic-a";
  const classId = "class-synthetic-1";
  const periodId = "period-1";
  const startsAt = "2026-12-02T01:00:00.000Z";
  const expectedPadding = ["", "==", "="];

  for (const mod3 of [0, 1, 2]) {
    const occurrence = findOccurrenceForMod3(owner, classId, periodId, startsAt, mod3);
    const scope = { owner, class: classId, period: periodId, occurrence, startsAt };
    const raw = JSON.stringify(scope);
    const byteLen = Buffer.byteLength(raw, "utf8");
    assert.equal(byteLen % 3, mod3);

    const key = cp.scopeKey(scope);
    assert.ok(key.startsWith("participation-draft:v1:"));
    const encoded = key.slice("participation-draft:v1:".length);

    assert.equal(encoded.length % 4, 0, `mod3=${mod3} must be padded to a multiple of 4`);
    assert.ok(!encoded.includes("+") && !encoded.includes("/"), "must use URL-safe alphabet");
    if (expectedPadding[mod3] === "") {
      assert.ok(!encoded.endsWith("="), "mod3=0 must not have trailing '='");
    } else {
      assert.ok(
        encoded.endsWith(expectedPadding[mod3]),
        `mod3=${mod3} expected trailing '${expectedPadding[mod3]}', got '${encoded.slice(-4)}'`,
      );
      if (mod3 === 2) {
        assert.ok(!encoded.endsWith("=="), "mod3=2 must end with single '='");
      }
    }

    // Round-trip decode back to exact JSON.
    const standardB64 = encoded.replace(/-/g, "+").replace(/_/g, "/");
    assert.equal(Buffer.from(standardB64, "base64").toString("utf8"), raw);
  }
});

test("digest is canonical across object key ordering", () => {
  const a = cp.digest({ b: 2, a: { y: 1, x: 0 } });
  const b = cp.digest({ a: { x: 0, y: 1 }, b: 2 });
  assert.equal(a, b);
  assert.equal(a.length, 64);
});

test("computeStudentScore clamps deductions at 0, applies overrides, and respects undo", () => {
  const events = [
    { id: "e1", student: "s-1", at: "2026-12-02T01:00:00.000Z", kind: "deduction", reason: "eating", points: 10, note: null, target: null },
    { id: "e2", student: "s-1", at: "2026-12-02T01:01:00.000Z", kind: "deduction", reason: "sleeping", points: 10, note: null, target: null },
    { id: "u1", student: "s-1", at: "2026-12-02T01:02:00.000Z", kind: "undo", reason: null, points: null, note: null, target: "e1" },
  ];
  assert.equal(cp.computeStudentScore(events, "s-1"), 90);
  assert.equal(cp.computeStudentScore(events, "s-2"), 100);

  const many = Array.from({ length: 12 }, (_, i) => ({
    id: `d-${i}`,
    student: "s-1",
    at: "2026-12-02T01:00:00.000Z",
    kind: "deduction",
    reason: "eating",
    points: 10,
    note: null,
    target: null,
  }));
  assert.equal(cp.computeStudentScore(many, "s-1"), 0);

  const overridden = [
    ...events,
    { id: "c1", student: "s-1", at: "2026-12-02T01:03:00.000Z", kind: "overrideScore", reason: null, points: 77, note: "Synthetic adjustment", target: null },
  ];
  assert.equal(cp.computeStudentScore(overridden, "s-1"), 77);
});

test("applyParticipationTransition commits start, deduct, correct, undo across all three mod 3 padding cases", () => {
  const owner = "teacher-synthetic-a";
  const classId = "class-synthetic-1";
  const periodId = "period-1";
  const startsAt = "2026-12-02T01:00:00.000Z";
  let dataset = makeSyntheticDataset(classId, periodId, owner);
  let revision = 0;

  for (const mod3 of [0, 1, 2]) {
    const lessonId = findOccurrenceForMod3(owner, classId, periodId, startsAt, mod3);
    const scope = { owner, class: classId, period: periodId, occurrence: lessonId, startsAt };
    const expectedKey = cp.scopeKey(scope);

    // start
    dataset = cp.applyParticipationTransition({
      owner,
      dataset,
      payload: {
        kind: "start",
        classId,
        periodId,
        lessonId,
        startsAt,
        at: startsAt,
        expectedRevision: revision,
        operationId: `start-${lessonId}`,
      },
      nextRevision: ++revision,
    });

    // deduct
    dataset = cp.applyParticipationTransition({
      owner,
      dataset,
      payload: {
        kind: "deduct",
        classId,
        periodId,
        lessonId,
        startsAt,
        at: "2026-12-02T01:05:00.000Z",
        expectedRevision: revision,
        operationId: `deduct-${lessonId}`,
        studentId: "s-1",
        reason: "eating",
      },
      nextRevision: ++revision,
    });

    // correct
    dataset = cp.applyParticipationTransition({
      owner,
      dataset,
      payload: {
        kind: "correct",
        classId,
        periodId,
        lessonId,
        startsAt,
        at: "2026-12-02T01:06:00.000Z",
        expectedRevision: revision,
        operationId: `correct-${lessonId}`,
        studentId: "s-1",
        score: 85,
        explanation: "Synthetic correction",
      },
      nextRevision: ++revision,
    });

    // undo correction -> back to 90
    dataset = cp.applyParticipationTransition({
      owner,
      dataset,
      payload: {
        kind: "undo",
        classId,
        periodId,
        lessonId,
        startsAt,
        at: "2026-12-02T01:07:00.000Z",
        expectedRevision: revision,
        operationId: `undo-${lessonId}`,
        studentId: "s-1",
        targetOperationId: `correct-${lessonId}`,
      },
      nextRevision: ++revision,
    });

    const participation = JSON.parse(dataset.participationJson);
    const binding = participation.bindings.find((b) => b.lesson === expectedKey);
    assert.ok(binding, `binding missing for mod3=${mod3}`);
    assert.equal(binding.scores["s-1"], 90);
    assert.equal(binding.scores["s-2"], 100);
  }

  assert.equal(dataset.schemaVersion, 2);
  const finalParticipation = JSON.parse(dataset.participationJson);
  assert.equal(finalParticipation.lessons.length, 3);
  assert.equal(finalParticipation.bindings.length, 3);
});

test("applyParticipationTransition overflows cleanly beyond 6 reserved assessments and guards invariants", () => {
  const owner = "teacher-synthetic-a";
  const classId = "class-synthetic-1";
  const periodId = "period-1";
  let dataset = makeSyntheticDataset(classId, periodId, owner);

  for (let i = 1; i <= 7; i++) {
    dataset = cp.applyParticipationTransition({
      owner,
      dataset,
      payload: {
        kind: "start",
        classId,
        periodId,
        lessonId: `lesson-${i}`,
        startsAt: `2026-12-0${i}T01:00:00.000Z`,
        at: `2026-12-0${i}T01:00:00.000Z`,
        expectedRevision: i - 1,
        operationId: `start-lesson-${i}`,
      },
      nextRevision: i,
    });
  }

  const participation = JSON.parse(dataset.participationJson);
  assert.equal(participation.bindings.length, 7);
  assert.equal(participation.bindings[5].assessment, `${periodId}:participation:6`);
  assert.equal(participation.bindings[6].assessment, "participation:lesson-7");
  assert.equal(dataset.assessments.length, 7);

  // Duplicate start rejected
  assert.throws(
    () =>
      cp.applyParticipationTransition({
        owner,
        dataset,
        payload: {
          kind: "start",
          classId,
          periodId,
          lessonId: "lesson-1",
          startsAt: "2026-12-01T01:00:00.000Z",
          at: "2026-12-01T01:00:00.000Z",
          expectedRevision: 7,
          operationId: "start-dup",
        },
        nextRevision: 8,
      }),
    /already been started/,
  );

  // Outside-roster student rejected
  assert.throws(
    () =>
      cp.applyParticipationTransition({
        owner,
        dataset,
        payload: {
          kind: "deduct",
          classId,
          periodId,
          lessonId: "lesson-1",
          startsAt: "2026-12-01T01:00:00.000Z",
          at: "2026-12-01T01:05:00.000Z",
          expectedRevision: 7,
          operationId: "deduct-outsider",
          studentId: "outsider-99",
          reason: "eating",
        },
        nextRevision: 8,
      }),
    /outside this lesson roster/,
  );
});
