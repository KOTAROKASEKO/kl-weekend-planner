"use strict";

function safeJsonParse(text) {
  let t = text.trim();
  if (t.startsWith("```")) {
    const firstNl = t.indexOf("\n");
    const lastFence = t.lastIndexOf("```");
    if (firstNl !== -1 && lastFence > firstNl) {
      t = t.slice(firstNl + 1, lastFence).trim();
    }
  }
  try {
    return JSON.parse(t);
  } catch (e) {
    const start = t.indexOf("{");
    const end = t.lastIndexOf("}");
    if (start !== -1 && end > start) {
      return JSON.parse(t.slice(start, end + 1));
    }
    throw e;
  }
}

module.exports = { safeJsonParse };