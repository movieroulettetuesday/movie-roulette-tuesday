import { handleAdminQueueGet, handleAdminQueuePost } from "./admin.js";
import { runCloudKitImport } from "./cloudkit.js";
import { bearerToStoredHash, computeEtag, storedInstallHash } from "./crypto.js";
import {
  checkDailyWriteLimit,
  checkInboxCooldown,
  deleteMeAtomic,
  deleteRatingAtomic,
  deleteVoteAtomic,
  getAllRatingsSummary,
  getMovieRatings,
  getPollTally,
  insertInboxAtomic,
  installExists,
  pruneOldInstallWrites,
  registerInstallHash,
  upsertRatingAtomic,
  upsertVoteAtomic,
} from "./db.js";
import { ApiError, type ApiErrorBody, type AppEnv, type RuntimeDeps } from "./types.js";
import {
  isOptionAllowed,
  isValidBearerSecret,
  isValidHalfStars,
  isValidInstallHash,
  isValidMovieId,
  isValidPollId,
  validateMailBody,
  validateSuggestionBody,
} from "./validation.js";

function jsonError(error: ApiError): Response {
  const body: ApiErrorBody = { error: error.code, message: error.message };
  const headers: Record<string, string> = { "Cache-Control": "no-store" };
  if (error.retryAfter !== undefined) {
    body.retryAfter = error.retryAfter;
    headers["Retry-After"] = String(error.retryAfter);
  }
  return Response.json(body, { status: error.status, headers });
}

function getPepper(env: AppEnv): string {
  if (!env.PEPPER || env.PEPPER.length === 0) {
    throw new ApiError(500, "internal_error", "Server PEPPER secret is not configured.");
  }
  return env.PEPPER;
}

function getDailyWriteLimit(env: AppEnv): number {
  const parsed = Number(env.DAILY_WRITE_LIMIT ?? "200");
  return Number.isInteger(parsed) && parsed > 0 ? parsed : 200;
}

async function parseJsonObject(request: Request): Promise<Record<string, unknown>> {
  let raw: unknown;
  try {
    raw = await request.json();
  } catch {
    throw new ApiError(400, "bad_request", "Invalid JSON body.");
  }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new ApiError(400, "bad_request", "Request body must be a JSON object.");
  }
  return raw as Record<string, unknown>;
}

async function requireBearerInstall(request: Request, env: AppEnv): Promise<string> {
  const header = request.headers.get("Authorization") ?? "";
  if (!header.startsWith("Bearer ")) {
    throw new ApiError(401, "unauthorized", "Missing Bearer authorization.");
  }
  const secret = header.slice("Bearer ".length).trim();
  if (!isValidBearerSecret(secret)) {
    throw new ApiError(401, "unauthorized", "Invalid Bearer token.");
  }
  const stored = await bearerToStoredHash(secret, getPepper(env));
  const exists = await installExists(env.DB, stored);
  if (!exists) {
    throw new ApiError(401, "unauthorized", "Install is not registered.");
  }
  return stored;
}

async function enforceDailyWriteLimit(
  env: AppEnv,
  install: string,
  nowMs: number
): Promise<void> {
  const check = await checkDailyWriteLimit(env.DB, install, nowMs, getDailyWriteLimit(env));
  if (!check.allowed) {
    throw new ApiError(
      429,
      "rate_limited",
      "Daily write limit reached.",
      check.retryAfter
    );
  }
}

function resolveCache(deps: RuntimeDeps): Cache | null {
  if (deps.cache !== undefined) return deps.cache;
  if (typeof caches !== "undefined" && "default" in caches) {
    return (caches as unknown as { default: Cache }).default;
  }
  return null;
}

