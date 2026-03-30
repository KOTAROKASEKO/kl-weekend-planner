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
  return JSON.parse(t);
}

module.exports = { safeJsonParse };