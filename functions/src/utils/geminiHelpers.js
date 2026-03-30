"use strict";

const logger = require("firebase-functions/logger");

/**
 * Enables Grounding with Google Search on supported models (e.g. gemini-2.5-flash).
 * REST JSON uses snake_case. @see https://ai.google.dev/gemini-api/docs/google-search
 */
const googleSearchGroundingTools = [{ google_search: {} }];

/**
 * Logs the full prompt sent to Gemini (debugging quality / latency).
 * @param {string} callableName
 * @param {string} branch e.g. destination_suggestions, chat, trip_save_advice
 * @param {string} prompt
 */
function logGeminiPrompt(callableName, branch, prompt) {
  const text = (prompt || "").toString();
  logger.info(`[gemini prompt] ${callableName} ${branch}`, {
    callableName,
    branch,
    promptLength: text.length,
    prompt: text,
  });
}

/** @param {object} result generateContent() return value */
function logGeminiGroundingIfAny(result, callableName, branch) {
  const gm = result?.response?.candidates?.[0]?.groundingMetadata;
  if (!gm || typeof gm !== "object") return;
  logger.info(`[gemini grounding] ${callableName} ${branch}`, {
    callableName,
    branch,
    webSearchQueries: gm.webSearchQueries,
    groundingChunksCount: Array.isArray(gm.groundingChunks)
      ? gm.groundingChunks.length
      : undefined,
  });
}

module.exports = {
  googleSearchGroundingTools,
  logGeminiPrompt,
  logGeminiGroundingIfAny,
};
