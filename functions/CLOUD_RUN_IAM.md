# Region vs URL (`us-central1` vs `asia-northeast1`)

Firebase callables use a **region-specific** host:

- `https://us-central1-PROJECT.cloudfunctions.net/chatDestinationAssistant`
- `https://asia-northeast1-PROJECT.cloudfunctions.net/chatDestinationAssistant`

Those are **not** the same deployment. This app uses **`asia-northeast1`** (see `setGlobalOptions` in `index.js` and `kFirebaseFunctionsRegion` in Flutter).  
If you open or test the **`us-central1`** URL, you may hit nothing, an old revision, or different IAM — ignore that URL unless you deploy there.

---

# Cloud Run “request was not authenticated” (callable / gen-2)

Gen-2 Firebase Functions run on **Cloud Run**. The URL must allow invocations from the Firebase client. This repo sets:

```js
setGlobalOptions({ invoker: "public", region: "asia-northeast1", ... });
```

**Redeploy** so IAM updates:

```bash
firebase deploy --only functions
```

If logs still say *Either allow unauthenticated invocations or set the proper Authorization header*, apply IAM manually (replace `PROJECT_ID` and confirm `SERVICE_NAME` from the list):

```bash
gcloud config set project PROJECT_ID
gcloud run services list --region=asia-northeast1
```

Then (example — your **SERVICE** name may differ, e.g. `chatdestinationassistant`):

```bash
gcloud run services add-iam-policy-binding SERVICE_NAME \
  --region=asia-northeast1 \
  --member="allUsers" \
  --role="roles/run.invoker"
```

`invoker: "public"` is the same as granting **Cloud Run → Invoker** to **allUsers**. Your function code can still require `request.auth` for Firebase-signed-in users only.

---

## HTTP 401: “The request was not authorized to invoke this service”

This is **Cloud Run IAM**, not your Node handler. The Firebase client reaches the **Cloud Run** URL behind the callable; if **Invoker** is not allowed for anonymous/public callers, Cloud Run returns **401** before your code runs (so **no** `chatDestinationAssistant invoked` log).

### Flutter / `firebase_functions` shows `unauthenticated`

If debug logs show a **Firebase `uid`** right before the failure, sign-in is fine. The client often maps **Cloud Run HTTP 401** (missing Invoker) to **`FirebaseFunctionsException` code `unauthenticated`**, which is easy to confuse with “not signed in.” Fix IAM as below.

### Fix A — Google Cloud Console (fastest)

1. Open **Google Cloud Console** → **Cloud Run** (not only Firebase → Functions).
2. Region: **`asia-northeast1`** (must match `setGlobalOptions` in `index.js`).
3. Click the service whose name matches your function (often like **`chatdestinationassistant`** or contains **`chatDestinationAssistant`** — **exact name varies**).
4. **Security** (or **Permissions**) → ensure **“Allow unauthenticated invocations”** is **ON**,  
   **or** **Permissions** → **Grant access** → Principal: **`allUsers`** → Role: **Cloud Run Invoker** (`roles/run.invoker`).

### Fix B — `gcloud` (same as above)

```bash
gcloud config set project ichinoyu   # your Firebase / GCP project id

gcloud run services list --region=asia-northeast1
# Note the SERVICE_NAME for your callable (see Cloud Run UI if unsure)

gcloud run services add-iam-policy-binding SERVICE_NAME \
  --region=asia-northeast1 \
  --member="allUsers" \
  --role="roles/run.invoker"
```

Then redeploy the app and try the callable again.

### If `allUsers` is blocked

Some **organization policies** forbid public Cloud Run invokers. Then either:

- Ask an org admin to allow it for this project, **or**
- Use a **VPC / internal** pattern (advanced) — not typical for Firebase callables.

After IAM is fixed, **`firebase deploy --only functions`** is still recommended so `invoker: "public"` in code stays in sync with Cloud Run.

---

## “Function is not called” (no logs in Firebase / Cloud Logging)

1. **Flutter console** (debug): look for lines starting with `[chatDestinationAssistant]` — you should see `project=… region=asia-northeast1`, then `uid=…`, then `response received` or `call failed: …`.
2. **Google Cloud Console → Logging** (or Firebase → Functions → `chatDestinationAssistant` → Logs): search for **`chatDestinationAssistant invoked`**.  
   - If this line **never** appears, the request is not reaching the function (wrong region/project, network, client error before HTTP, or callable not deployed).  
   - If it **does** appear, the handler ran — any issue is after that (Gemini, etc.).
3. Confirm **Blaze** billing if your project requires it for Cloud Functions.
4. Redeploy: `firebase deploy --only functions`
