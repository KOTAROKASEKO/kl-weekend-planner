"use strict";

const logger = require("firebase-functions/logger");

const PLACES_BASE = "https://maps.googleapis.com/maps/api/place";

/**
 * @param {string} url
 * @returns {Promise<object>}
 */
async function fetchJson(url) {
  const res = await fetch(url, { method: "GET" });
  if (!res.ok) {
    throw new Error(`Places HTTP ${res.status}`);
  }
  return res.json();
}

/**
 * Find a photo URL for a place name (Malaysia bias, then unrestricted).
 * @param {string} name
 * @param {string} apiKey
 * @returns {Promise<string|null>}
 */
async function findPhotoUrlForPlaceName(name, apiKey) {
  const q = (name || "").trim();
  if (!q || !apiKey) return null;

  const input = encodeURIComponent(q);
  const tryUrls = [
    `${PLACES_BASE}/findplacefromtext/json?input=${input}&inputtype=textquery&fields=photos,place_id&components=country:my&key=${apiKey}`,
    `${PLACES_BASE}/findplacefromtext/json?input=${input}&inputtype=textquery&fields=photos,place_id&key=${apiKey}`,
  ];

  for (const url of tryUrls) {
    try {
      const data = await fetchJson(url);
      const status = data?.status;
      if (status && status !== "OK" && status !== "ZERO_RESULTS") {
        logger.warn("placesPhoto findplace status", { status, name: q });
      }
      const cand = data?.candidates?.[0];
      const ref = cand?.photos?.[0]?.photo_reference;
      if (ref) {
        return `${PLACES_BASE}/photo?maxwidth=1200&photo_reference=${encodeURIComponent(ref)}&key=${apiKey}`;
      }
    } catch (e) {
      logger.warn("placesPhoto findplace failed", { name: q, err: e.message });
    }
  }
  return null;
}

/**
 * Adds `photoUrl` to each place object when Google Places returns a photo.
 * Requires `GOOGLE_MAPS_API_KEY` with Places API enabled.
 *
 * @param {Array<{name:string, description?:string, routeFromPrevious?:string}>} places
 * @returns {Promise<Array<object>>}
 */
async function enrichPlacesWithPhotos(places) {
  const key = process.env.GOOGLE_MAPS_API_KEY || "";
  if (!key || !Array.isArray(places) || places.length === 0) {
    return places;
  }

  const enriched = await Promise.all(
    places.map(async (p) => {
      const base = {
        name: p.name,
        description: p.description || "",
        routeFromPrevious: p.routeFromPrevious || "",
      };
      try {
        const photoUrl = await findPhotoUrlForPlaceName(p.name, key);
        if (photoUrl) {
          return { ...base, photoUrl };
        }
      } catch (e) {
        logger.warn("placesPhoto enrich row failed", {
          name: p.name,
          err: e.message,
        });
      }
      return base;
    }),
  );

  return enriched;
}

module.exports = {
  enrichPlacesWithPhotos,
  findPhotoUrlForPlaceName,
};
