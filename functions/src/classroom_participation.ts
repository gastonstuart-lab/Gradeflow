import * as crypto from "node:crypto";
import {getApps, initializeApp} from "firebase-admin/app";
import {getFirestore} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {HttpsError, onCall} from "firebase-functions/v2/https";

if (getApps().length === 0) {
  initializeApp();
}

const MAX_PERIOD_BYTES = 600_000;
const NATIVE_POLICY_VERSION = "gradeflow-native-v2";
const DEFAULT_DEDUCTION_POINTS = 10;

const VALID_REASONS = new Set<string>([
  "talkingAfterWarning",
  "eating",
  "sleeping",
  "walkingWithoutPermission",
  "incompleteWork",
  "lateAtStart",
  "lateAfterBreak",
  "extraToiletBreak",
  "otherHomework",
  "badLanguage",
]);

export type ParticipationKind = "start" | "deduct" | "correct" | "undo";

export interface RecordParticipationPayload {
  kind: ParticipationKind;
  classId: string;
  periodId: string;
  lessonId: string;
  startsAt: string;
  at: string;
  expectedRevision: number;
  operationId: string;
  studentId?: string;
  reason?: string;
  score?: number;
  explanation?: string;
  targetOperationId?: string;
}

export interface ParticipationReceipt {
  operationId: string;
  intentDigest: string;
  periodId: string;
  revision: number;
}

export interface RecordParticipationResponse {
  receipt: ParticipationReceipt;
  replayed: boolean;
}

export interface StoredScope {
  owner: string;
  class: string;
  period: string;
  occurrence: string;
  startsAt: string;
}

interface StoredEvent {
  id: string;
  student: string;
  at: string;
  kind: "deduction" | "overrideScore" | "undo";
  reason: string | null;
  points: number | null;
  note: string | null;
  target: string | null;
}

interface StoredLedger {
  version: number;
  scope: StoredScope;
  students: string[];
  revision: number;
  events: StoredEvent[];
}

interface StoredBinding {
  lesson: string;
  assessment: string;
  revision: number;
  scores: Record<string, number>;
}

interface StoredParticipation {
  version: number;
  owner: string;
  class: string;
  period: string;
  revision: number;
  category: string;
  reserved: string[];
  lessons: string[];
  bindings: StoredBinding[];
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
  [key: string]: unknown;
}

interface StudentScoreJson {
  studentId: string;
  gradeItemId: string;
  score: number | null;
  createdAt: string;
  updatedAt: string;
  [key: string]: unknown;
}

function canonical(value: unknown): unknown {
  if (Array.isArray(value)) {
    return value.map(canonical);
  }
  if (value !== null && typeof value === "object") {
    const record = value as Record<string, unknown>;
    const sorted: Record<string, unknown> = {};
    for (const key of Object.keys(record).sort()) {
      sorted[key] = canonical(record[key]);
    }
    return sorted;
  }
  return value;
}

