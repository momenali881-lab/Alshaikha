import { createRemoteJWKSet, jwtVerify } from "https://esm.sh/jose@5.9.6";

const FIREBASE_PROJECT_ID = "alshaikha";
const SUPABASE_URL = (Deno.env.get("SUPABASE_URL") ?? Deno.env.get("PROJECT_URL") ?? "").replace(/\/$/, "");
const SERVICE_ROLE_KEY = Deno.env.get("SERVICE_ROLE_KEY") ?? "";
const jwks = createRemoteJWKSet(new URL("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com"));

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });

function requireConfiguration() {
  if (!SUPABASE_URL || !SERVICE_ROLE_KEY) throw new Error("server_configuration_missing");
}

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
  const url = `https://firestore.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/databases/(default)/documents/profiles/${encodeURIComponent(uid)}`;
  const response = await fetch(url, { headers: { authorization: `Bearer ${token}` } });
  if (!response.ok) return false;
  const doc = await response.json();
  return doc.fields?.role?.stringValue === "admin";
}

function safePath(value: unknown) {
  if (
    typeof value !== "string" ||
    value.length > 400 ||
    value.startsWith("/") ||
    value.includes("..") ||
    !/^[-A-Za-z0-9_./]+\.(mp3|m4a|wav|aac|ogg|opus)$/i.test(value) ||
    !value.startsWith("members/")
  ) throw new Error("invalid_path");
  return value;
}

async function storageRequest(path: string, action: "upload" | "download" | "delete") {
  const encodedPath = path.split("/").map(encodeURIComponent).join("/");
  const headers = {
    apikey: SERVICE_ROLE_KEY,
    authorization: `Bearer ${SERVICE_ROLE_KEY}`,
  };

  if (action === "upload") {
    const response = await fetch(
      `${SUPABASE_URL}/storage/v1/object/upload/sign/member-audio/${encodedPath}`,
      { method: "POST", headers: { ...headers, "x-upsert": "true" } },
    );
    const result = await response.json();
    if (!response.ok) return { response, result };
    const signedURL = new URL(result.url, SUPABASE_URL).toString();
    return { response, result: { signedURL, path } };
  }

  if (action === "download") {
    const response = await fetch(
      `${SUPABASE_URL}/storage/v1/object/sign/member-audio/${encodedPath}`,
      {
        method: "POST",
        headers: { ...headers, "content-type": "application/json" },
        body: JSON.stringify({ expiresIn: 3600 }),
      },
    );
    const result = await response.json();
    if (!response.ok) return { response, result };
    const rawURL = result.signedURL ?? result.signedUrl ?? result.url;
    const signedURL = typeof rawURL === "string" ? new URL(rawURL, `${SUPABASE_URL}/storage/v1/`).toString() : null;
    return { response, result: { signedURL, expiresIn: 3600 } };
  }

  const response = await fetch(
    `${SUPABASE_URL}/storage/v1/object/member-audio/${encodedPath}`,
    { method: "DELETE", headers },
  );
  return { response, result: response.ok ? { ok: true } : { error: await response.text() } };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  try {
    requireConfiguration();
    const { uid, token } = await authenticate(req);
    const body = await req.json();
    const action = body.action;
    if (action !== "upload" && action !== "download" && action !== "delete") {
      return json({ error: "unknown_action" }, 400);
    }
    const path = safePath(body.path);

    if ((action === "upload" || action === "delete") && !await isAdmin(token, uid)) {
      return json({ error: "admin_required" }, 403);
    }

    const { response, result } = await storageRequest(path, action);
    if (!response.ok) return json({ error: `storage_${action}_failed`, detail: result }, response.status);
    if (action === "upload" && !result.signedURL) return json({ error: "signed_upload_url_missing" }, 502);
    if (action === "download" && !result.signedURL) return json({ error: "signed_download_url_missing" }, 502);
    return json(result);
  } catch (error) {
    const message = error instanceof Error ? error.message : "request_failed";
    const status = message === "unauthorized" ? 401 : message === "admin_required" ? 403 : 400;
    return json({ error: message }, status);
  }
});
