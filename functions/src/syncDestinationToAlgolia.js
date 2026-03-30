"use strict";

/**
 * Firestore `destinations/{docId}` → Algolia index sync (create / update / delete).
 *
 * Env (set in Firebase Console → Functions → your function → Environment variables,
 * or `firebase functions:secrets:set` / `.env` for emulators):
 *   ALGOLIA_APP_ID           — Application ID
 *   ALGOLIA_ADMIN_API_KEY    — Admin API Key (indexing ACL; never ship to the app)
 *   ALGOLIA_DESTINATIONS_INDEX — optional, default `destinations`
 *
 * Client-side search uses the Search-Only API Key; indexing must use Admin key here.
 */

const { onDocumentWritten } = require("firebase-functions/v2/firestore");
const logger = require("firebase-functions/logger");
const { algoliasearch } = require("algoliasearch");
const admin = require("firebase-admin");
const { Timestamp, GeoPoint } = require("firebase-admin/firestore");

if (!admin.apps.length) {
  admin.initializeApp();
}

const ALGOLIA_APP_ID = process.env.ALGOLIA_APP_ID || "";
const ALGOLIA_ADMIN_API_KEY = process.env.ALGOLIA_ADMIN_API_KEY || "";
const ALGOLIA_DESTINATIONS_INDEX =
  process.env.ALGOLIA_DESTINATIONS_INDEX || "destinations";

/**
 * Same rules as Flutter hitAccessibleWithoutCar / facet values: grab, publicTransportation, car.
 * @param {unknown} transportTags
 * @returns {string[]}
 */
function deriveAvailableTransportationFromTransportTags(transportTags) {
  if (!Array.isArray(transportTags)) return [];
  const text = transportTags.map((t) => String(t)).join(" ");
  const lower = text.toLowerCase();
  /** @type {Set<string>} */
  const modes = new Set();
  if (lower.includes("grab")) modes.add("grab");
  if (
    /電車|バス|MRT|LRT|KTM|monorail|公共交通/i.test(text) ||
    /\b(bus|train|transit)\b/i.test(lower)
  ) {
    modes.add("publicTransportation");
  }
  if (text.includes("車") || /\bcar\b/i.test(lower)) modes.add("car");
  return [...modes];
}

/**
 * @param {FirebaseFirestore.DocumentData | undefined} data
 * @returns {Record<string, unknown>}
 */
function firestoreDataToAlgoliaBody(data) {
  if (!data || typeof data !== "object") return {};

  const body = /** @type {Record<string, unknown>} */ ({});
  /** @type {{ lat: number, lng: number } | null} */
  let geolocFromField = null;

  for (const [key, val] of Object.entries(data)) {
    if (val === undefined) continue;

    if (val instanceof Timestamp) {
      body[key] = val.toDate().toISOString();
      continue;
    }
    if (val instanceof GeoPoint) {
      geolocFromField = { lat: val.latitude, lng: val.longitude };
      continue;
    }
    if (
      typeof val === "string" ||
      typeof val === "number" ||
      typeof val === "boolean"
    ) {
      body[key] = val;
      continue;
    }
    if (Array.isArray(val)) {
      body[key] = val.map((item) =>
        item instanceof Timestamp ? item.toDate().toISOString() : item,
      );
      continue;
    }
    if (val && typeof val === "object" && val.constructor === Object) {
      const nested = {};
      for (const [nk, nv] of Object.entries(val)) {
        if (nv instanceof Timestamp) nested[nk] = nv.toDate().toISOString();
        else if (
          typeof nv === "string" ||
          typeof nv === "number" ||
          typeof nv === "boolean"
        ) {
          nested[nk] = nv;
        }
      }
      if (Object.keys(nested).length) body[key] = nested;
      continue;
    }
    // Skip DocumentReference, FieldValue, deep custom types, etc.
  }

  const lat = data.latitude;
  const lng = data.longitude;
  if (typeof lat === "number" && typeof lng === "number") {
    body._geoloc = { lat, lng };
  } else if (geolocFromField) {
    body._geoloc = geolocFromField;
  }

  const existing = body.availableTransportation;
  if (
    (!Array.isArray(existing) || existing.length === 0) &&
    Array.isArray(data.transportTags)
  ) {
    const derived = deriveAvailableTransportationFromTransportTags(
      data.transportTags,
    );
    if (derived.length) body.availableTransportation = derived;
  }

  return body;
}

const syncDestinationToAlgolia = onDocumentWritten(
  {
    document: "destinations/{docId}",
    region: "asia-northeast1",
  },
  async (event) => {
    if (!ALGOLIA_APP_ID || !ALGOLIA_ADMIN_API_KEY) {
      logger.warn(
        "syncDestinationToAlgolia: set ALGOLIA_APP_ID and ALGOLIA_ADMIN_API_KEY on the function",
      );
      return;
    }

    const docId = event.params.docId;
    const client = algoliasearch(ALGOLIA_APP_ID, ALGOLIA_ADMIN_API_KEY);
    const indexName = ALGOLIA_DESTINATIONS_INDEX;

    try {
      if (!event.data.after.exists) {
        await client.deleteObject({ indexName, objectID: docId });
        logger.info("Algolia record deleted", { docId, indexName });
        return;
      }

      const data = event.data.after.data();
      const body = firestoreDataToAlgoliaBody(data);

      await client.addOrUpdateObject({
        indexName,
        objectID: docId,
        body,
      });
      logger.info("Algolia record upserted", { docId, indexName });
    } catch (err) {
      logger.error("syncDestinationToAlgolia failed", {
        docId,
        error: err?.message || String(err),
      });
      throw err;
    }
  },
);

module.exports = { syncDestinationToAlgolia };
