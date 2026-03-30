"use strict";

function normalizePlaceName(name) {
  return (name || "")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s]/gu, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function isSamePlaceName(a, b) {
  const na = normalizePlaceName(a);
  const nb = normalizePlaceName(b);
  if (!na || !nb) return false;
  if (na === nb) return true;
  if (na.length >= 6 && nb.length >= 6) return na.includes(nb) || nb.includes(na);
  return false;
}

function filterOutKnownPlaces(places, knownNames) {
  return (places || [])
    .map((p) => ({
      name: (p?.name || "").toString().trim(),
      description: (p?.description || "").toString().trim(),
      routeFromPrevious: (p?.routeFromPrevious || "").toString().trim(),
    }))
    .filter((p) => p.name)
    .filter((p) => !knownNames.some((k) => isSamePlaceName(p.name, k)));
}

module.exports = {
  normalizePlaceName,
  isSamePlaceName,
  filterOutKnownPlaces,
};
