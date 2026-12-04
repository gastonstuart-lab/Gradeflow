import {getApps, initializeApp} from "firebase-admin/app";
import {getFirestore} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {digest} from "./classroom_participation";

if (getApps().length === 0) {
  initializeApp();
}

const MAX_PERIOD_BYTES = 600_000;
const MAX_PERIODS_PER_CLASS = 50;
export const LEGACY_POLICY_VERSION = "gradeflow-legacy-v1";
export const NATIVE_POLICY_VERSION = "gradeflow-native-v2";

type AssessmentKind = "quiz" | "classwork" | "homework" | "participation";
const ASSESSMENT_KINDS: AssessmentKind[] = [
  "quiz",
  "classwork",
  "homework",
  "participation",
];
const KIND_LABELS: Record<AssessmentKind, string> = {
  quiz: "Quiz",
  classwork: "Classwork",
  homework: "Homework",
  participation: "Participation",
};
const DEFAULT_NATIVE_WEIGHTS: Record<AssessmentKind, number> = {
  quiz: 30,
  classwork: 20,
  homework: 30,
  participation: 20,
};

interface CategoryJson {
  categoryId: string;
  classId: string;
  name: string;
  weightPercent: number;
  aggregationMethod: string;
  aggregationParam: number | null;
  isActive: boolean;
  createdAt: string;
  updatedAt: string;
}

interface GradeItemJson {
  gradeItemId: string;
  classId: string;
  categoryId: string;
  name: string;
  maxScore: number;
  isActive: boolean;
  createdAt: string;
  updatedAt: string;
}

interface ScoreJson {
  studentId: string;
  gradeItemId: string;
  score: number | null;
  createdAt: string;
  updatedAt: string;
}

interface ExamJson {
  studentId: string;
  examScore: number | null;
  createdAt: string;
  updatedAt: string;
}

interface StudentJson {
  studentId: string;
  classId: string;
  [key: string]: unknown;
}

export interface GradebookDatasetJson {
  schemaVersion: number;
  participationJson?: string;
  ownerId: string;
  classId: string;
  className: string;
  subject: string;
  groupNumber: string | null;
  schoolYear: string;
  term: string;
  courseworkWeightPercent?: number;
  students: StudentJson[];
  categories: CategoryJson[];
  assessments: GradeItemJson[];
  scores: ScoreJson[];
  exams: ExamJson[];
}

export interface GradingPeriodJson {
  schemaVersion: number;
  periodId: string;
  label: string;
  createdAt: string;
  sealedAt: string | null;
  policyVersion: string;
  dataset: GradebookDatasetJson;
  results: Record<string, Record<string, number | null>> | null;
}

function requireSafeId(value: unknown, field: string): string {
  if (typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${field} must be a string.`);
  }
  const trimmed = value.trim();
  if (
    trimmed.length === 0 ||
    trimmed.length > 160 ||
    trimmed.includes("/") ||
    trimmed === "." ||
    trimmed === ".."
  ) {
    throw new HttpsError("invalid-argument", `Invalid ${field}.`);
  }
  return trimmed;
}

function requireLabel(value: unknown, field: string): string {
  if (typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${field} must be a string.`);
  }
  const trimmed = value.trim();
  if (trimmed.length === 0 || trimmed.length > 80) {
    throw new HttpsError(
      "invalid-argument",
      `${field} must be between 1 and 80 characters.`,
    );
  }
  return trimmed;
}

