"use strict";

const { onCall, HttpsError } = require("firebase-functions/v2/https");
const logger = require("firebase-functions/logger");
const { GoogleGenerativeAI } = require("@google/generative-ai");

const { GEMINI_API_KEY } = require("./config");
const { safeJsonParse } = require("./utils/json");
const { filterOutKnownPlaces } = require("./utils/placeFilters");
const { enrichPlacesWithPhotos } = require("./utils/placesPhoto");
const {
  googleSearchGroundingTools,
  logGeminiPrompt,
  logGeminiGroundingIfAny,
} = require("./utils/geminiHelpers");

const chatDestinationAssistant = onCall(async (request) => {
  logger.info("chatDestinationAssistant invoked");
  if (request.auth?.uid) {
    logger.info("chatDestinationAssistant", { uid: request.auth.uid });
  } else {
    logger.warn(
      "chatDestinationAssistant: no request.auth (callable token missing?)"
    );
  }
  const requestType = (request.data?.requestType || "").toString().trim();
  const prompt = (request.data?.prompt || "").toString().trim();
  const currentLocation = (request.data?.currentLocation || "")
    .toString()
    .trim();
  const previousDestination = (request.data?.previousDestination || "")
    .toString()
    .trim();
  const transportMode = (request.data?.transportMode || "")
    .toString()
    .trim();
  const userPreference = (request.data?.userPreference || "")
    .toString()
    .trim();
  const knownStops = (request.data?.knownStops || "").toString().trim();
  if (!prompt) {
    throw new HttpsError("invalid-argument", "prompt is required");
  }

  const history = Array.isArray(request.data?.history)
    ? request.data.history
    : [];

  if (!GEMINI_API_KEY) {
    logger.warn("GEMINI_API_KEY is not set. Returning fallback response.");
    if (requestType === "destination_suggestions") {
      const names = [
        "Batu Caves",
        "Putrajaya",
        "Genting Highlands",
        "Kuala Selangor",
        "Melaka",
        "Port Dickson",
      ];
      return {
        header: "place",
        text: "",
        places: names.map((name) => ({
          name,
          description: "Set GEMINI_API_KEY for AI-generated descriptions.",
          routeFromPrevious: "",
        })),
        activities: [],
      };
    }
    return {
      header: "place",
      text:
        "## Destination ideas\n\n" +
        `Current location: **${currentLocation || "Unknown"}**\n\n` +
        "1. **Kamakura** - Easy weekend access, temples and cafes.\n" +
        "2. **Hakone** - Onsen + nature, good for a relaxing trip.\n" +
        "3. **Kanazawa** - Food + traditional streets and museums.\n\n" +
        "> Recommended destination: **Kamakura**\n\n" +
        "_Server fallback response (set GEMINI_API_KEY in functions env)._",
      places: [
        {
          name: "Kamakura",
          description: "Easy weekend access, temples and cafes.",
        },
        {
          name: "Hakone",
          description: "Onsen + nature, relaxing trip.",
        },
        {
          name: "Kanazawa",
          description: "Food, traditional streets and museums.",
        },
      ],
      activities: [],
    };
  }

  const genAI = new GoogleGenerativeAI(GEMINI_API_KEY);
  const jsonModel = genAI.getGenerativeModel({
    //Please do not change the model code
    model: "gemini-2.5-flash",
    tools: googleSearchGroundingTools,
    generationConfig: {
      temperature: 0.75,
    },
  });

  const toParts = (entry) => {
    const role = entry?.role === "assistant" ? "model" : "user";
    const text = (entry?.text || "").toString();
    return { role, parts: [{ text }] };
  };

  if (requestType === "destination_suggestions") {
    const fullPrompt = [
      "You are a friendly Malaysia travel assistant!",
      "Decide whether the user wants place suggestions or activity suggestions.",
      transportMode
        ? `The user will use ${transportMode}. Keep distance realistic by this transportation.`
        : "the user can use any transportation other than airplane",
      `The current destination is: ${previousDestination || currentLocation || "KL"}.`,
      userPreference
        ? `User request is : ${userPreference}.`
        : "suggest me a popular spot",
      knownStops ? `User plans to go to ${knownStops} next.` : "",
      "Return a JSON object ONLY with this shape:",
      '{"header":"place|activity","places":[{"name":"string","description":"string (1-2 short sentences)","routeFromPrevious":"string"}],"activities":[{"name":"string","description":"string (1-2 short sentences)","bestFor":"string","locationHint":"string"}]}',
      'Rules: if user is asking places/destinations, set header to "place" and fill places (3-5 items), keep activities empty.',
      'If user is asking things to do (e.g. fishing, scuba diving, hiking), set header to "activity" and fill with actually available service with price, service name(store name). Also keep places empty.',
      "Descriptions: use some emojis so the user will feel fun and also talk in the language used in user's request. Include important tips when relevant.",
      "You have Google Search grounding: use it when it helps (real place names, how to get there, rough times).",
    ]
      .filter(Boolean)
      .join("\n");

    logGeminiPrompt("chatDestinationAssistant", "destination_suggestions", fullPrompt);
    const result = await jsonModel.generateContent(fullPrompt);
    logGeminiGroundingIfAny(result, "chatDestinationAssistant", "destination_suggestions");
    const raw = result.response.text()?.trim();
    if (!raw) {
      throw new HttpsError("internal", "empty response from model");
    }
    let parsed;
    try {
      parsed = safeJsonParse(raw);
    } catch (e) {
      logger.error("destination_suggestions JSON parse failed", e);
      throw new HttpsError("internal", "invalid JSON from model");
    }
    const header = parsed?.header === "activity" ? "activity" : "place";
    const aiPlaces = Array.isArray(parsed?.places) ? parsed.places : [];
    const aiActivities = Array.isArray(parsed?.activities) ? parsed.activities : [];
    let places = [];
    if (header === "place") {
      const knownNames = [
        previousDestination,
        currentLocation,
        ...knownStops.split(",").map((s) => s.trim()).filter(Boolean),
      ];
      places = filterOutKnownPlaces(aiPlaces, knownNames);
      places = await enrichPlacesWithPhotos(places);
    }
    return {
      header,
      text: "",
      places,
      activities: header === "activity" ? aiActivities : [],
    };
  }

  const chatModel = genAI.getGenerativeModel({
    //dont change the model code
    model: "gemini-2.5-flash",
    tools: googleSearchGroundingTools,
    generationConfig: {
      temperature: 0.8,
    },
  });

  const chat = chatModel.startChat({
    history: history
      .filter((h) => h && typeof h === "object")
      .map(toParts),
  });

  const fullPrompt =
    "You are a concise travel assistant for weekend plans. " +
    "Respond with a JSON object ONLY:\n" +
    '{"text":"string (Markdown: intro + 3 bullet ideas + one line Recommended destination)","places":[{"name":"string","description":"string (one short sentence)"}]}\n' +
    "Include EXACTLY 3 items in places (distinct destinations). " +
    "Use real place names the user can search for.\n" +
    `Current location: ${currentLocation || "Unknown"}\n\n` +
    `User request: ${prompt}\n\n` +
    "You have Google Search grounding: search when it helps for real destinations or up-to-date tips. Keep JSON shape as specified.";

  logGeminiPrompt("chatDestinationAssistant", "chat", fullPrompt);
  const result = await chat.sendMessage(fullPrompt);
  logGeminiGroundingIfAny(result, "chatDestinationAssistant", "chat");
  const raw = result.response.text()?.trim();
  if (!raw) {
    throw new HttpsError("internal", "empty response from model");
  }
  let parsed;
  try {
    parsed = safeJsonParse(raw);
  } catch (e) {
    logger.error("chat JSON parse failed", e);
    throw new HttpsError("internal", "invalid JSON from model");
  }
  const text = (parsed.text || "").toString().trim();
  const aiPlaces = Array.isArray(parsed.places) ? parsed.places : [];
  let places = filterOutKnownPlaces(aiPlaces, [currentLocation]);
  places = await enrichPlacesWithPhotos(places);
  if (!text && (!places || !places.length)) {
    throw new HttpsError("internal", "empty structured response from model");
  }
  return { text, places };
});

module.exports = { chatDestinationAssistant };
