# Free storage migration (staging branch)

This branch prepares a private Supabase Storage integration for member audio. It does not alter the deployed app or main branch.

## Supabase project configuration

- Project URL: `https://tyinmtjdioegzraywjrw.supabase.co`
- Private bucket: `member-audio`
- Edge Function: `member-audio`
- Configure Edge Function secrets outside source control:
  - `SUPABASE_URL`
  - `SUPABASE_SERVICE_ROLE_KEY` (never put this in Flutter, GitHub files, or chat)
- Deploy the function only after reviewing it and setting secrets.

## Request contract

POST to the function with Firebase ID token in Authorization Bearer header:
- `{ "action": "upload", "path": "members/<memberId>/<filename>.opus" }` — admin only; returns a short-lived signed upload URL.
- `{ "action": "download", "path": "members/<memberId>/<filename>.opus" }` — signed-in Firebase users; returns a 1-hour signed download URL.
- `{ "action": "delete", "path": "members/<memberId>/<filename>.opus" }` — admin only.

The function validates Firebase ID tokens against the Firebase project's Secure Token signing keys and checks the admin role in Firestore before upload/delete. The bucket remains private; service-role credentials remain server-side.

## Important staging status

This is backend preparation only. Flutter upload/playback integration, deployment, and end-to-end tests are not complete. Do not publish a new APK or merge this branch yet. GitHub Releases publishing is intentionally separate and still needs a secure publishing workflow plus app-side metadata wiring.
