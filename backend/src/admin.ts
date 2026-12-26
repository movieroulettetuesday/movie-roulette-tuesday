import { listInbox, updateInboxStatus, type AdminInboxRow } from "./db.js";
import { ApiError, type AdminStatus, type AppEnv, type InboxKind, type RuntimeDeps } from "./types.js";
import { isValidAdminStatus } from "./validation.js";

function escapeHtml(text: string): string {
  return text
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function base64UrlToBytes(input: string): Uint8Array {
  const padded = input.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (input.length % 4)) % 4);
  const bin = atob(padded);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

interface JwkKey extends JsonWebKey {
  kid?: string;
}

async function verifyCloudflareAccessJwt(
  jwt: string,
  env: AppEnv,
  fetchImpl: typeof fetch,
  nowMs: number
): Promise<string | null> {
  const parts = jwt.split(".");
  if (parts.length !== 3) return null;
  const [headerB64, payloadB64, sigB64] = parts as [string, string, string];

  let header: { kid?: string; alg?: string };
  let payload: { aud?: string | string[]; exp?: number; email?: string; iss?: string };
  try {
    header = JSON.parse(new TextDecoder().decode(base64UrlToBytes(headerB64))) as {
      kid?: string;
      alg?: string;
    };
    payload = JSON.parse(new TextDecoder().decode(base64UrlToBytes(payloadB64))) as {
      aud?: string | string[];
      exp?: number;
      email?: string;
      iss?: string;
    };
  } catch {
    return null;
  }

  if (header.alg !== "RS256" || !header.kid) return null;
  if (typeof payload.exp !== "number" || payload.exp * 1000 <= nowMs) return null;

  const aud = env.CF_ACCESS_AUD;
  const audList = Array.isArray(payload.aud) ? payload.aud : payload.aud ? [payload.aud] : [];
  if (aud && !audList.includes(aud)) return null;

  const domain = env.CF_ACCESS_TEAM_DOMAIN?.replace(/^https?:\/\//, "").replace(/\/+$/, "");
  if (!domain) return null;

  const certsRes = await fetchImpl(`https://${domain}/cdn-cgi/access/certs`);
  if (!certsRes.ok) return null;
  const certsJson = (await certsRes.json()) as { keys?: JwkKey[] };
  const jwk = certsJson.keys?.find((k) => k.kid === header.kid);
  if (!jwk) return null;

  const cryptoKey = await crypto.subtle.importKey(
    "jwk",
    jwk,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["verify"]
  );
  const sigBytes = base64UrlToBytes(sigB64);
  const data = new TextEncoder().encode(`${headerB64}.${payloadB64}`);
  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    cryptoKey,
    new Uint8Array(sigBytes),
    data
  );
  if (!valid) return null;
  return typeof payload.email === "string" && payload.email.length > 0 ? payload.email : null;
}

export async function requireCloudflareAccess(
  request: Request,
  env: AppEnv,
  deps: RuntimeDeps
): Promise<string> {
  const nowMs = deps.now ? deps.now() : Date.now();
  const fetchImpl = deps.fetchImpl ?? fetch;

  let email: string | null = null;

  if (env.CF_ACCESS_AUD && env.CF_ACCESS_TEAM_DOMAIN) {
    const jwt = request.headers.get("Cf-Access-Jwt-Assertion")?.trim() ?? "";
    if (!jwt) {
      throw new ApiError(403, "forbidden", "Cloudflare Access JWT assertion required.");
    }
    email = deps.verifyAccessJwt
      ? await deps.verifyAccessJwt(jwt, env)
      : await verifyCloudflareAccessJwt(jwt, env, fetchImpl, nowMs);
    if (!email) {
      throw new ApiError(403, "forbidden", "Invalid Cloudflare Access JWT assertion.");
    }
  } else {
    const headerEmail = request.headers.get("Cf-Access-Authenticated-User-Email")?.trim() ?? "";
    if (!headerEmail) {
      throw new ApiError(403, "forbidden", "Cloudflare Access authentication required.");
    }
    email = headerEmail;
  }

  if (env.CF_ACCESS_ALLOWED_EMAILS) {
    const allowed = env.CF_ACCESS_ALLOWED_EMAILS.split(",")
      .map((s) => s.trim().toLowerCase())
      .filter((s) => s.length > 0);
    if (allowed.length > 0 && !allowed.includes(email.toLowerCase())) {
      throw new ApiError(403, "forbidden", "Access denied for this account.");
    }
  }

  return email;
}

function parseBodySafe(raw: string): Record<string, unknown> {
  try {
    const parsed = JSON.parse(raw) as unknown;
    return parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? (parsed as Record<string, unknown>)
      : { raw };
  } catch {
    return { raw };
  }
}

