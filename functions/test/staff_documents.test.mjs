import test from "node:test";
import assert from "node:assert/strict";
import {HttpsError} from "firebase-functions/v2/https";
import {
  verifyStaffDocumentAuthorization,
  verifyStaffDocumentPublishRequest,
  MAX_INLINE_PDF_BYTES,
} from "../lib/staff_documents.js";

function validAccess(overrides = {}) {
  return {
    active: true,
    schoolKey: "demo-academy",
    role: "teacher",
    audienceIds: ["all-staff", "science-dept", "class-7b"],
    ...overrides,
  };
}

function validDoc(overrides = {}) {
  return {
    schoolKey: "demo-academy",
    audienceIds: ["science-dept"],
    fileName: "lab-safety-checklist.pdf",
    storagePath: "schools/demo-academy/sharedDocuments/doc-lab/lab-safety-checklist.pdf",
    ...overrides,
  };
}

test("authorizes active member with overlapping audience and valid storagePath", () => {
  const result = verifyStaffDocumentAuthorization({
    schoolKey: "demo-academy",
    docId: "doc-lab",
    accessExists: true,
    accessData: validAccess(),
    documentExists: true,
    documentData: validDoc(),
  });
  assert.equal(result.fileName, "lab-safety-checklist.pdf");
  assert.equal(
    result.storagePath,
    "schools/demo-academy/sharedDocuments/doc-lab/lab-safety-checklist.pdf",
  );
  assert.equal(result.contentType, "application/pdf");
});

test("denies immediately when access is revoked (active: false)", () => {
  assert.throws(
    () =>
      verifyStaffDocumentAuthorization({
        schoolKey: "demo-academy",
        docId: "doc-lab",
        accessExists: true,
        accessData: validAccess({active: false}),
        documentExists: true,
        documentData: validDoc(),
      }),
    (err) => err instanceof HttpsError && err.code === "permission-denied",
  );
});

test("denies cross-school access even with identical audienceId", () => {
  assert.throws(
    () =>
      verifyStaffDocumentAuthorization({
        schoolKey: "demo-academy",
        docId: "doc-lab",
        accessExists: true,
        accessData: validAccess({schoolKey: "other-school"}),
        documentExists: true,
        documentData: validDoc(),
      }),
    (err) => err instanceof HttpsError && err.code === "permission-denied",
  );
});

test("denies when teacher lacks document audience", () => {
  assert.throws(
    () =>
      verifyStaffDocumentAuthorization({
        schoolKey: "demo-academy",
        docId: "doc-lab",
        accessExists: true,
        accessData: validAccess({audienceIds: ["all-staff"]}),
        documentExists: true,
        documentData: validDoc({audienceIds: ["science-dept"]}),
      }),
    (err) => err instanceof HttpsError && err.code === "permission-denied",
  );
});

test("rejects tampered storagePath outside document prefix", () => {
  assert.throws(
    () =>
      verifyStaffDocumentAuthorization({
        schoolKey: "demo-academy",
        docId: "doc-lab",
        accessExists: true,
        accessData: validAccess(),
        documentExists: true,
        documentData: validDoc({
          storagePath: "schools/demo-academy/sharedDocuments/doc-other/../secret.pdf",
        }),
      }),
    (err) => err instanceof HttpsError && err.code === "failed-precondition",
  );
});

const SAMPLE_PDF_BASE64 = Buffer.from("%PDF-1.4\n1 0 obj\n<<>>\nendobj\n%%EOF\n", "ascii").toString("base64");

test("publish allows active admin to publish valid PDF to school audiences", () => {
  const result = verifyStaffDocumentPublishRequest({
    uid: "admin-1",
    accessExists: true,
    accessData: validAccess({role: "admin", displayName: "Alex Chen"}),
    payload: {
      schoolKey: "demo-academy",
      docId: "doc-policy-2026",
      title: "Lab Safety Handbook",
      summary: "Updated safety guidelines.",
      fileName: "lab-safety-2026.pdf",
      audienceIds: ["all-staff", "science-dept"],
      spaceIds: ["space-sci"],
      pdfBase64: SAMPLE_PDF_BASE64,
    },
  });
  assert.equal(result.storagePath, "schools/demo-academy/sharedDocuments/doc-policy-2026/lab-safety-2026.pdf");
  assert.equal(result.uploaderName, "Alex Chen");
  assert.equal(result.bytes.subarray(0, 5).toString("ascii"), "%PDF-");
});

test("publish enforces deptLead audience scope", () => {
  assert.throws(
    () =>
      verifyStaffDocumentPublishRequest({
        uid: "lead-1",
        accessExists: true,
        accessData: validAccess({
          role: "deptLead",
          audienceIds: ["all-staff", "science-dept"],
          canPublishAudiences: ["science-dept"],
        }),
        payload: {
          schoolKey: "demo-academy",
          docId: "doc-bad-scope",
          title: "All Staff Memo",
          fileName: "memo.pdf",
          audienceIds: ["all-staff"],
          pdfBase64: SAMPLE_PDF_BASE64,
        },
      }),
    (err) => err instanceof HttpsError && err.code === "permission-denied",
  );
});

test("publish denies teacher role", () => {
  assert.throws(
    () =>
      verifyStaffDocumentPublishRequest({
        uid: "teacher-1",
        accessExists: true,
        accessData: validAccess({role: "teacher"}),
        payload: {
          schoolKey: "demo-academy",
          docId: "doc-nope",
          title: "Unauthorized",
          fileName: "nope.pdf",
          audienceIds: ["science-dept"],
          pdfBase64: SAMPLE_PDF_BASE64,
        },
      }),
    (err) => err instanceof HttpsError && err.code === "permission-denied",
  );
});

test("publish rejects non-PDF bytes, path traversal, and oversize payload", () => {
  assert.throws(
    () =>
      verifyStaffDocumentPublishRequest({
        uid: "admin-1",
        accessExists: true,
        accessData: validAccess({role: "admin"}),
        payload: {
          schoolKey: "demo-academy",
          docId: "doc-fake-pdf",
          title: "Not a PDF",
          fileName: "fake.pdf",
          audienceIds: ["all-staff"],
          pdfBase64: Buffer.from("hello world", "utf8").toString("base64"),
        },
      }),
    (err) => err instanceof HttpsError && err.code === "invalid-argument",
  );
  assert.throws(
    () =>
      verifyStaffDocumentPublishRequest({
        uid: "admin-1",
        accessExists: true,
        accessData: validAccess({role: "admin"}),
        payload: {
          schoolKey: "demo-academy",
          docId: "doc-trav",
          title: "Traversal",
          fileName: "../evil.pdf",
          audienceIds: ["all-staff"],
          pdfBase64: SAMPLE_PDF_BASE64,
        },
      }),
    (err) => err instanceof HttpsError && err.code === "invalid-argument",
  );
  assert.throws(
    () =>
      verifyStaffDocumentPublishRequest({
        uid: "admin-1",
        accessExists: true,
        accessData: validAccess({role: "admin"}),
        payload: {
          schoolKey: "demo-academy",
          docId: "doc-big",
          title: "Too big",
          fileName: "huge.pdf",
          audienceIds: ["all-staff"],
          pdfBase64: Buffer.alloc(MAX_INLINE_PDF_BYTES + 1, 0x25).toString("base64"),
        },
      }),
    (err) => err instanceof HttpsError && err.code === "invalid-argument",
  );
});
