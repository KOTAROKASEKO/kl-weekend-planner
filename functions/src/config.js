"use strict";

const { setGlobalOptions } = require("firebase-functions/v2");

const GEMINI_API_KEY = process.env.GEMINI_API_KEY || "";
/** Places API (Find Place + Photo); optional — used to attach `photoUrl` to AI suggestions. */
const GOOGLE_MAPS_API_KEY = process.env.GOOGLE_MAPS_API_KEY || "";

setGlobalOptions({
  region: "asia-northeast1",
  invoker: "public",
  enforceAppCheck: false,
});

module.exports = { GEMINI_API_KEY, GOOGLE_MAPS_API_KEY };