export function digest(value: unknown): string {
  return crypto
    .createHash("sha256")
    .update(JSON.stringify(canonical(value)), "utf8")
    .digest("hex");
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

/**
 * Encodes a lesson scope key using padded Base64URL (`+` -> `-`, `/` -> `_`,
 * preserving `=` padding) so it matches Dart's `base64Url.encode` in
 * `ParticipationLedgerCodec.keyFor`.
 */
export function scopeKey(scope: StoredScope): string {
  const encoded = Buffer.from(JSON.stringify(scope), "utf8")
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_");
  return `participation-draft:v1:${encoded}`;
}

function sameScope(a: StoredScope, b: StoredScope): boolean {
  return (
    a.owner === b.owner &&
    a.class === b.class &&
    a.period === b.period &&
    a.occurrence === b.occurrence &&
    a.startsAt === b.startsAt
  );
}

export function computeStudentScore(
  events: StoredEvent[],
  studentId: string,
): number {
  const history = events.filter((e) => e.student === studentId);
  const undone = new Set(
    history
      .filter((e) => e.kind === "undo" && e.target !== null)
      .map((e) => e.target as string),
  );
  let score = 100;
  for (const event of history) {
    if (undone.has(event.id)) continue;
    if (event.kind === "deduction") {
      score = Math.max(0, Math.min(100, score - (event.points ?? 0)));
    } else if (event.kind === "overrideScore") {
      score = event.points ?? score;
    }
  }
  return score;
}

function validatePayload(data: unknown): {
  kind: ParticipationKind;
  classId: string;
  periodId: string;
  lessonId: string;
  startsAt: string;
  at: string;
  expectedRevision: number;
  operationId: string;
  studentId?: string;
  reason?: string;
  score?: number;
  explanation?: string;
  targetOperationId?: string;
} {
  if (data === null || typeof data !== "object" || Array.isArray(data)) {
    throw new HttpsError("invalid-argument", "Request body must be an object.");
  }
  const raw = data as Record<string, unknown>;
  const kind = raw.kind;
  if (
    kind !== "start" &&
    kind !== "deduct" &&
    kind !== "correct" &&
    kind !== "undo"
  ) {
    throw new HttpsError("invalid-argument", "Unsupported participation kind.");
  }
  const classId = requireSafeId(raw.classId, "classId");
  const periodId = requireSafeId(raw.periodId, "periodId");
  const lessonId = requireSafeId(raw.lessonId, "lessonId");
  const operationId = requireSafeId(raw.operationId, "operationId");
  const startsAt = requireUtcIso(raw.startsAt, "startsAt");
  const at = requireUtcIso(raw.at, "at");
  if (new Date(at).getTime() < new Date(startsAt).getTime()) {
    throw new HttpsError(
      "invalid-argument",
      "Participation timestamp precedes lesson start.",
    );
  }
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

  let studentId: string | undefined;
  let reason: string | undefined;
  let score: number | undefined;
  let explanation: string | undefined;
  let targetOperationId: string | undefined;

  if (kind !== "start") {
    studentId = requireSafeId(raw.studentId, "studentId");
  }
  if (kind === "deduct") {
    if (typeof raw.reason !== "string" || !VALID_REASONS.has(raw.reason)) {
      throw new HttpsError("invalid-argument", "Invalid behaviour reason.");
    }
    reason = raw.reason;
  } else if (kind === "correct") {
    if (
      typeof raw.score !== "number" ||
      !Number.isInteger(raw.score) ||
      raw.score < 0 ||
      raw.score > 100
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Override score must be an integer between 0 and 100.",
      );
    }
    if (
      typeof raw.explanation !== "string" ||
      raw.explanation.trim().length === 0 ||
      raw.explanation.trim().length > 400
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Override requires a non-empty explanation.",
      );
    }
    score = raw.score;
    explanation = raw.explanation.trim();
  } else if (kind === "undo") {
    targetOperationId = requireSafeId(
      raw.targetOperationId,
      "targetOperationId",
    );
    if (targetOperationId === operationId) {
      throw new HttpsError(
        "invalid-argument",
        "Undo targetOperationId must differ from operationId.",
      );
    }
  }

  return {
    kind,
    classId,
    periodId,
    lessonId,
    startsAt,
    at,
    expectedRevision,
    operationId,
    studentId,
    reason,
    score,
    explanation,
    targetOperationId,
  };
}

/**
 * Pure transactional state transition matching Dart's
 * GradingPeriodParticipationStore + ParticipationPeriodCodec v1 contract.
 */