function renderAdminHtml(
  items: AdminInboxRow[],
  email: string,
  statusFilter: string,
  kindFilter: string
): string {
  const rows = items
    .map((item) => {
      const body = parseBodySafe(item.body);
      const createdIso = new Date(item.created).toISOString();
      const details = Object.entries(body)
        .filter(([, v]) => v !== "" && v !== null && v !== undefined)
        .map(([k, v]) => `<div><strong>${escapeHtml(k)}:</strong> ${escapeHtml(String(v))}</div>`)
        .join("");
      const buttons = (["approved", "archived", "spam", "new"] as const)
        .filter((s) => s !== item.status)
        .map(
          (s) =>
            `<form method="POST" action="/admin/queue/${encodeURIComponent(item.id)}" style="display:inline-block;margin-right:6px;">` +
            `<input type="hidden" name="status" value="${s}">` +
            `<button type="submit">${s}</button></form>`
        )
        .join("");
      return (
        `<article style="border:1px solid #ccc;border-radius:8px;padding:12px;margin-bottom:12px;">` +
        `<div style="font-size:12px;color:#555;margin-bottom:6px;">` +
        `<strong>${escapeHtml(item.kind.toUpperCase())}</strong> · status: <code>${escapeHtml(item.status)}</code> · ${escapeHtml(createdIso)} · id: <code>${escapeHtml(item.id)}</code>` +
        `</div>` +
        `<div style="margin-bottom:8px;">${details}</div>` +
        `<div>${buttons}</div>` +
        `</article>`
      );
    })
    .join("");

  return (
    `<!doctype html><html lang="en"><head><meta charset="utf-8"><title>MRT Moderation Queue</title></head>` +
    `<body style="font-family:system-ui,sans-serif;max-width:860px;margin:24px auto;padding:0 16px;">` +
    `<h1>MRT Moderation Queue</h1>` +
    `<p style="color:#555;">Signed in via Cloudflare Access as <strong>${escapeHtml(email)}</strong> · filter: status=${escapeHtml(statusFilter)}, kind=${escapeHtml(kindFilter)} (${items.length} shown)</p>` +
    `<nav style="margin-bottom:16px;">` +
    `<a href="/admin/queue?status=new&amp;format=html">New</a> · ` +
    `<a href="/admin/queue?status=approved&amp;format=html">Approved</a> · ` +
    `<a href="/admin/queue?status=archived&amp;format=html">Archived</a> · ` +
    `<a href="/admin/queue?status=spam&amp;format=html">Spam</a> · ` +
    `<a href="/admin/queue?status=all&amp;format=html">All</a>` +
    `</nav>` +
    (rows || `<p>No items match this filter.</p>`) +
    `</body></html>`
  );
}

export async function handleAdminQueueGet(
  request: Request,
  env: AppEnv,
  deps: RuntimeDeps
): Promise<Response> {
  const email = await requireCloudflareAccess(request, env, deps);
  const url = new URL(request.url);

  const statusParam = url.searchParams.get("status") ?? "new";
  const kindParam = url.searchParams.get("kind") ?? "all";
  const limitParam = Number(url.searchParams.get("limit") ?? "50");
  const formatParam = url.searchParams.get("format");

  const status: AdminStatus | "all" =
    statusParam === "all" || isValidAdminStatus(statusParam) ? statusParam : "new";
  const kind: InboxKind | "all" =
    kindParam === "suggestion" || kindParam === "mail" || kindParam === "all" ? kindParam : "all";
  const limit = Number.isInteger(limitParam) && limitParam >= 1 && limitParam <= 200 ? limitParam : 50;

  const rows = await listInbox(env.DB, { status, kind, limit });

  const accept = request.headers.get("Accept") ?? "";
  const wantsHtml = formatParam === "html" || (formatParam !== "json" && accept.includes("text/html"));

  if (wantsHtml) {
    return new Response(renderAdminHtml(rows, email, status, kind), {
      status: 200,
      headers: {
        "Content-Type": "text/html; charset=utf-8",
        "Cache-Control": "no-store",
        "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'",
      },
    });
  }

  return Response.json(
    {
      items: rows.map((r) => ({
        id: r.id,
        kind: r.kind,
        body: parseBodySafe(r.body),
        status: r.status,
        created: r.created,
      })),
      total: rows.length,
    },
    { status: 200, headers: { "Cache-Control": "no-store" } }
  );
}

export async function handleAdminQueuePost(
  request: Request,
  id: string,
  env: AppEnv,
  deps: RuntimeDeps
): Promise<Response> {
  await requireCloudflareAccess(request, env, deps);

  const contentType = request.headers.get("Content-Type") ?? "";
  let statusValue: unknown;
  let isForm = false;

  if (contentType.includes("application/x-www-form-urlencoded")) {
    isForm = true;
    const params = new URLSearchParams(await request.text());
    statusValue = params.get("status");
  } else {
    let body: unknown;
    try {
      body = await request.json();
    } catch {
      throw new ApiError(400, "bad_request", "Invalid JSON body.");
    }
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      throw new ApiError(400, "bad_request", "Request body must be a JSON object.");
    }
    statusValue = (body as Record<string, unknown>).status;
  }

  if (!isValidAdminStatus(statusValue)) {
    throw new ApiError(400, "bad_request", "status must be one of new, approved, archived, spam.");
  }

  const updated = await updateInboxStatus(env.DB, id, statusValue);
  if (!updated) {
    throw new ApiError(404, "not_found", "Inbox item not found.");
  }

  if (isForm) {
    return new Response(null, {
      status: 303,
      headers: { Location: "/admin/queue?format=html", "Cache-Control": "no-store" },
    });
  }

  return Response.json(
    { id, status: statusValue },
    { status: 200, headers: { "Cache-Control": "no-store" } }
  );
}
