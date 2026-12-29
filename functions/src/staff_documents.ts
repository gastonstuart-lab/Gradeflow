import {getApps, initializeApp} from "firebase-admin/app";
import {getFirestore} from "firebase-admin/firestore";
import {getStorage} from "firebase-admin/storage";
import {logger} from "firebase-functions";
import {HttpsError, onCall} from "firebase-functions/v2/https";

if (getApps().length === 0) {
  initializeApp();
}

export const MAX_INLINE_PDF_BYTES = 6 * 1024 * 1024;
const ALLOWED_ROLES = new Set<string>(["admin", "deptLead", "teacher"]);

export interface StaffDocumentAuthRequest {
  schoolKey: string;
  docId: string;
}

export interface VerifiedStaffDocumentTarget {
  schoolKey: string;
  docId: string;
  storagePath: string;
  fileName: string;
  contentType: "application/pdf";
}

function isSafeSegment(value: unknown): value is string {
  if (typeof value !== "string") return false;
  const trimmed = value.trim();
  return (
    trimmed.length > 0 &&
    trimmed.length <= 160 &&
    !trimmed.includes("/") &&
    !trimmed.includes("\\") &&
    trimmed !== "." &&
    trimmed !== ".."
  );
}

function stringList(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value
    .filter((entry): entry is string => typeof entry === "string")
    .map((entry) => entry.trim())
    .filter((entry) => entry.length > 0);
}

export function verifyStaffDocumentAuthorization(params: {
  schoolKey: unknown;
  docId: unknown;
  accessExists: boolean;
  accessData: Record<string, unknown> | undefined;
  documentExists: boolean;
  documentData: Record<string, unknown> | undefined;
}): VerifiedStaffDocumentTarget {
  if (!isSafeSegment(params.schoolKey) || !isSafeSegment(params.docId)) {
    throw new HttpsError(
      "invalid-argument",
      "A valid schoolKey and docId are required.",
    );
  }
  const schoolKey = params.schoolKey.trim();
  const docId = params.docId.trim();

  const access = params.accessData;
  if (
    !params.accessExists ||
    !access ||
    access.active !== true ||
    access.schoolKey !== schoolKey ||
    !ALLOWED_ROLES.has(String(access.role ?? ""))
  ) {
    throw new HttpsError(
      "permission-denied",
      "Active school staff access is required for this document.",
    );
  }

  const userAudiences = new Set<string>(stringList(access.audienceIds));
  if (userAudiences.size === 0) {
    throw new HttpsError(
      "permission-denied",
      "Your account has no active audience memberships.",
    );
  }

  const docData = params.documentData;
  if (!params.documentExists || !docData) {
    throw new HttpsError("not-found", "Staff document metadata not found.");
  }

  if (
    typeof docData.schoolKey === "string" &&
    docData.schoolKey.trim() !== schoolKey
  ) {
    throw new HttpsError(
      "permission-denied",
      "Document belongs to a different school.",
    );
  }

  const docAudiences = stringList(docData.audienceIds);
  const authorized = docAudiences.some((aud) => userAudiences.has(aud));
  if (!authorized) {
    throw new HttpsError(
      "permission-denied",
      "You are not authorized to access this staff document.",
    );
  }

  const storagePathRaw =
    typeof docData.storagePath === "string" ? docData.storagePath.trim() : "";
  const expectedPrefix = `schools/${schoolKey}/sharedDocuments/${docId}/`;
  if (
    !storagePathRaw.startsWith(expectedPrefix) ||
    storagePathRaw.includes("..") ||
    storagePathRaw.includes("\\")
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Document storagePath fails integrity verification.",
    );
  }

  const rawFileName =
    typeof docData.fileName === "string" && docData.fileName.trim().length > 0
      ? docData.fileName.trim()
      : storagePathRaw.slice(expectedPrefix.length);

  return {
    schoolKey,
    docId,
    storagePath: storagePathRaw,
    fileName: rawFileName.length > 0 ? rawFileName : `${docId}.pdf`,
    contentType: "application/pdf",
  };
}