async function cachedJsonGet(
  request: Request,
  ctx: ExecutionContext | undefined,
  deps: RuntimeDeps,
  maxAgeSeconds: number,
  computePayload: () => Promise<unknown>
): Promise<Response> {
  const cache = resolveCache(deps);
  const cacheKey = new Request(request.url, { method: "GET" });
  const ifNoneMatch = request.headers.get("If-None-Match");

  if (cache) {
    const cached = await cache.match(cacheKey);
    if (cached) {
      const cachedEtag = cached.headers.get("ETag");
      if (ifNoneMatch && cachedEtag && ifNoneMatch === cachedEtag) {
        return new Response(null, {
          status: 304,
          headers: { ETag: cachedEtag, "Cache-Control": `public, max-age=${maxAgeSeconds}` },
        });
      }
      return cached;
    }
  }

  const data = await computePayload();
  const bodyText = JSON.stringify(data);
  const etag = await computeEtag(bodyText);
  const headers = {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": `public, max-age=${maxAgeSeconds}`,
    ETag: etag,
  };

  if (ifNoneMatch && ifNoneMatch === etag) {
    return new Response(null, { status: 304, headers });
  }

  const response = new Response(bodyText, { status: 200, headers });
  if (cache) {
    const putPromise = cache.put(cacheKey, response.clone());
    if (ctx) ctx.waitUntil(putPromise);
    else await putPromise;
  }
  return response;
}

function decodeSegment(segment: string): string {
  try {
    return decodeURIComponent(segment);
  } catch {
    throw new ApiError(400, "bad_request", "Malformed URL path segment.");
  }
}

