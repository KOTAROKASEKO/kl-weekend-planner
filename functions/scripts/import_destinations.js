"use strict";

/**
 * Import repo-root destinations.json into Firestore `destinations/{objectID}`.
 * Bypasses the broken Firestore Importer extension (v1/v2 event mismatch).
 *
 * Prereq: Application Default Credentials with Firestore write access, e.g.:
 *   gcloud auth application-default login
 *   (or set GOOGLE_APPLICATION_CREDENTIALS to a service account JSON)
 *
 * Usage (from functions/):
 *   node scripts/import_destinations.js ../destinations.json
 */

const fs = require("fs");
const path = require("path");
const admin = require("firebase-admin");

const jsonPath = process.argv[2];
if (!jsonPath) {
  console.error("Usage: node scripts/import_destinations.js <destinations.json>");
  process.exit(1);
}

if (!admin.apps.length) {
  admin.initializeApp();
}

const db = admin.firestore();

/**
 * @param {Record<string, unknown>} raw
 * @returns {Record<string, unknown>}
 */
function normalizeForFirestore(raw) {
  const d = /** @type {Record<string, unknown>} */ (
    JSON.parse(JSON.stringify(raw))
  );
  const lm = d.lastmodified;
  if (
    lm &&
    typeof lm === "object" &&
    !Array.isArray(lm) &&
    typeof lm.value === "number"
  ) {
    d.lastmodified = lm.value;
  }
  return d;
}

/**
 * @param {Record<string, unknown>} item
 * @returns {string | null}
 */
function docIdFor(item) {
  if (item.objectID != null && String(item.objectID).trim() !== "") {
    return String(item.objectID).trim();
  }
  const p = item.path;
  if (typeof p === "string") {
    const seg = p.split("/").filter(Boolean).pop();
    if (seg) return seg;
  }
  return null;
}

async function main() {
  const abs = path.resolve(process.cwd(), jsonPath);
  const raw = JSON.parse(fs.readFileSync(abs, "utf8"));
  if (!Array.isArray(raw)) {
    throw new Error("JSON root must be an array of destination objects");
  }

  const COLLECTION = "destinations";
  const MAX_BATCH = 400;
  let batch = db.batch();
  let count = 0;
  let skipped = 0;

  for (const item of raw) {
    const id = docIdFor(item);
    if (!id) {
      skipped++;
      console.warn("skip (no objectID / path):", item.name ?? item);
      continue;
    }
    const ref = db.collection(COLLECTION).doc(id);
    batch.set(ref, normalizeForFirestore(item));
    count++;
    if (count % MAX_BATCH === 0) {
      await batch.commit();
      batch = db.batch();
      console.log(`committed… ${count} docs`);
    }
  }

  if (count % MAX_BATCH !== 0) {
    await batch.commit();
  }

  console.log(`Done. Wrote ${count} documents to ${COLLECTION}. Skipped ${skipped}.`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