function requireUtcIso(value: unknown, field: string): string {
  if (typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${field} must be an ISO string.`);
  }
  const parsed = new Date(value);
  if (Number.isNaN(parsed.getTime())) {
    throw new HttpsError("invalid-argument", `Invalid timestamp for ${field}.`);
  }
  return parsed.toISOString();
}

function parseWeights(
  raw: unknown,
  nativeMode: boolean,
): Record<AssessmentKind, number> | undefined {
  if (raw === undefined || raw === null) return undefined;
  if (typeof raw !== "object" || Array.isArray(raw)) {
    throw new HttpsError("invalid-argument", "weights must be an object.");
  }
  const record = raw as Record<string, unknown>;
  const keys = Object.keys(record);
  if (
    keys.length !== ASSESSMENT_KINDS.length ||
    !ASSESSMENT_KINDS.every((k) => keys.includes(k))
  ) {
    throw new HttpsError("invalid-argument", "Provide all four category weights.");
  }
  const out = {} as Record<AssessmentKind, number>;
  let sum = 0;
  for (const kind of ASSESSMENT_KINDS) {
    const val = record[kind];
    if (
      typeof val !== "number" ||
      !Number.isFinite(val) ||
      (nativeMode ? val <= 0 : val < 0)
    ) {
      throw new HttpsError("invalid-argument", `Invalid weight for ${kind}.`);
    }
    out[kind] = val;
    sum += val;
  }
  if (nativeMode ? Math.abs(sum - 100) >= 0.001 : sum <= 0) {
    throw new HttpsError(
      "invalid-argument",
      "Category weights must total 100.",
    );
  }
  return out;
}

function canonicalCategoryName(name: string): string {
  const lower = name.toLowerCase();
  if (lower.includes("quiz")) return "Quizzes";
  for (const candidate of ["Participation", "Homework", "Classwork"]) {
    if (lower.includes(candidate.toLowerCase())) return candidate;
  }
  return name;
}

function calculateLegacyCategoryScore(
  category: CategoryJson,
  items: GradeItemJson[],
  studentScores: ScoreJson[],
): number | null {
  if (items.length === 0) return null;
  const itemScores: number[] = [];
  for (const item of items) {
    const existing = studentScores.find(
      (s) => s.gradeItemId === item.gradeItemId,
    );
    if (!existing) {
      itemScores.push(100.0);
    } else if (existing.score !== null && existing.score !== undefined) {
      itemScores.push((existing.score / item.maxScore) * 100);
    }
  }
  if (itemScores.length === 0) return null;

  switch (category.aggregationMethod) {
    case "average":
      return itemScores.reduce((a, b) => a + b, 0) / itemScores.length;
    case "sum":
      return itemScores.reduce((a, b) => a + b, 0);
    case "bestN": {
      if (
        category.aggregationParam === null ||
        category.aggregationParam === undefined ||
        category.aggregationParam <= 0
      ) {
        return null;
      }
      const sorted = [...itemScores].sort((a, b) => b - a);
      const top = sorted.slice(0, category.aggregationParam);
      if (top.length === 0) return null;
      return top.reduce((a, b) => a + b, 0) / top.length;
    }
    case "dropLowestN": {
      if (
        category.aggregationParam === null ||
        category.aggregationParam === undefined ||
        category.aggregationParam < 0
      ) {
        return null;
      }
      const sorted = [...itemScores].sort((a, b) => a - b);
      const kept = sorted.slice(category.aggregationParam);
      if (kept.length === 0) return null;
      return kept.reduce((a, b) => a + b, 0) / kept.length;
    }
    default:
      throw new HttpsError(
        "failed-precondition",
        `Unsupported aggregation method: ${category.aggregationMethod}`,
      );
  }
}

export function calculatePeriodResults(
  policyVersion: string,
  dataset: GradebookDatasetJson,
): Record<string, Record<string, number | null>> {
  const isNative = policyVersion === NATIVE_POLICY_VERSION;
  if (!isNative && policyVersion !== LEGACY_POLICY_VERSION) {
    throw new HttpsError(
      "failed-precondition",
      "Unknown historical calculation policy.",
    );
  }
  if (isNative !== (dataset.courseworkWeightPercent !== undefined && dataset.courseworkWeightPercent !== null)) {
    throw new HttpsError(
      "failed-precondition",
      "Snapshot and calculation policy do not match.",
    );
  }
  for (const item of dataset.assessments) {
    if (typeof item.maxScore !== "number" || !Number.isFinite(item.maxScore) || item.maxScore <= 0) {
      throw new HttpsError("failed-precondition", "Invalid assessment maxScore.");
    }
  }
  for (const cat of dataset.categories) {
    if (typeof cat.weightPercent !== "number" || !Number.isFinite(cat.weightPercent)) {
      throw new HttpsError("failed-precondition", "Invalid category weight.");
    }
    if (
      cat.aggregationMethod === "bestN" &&
      (cat.aggregationParam ?? 0) <= 0
    ) {
      throw new HttpsError("failed-precondition", "Invalid bestN parameter.");
    }
    if (
      cat.aggregationMethod === "dropLowestN" &&
      (cat.aggregationParam === null ||
        cat.aggregationParam === undefined ||
        cat.aggregationParam < 0)
    ) {
      throw new HttpsError("failed-precondition", "Invalid dropLowestN parameter.");
    }
  }

  const activeCategories = dataset.categories.filter((c) => c.isActive);
  const examsByStudent = new Map<string, ExamJson>();
  for (const exam of dataset.exams) {
    examsByStudent.set(exam.studentId, exam);
  }

  let partCategoryId: string | null = null;
  let reservedIds = new Set<string>();
  let openedIds = new Set<string>();
  if (isNative && typeof dataset.participationJson === "string") {
    const parsedPart = JSON.parse(dataset.participationJson) as {
      category?: string;
      reserved?: string[];
      bindings?: Array<{assessment: string}>;
    };
    partCategoryId = parsedPart.category ?? null;
    reservedIds = new Set(parsedPart.reserved ?? []);
    openedIds = new Set((parsedPart.bindings ?? []).map((b) => b.assessment));
  }

  const results: Record<string, Record<string, number | null>> = {};

  for (const student of dataset.students) {
    const sid = student.studentId;
    const studentScores = dataset.scores.filter((s) => s.studentId === sid);
    const examScore = examsByStudent.get(sid)?.examScore ?? null;
    const row: Record<string, number | null> = {};

    if (isNative) {
      const split = dataset.courseworkWeightPercent as number;
      const marks = new Map<string, number | null>();
      for (const s of studentScores) {
        marks.set(s.gradeItemId, s.score);
      }
      for (const cat of activeCategories) {
        const items = dataset.assessments.filter(
          (a) =>
            a.isActive &&
            a.categoryId === cat.categoryId &&
            a.name.toLowerCase() !== "category total" &&
            !(
              partCategoryId === cat.categoryId &&
              reservedIds.has(a.gradeItemId) &&
              !openedIds.has(a.gradeItemId)
            ),
        );
        if (
          items.length === 0 ||
          items.some((a) => a.maxScore <= 0 || marks.get(a.gradeItemId) == null)
        ) {
          row[cat.categoryId] = null;
        } else {
          const sumPct = items.reduce(
            (sum, a) => sum + ((marks.get(a.gradeItemId) as number) / a.maxScore) * 100,
            0,
          );
          row[cat.categoryId] = sumPct / items.length;
        }
      }
      const canonicalNames = activeCategories.map((c) => canonicalCategoryName(c.name));
      const matches =
        activeCategories.length === 4 &&
        activeCategories.every(
          (c) =>
            c.weightPercent > 0 &&
            Number.isFinite(c.weightPercent) &&
            c.aggregationMethod === "average",
        ) &&
        ["Participation", "Homework", "Quizzes", "Classwork"].every(
          (target) => canonicalNames.filter((n) => n === target).length === 1,
        ) &&
        Math.abs(
          activeCategories.reduce((sum, c) => sum + c.weightPercent, 0) - 100,
        ) < 0.001;

      let processScore: number | null = null;
      if (
        matches &&
        activeCategories.every((c) => row[c.categoryId] !== null && row[c.categoryId] !== undefined)
      ) {
        processScore = activeCategories.reduce(
          (sum, c) => sum + (row[c.categoryId] as number) * (c.weightPercent / 100),
          0,
        );
      }
      const finalGrade =
        processScore === null || examScore === null
          ? null
          : (processScore * split) / 100 + (examScore * (100 - split)) / 100;
      row.processScore = processScore;
      row.examScore = examScore;
      row.finalGrade = finalGrade;
    } else {
      let weightedSum = 0;
      let totalWeight = 0;
      for (const cat of activeCategories) {
        const items = dataset.assessments.filter(
          (a) => a.categoryId === cat.categoryId && a.isActive,
        );
        const catScore = calculateLegacyCategoryScore(cat, items, studentScores);
        row[cat.categoryId] = catScore;
        if (catScore !== null) {
          weightedSum += catScore * cat.weightPercent;
          totalWeight += cat.weightPercent;
        }
      }
      const processScore = totalWeight === 0 ? null : weightedSum / totalWeight;
      const finalGrade =
        processScore === null || examScore === null
          ? null
          : processScore * 0.4 + examScore * 0.6;
      row.processScore = processScore;
      row.examScore = examScore;
      row.finalGrade = finalGrade;
    }

    for (const val of Object.values(row)) {
      if (val !== null && !Number.isFinite(val)) {
        throw new HttpsError(
          "failed-precondition",
          "Non-finite calculation result.",
        );
      }
    }
    results[sid] = row;
  }

  return results;
}

function resolveNativeWeights(
  categories: CategoryJson[],
): Record<AssessmentKind, number> {
  if (categories.length === 0) {
    return {...DEFAULT_NATIVE_WEIGHTS};
  }
  const active = categories.filter((c) => c.isActive);
  if (
    active.length !== 4 ||
    active.some((c) => c.aggregationMethod !== "average")
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Review grading category weights before starting a new period.",
    );
  }
  const out = {} as Record<AssessmentKind, number>;
  for (const kind of ASSESSMENT_KINDS) {
    const matches = active.filter((c) =>
      c.name.toLowerCase().includes(kind),
    );
    if (matches.length !== 1) {
      throw new HttpsError(
        "failed-precondition",
        `Expected unique active category for ${kind}.`,
      );
    }
    out[kind] = matches[0].weightPercent;
  }
  return out;
}

export function createDefaultPeriod(params: {
  context: GradebookDatasetJson;
  periodId: string;
  label: string;
  at: string;
  weights?: Record<AssessmentKind, number>;
}): GradingPeriodJson {
  const {context, periodId, label, at, weights} = params;
  const native =
    context.courseworkWeightPercent !== undefined &&
    context.courseworkWeightPercent !== null;
  const effectiveWeights =
    weights ?? (native ? resolveNativeWeights(context.categories) : undefined);

  if (native && effectiveWeights) {
    const sum = Object.values(effectiveWeights).reduce((a, b) => a + b, 0);
    if (
      Object.values(effectiveWeights).some((w) => !Number.isFinite(w) || w <= 0) ||
      Math.abs(sum - 100) >= 0.001
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Native category weights must be positive and total 100.",
      );
    }
  }

  const categories: CategoryJson[] = ASSESSMENT_KINDS.map((kind) => ({
    categoryId: `${periodId}:${kind}`,
    classId: context.classId,
    name: KIND_LABELS[kind],
    weightPercent: effectiveWeights ? effectiveWeights[kind] : 25,
    aggregationMethod: "average",
    aggregationParam: null,
    isActive: true,
    createdAt: at,
    updatedAt: at,
  }));

  const assessments: GradeItemJson[] = [];
  for (const kind of ASSESSMENT_KINDS) {
    const count = kind === "quiz" ? 2 : 6;
    for (let n = 1; n <= count; n++) {
      assessments.push({
        gradeItemId: `${periodId}:${kind}:${n}`,
        classId: context.classId,
        categoryId: `${periodId}:${kind}`,
        name: `${KIND_LABELS[kind]} ${n}`,
        maxScore: 100,
        isActive: true,
        createdAt: at,
        updatedAt: at,
      });
    }
  }

  const dataset: GradebookDatasetJson = {
    schemaVersion: 1,
    ownerId: context.ownerId,
    classId: context.classId,
    className: context.className,
    subject: context.subject,
    groupNumber: context.groupNumber ?? null,
    schoolYear: context.schoolYear,
    term: context.term,
    ...(native ? {courseworkWeightPercent: context.courseworkWeightPercent} : {}),
    students: context.students,
    categories,
    assessments,
    scores: [],
    exams: [],
  };

  return {
    schemaVersion: 1,
    periodId,
    label,
    createdAt: at,
    sealedAt: null,
    policyVersion: native ? NATIVE_POLICY_VERSION : LEGACY_POLICY_VERSION,
    dataset,
    results: null,
  };
}

function encodeStoredPeriod(period: GradingPeriodJson): Record<string, unknown> {
  const data: Record<string, unknown> = {
    schemaVersion: 1,
    ownerId: period.dataset.ownerId,
    classId: period.dataset.classId,
    periodId: period.periodId,
    label: period.label,
    createdAt: period.createdAt,
    sealedAt: period.sealedAt,
    policyVersion: period.policyVersion,
    datasetJson: JSON.stringify(period.dataset),
    resultsJson: period.results === null ? null : JSON.stringify(period.results),
  };
  if (Buffer.byteLength(JSON.stringify(data), "utf8") > MAX_PERIOD_BYTES) {
    throw new HttpsError(
      "resource-exhausted",
      "Period exceeds 600 KB storage limit.",
    );
  }
  return data;
}

function decodeStoredPeriod(data: Record<string, unknown>): GradingPeriodJson {
  return {
    schemaVersion: 1,
    periodId: data.periodId as string,
    label: data.label as string,
    createdAt: data.createdAt as string,
    sealedAt: (data.sealedAt as string | null) ?? null,
    policyVersion: data.policyVersion as string,
    dataset: JSON.parse(data.datasetJson as string) as GradebookDatasetJson,
    results:
      data.resultsJson === null || data.resultsJson === undefined
        ? null
        : (JSON.parse(data.resultsJson as string) as Record<
            string,
            Record<string, number | null>
          >),
  };
}

export const ensureClassroomParticipationPeriod = onCall<{
  classId: string;
  label?: string;
  at?: string;
}>(
  {
    region: "us-central1",
    invoker: "public",
    timeoutSeconds: 30,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in is required to initialize grading periods.",
      );
    }
    const owner = request.auth.uid;
    const raw = (request.data ?? {}) as Record<string, unknown>;
    const classId = requireSafeId(raw.classId, "classId");
    const requestedLabel =
      typeof raw.label === "string" && raw.label.trim().length > 0
        ? requireLabel(raw.label, "label")
        : undefined;
    const at =
      typeof raw.at === "string" && raw.at.trim().length > 0
        ? requireUtcIso(raw.at, "at")
        : new Date().toISOString();

    const db = getFirestore();
    const classRef = db
      .collection("users")
      .doc(owner)
      .collection("classes")
      .doc(classId);
    const bookRef = db
      .collection("gradingPeriodBooks")
      .doc(owner)
      .collection("classes")
      .doc(classId);

    // Preload existing class gradebook records read-only so existing scores,
    // weights, and exams can be adopted verbatim without touching legacy docs.
    const [studentsSnap, categoriesSnap, itemsSnap, examsSnap] =
      await Promise.all([
        classRef.collection("students").get(),
        classRef.collection("categories").get(),
        classRef.collection("gradeItems").get(),
        classRef.collection("exams").get(),
      ]);

    const itemDocs = itemsSnap.docs.map((d) => d.data() as GradeItemJson);
    const scoreSnaps = await Promise.all(
      itemDocs.map((item) =>
        classRef
          .collection("gradeItems")
          .doc(item.gradeItemId)
          .collection("scores")
          .get(),
      ),
    );
    const scores: ScoreJson[] = [];
    for (let i = 0; i < itemDocs.length; i++) {
      const itemId = itemDocs[i].gradeItemId;
      for (const doc of scoreSnaps[i].docs) {
        const s = doc.data() as ScoreJson;
        if (s.gradeItemId !== itemId) {
          throw new HttpsError(
            "failed-precondition",
            "Existing assessment score scope mismatch.",
          );
        }
        scores.push(s);
      }
    }

    const result = await db.runTransaction(async (tx) => {
      const [classSnap, bookSnap] = await Promise.all([
        tx.get(classRef),
        tx.get(bookRef),
      ]);
      const classroom = classSnap.data();
      if (
        !classSnap.exists ||
        classroom?.teacherId !== owner ||
        classroom?.classId !== classId ||
        classroom?.isArchived === true
      ) {
        throw new HttpsError(
          "permission-denied",
          "Classroom is outside this account or archived.",
        );
      }

      if (bookSnap.exists) {
        const existingBook = bookSnap.data() as {
          schemaVersion: number;
          ownerId: string;
          classId: string;
          revision: number;
          activePeriodId: string;
          periodIds: string[];
        };
        if (
          existingBook.schemaVersion !== 1 ||
          existingBook.ownerId !== owner ||
          existingBook.classId !== classId
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Invalid stored grading book scope.",
          );
        }
        const periodSnaps = await Promise.all(
          existingBook.periodIds.map((id) =>
            tx.get(bookRef.collection("periods").doc(id)),
          ),
        );
        return {
          created: false,
          book: {
            schemaVersion: 1,
            ownerId: owner,
            classId,
            revision: existingBook.revision,
            activePeriodId: existingBook.activePeriodId,
            periods: periodSnaps.map((snap) =>
              decodeStoredPeriod(snap.data() as Record<string, unknown>),
            ),
          },
        };
      }

      const students = studentsSnap.docs.map((d) => d.data() as StudentJson);
      const categories = categoriesSnap.docs.map(
        (d) => d.data() as CategoryJson,
      );
      const exams = examsSnap.docs.map((d) => d.data() as ExamJson);
      const hasLegacyContent =
        categories.length > 0 || itemDocs.length > 0 || exams.length > 0;
      const rawSplit = classroom.courseworkWeightPercent;
      const hasNumericSplit =
        typeof rawSplit === "number" && Number.isFinite(rawSplit);

      const periodId = "period-initial";
      let initialPeriod: GradingPeriodJson;
      if (hasLegacyContent) {
        const dataset: GradebookDatasetJson = {
          schemaVersion: 1,
          ownerId: owner,
          classId,
          className: String(classroom.className ?? ""),
          subject: String(classroom.subject ?? ""),
          groupNumber: (classroom.groupNumber as string | null) ?? null,
          schoolYear: String(classroom.schoolYear ?? ""),
          term: String(classroom.term ?? ""),
          ...(hasNumericSplit ? {courseworkWeightPercent: rawSplit} : {}),
          students,
          categories,
          assessments: itemDocs,
          scores,
          exams,
        };
        initialPeriod = {
          schemaVersion: 1,
          periodId,
          label: requestedLabel ?? "Current period",
          createdAt: at,
          sealedAt: null,
          policyVersion: hasNumericSplit
            ? NATIVE_POLICY_VERSION
            : LEGACY_POLICY_VERSION,
          dataset,
          results: null,
        };
      } else {
        const split = hasNumericSplit ? rawSplit : 40;
        initialPeriod = createDefaultPeriod({
          context: {
            schemaVersion: 1,
            ownerId: owner,
            classId,
            className: String(classroom.className ?? ""),
            subject: String(classroom.subject ?? ""),
            groupNumber: (classroom.groupNumber as string | null) ?? null,
            schoolYear: String(classroom.schoolYear ?? ""),
            term: String(classroom.term ?? ""),
            courseworkWeightPercent: split,
            students,
            categories: [],
            assessments: [],
            scores: [],
            exams: [],
          },
          periodId,
          label: requestedLabel ?? "Period 1",
          at,
        });
      }

      const storedPeriod = encodeStoredPeriod(initialPeriod);
      tx.set(bookRef, {
        schemaVersion: 1,
        ownerId: owner,
        classId,
        revision: 0,
        activePeriodId: periodId,
        periodIds: [periodId],
      });
      tx.set(bookRef.collection("periods").doc(periodId), storedPeriod);
      tx.set(bookRef.collection("operations").doc("0"), {
        ownerId: owner,
        classId,
        revision: 0,
        fromPeriodId: null,
        toPeriodId: periodId,
      });

      return {
        created: true,
        book: {
          schemaVersion: 1,
          ownerId: owner,
          classId,
          revision: 0,
          activePeriodId: periodId,
          periods: [initialPeriod],
        },
      };
    });

    logger.info("Grading period book ensured", {
      uid: owner,
      classId,
      created: result.created,
      activePeriodId: result.book.activePeriodId,
    });

    return result;
  },
);

export const rolloverGradingPeriod = onCall<{
  ownerId?: string;
  classId: string;
  sourcePeriodId: string;
  expectedRevision: number;
  nextPeriodId: string;
  label: string;
  at: string;
  operationId: string;
  weights?: Record<string, number> | null;
}>(
  {
    region: "us-central1",
    invoker: "public",
    timeoutSeconds: 30,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in is required to start a new grading period.",
      );
    }
    const owner = request.auth.uid;
    const raw = (request.data ?? {}) as Record<string, unknown>;
    if (
      typeof raw.ownerId === "string" &&
      raw.ownerId.length > 0 &&
      raw.ownerId !== owner
    ) {
      throw new HttpsError("permission-denied", "Account mismatch.");
    }
    const classId = requireSafeId(raw.classId, "classId");
    const sourcePeriodId = requireSafeId(raw.sourcePeriodId, "sourcePeriodId");
    const nextPeriodId = requireSafeId(raw.nextPeriodId, "nextPeriodId");
    if (sourcePeriodId === nextPeriodId) {
      throw new HttpsError(
        "invalid-argument",
        "Next period ID must differ from source period ID.",
      );
    }
    const label = requireLabel(raw.label, "label");
    const at = requireUtcIso(raw.at, "at");
    const operationId = requireSafeId(raw.operationId, "operationId");
    const expectedRevision = raw.expectedRevision;
    if (
      typeof expectedRevision !== "number" ||
      !Number.isInteger(expectedRevision) ||
      expectedRevision < 0
    ) {
      throw new HttpsError(
        "invalid-argument",
        "expectedRevision must be a non-negative integer.",
      );
    }
    const weights = parseWeights(raw.weights, true);
    const intentDigest = digest({
      ownerId: owner,
      classId,
      sourcePeriodId,
      nextPeriodId,
      label,
      expectedRevision,
      weights: weights ?? null,
    });

    const db = getFirestore();
    const classRef = db
      .collection("users")
      .doc(owner)
      .collection("classes")
      .doc(classId);
    const bookRef = db
      .collection("gradingPeriodBooks")
      .doc(owner)
      .collection("classes")
      .doc(classId);
    const receiptRef = bookRef
      .collection("rollovers")
      .doc(digest(operationId));

    const result = await db.runTransaction(async (tx) => {
      const [classSnap, bookSnap, receiptSnap] = await Promise.all([
        tx.get(classRef),
        tx.get(bookRef),
        tx.get(receiptRef),
      ]);
      const classroom = classSnap.data();
      if (
        !classSnap.exists ||
        classroom?.teacherId !== owner ||
        classroom?.classId !== classId ||
        classroom?.isArchived === true
      ) {
        throw new HttpsError(
          "permission-denied",
          "Classroom is outside this account or archived.",
        );
      }
      if (!bookSnap.exists) {
        throw new HttpsError(
          "failed-precondition",
          "Grading period book does not exist.",
        );
      }
      const book = bookSnap.data() as {
        schemaVersion: number;
        ownerId: string;
        classId: string;
        revision: number;
        activePeriodId: string;
        periodIds: string[];
      };
      if (
        book.schemaVersion !== 1 ||
        book.ownerId !== owner ||
        book.classId !== classId
      ) {
        throw new HttpsError(
          "failed-precondition",
          "Invalid grading period book scope.",
        );
      }

      if (receiptSnap.exists) {
        const receipt = receiptSnap.data() as {
          operationId: string;
          intentDigest: string;
          revision: number;
        };
        if (
          receipt.operationId !== operationId ||
          receipt.intentDigest !== intentDigest ||
          book.revision < receipt.revision
        ) {
          throw new HttpsError(
            "aborted",
            "Rollover operation ID does not match original request.",
          );
        }
        const periodSnaps = await Promise.all(
          book.periodIds.map((id) =>
            tx.get(bookRef.collection("periods").doc(id)),
          ),
        );
        return {
          replayed: true,
          book: {
            schemaVersion: 1,
            ownerId: owner,
            classId,
            revision: book.revision,
            activePeriodId: book.activePeriodId,
            periods: periodSnaps.map((s) =>
              decodeStoredPeriod(s.data() as Record<string, unknown>),
            ),
          },
        };
      }

      if (
        book.revision !== expectedRevision ||
        book.activePeriodId !== sourcePeriodId ||
        book.periodIds.includes(nextPeriodId)
      ) {
        throw new HttpsError(
          "aborted",
          "Stale period revision or duplicate period ID.",
        );
      }
      if (book.periodIds.length >= MAX_PERIODS_PER_CLASS) {
        throw new HttpsError(
          "resource-exhausted",
          "Maximum period limit reached for this class.",
        );
      }

      const periodSnaps = await Promise.all(
        book.periodIds.map((id) =>
          tx.get(bookRef.collection("periods").doc(id)),
        ),
      );
      const periods = periodSnaps.map((s) => {
        if (!s.exists) {
          throw new HttpsError(
            "failed-precondition",
            "Missing grading period document.",
          );
        }
        return decodeStoredPeriod(s.data() as Record<string, unknown>);
      });

      const sourcePeriod = periods.find((p) => p.periodId === sourcePeriodId);
      if (!sourcePeriod || sourcePeriod.sealedAt !== null) {
        throw new HttpsError(
          "failed-precondition",
          "Source period is missing or already sealed.",
        );
      }

      const computedResults = calculatePeriodResults(
        sourcePeriod.policyVersion,
        sourcePeriod.dataset,
      );
      const sealedSource: GradingPeriodJson = {
        ...sourcePeriod,
        sealedAt: at,
        results: computedResults,
      };

      const nextContext: GradebookDatasetJson = {
        ...sourcePeriod.dataset,
        courseworkWeightPercent:
          sourcePeriod.dataset.courseworkWeightPercent ??
          (typeof classroom.courseworkWeightPercent === "number" &&
          Number.isFinite(classroom.courseworkWeightPercent)
            ? classroom.courseworkWeightPercent
            : 40),
      };
      const nextPeriod = createDefaultPeriod({
        context: nextContext,
        periodId: nextPeriodId,
        label,
        at,
        weights,
      });

      const nextRevision = expectedRevision + 1;
      const nextPeriodIds = [...book.periodIds, nextPeriodId];
      const storedSealed = encodeStoredPeriod(sealedSource);
      const storedNext = encodeStoredPeriod(nextPeriod);

      tx.set(bookRef, {
        schemaVersion: 1,
        ownerId: owner,
        classId,
        revision: nextRevision,
        activePeriodId: nextPeriodId,
        periodIds: nextPeriodIds,
      });
      tx.set(bookRef.collection("periods").doc(sourcePeriodId), storedSealed);
      tx.set(bookRef.collection("periods").doc(nextPeriodId), storedNext);
      tx.set(bookRef.collection("operations").doc(String(nextRevision)), {
        ownerId: owner,
        classId,
        revision: nextRevision,
        fromPeriodId: sourcePeriodId,
        toPeriodId: nextPeriodId,
      });
      tx.set(receiptRef, {
        operationId,
        intentDigest,
        fromPeriodId: sourcePeriodId,
        toPeriodId: nextPeriodId,
        revision: nextRevision,
      });

      return {
        replayed: false,
        book: {
          schemaVersion: 1,
          ownerId: owner,
          classId,
          revision: nextRevision,
          activePeriodId: nextPeriodId,
          periods: [
            ...periods.filter((p) => p.periodId !== sourcePeriodId),
            sealedSource,
            nextPeriod,
          ],
        },
      };
    });

    logger.info("Grading period rollover completed", {
      uid: owner,
      classId,
      sourcePeriodId,
      nextPeriodId,
      revision: result.book.revision,
      replayed: result.replayed,
    });

    return result;
  },
);

export const updateActiveGradingPeriod = onCall<{
  classId: string;
  periodId: string;
  expectedRevision: number;
  datasetJson: string;
}>(
  {
    region: "us-central1",
    invoker: "public",
    timeoutSeconds: 30,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in is required to save grading period changes.",
      );
    }
    const owner = request.auth.uid;
    const raw = (request.data ?? {}) as Record<string, unknown>;
    const classId = requireSafeId(raw.classId, "classId");
    const periodId = requireSafeId(raw.periodId, "periodId");
    const expectedRevision = raw.expectedRevision;
    if (
      typeof expectedRevision !== "number" ||
      !Number.isInteger(expectedRevision) ||
      expectedRevision < 0
    ) {
      throw new HttpsError(
        "invalid-argument",
        "expectedRevision must be a non-negative integer.",
      );
    }
    if (typeof raw.datasetJson !== "string") {
      throw new HttpsError("invalid-argument", "datasetJson must be a string.");
    }
    const incomingDataset = JSON.parse(raw.datasetJson) as GradebookDatasetJson;
    if (
      incomingDataset.ownerId !== owner ||
      incomingDataset.classId !== classId
    ) {
      throw new HttpsError("permission-denied", "Dataset scope mismatch.");
    }
    for (const item of incomingDataset.assessments) {
      if (
        item.classId !== classId ||
        typeof item.maxScore !== "number" ||
        !Number.isFinite(item.maxScore) ||
        item.maxScore <= 0
      ) {
        throw new HttpsError("invalid-argument", "Invalid assessment item.");
      }
    }

    const db = getFirestore();
    const classRef = db
      .collection("users")
      .doc(owner)
      .collection("classes")
      .doc(classId);
    const bookRef = db
      .collection("gradingPeriodBooks")
      .doc(owner)
      .collection("classes")
      .doc(classId);
    const periodRef = bookRef.collection("periods").doc(periodId);

    const result = await db.runTransaction(async (tx) => {
      const [classSnap, bookSnap, periodSnap] = await Promise.all([
        tx.get(classRef),
        tx.get(bookRef),
        tx.get(periodRef),
      ]);
      const classroom = classSnap.data();
      if (
        !classSnap.exists ||
        classroom?.teacherId !== owner ||
        classroom?.classId !== classId ||
        classroom?.isArchived === true
      ) {
        throw new HttpsError(
          "permission-denied",
          "Classroom is outside this account or archived.",
        );
      }
      const book = bookSnap.data() as
        | {
            schemaVersion: number;
            ownerId: string;
            classId: string;
            revision: number;
            activePeriodId: string;
            periodIds: string[];
          }
        | undefined;
      if (
        !bookSnap.exists ||
        !book ||
        book.schemaVersion !== 1 ||
        book.ownerId !== owner ||
        book.classId !== classId ||
        book.revision !== expectedRevision ||
        book.activePeriodId !== periodId
      ) {
        throw new HttpsError(
          "aborted",
          "Stale revision or inactive grading period.",
        );
      }
      if (!periodSnap.exists) {
        throw new HttpsError("failed-precondition", "Active period missing.");
      }
      const stored = decodeStoredPeriod(
        periodSnap.data() as Record<string, unknown>,
      );
      if (stored.sealedAt !== null) {
        throw new HttpsError(
          "failed-precondition",
          "Archived grading periods are immutable.",
        );
      }

      // Preserve server-owned private participation history/schema intact so
      // clients cannot overwrite or drop participation ledgers.
      const sanitizedDataset: GradebookDatasetJson = {
        ...incomingDataset,
        schemaVersion: stored.dataset.participationJson ? 2 : 1,
        ...(stored.dataset.participationJson
          ? {participationJson: stored.dataset.participationJson}
          : {}),
      };
      if (!stored.dataset.participationJson) {
        delete sanitizedDataset.participationJson;
      }

      const nextPeriod: GradingPeriodJson = {
        ...stored,
        dataset: sanitizedDataset,
      };
      const nextRevision = expectedRevision + 1;
      const nextStored = encodeStoredPeriod(nextPeriod);

      tx.set(bookRef, {
        ...book,
        revision: nextRevision,
      });
      tx.set(periodRef, nextStored);
      tx.set(bookRef.collection("operations").doc(String(nextRevision)), {
        ownerId: owner,
        classId,
        revision: nextRevision,
        fromPeriodId: periodId,
        toPeriodId: periodId,
      });

      return {revision: nextRevision};
    });

    return result;
  },
);