export const getAuthorizedStaffDocumentPdf = onCall(
  {cors: true, region: "us-central1"},
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in before loading a shared staff document.",
      );
    }

    const rawData =
      typeof request.data === "object" && request.data !== null
        ? (request.data as Record<string, unknown>)
        : {};

    const db = getFirestore();
    const rawSchoolKey = rawData.schoolKey;
    const rawDocId = rawData.docId;

    if (!isSafeSegment(rawSchoolKey) || !isSafeSegment(rawDocId)) {
      throw new HttpsError(
        "invalid-argument",
        "A valid schoolKey and docId are required.",
      );
    }
    const schoolKey = rawSchoolKey.trim();
    const docId = rawDocId.trim();

    const [accessSnap, docSnap] = await Promise.all([
      db.collection("communicationAccess").doc(uid).get(),
      db
        .collection("schools")
        .doc(schoolKey)
        .collection("sharedDocuments")
        .doc(docId)
        .get(),
    ]);

    const verified = verifyStaffDocumentAuthorization({
      schoolKey,
      docId,
      accessExists: accessSnap.exists,
      accessData: accessSnap.data() as Record<string, unknown> | undefined,
      documentExists: docSnap.exists,
      documentData: docSnap.data() as Record<string, unknown> | undefined,
    });

    const bucket = getStorage().bucket();
    const file = bucket.file(verified.storagePath);
    const [exists] = await file.exists();
    if (!exists) {
      throw new HttpsError(
        "not-found",
        "The authorized PDF file is not available in storage.",
      );
    }

    const [metadata] = await file.getMetadata();
    const declaredSize = Number(metadata?.size ?? 0);
    if (Number.isFinite(declaredSize) && declaredSize > MAX_INLINE_PDF_BYTES) {
      throw new HttpsError(
        "failed-precondition",
        "PDF exceeds 6 MB inline delivery limit.",
      );
    }

    const [bytes] = await file.download();
    if (bytes.length === 0 || bytes.length > MAX_INLINE_PDF_BYTES) {
      throw new HttpsError(
        "failed-precondition",
        "PDF file is empty or exceeds the 6 MB delivery limit.",
      );
    }

    logger.info("Served authorized staff PDF", {
      uid,
      schoolKey: verified.schoolKey,
      docId: verified.docId,
      byteLength: bytes.length,
    });

    return {
      schoolKey: verified.schoolKey,
      docId: verified.docId,
      fileName: verified.fileName,
      contentType: verified.contentType,
      byteLength: bytes.length,
      base64Bytes: bytes.toString("base64"),
    };
  },
);

export interface VerifiedStaffDocumentPublish {
  schoolKey: string;
  docId: string;
  title: string;
  summary: string;
  fileName: string;
  storagePath: string;
  audienceIds: string[];
  spaceIds: string[];
  classIds: string[];
  bytes: Buffer;
  uploaderName: string;
}

const PDF_MAGIC = Buffer.from("%PDF-", "ascii");

function safePdfFileName(raw: unknown): string {
  if (typeof raw !== "string") return "";
  const trimmed = raw.trim();
  if (
    trimmed.length === 0 ||
    trimmed.length > 160 ||
    trimmed.includes("/") ||
    trimmed.includes("\\") ||
    trimmed.includes("..")
  ) {
    return "";
  }
  const lower = trimmed.toLowerCase();
  if (!lower.endsWith(".pdf")) return "";
  return trimmed;
}

/**
 * Pure server-side validator for `publishStaffDocumentPdf`.
 * Exported for unit testing without Firebase Admin.
 */
