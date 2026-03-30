"use strict";

// Global options (region, etc.) — load before exporting functions.
require("./src/config");

const { chatDestinationAssistant } = require("./src/chatDestinationAssistant");
const { generateTripSaveAdvice } = require("./src/generateTripSaveAdvice");
const { onTripPlanWritten } = require("./src/onTripPlanWritten");
const { syncDestinationToAlgolia } = require("./src/syncDestinationToAlgolia");

exports.chatDestinationAssistant = chatDestinationAssistant;
exports.generateTripSaveAdvice = generateTripSaveAdvice;
exports.onTripPlanWritten = onTripPlanWritten;
exports.syncDestinationToAlgolia = syncDestinationToAlgolia;