async function routeRequest(
  request: Request,
  env: AppEnv,
  ctx: ExecutionContext | undefined,
  deps: RuntimeDeps
): Promise<Response> {
  const url = new URL(request.url);
  const path = url.pathname;
  const method = request.method.toUpperCase();
  const nowMs = deps.now ? deps.now() : Date.now();

  // POST /v1/register
  if (path === "/v1/register") {
    if (method !== "POST") throw new ApiError(405, "method_not_allowed", "Method not allowed.");
    const body = await parseJsonObject(request);
    if (!isValidInstallHash(body.installHash)) {
      throw new ApiError(400, "bad_request", "installHash must be a 64-character lowercase hex SHA-256.");
    }
    const stored = await storedInstallHash(body.installHash, getPepper(env));
    await registerInstallHash(env.DB, stored, nowMs);
    return Response.json({ registered: true }, { status: 201, headers: { "Cache-Control": "no-store" } });
  }

  // PUT|DELETE /v1/polls/{pollId}/vote
  const pollVoteMatch = /^\/v1\/polls\/([^/]+)\/vote$/.exec(path);
  if (pollVoteMatch?.[1]) {
    const pollId = decodeSegment(pollVoteMatch[1]);
    if (!isValidPollId(pollId)) {
      throw new ApiError(400, "bad_request", "Invalid pollId.");
    }
    if (method === "PUT") {
      const install = await requireBearerInstall(request, env);
      const body = await parseJsonObject(request);
      if (typeof body.option !== "string" || !isOptionAllowed(pollId, body.option)) {
        throw new ApiError(400, "invalid_option", "Invalid poll option.");
      }
      await enforceDailyWriteLimit(env, install, nowMs);
      await upsertVoteAtomic(env.DB, pollId, install, body.option, nowMs, true);
      const tally = await getPollTally(env.DB, pollId);
      return Response.json(
        { ...tally, option: body.option },
        { status: 200, headers: { "Cache-Control": "no-store" } }
      );
    }
    if (method === "DELETE") {
      const install = await requireBearerInstall(request, env);
      await enforceDailyWriteLimit(env, install, nowMs);
      const deleted = await deleteVoteAtomic(env.DB, pollId, install, nowMs);
      const tally = await getPollTally(env.DB, pollId);
      return Response.json(
        { ...tally, deleted },
        { status: 200, headers: { "Cache-Control": "no-store" } }
      );
    }
    throw new ApiError(405, "method_not_allowed", "Method not allowed.");
  }

  // GET /v1/polls/{pollId}
  const pollGetMatch = /^\/v1\/polls\/([^/]+)$/.exec(path);
  if (pollGetMatch?.[1]) {
    if (method !== "GET") throw new ApiError(405, "method_not_allowed", "Method not allowed.");
    const pollId = decodeSegment(pollGetMatch[1]);
    if (!isValidPollId(pollId)) {
      throw new ApiError(400, "bad_request", "Invalid pollId.");
    }
    return cachedJsonGet(request, ctx, deps, 60, () => getPollTally(env.DB, pollId));
  }

  // PUT|DELETE /v1/movies/{movieId}/rating
  const movieRatingMatch = /^\/v1\/movies\/([^/]+)\/rating$/.exec(path);
  if (movieRatingMatch?.[1]) {
    const movieId = decodeSegment(movieRatingMatch[1]);
    if (!isValidMovieId(movieId)) {
      throw new ApiError(400, "bad_request", "Invalid movieId.");
    }
    if (method === "PUT") {
      const install = await requireBearerInstall(request, env);
      const body = await parseJsonObject(request);
      if (!isValidHalfStars(body.halfStars)) {
        throw new ApiError(400, "invalid_stars", "halfStars must be an integer 1..10.");
      }
      await enforceDailyWriteLimit(env, install, nowMs);
      await upsertRatingAtomic(env.DB, movieId, install, body.halfStars, nowMs, true);
      const agg = await getMovieRatings(env.DB, movieId);
      return Response.json(
        { ...agg, halfStars: body.halfStars },
        { status: 200, headers: { "Cache-Control": "no-store" } }
      );
    }
    if (method === "DELETE") {
      const install = await requireBearerInstall(request, env);
      await enforceDailyWriteLimit(env, install, nowMs);
      const deleted = await deleteRatingAtomic(env.DB, movieId, install, nowMs);
      const agg = await getMovieRatings(env.DB, movieId);
      return Response.json(
        { ...agg, deleted },
        { status: 200, headers: { "Cache-Control": "no-store" } }
      );
    }
    throw new ApiError(405, "method_not_allowed", "Method not allowed.");
  }

  // GET /v1/movies/{movieId}/ratings
  const movieRatingsGetMatch = /^\/v1\/movies\/([^/]+)\/ratings$/.exec(path);
  if (movieRatingsGetMatch?.[1]) {
    if (method !== "GET") throw new ApiError(405, "method_not_allowed", "Method not allowed.");
    const movieId = decodeSegment(movieRatingsGetMatch[1]);
    if (!isValidMovieId(movieId)) {
      throw new ApiError(400, "bad_request", "Invalid movieId.");
    }
    return cachedJsonGet(request, ctx, deps, 60, () => getMovieRatings(env.DB, movieId));
  }

  // GET /v1/ratings/summary
  if (path === "/v1/ratings/summary") {
    if (method !== "GET") throw new ApiError(405, "method_not_allowed", "Method not allowed.");
    return cachedJsonGet(request, ctx, deps, 600, async () => ({
      movies: await getAllRatingsSummary(env.DB),
    }));
  }

  // POST /v1/suggestions
  if (path === "/v1/suggestions") {
    if (method !== "POST") throw new ApiError(405, "method_not_allowed", "Method not allowed.");
    const install = await requireBearerInstall(request, env);
    const body = validateSuggestionBody(await parseJsonObject(request));
    await enforceDailyWriteLimit(env, install, nowMs);
    const cooldown = await checkInboxCooldown(env.DB, install, "suggestion", nowMs);
    if (!cooldown.allowed) {
      const minutes = Math.max(1, Math.ceil(cooldown.retryAfter / 60));
      throw new ApiError(
        429,
        "rate_limited",
        `You just sent one. Try again in ${minutes} min.`,
        cooldown.retryAfter
      );
    }
    const id = crypto.randomUUID();
    await insertInboxAtomic(env.DB, id, install, "suggestion", JSON.stringify(body), nowMs, true);
    return Response.json(
      { id, kind: "suggestion", created: nowMs },
      { status: 201, headers: { "Cache-Control": "no-store" } }
    );
  }

  // POST /v1/mail
  if (path === "/v1/mail") {
    if (method !== "POST") throw new ApiError(405, "method_not_allowed", "Method not allowed.");
    const install = await requireBearerInstall(request, env);
    const body = validateMailBody(await parseJsonObject(request));
    await enforceDailyWriteLimit(env, install, nowMs);
    const cooldown = await checkInboxCooldown(env.DB, install, "mail", nowMs);
    if (!cooldown.allowed) {
      const minutes = Math.max(1, Math.ceil(cooldown.retryAfter / 60));
      throw new ApiError(
        429,
        "rate_limited",
        `You just sent mail. Try again in ${minutes} min.`,
        cooldown.retryAfter
      );
    }
    const id = crypto.randomUUID();
    await insertInboxAtomic(env.DB, id, install, "mail", JSON.stringify(body), nowMs, true);
    return Response.json(
      { id, kind: "mail", created: nowMs },
      { status: 201, headers: { "Cache-Control": "no-store" } }
    );
  }

  // DELETE /v1/me
  if (path === "/v1/me") {
    if (method !== "DELETE") throw new ApiError(405, "method_not_allowed", "Method not allowed.");
    const install = await requireBearerInstall(request, env);
    const removed = await deleteMeAtomic(env.DB, install);
    return Response.json(
      { deleted: true, removed },
      { status: 200, headers: { "Cache-Control": "no-store" } }
    );
  }

  // GET /admin/queue
  if (path === "/admin/queue") {
    if (method !== "GET") throw new ApiError(405, "method_not_allowed", "Method not allowed.");
    return handleAdminQueueGet(request, env, deps);
  }

  // POST /admin/queue/{id}
  const adminItemMatch = /^\/admin\/queue\/([^/]+)$/.exec(path);
  if (adminItemMatch?.[1]) {
    if (method !== "POST") throw new ApiError(405, "method_not_allowed", "Method not allowed.");
    const id = decodeSegment(adminItemMatch[1]);
    return handleAdminQueuePost(request, id, env, deps);
  }

  throw new ApiError(404, "not_found", "Route not found.");
}

