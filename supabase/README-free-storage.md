# Free storage migration (staging branch)

This branch prepares a private Supabase Storage integration for member audio. It does not alter the deployed app or the `main` branch.

## Supabase project configuration

- Project URL: `https://tyinmtjdioegzrqywjrw.supabase.co`
- Private bucket: `member-audio`
- Edge Function: `member-audio`
- Configure these Edge Function secrets in the Supabase Dashboard:
  - `SERVICE_ROLE_KEY` — the project's newly rotated secret/service-role key; never put it in Flutter, GitHub files, or chat.
  - Supabase provides `SUPABASE_URL` as a default Edge Function secret. The function also accepts `PROJECT_URL` as a fallback if needed.
- Set the function's gateway JWT verification to OFF (`verify_jwt = false`); the function validates Firebase ID tokens itself for upload/delete, while download is intentionally public.
- Deploy the function only after reviewing it and setting secrets.

## Request contract

POST to the function with a Firebase ID token in the Authorization Bearer header:
- `{ "action": "upload", "path": "members/<memberId>/<filename>.opus" }` — admin only; returns a short-lived signed upload URL.
- `{ "action": "download", "path": "members/<memberId>/<filename>.opus" }` — intentionally callable without a Firebase account; returns a 1-hour signed download URL so all customer app users can listen to member profiles.
- `{ "action": "delete", "path": "members/<memberId>/<filename>.opus" }` — admin only.

The function validates Firebase ID tokens against Firebase Secure Token signing keys and checks the admin role in Firestore before upload/delete. The bucket remains private; service-role credentials remain server-side. Signed upload URLs are generated through Supabase Storage's signed-upload endpoint with upsert enabled.

## Important staging status

This is backend preparation only. Flutter upload/playback integration, deployment, and end-to-end tests are not complete. Do not publish a new APK or merge this branch yet. GitHub Releases publishing is intentionally separate and still needs a secure publishing workflow plus app-side metadata wiring.
