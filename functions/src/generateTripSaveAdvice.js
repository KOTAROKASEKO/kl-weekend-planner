"use strict";

const { onCall, HttpsError } = require("firebase-functions/v2/https");
const logger = require("firebase-functions/logger");
const { GoogleGenerativeAI } = require("@google/generative-ai");

const { GEMINI_API_KEY } = require("./config");
const { safeJsonParse } = require("./utils/json");
const {
  googleSearchGroundingTools,
  logGeminiPrompt,
  logGeminiGroundingIfAny,
} = require("./utils/geminiHelpers");

const generateTripSaveAdvice = onCall(async (request) => {
  logger.info("generateTripSaveAdvice invoked");
  if (request.auth?.uid) {
    logger.info("generateTripSaveAdvice", { uid: request.auth.uid });
  } else {
    logger.warn("generateTripSaveAdvice: no request.auth");
  }

  const stops = Array.isArray(request.data?.stops)
    ? request.data.stops
        .map((s) => (s || "").toString().trim())
        .filter(Boolean)
    : [];
  const transportModes = Array.isArray(request.data?.transportModes)
    ? request.data.transportModes
        .map((m) => (m || "").toString().trim())
        .filter(Boolean)
    : [];

  if (!stops.length) {
    throw new HttpsError("invalid-argument", "stops is required");
  }

  if (!GEMINI_API_KEY) {
    return {
      text:
        "## Trip memo\n\n" +
        "### Must bring\n" +
        "- Water bottle\n" +
        "- Light rain jacket\n" +
        "- Power bank\n\n" +
        "### Cautions\n" +
        "- Rain can start suddenly in Malaysia.\n" +
        "- In suburban areas, Grab wait time can be longer than expected.",
    };
  }

  const genAI = new GoogleGenerativeAI(GEMINI_API_KEY);
  const model = genAI.getGenerativeModel({
    model: "gemini-2.5-flash",
    tools: googleSearchGroundingTools,
    generationConfig: {
      temperature: 0.7,
      responseMimeType: "application/json",
    },
  });

  const prompt = [
    "You are a practical Malaysia weekend-trip risk and packing advisor.",
    `Trip stops: ${stops.join(" -> ")}.`,
    transportModes.length
      ? `Transport modes: ${transportModes.join(", ")}.`
      : "Transport modes: not specified.",
    "Return JSON only with shape:",
    '{"text":"string markdown"}',
    "Write concise markdown with these sections in Japanese:",
    "## 持ち物",
    "- 5-8 bullet points tailored to this trip",
    "## 注意点",
    "- 4-7 bullet points including weather risk and transport/Grab availability",
    "No preface and no extra keys.",
    "You have Google Search grounding: use search if it helps for seasonal weather or recent local notes; stay practical, not encyclopedic.",
  ].join("\n");

  logGeminiPrompt("generateTripSaveAdvice", "trip_save_advice", prompt);
  const result = await model.generateContent(prompt);
  logGeminiGroundingIfAny(result, "generateTripSaveAdvice", "trip_save_advice");
  const raw = result.response.text()?.trim();
  if (!raw) {
    throw new HttpsError("internal", "empty response from model");
  }
  let parsed;
  try {
    parsed = safeJsonParse(raw);
  } catch (e) {
    logger.error("generateTripSaveAdvice JSON parse failed", e);
    throw new HttpsError("internal", "invalid JSON from model");
  }
  const text = (parsed?.text || "").toString().trim();
  if (!text) {
    throw new HttpsError("internal", "empty structured response from model");
  }
  return { text };
});

module.exports = { generateTripSaveAdvice };
