/**
 * Minimal server for Firebase App Hosting (Node buildpack).
 * Serves `public/` and maps `/destination/*` to `destination.html` (same as firebase.json hosting rewrites).
 */
const express = require("express");
const path = require("path");

const app = express();
const publicDir = path.join(__dirname, "public");
const port = Number(process.env.PORT) || 8080;

app.get(/^\/destination(?:\/.*)?$/, (_req, res) => {
  res.sendFile(path.join(publicDir, "destination.html"));
});

// Trip share links (new + backward compatibility)
app.get(/^\/trips?(?:\/.*)?$/, (_req, res) => {
  res.sendFile(path.join(publicDir, "trip.html"));
});
app.get(/^\/users(?:\/.*)?$/, (_req, res) => {
  res.sendFile(path.join(publicDir, "trip.html"));
});

app.use(express.static(publicDir));

app.listen(port, "0.0.0.0", () => {
  console.log(`listening on ${port}`);
});