export function verifyStaffDocumentPublishRequest(params: {
  uid: string;
  accessExists: boolean;
  accessData: Record<string, unknown> | undefined;
  payload: Record<string, unknown>;
}): VerifiedStaffDocumentPublish {
  const payload = params.payload;
  const rawSchoolKey = payload.schoolKey;
  const rawDocId = payload.docId;
  if (!isSafeSegment(rawSchoolKey) || !isSafeSegment(rawDocId)) {
    throw new HttpsError(
      "invalid-argument",
      "A valid schoolKey and docId are required.",
    );
  }
  const schoolKey = rawSchoolKey.trim();
  const docId = rawDocId.trim();

  const access = params.accessData;
  const role = String(access?.role ?? "");
  if (
    !params.accessExists ||
    !access ||
    access.active !== true ||
    access.schoolKey !== schoolKey ||
    (role !== "admin" && role !== "deptLead")
  ) {
    throw new HttpsError(
      "permission-denied",
      "Only active school admins or department leads may publish shared PDFs.",
    );
  }

  const title =
    typeof payload.title === "string" ? payload.title.trim() : "";
  if (title.length === 0 || title.length > 160) {
    throw new HttpsError(
      "invalid-argument",
      "Document title must be between 1 and 160 characters.",
    );
  }

  const summary =
    typeof payload.summary === "string" ? payload.summary.trim() : "";
  if (summary.length > 600) {
    throw new HttpsError(
      "invalid-argument",
      "Document summary must be 600 characters or fewer.",
    );
  }

  const fileName = safePdfFileName(payload.fileName);
  if (!fileName) {
    throw new HttpsError(
      "invalid-argument",
      "A safe .pdf fileName is required.",
    );
  }

  const audienceIds = [...new Set(stringList(payload.audienceIds))];
  if (audienceIds.length === 0 || audienceIds.length > 20) {
    throw new HttpsError(
      "invalid-argument",
      "Select at least one valid audience group.",
    );
  }
  for (const aud of audienceIds) {
    if (!isSafeSegment(aud)) {
      throw new HttpsError("invalid-argument", "Invalid audience identifier.");
    }
  }
  if (role === "deptLead") {
    const allowedAudiences = new Set<string>(stringList(access.audienceIds));
    const canPublish = stringList(access.canPublishAudiences);
    const scopeSet =
      canPublish.length > 0 ? new Set<string>(canPublish) : allowedAudiences;
    if (audienceIds.some((aud) => !scopeSet.has(aud))) {
      throw new HttpsError(
        "permission-denied",
        "Department leads may only publish to their assigned audiences.",
      );
    }
  }

  const spaceIds = [...new Set(stringList(payload.spaceIds))]
    .filter((s) => isSafeSegment(s))
    .slice(0, 20);
  const classIds = [...new Set(stringList(payload.classIds))]
    .filter((c) => isSafeSegment(c))
    .slice(0, 20);

  const rawBase64 =
    typeof payload.pdfBase64 === "string" ? payload.pdfBase64.trim() : "";
  if (!rawBase64) {
    throw new HttpsError("invalid-argument", "PDF file bytes are required.");
  }
  const bytes = Buffer.from(rawBase64, "base64");
  if (bytes.length === 0 || bytes.length > MAX_INLINE_PDF_BYTES) {
    throw new HttpsError(
      "invalid-argument",
      "PDF file must be non-empty and 6 MB or smaller.",
    );
  }
  if (
    bytes.length < PDF_MAGIC.length ||
    !bytes.subarray(0, PDF_MAGIC.length).equals(PDF_MAGIC)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Uploaded file is not a valid PDF document (%PDF- header missing).",
    );
  }

  const uploaderName =
    typeof access.displayName === "string" &&
    access.displayName.trim().length > 0
      ? access.displayName.trim()
      : params.uid;

  return {
    schoolKey,
    docId,
    title,
    summary,
    fileName,
    storagePath: `schools/${schoolKey}/sharedDocuments/${docId}/${fileName}`,
    audienceIds,
    spaceIds,
    classIds,
    bytes,
    uploaderName,
  };
}

export const publishStaffDocumentPdf = onCall(
  {cors: true, region: "us-central1"},
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in before publishing a shared staff document.",
      );
    }

    const payload =
      typeof request.data === "object" && request.data !== null
        ? (request.data as Record<string, unknown>)
        : {};

    const db = getFirestore();
    const accessSnap = await db.collection("communicationAccess").doc(uid).get();
    const verified = verifyStaffDocumentPublishRequest({
      uid,
      accessExists: accessSnap.exists,
      accessData: accessSnap.data() as Record<string, unknown> | undefined,
      payload,
    });

    const bucket = getStorage().bucket();
    const file = bucket.file(verified.storagePath);
    await file.save(verified.bytes, {
      contentType: "application/pdf",
      resumable: false,
      metadata: {
        contentType: "application/pdf",
        metadata: {
          schoolKey: verified.schoolKey,
          docId: verified.docId,
          uploadedByUid: uid,
        },
      },
    });

    const nowIso = new Date().toISOString();
    const docRef = db
      .collection("schools")
      .doc(verified.schoolKey)
      .collection("sharedDocuments")
      .doc(verified.docId);

    const existing = await docRef.get();
    await docRef.set(
      {
        schoolKey: verified.schoolKey,
        docId: verified.docId,
        displayTitle: verified.title,
        title: verified.title,
        rawFileName: verified.fileName,
        fileName: verified.fileName,
        summaryText: verified.summary,
        summary: verified.summary,
        versionLabel: existing.exists
          ? String(existing.data()?.versionLabel ?? "v1")
          : "v1",
        pageCount: existing.exists
          ? Number(existing.data()?.pageCount ?? 1)
          : 1,
        storagePath: verified.storagePath,
        audienceIds: verified.audienceIds,
        spaceIds: verified.spaceIds,
        classIds: verified.classIds,
        uploadedByUid: uid,
        uploadedByName: verified.uploaderName,
        fileSizeBytes: verified.bytes.length,
        byteSize: verified.bytes.length,
        updatedAt: nowIso,
        ...(existing.exists ? {} : {createdAt: nowIso}),
      },
      {merge: true},
    );

    logger.info("Published authorized staff PDF", {
      uid,
      schoolKey: verified.schoolKey,
      docId: verified.docId,
      byteLength: verified.bytes.length,
    });

    return {
      ok: true,
      schoolKey: verified.schoolKey,
      docId: verified.docId,
      title: verified.title,
      fileName: verified.fileName,
      storagePath: verified.storagePath,
      byteSize: verified.bytes.length,
      uploadedByUid: uid,
      uploadedByName: verified.uploaderName,
      updatedAt: nowIso,
    };
  },
);
