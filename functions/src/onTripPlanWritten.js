"use strict";

const { onDocumentWritten } = require("firebase-functions/v2/firestore");
const logger = require("firebase-functions/logger");
const { GoogleGenerativeAI } = require("@google/generative-ai");
const admin = require("firebase-admin");

const { GEMINI_API_KEY } = require("./config");
const { safeJsonParse } = require("./utils/json");
const {
  googleSearchGroundingTools,
  logGeminiPrompt,
  logGeminiGroundingIfAny,
} = require("./utils/geminiHelpers");

if (!admin.apps.length) {
  admin.initializeApp();
}

const USERS = "users";
const TRIPS = "trips";

function tripPlanFingerprint(data) {
  if (!data) return null;
  return JSON.stringify({
    stops: data.stops ?? [],
    legModes: data.legModes ?? [],
    legLeaveAt24h: data.legLeaveAt24h ?? [],
    title: data.title ?? "",
    subtitle: data.subtitle ?? "",
  });
}

function shouldRegeneratePlanFeedback(event) {
  const before = event.data.before.exists ? event.data.before.data() : null;
  const after = event.data.after.exists ? event.data.after.data() : null;
  if (!after) return false;
  return tripPlanFingerprint(before) !== tripPlanFingerprint(after);
}

function stopsFromData(data) {
  const raw = data?.stops;
  if (!Array.isArray(raw)) return [];
  return raw.map((s) => (s || "").toString().trim()).filter(Boolean);
}

function transportModesFromData(data) {
  const raw = data?.legModes;
  if (!Array.isArray(raw)) return [];
  return raw.map((m) => (m || "").toString().trim()).filter(Boolean);
}

async function generatePlanFeedbackText(stops, transportModes) {
  if (!GEMINI_API_KEY) {
    return (
      "Example: you might reach the trailhead by Grab, but getting a Grab back " +
      "from deep forest can be unreliable—plan a fixed return time or book a driver. " +
      "Also pack insect repellent if you are stopping near jungle or water."
    );
  }

  const genAI = new GoogleGenerativeAI(GEMINI_API_KEY);
  const model = genAI.getGenerativeModel({
    model: "gemini-2.5-flash",
    tools: googleSearchGroundingTools,
    generationConfig: {
      temperature: 0.85,
    },
  });

  const prompt = [
    "You give short, practical travel feedback for a Malaysia (or nearby) weekend trip.",
    "Sound like a friend texting: casual English, 2–4 sentences max.",
    "Mention real-world issues when relevant, for example:",
    "- One-way transport works but return is hard (Grab in remote/forest areas, last bus times).",
    "- Bugs, mosquitos, heat, rain, crowds, or that a place is not ideal for chilling.",
    "Do not repeat the full itinerary as a list. No markdown. No bullet points.",
    "Return JSON only: {\"text\":\"...\"}",
    `Stops in order: ${stops.join(" -> ") || "(none)"}.`,
    transportModes.length
      ? `Transport per leg (same order as legs between stops): ${transportModes.join(", ")}.`
      : "Transport not specified.",
    "You have Google Search grounding: search if it helps for a specific stop or route caveat; keep the reply short.",
  ].join("\n");

  logGeminiPrompt("onTripPlanWritten", "plan_feedback", prompt);
  const result = await model.generateContent(prompt);
  logGeminiGroundingIfAny(result, "onTripPlanWritten", "plan_feedback");
  const raw = result.response.text()?.trim();
  if (!raw) {
    throw new Error("empty model response");
  }
  const parsed = safeJsonParse(raw);
  const text = (parsed?.text || "").toString().trim();
  if (!text) {
    throw new Error("empty text in JSON");
  }
  return text;
}

/** Runs when a trip doc in `users/{uid}/trips/{tripId}` is created/updated. */
const onTripPlanWritten = onDocumentWritten(
  {
    document: `${USERS}/{uid}/${TRIPS}/{tripId}`,
    region: "asia-northeast1",
  },
  async (event) => {
    if (!shouldRegeneratePlanFeedback(event)) {
      return;
    }

    const uid = event.params.uid;
    const tripId = event.params.tripId;
    const after = event.data.after.exists ? event.data.after.data() : null;
    if (!after) return;

    const stops = stopsFromData(after);
    if (!stops.length) {
      logger.info("onTripPlanWritten: no stops, skip", { uid, tripId });
      return;
    }

    const transportModes = transportModesFromData(after);

    try {
      const text = await generatePlanFeedbackText(stops, transportModes);
      await admin
        .firestore()
        .collection(USERS)
        .doc(uid)
        .collection(TRIPS)
        .doc(tripId)
        .update({
        planFeedback: text,
        planFeedbackAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      logger.info("onTripPlanWritten: planFeedback written", { uid, tripId });
    } catch (e) {
      logger.error("onTripPlanWritten failed", { uid, tripId, err: e });
    }
  }
);

module.exports = { onTripPlanWritten };
