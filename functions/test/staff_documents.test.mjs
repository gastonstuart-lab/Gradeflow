import test from "node:test";
import assert from "node:assert/strict";
import {HttpsError} from "firebase-functions/v2/https";
import {verifyStaffDocumentAuthorization} from "../lib/staff_documents.js";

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