export function applyParticipationTransition(params: {
  owner: string;
  dataset: Record<string, unknown>;
  payload: ReturnType<typeof validatePayload>;
  nextRevision: number;
}): Record<string, unknown> {
  const {owner, dataset, payload, nextRevision} = params;
  const {classId, periodId, lessonId, startsAt, at, kind, operationId} =
    payload;
  const scope: StoredScope = {
    owner,
    class: classId,
    period: periodId,
    occurrence: lessonId,
    startsAt,
  };
  const categoryId = `${periodId}:participation`;
  const reservedDefaultIds = Array.from(
    {length: 6},
    (_, idx) => `${periodId}:participation:${idx + 1}`,
  );

  const categories = (dataset.categories as Array<Record<string, unknown>>) ?? [];
  const hasCategory = categories.some(
    (c) => c.categoryId === categoryId && c.isActive === true,
  );
  if (!hasCategory) {
    throw new HttpsError(
      "failed-precondition",
      "Active participation grading category not found in period.",
    );
  }

  const students = (dataset.students as Array<Record<string, unknown>>) ?? [];
  const roster = students
    .map((s) => String(s.studentId ?? "").trim())
    .filter((id) => id.length > 0)
    .sort();

  const assessments: GradeItemJson[] = Array.isArray(dataset.assessments)
    ? (dataset.assessments as GradeItemJson[]).map((a) => ({...a}))
    : [];
  const scores: StudentScoreJson[] = Array.isArray(dataset.scores)
    ? (dataset.scores as StudentScoreJson[]).map((s) => ({...s}))
    : [];

  let participation: StoredParticipation;
  if (typeof dataset.participationJson === "string") {
    participation = JSON.parse(dataset.participationJson) as StoredParticipation;
    if (
      participation.version !== 1 ||
      participation.owner !== owner ||
      participation.class !== classId ||
      participation.period !== periodId
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Stored participation metadata mismatch.",
      );
    }
  } else {
    participation = {
      version: 1,
      owner,
      class: classId,
      period: periodId,
      revision: nextRevision - 1,
      category: categoryId,
      reserved: reservedDefaultIds,
      lessons: [],
      bindings: [],
    };
  }

  const decodedLedgers = participation.lessons.map(
    (raw) => JSON.parse(raw) as StoredLedger,
  );
  const existingIndex = decodedLedgers.findIndex(
    (l) => l.scope.occurrence === lessonId,
  );
  const existingLedger =
    existingIndex >= 0 ? decodedLedgers[existingIndex] : undefined;

  if (kind === "start") {
    if (existingLedger !== undefined) {
      throw new HttpsError(
        "failed-precondition",
        "Lesson participation has already been started.",
      );
    }
  } else {
    if (existingLedger === undefined || !sameScope(existingLedger.scope, scope)) {
      throw new HttpsError(
        "failed-precondition",
        "Start the lesson or select its exact saved identity first.",
      );
    }
  }

  let updatedLedger: StoredLedger;
  if (kind === "start") {
    updatedLedger = {
      version: 1,
      scope,
      students: roster,
      revision: 0,
      events: [],
    };
    decodedLedgers.push(updatedLedger);
  } else {
    const ledger = existingLedger as StoredLedger;
    const studentId = payload.studentId as string;
    if (!ledger.students.includes(studentId)) {
      throw new HttpsError(
        "invalid-argument",
        "Student is outside this lesson roster.",
      );
    }
    const newEvent: StoredEvent =
      kind === "deduct"
        ? {
            id: operationId,
            student: studentId,
            at,
            kind: "deduction",
            reason: payload.reason ?? null,
            points: DEFAULT_DEDUCTION_POINTS,
            note: null,
            target: null,
          }
        : kind === "correct"
          ? {
              id: operationId,
              student: studentId,
              at,
              kind: "overrideScore",
              reason: null,
              points: payload.score ?? null,
              note: payload.explanation ?? null,
              target: null,
            }
          : {
              id: operationId,
              student: studentId,
              at,
              kind: "undo",
              reason: null,
              points: null,
              note: null,
              target: payload.targetOperationId ?? null,
            };

    if (newEvent.kind === "undo") {
      const target = ledger.events.find((e) => e.id === newEvent.target);
      const alreadyUndone = ledger.events.some(
        (e) => e.kind === "undo" && e.target === newEvent.target,
      );
      if (
        !target ||
        target.student !== studentId ||
        target.kind === "undo" ||
        new Date(at).getTime() < new Date(target.at).getTime() ||
        alreadyUndone
      ) {
        throw new HttpsError(
          "failed-precondition",
          "Undo target missing, out of scope, or already undone.",
        );
      }
    }

    const dup = ledger.events.find((e) => e.id === operationId);
    if (dup) {
      throw new HttpsError(
        "already-exists",
        "Operation ID already exists in participation ledger.",
      );
    }

    updatedLedger = {
      ...ledger,
      revision: ledger.events.length + 1,
      events: [...ledger.events, newEvent],
    };
    decodedLedgers[existingIndex] = updatedLedger;
  }

  // Project ledger scores into the period's bound participation assessment.
  const lessonKey = scopeKey(scope);
  const existingBindingIdx = participation.bindings.findIndex(
    (b) => b.lesson === lessonKey,
  );
  let assessmentId: string;

  if (existingBindingIdx >= 0) {
    assessmentId = participation.bindings[existingBindingIdx].assessment;
  } else {
    const boundIds = new Set(participation.bindings.map((b) => b.assessment));
    const scoredItemIds = new Set(scores.map((s) => s.gradeItemId));
    const reservedCandidate = participation.reserved.find((id) => {
      const item = assessments.find((a) => a.gradeItemId === id);
      return (
        item !== undefined &&
        item.isActive === true &&
        item.categoryId === categoryId &&
        item.maxScore === 100 &&
        !boundIds.has(id) &&
        !scoredItemIds.has(id)
      );
    });
    if (reservedCandidate !== undefined) {
      assessmentId = reservedCandidate;
    } else {
      assessmentId = `participation:${lessonId}`;
      assessments.push({
        gradeItemId: assessmentId,
        classId,
        categoryId,
        name: `Participation ${participation.bindings.length + 1}`,
        maxScore: 100,
        isActive: true,
        createdAt: at,
        updatedAt: at,
      });
    }
  }

  const computedScores: Record<string, number> = {};
  for (const sid of updatedLedger.students) {
    computedScores[sid] = computeStudentScore(updatedLedger.events, sid);
  }

  const oldScoresByStudent = new Map<string, StudentScoreJson>();
  const retainedScores: StudentScoreJson[] = [];
  for (const s of scores) {
    if (s.gradeItemId === assessmentId) {
      oldScoresByStudent.set(s.studentId, s);
    } else {
      retainedScores.push(s);
    }
  }

  for (const sid of updatedLedger.students) {
    const val = computedScores[sid];
    const prior = oldScoresByStudent.get(sid);
    if (prior && prior.score === val) {
      retainedScores.push(prior);
    } else {
      retainedScores.push({
        studentId: sid,
        gradeItemId: assessmentId,
        score: val,
        createdAt: prior?.createdAt ?? at,
        updatedAt: at,
      });
    }
  }

  const nextBinding: StoredBinding = {
    lesson: lessonKey,
    assessment: assessmentId,
    revision: updatedLedger.revision,
    scores: computedScores,
  };
  const nextBindings = [...participation.bindings];
  if (existingBindingIdx >= 0) {
    nextBindings[existingBindingIdx] = nextBinding;
  } else {
    nextBindings.push(nextBinding);
  }

  const nextParticipation: StoredParticipation = {
    ...participation,
    revision: nextRevision,
    lessons: decodedLedgers.map((l) => JSON.stringify(l)),
    bindings: nextBindings,
  };

  return {
    ...dataset,
    schemaVersion: 2,
    participationJson: JSON.stringify(nextParticipation),
    assessments,
    scores: retainedScores,
  };
}

