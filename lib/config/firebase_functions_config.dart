/// Region for [chatDestinationAssistant].
/// Must match `functions/index.js` → `setGlobalOptions({ region: ... })`.
///
/// Not `us-central1` unless you deploy the function there — the callable URL
/// host is region-specific (`asia-northeast1-...` vs `us-central1-...`).
const kFirebaseFunctionsRegion = 'asia-northeast1';
