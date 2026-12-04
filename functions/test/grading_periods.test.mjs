import assert from "node:assert/strict";
import test from "node:test";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const gp = require("../lib/grading_periods.js");

function makeNativeDataset() {
  const at = "2026-12-03T00:00:00.000Z";
  const periodId = "p1";
  const base = {
    schemaVersion: 1,
    ownerId: "teacher-a",
    classId: "cls-1",
    className: "Science 7B",
    subject: "Science",
    groupNumber: null,
    schoolYear: "2026-2027",
    term: "Fall",
    courseworkWeightPercent: 40,
    students: [
      {
        studentId: "s1",
        classId: "cls-1",
        chineseName: "測試一",
        englishFirstName: "Alex",
        englishLastName: "Lin",
        createdAt: at,
        updatedAt: at,
      },
      {
        studentId: "s2",
        classId: "cls-1",
        chineseName: "測試二",
        englishFirstName: "Maya",
        englishLastName: "Chen",
        createdAt: at,
        updatedAt: at,
      },
    ],
    categories: [],
    assessments: [],
    scores: [],
    exams: [],
  };
  const created = gp.createDefaultPeriod({
    context: base,
    periodId,
    label: "Period 1",
    at,
  });
  return created.dataset;
}

test("createDefaultPeriod creates 2 quizzes, 6 classwork, 6 homework, and 6 participation (20 items)", () => {
  const dataset = makeNativeDataset();
  assert.equal(dataset.categories.length, 4);
  assert.equal(dataset.assessments.length, 20);
  const counts = {
    "p1:quiz": 0,
    "p1:classwork": 0,
    "p1:homework": 0,
    "p1:participation": 0,
  };
  for (const item of dataset.assessments) {
    counts[item.categoryId] += 1;
    assert.equal(item.maxScore, 100);
    assert.equal(item.isActive, true);
  }
  assert.deepEqual(counts, {
    "p1:quiz": 2,
    "p1:classwork": 6,
    "p1:homework": 6,
    "p1:participation": 6,
  });
});

test("calculatePeriodResults matches native-v2 blank handling and unused reserved participation slots", () => {
  const at = "2026-12-03T00:00:00.000Z";
  const dataset = makeNativeDataset();
  // Fill Quiz 1+2, Classwork 1..6, Homework 1..6 for s1; leave s2 blank on Quiz 2.
  const scores = [];
  for (const a of dataset.assessments) {
    if (a.categoryId === "p1:participation") continue;
    scores.push({
      studentId: "s1",
      gradeItemId: a.gradeItemId,
      score: 80,
      createdAt: at,
      updatedAt: at,
    });
    if (a.gradeItemId !== "p1:quiz:2") {
      scores.push({
        studentId: "s2",
        gradeItemId: a.gradeItemId,
        score: 90,
        createdAt: at,
        updatedAt: at,
      });
    }
  }
  // Open only participation slot 1 via participationJson; slots 2..6 are unused reserved.
  scores.push(
    { studentId: "s1", gradeItemId: "p1:participation:1", score: 100, createdAt: at, updatedAt: at },
    { studentId: "s2", gradeItemId: "p1:participation:1", score: 90, createdAt: at, updatedAt: at },
  );
  const participationJson = JSON.stringify({
    version: 1,
    owner: "teacher-a",
    class: "cls-1",
    period: "p1",
    revision: 1,
    category: "p1:participation",
    reserved: [
      "p1:participation:1",
      "p1:participation:2",
      "p1:participation:3",
      "p1:participation:4",
      "p1:participation:5",
      "p1:participation:6",
    ],
    lessons: [],
    bindings: [{ lesson: "l1", assessment: "p1:participation:1", revision: 0, scores: { s1: 100, s2: 90 } }],
  });

  const results = gp.calculatePeriodResults(gp.NATIVE_POLICY_VERSION, {
    ...dataset,
    schemaVersion: 2,
    participationJson,
    scores,
    exams: [
      { studentId: "s1", examScore: 90, createdAt: at, updatedAt: at },
      { studentId: "s2", examScore: 85, createdAt: at, updatedAt: at },
    ],
  });

  // s1: Quiz=80, CW=80, HW=80, Part=100 => process = 80*0.3 + 80*0.2 + 80*0.3 + 100*0.2 = 84
  // final = 84*0.4 + 90*0.6 = 33.6 + 54 = 87.6
  assert.equal(results.s1["p1:participation"], 100);
  assert.ok(Math.abs(results.s1.processScore - 84) < 1e-9);
  assert.ok(Math.abs(results.s1.finalGrade - 87.6) < 1e-9);

  // s2: Quiz=null (missing Quiz 2) => process=null, final=null
  assert.equal(results.s2["p1:quiz"], null);
  assert.equal(results.s2.processScore, null);
  assert.equal(results.s2.finalGrade, null);
});

test("calculatePeriodResults preserves legacy-v1 missing-as-100 vs explicit null semantics", () => {
  const at = "2026-12-03T00:00:00.000Z";
  const dataset = {
    schemaVersion: 1,
    ownerId: "teacher-a",
    classId: "cls-legacy",
    className: "Legacy Math",
    subject: "Math",
    groupNumber: null,
    schoolYear: "2026-2027",
    term: "Fall",
    students: [
      { studentId: "s1", classId: "cls-legacy", chineseName: "甲", englishFirstName: "A", englishLastName: "One", createdAt: at, updatedAt: at },
      { studentId: "s2", classId: "cls-legacy", chineseName: "乙", englishFirstName: "B", englishLastName: "Two", createdAt: at, updatedAt: at },
    ],
    categories: [
      { categoryId: "c1", classId: "cls-legacy", name: "Quiz", weightPercent: 100, aggregationMethod: "average", aggregationParam: null, isActive: true, createdAt: at, updatedAt: at },
    ],
    assessments: [
      { gradeItemId: "i1", classId: "cls-legacy", categoryId: "c1", name: "Q1", maxScore: 100, isActive: true, createdAt: at, updatedAt: at },
      { gradeItemId: "i2", classId: "cls-legacy", categoryId: "c1", name: "Q2", maxScore: 100, isActive: true, createdAt: at, updatedAt: at },
    ],
    scores: [
      { studentId: "s1", gradeItemId: "i1", score: 80, createdAt: at, updatedAt: at },
      // s1 i2 missing entirely => legacy treats as 100 => avg 90
      { studentId: "s2", gradeItemId: "i1", score: 80, createdAt: at, updatedAt: at },
      { studentId: "s2", gradeItemId: "i2", score: null, createdAt: at, updatedAt: at },
      // s2 i2 explicitly null => avg 80
    ],
    exams: [
      { studentId: "s1", examScore: 100, createdAt: at, updatedAt: at },
      { studentId: "s2", examScore: 100, createdAt: at, updatedAt: at },
    ],
  };

  const results = gp.calculatePeriodResults(gp.LEGACY_POLICY_VERSION, dataset);
  assert.equal(results.s1.c1, 90);
  assert.equal(results.s1.finalGrade, 96); // 90*0.4 + 100*0.6
  assert.equal(results.s2.c1, 80);
  assert.equal(results.s2.finalGrade, 92); // 80*0.4 + 100*0.6
});
