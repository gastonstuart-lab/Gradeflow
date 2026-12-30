import test from "node:test";
import assert from "node:assert/strict";
import {
  resolveBookingClassName,
  resolveStaffDisplayNames,
} from "../lib/equipment_pilot_admin_overview.js";

function makeFakeTx(docs) {
  return {
    async get(ref) {
      const data = docs.get(ref._path);
      return {
        exists: data !== undefined,
        data: () => data,
      };
    },
  };
}

function makeFakeRoot(schoolId) {
  return {
    id: schoolId,
    firestore: {
      collection(name) {
        return {
          doc(id) {
            return { _path: `${name}/${id}` };
          },
        };
      },
    },
    collection(name) {
      return {
        doc(id) {
          return { _path: `schools/${schoolId}/${name}/${id}` };
        },
      };
    },
  };
}

test("resolveStaffDisplayNames prefers staffDirectory, falls back to same-school communicationAccess, and ignores cross-school", async () => {
  const docs = new Map([
    ["schools/demo-school/staffDirectory/u-dir", { displayName: "Claire Lin" }],
    ["communicationAccess/u-acc", { schoolKey: "demo-school", displayName: "Sam Wu" }],
    ["communicationAccess/u-other", { schoolKey: "other-school", displayName: "Wrong School" }],
  ]);
  const map = await resolveStaffDisplayNames(
    makeFakeTx(docs),
    makeFakeRoot("demo-school"),
    ["u-dir", "u-acc", "u-other", "u-missing"],
  );
  assert.equal(map.get("u-dir"), "Claire Lin");
  assert.equal(map.get("u-acc"), "Sam Wu");
  assert.equal(map.has("u-other"), false);
  assert.equal(map.has("u-missing"), false);
});

test("resolveBookingClassName returns className or classLabel cleanly", () => {
  assert.equal(resolveBookingClassName({ className: "J2A Science" }), "J2A Science");
  assert.equal(resolveBookingClassName({ classLabel: "J3B History" }), "J3B History");
  assert.equal(resolveBookingClassName({}), undefined);
});