export const recordClassroomParticipation = onCall<RecordParticipationPayload>(
  {
    region: "us-central1",
    invoker: "public",
    timeoutSeconds: 30,
  },
  async (request): Promise<RecordParticipationResponse> => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in is required to record classroom participation.",
      );
    }

    const owner = request.auth.uid;
    const payload = validatePayload(request.data);
    const intentDigest = digest(payload);

    const db = getFirestore();
    const classDocRef = db
      .collection("users")
      .doc(owner)
      .collection("classes")
      .doc(payload.classId);
    const bookRef = db
      .collection("gradingPeriodBooks")
      .doc(owner)
      .collection("classes")
      .doc(payload.classId);
    const periodRef = bookRef.collection("periods").doc(payload.periodId);
    const receiptRef = bookRef
      .collection("participationReceipts")
      .doc(digest(payload.operationId));

    const result = await db.runTransaction<RecordParticipationResponse>(
      async (tx) => {
        const [classSnap, receiptSnap, bookSnap, periodSnap] = await Promise.all(
          [
            tx.get(classDocRef),
            tx.get(receiptRef),
            tx.get(bookRef),
            tx.get(periodRef),
          ],
        );

        const classroom = classSnap.data();
        if (
          !classSnap.exists ||
          classroom?.teacherId !== owner ||
          classroom?.classId !== payload.classId ||
          classroom?.isArchived === true
        ) {
          throw new HttpsError(
            "permission-denied",
            "Classroom is outside this account or archived.",
          );
        }

        const book = bookSnap.data();
        if (
          !bookSnap.exists ||
          book?.schemaVersion !== 1 ||
          book?.ownerId !== owner ||
          book?.classId !== payload.classId
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Grading period book is unavailable for this class.",
          );
        }

        const existingReceipt = receiptSnap.data() as
          | ParticipationReceipt
          | undefined;
        if (receiptSnap.exists && existingReceipt) {
          if (
            existingReceipt.operationId !== payload.operationId ||
            existingReceipt.periodId !== payload.periodId ||
            existingReceipt.intentDigest !== intentDigest ||
            existingReceipt.revision !== payload.expectedRevision + 1 ||
            (book.revision as number) < payload.expectedRevision + 1
          ) {
            throw new HttpsError(
              "aborted",
              "Participation receipt does not match the command.",
            );
          }
          return {receipt: existingReceipt, replayed: true};
        }

        if (
          book.revision !== payload.expectedRevision ||
          book.activePeriodId !== payload.periodId
        ) {
          throw new HttpsError(
            "aborted",
            "Stale participation period or revision. Reload and retry.",
          );
        }

        const period = periodSnap.data();
        if (
          !periodSnap.exists ||
          period?.ownerId !== owner ||
          period?.classId !== payload.classId ||
          period?.periodId !== payload.periodId ||
          period?.sealedAt !== null ||
          period?.policyVersion !== NATIVE_POLICY_VERSION ||
          typeof period?.datasetJson !== "string"
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Active native grading period is missing or sealed.",
          );
        }

        const nextRevision = payload.expectedRevision + 1;
        const currentDataset = JSON.parse(period.datasetJson) as Record<
          string,
          unknown
        >;
        const updatedDataset = applyParticipationTransition({
          owner,
          dataset: currentDataset,
          payload,
          nextRevision,
        });

        const nextPeriodData = {
          ...period,
          datasetJson: JSON.stringify(updatedDataset),
        };
        if (
          Buffer.byteLength(JSON.stringify(nextPeriodData), "utf8") >
          MAX_PERIOD_BYTES
        ) {
          throw new HttpsError(
            "resource-exhausted",
            "Period exceeds 600 KB storage limit.",
          );
        }

        const confirmed: ParticipationReceipt = {
          operationId: payload.operationId,
          intentDigest,
          periodId: payload.periodId,
          revision: nextRevision,
        };

        tx.set(bookRef, {
          schemaVersion: 1,
          ownerId: owner,
          classId: payload.classId,
          revision: nextRevision,
          activePeriodId: payload.periodId,
          periodIds: book.periodIds,
        });
        tx.set(periodRef, nextPeriodData);
        tx.set(bookRef.collection("operations").doc(String(nextRevision)), {
          ownerId: owner,
          classId: payload.classId,
          revision: nextRevision,
          fromPeriodId: payload.periodId,
          toPeriodId: payload.periodId,
        });
        tx.set(receiptRef, confirmed);

        return {receipt: confirmed, replayed: false};
      },
    );

    logger.info("Classroom participation recorded", {
      uid: owner,
      classId: payload.classId,
      periodId: payload.periodId,
      kind: payload.kind,
      revision: result.receipt.revision,
      replayed: result.replayed,
    });

    return result;
  },
);
