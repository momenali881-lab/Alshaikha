import { createRemoteJWKSet, jwtVerify } from "https://esm.sh/jose@5.9.6";

const PROJECT_ID = "alshaikha";
const SUPABASE_URL = (Deno.env.get("SUPABASE_URL") ?? Deno.env.get("PROJECT_URL") ?? "").replace(/\/$/, "");
const SERVICE_ROLE_KEY = Deno.env.get("SERVICE_ROLE_KEY") ?? "";
const jwks = createRemoteJWKSet(new URL("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com"));

const corsHeaders = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, "content-type": "application/json", "cache-control": "no-store" },
});

function requireConfiguration() {
  if (!SUPABASE_URL || !SERVICE_ROLE_KEY) throw new Error("server_configuration_missing");
}

function safePath(value: unknown) {
  if (typeof value !== "string" || value.length > 400 || value.startsWith("/") ||
      value.includes("..") || !/^members\/[A-Za-z0-9_-]+\/voice\.(mp3|m4a|wav|aac|ogg|opus)$/i.test(value)) {
    throw new Error("invalid_path");
  }
  return value;
}

async function authenticateAdmin(req: Request) {
  const header = req.headers.get("authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token) throw new Error("unauthorized");
  const { payload } = await jwtVerify(token, jwks, {
    audience: PROJECT_ID,
    issuer: `https://securetoken.google.com/${PROJECT_ID}`,
  });
  if (typeof payload.sub !== "string" || !payload.sub) throw new Error("unauthorized");

  const profileUrl = `https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/(default)/documents/profiles/${encodeURIComponent(payload.sub)}`;
  const profile = await fetch(profileUrl, { headers: { authorization: `Bearer ${token}` } });
  if (!profile.ok) throw new Error("admin_required");
  const doc = await profile.json();
  if (doc.fields?.role?.stringValue !== "admin") throw new Error("admin_required");
}

function absoluteStorageUrl(raw: string) {
  if (raw.startsWith("https://") || raw.startsWith("http://")) return raw;
  const normalized = raw.startsWith("/storage/v1/")
    ? raw
    : raw.startsWith("/")
      ? `/storage/v1${raw}`
      : `/storage/v1/${raw}`;
  return new URL(normalized, SUPABASE_URL).toString();
}

function storageHeaders() {
  return { apikey: SERVICE_ROLE_KEY, authorization: `Bearer ${SERVICE_ROLE_KEY}` };
}

async function signedDownload(path: string) {
  const encoded = path.split("/").map(encodeURIComponent).join("/");
  const response = await fetch(`${SUPABASE_URL}/storage/v1/object/sign/member-audio/${encoded}`, {
    method: "POST",
    headers: { ...storageHeaders(), "content-type": "application/json" },
    body: JSON.stringify({ expiresIn: 3600 }),
  });
  const data = await response.json();
  if (!response.ok) return json({ error: "storage_download_failed" }, response.status);
  const raw = data.signedURL ?? data.signedUrl ?? data.url;
  if (typeof raw !== "string") return json({ error: "signed_download_url_missing" }, 502);
  return json({ url: absoluteStorageUrl(raw), expiresIn: 3600 });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  try {
    requireConfiguration();
    const body = await req.json();
    const action = body.action;
    const path = safePath(body.path);

    // Public read is intentional: every customer app user may listen to public member profiles.
    if (action === "download") return await signedDownload(path);

    if (action !== "upload" && action !== "delete") return json({ error: "unknown_action" }, 400);
    await authenticateAdmin(req);
    const encoded = path.split("/").map(encodeURIComponent).join("/");

    if (action === "upload") {
      const response = await fetch(`${SUPABASE_URL}/storage/v1/object/upload/sign/member-audio/${encoded}`, {
        method: "POST",
        headers: { ...storageHeaders(), "x-upsert": "true" },
      });
      const data = await response.json();
      if (!response.ok) return json({ error: "storage_upload_sign_failed" }, response.status);
      const raw = data.signedURL ?? data.signedUrl ?? data.url;
      if (typeof raw !== "string") return json({ error: "signed_upload_url_missing" }, 502);
      return json({ url: absoluteStorageUrl(raw), token: data.token ?? null, path });
    }

    const response = await fetch(`${SUPABASE_URL}/storage/v1/object/member-audio/${encoded}`, {
      method: "DELETE", headers: storageHeaders(),
    });
    if (!response.ok) return json({ error: "storage_delete_failed" }, response.status);
    return json({ ok: true });
  } catch (error) {
    const message = error instanceof Error ? error.message : "request_failed";
    const status = message === "unauthorized" ? 401 : message === "admin_required" ? 403 :
      message === "invalid_path" ? 400 : 500;
    return json({ error: message }, status);
  }
});