export function createWorkerHandler(deps: RuntimeDeps = {}) {
  return {
    async fetch(request: Request, env: AppEnv, ctx?: ExecutionContext): Promise<Response> {
      try {
        return await routeRequest(request, env, ctx, deps);
      } catch (err) {
        if (err instanceof ApiError) {
          return jsonError(err);
        }
        console.error(
          JSON.stringify({
            message: "unhandled_worker_error",
            path: new URL(request.url).pathname,
            error: err instanceof Error ? err.message : String(err),
          })
        );
        return jsonError(new ApiError(500, "internal_error", "Internal server error."));
      }
    },

    async scheduled(_controller: ScheduledController, env: AppEnv, ctx: ExecutionContext): Promise<void> {
      const nowMs = deps.now ? deps.now() : Date.now();
      const job = (async () => {
        const [importRes, pruned] = await Promise.all([
          runCloudKitImport(env, deps),
          pruneOldInstallWrites(env.DB, nowMs),
        ]);
        console.log(
          JSON.stringify({
            message: "scheduled_cron_complete",
            import: importRes,
            prunedInstallWriteRows: pruned,
          })
        );
      })();
      ctx.waitUntil(job);
      await job;
    },
  };
}

const defaultHandler = createWorkerHandler();

export default {
  fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    return defaultHandler.fetch(request, env as AppEnv, ctx);
  },
  scheduled(controller: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
    return defaultHandler.scheduled(controller, env as AppEnv, ctx);
  },
} satisfies ExportedHandler<Env>;
