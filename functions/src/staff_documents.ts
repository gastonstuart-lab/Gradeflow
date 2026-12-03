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
