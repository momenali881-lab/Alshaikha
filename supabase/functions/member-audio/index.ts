import { createRemoteJWKSet, jwtVerify } from "https://esm.sh/jose@5.9.6";

const FIREBASE_PROJECT_ID = "alshaikha";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const jwks = createRemoteJWKSet(new URL("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com"));

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });

async function authenticate(req: Request) {
  const header = req.headers.get("authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token) throw new Error("unauthorized");
  const { payload } = await jwtVerify(token, jwks, {
    audience: FIREBASE_PROJECT_ID,
    issuer: `https://securetoken.google.com/${FIREBASE_PROJECT_ID}`,
  });
  if (typeof payload.sub !== "string" || !payload.sub) throw new Error("unauthorized");
  return { uid: payload.sub, token };
}

async function isAdmin(token: string, uid: string) {
  const url = `https://firestore.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/databases/(default)/documents/profiles/${uid}`;
  const response = await fetch(url, { headers: { authorization: `Bearer ${token}` } });
  if (!response.ok) return false;
  const doc = await response.json();
  return doc.fields?.role?.stringValue === "admin";
}

function safePath(value: unknown) {
  if (typeof value !== "string" || value.length > 400 || value.startsWith("/") ||
      value.includes("..") || !/^[-A-Za-z0-9_./]+\.(mp3|m4a|wav|aac|ogg|opus)$/i.test(value) ||
      !value.startsWith("members/")) throw new Error("invalid_path");
  return value;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  try {
    const { uid, token } = await authenticate(req);
    const body = await req.json();
    const action = body.action;
    const path = safePath(body.path);
    if (action === "upload" || action === "delete") {
      if (!await isAdmin(token, uid)) return json({ error: "admin_required" }, 403);
    }
    if (action === "upload") {
      const signed = await fetch(`${SUPABASE_URL}/storage/v1/object/upload/sign/member-audio/${path}`, {
        method: "POST",
        headers: { apikey: SERVICE_ROLE_KEY, authorization: `Bearer ${SERVICE_ROLE_KEY}`, "content-type": "application/json" },
        body: JSON.stringify({ upsert: true }),
      });
      const result = await signed.json();
      if (!signed.ok) return json({ error: "sign_upload_failed", detail: result }, signed.status);
      return json({ signedURL: result.url ?? result.signedURL, path });
    }
    if (action === "download") {
      const signed = await fetch(`${SUPABASE_URL}/storage/v1/object/sign/member-audio/${path}`, {
        method: "POST",
        headers: { apikey: SERVICE_ROLE_KEY, authorization: `Bearer ${SERVICE_ROLE_KEY}`, "content-type": "application/json" },
        body: JSON.stringify({ expiresIn: 3600 }),
      });
      const result = await signed.json();
      if (!signed.ok) return json({ error: "sign_download_failed", detail: result }, signed.status);
      const signedURL = result.signedURL ?? result.signedUrl ?? result.url;
      return json({ signedURL: signedURL?.startsWith("http") ? signedURL : `${SUPABASE_URL}/storage/v1${signedURL}`, expiresIn: 3600 });
    }
    if (action === "delete") {
      const removed = await fetch(`${SUPABASE_URL}/storage/v1/object/member-audio/${path}`, {
        method: "DELETE",
        headers: { apikey: SERVICE_ROLE_KEY, authorization: `Bearer ${SERVICE_ROLE_KEY}` },
      });
      if (!removed.ok) return json({ error: "delete_failed", detail: await removed.text() }, removed.status);
      return json({ ok: true });
    }
    return json({ error: "unknown_action" }, 400);
  } catch (error) {
    const message = error instanceof Error ? error.message : "request_failed";
    return json({ error: message === "unauthorized" ? "unauthorized" : message }, message === "unauthorized" ? 401 : 400);
  }
});
