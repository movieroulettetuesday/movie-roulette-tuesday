import { describe, expect, it } from "vitest";
import { sha256Hex } from "../src/crypto.js";
import { createWorkerHandler } from "../src/index.js";
import type { AppEnv } from "../src/types.js";
import { createMemoryCache } from "./cache-shim.js";
import { createTestD1 } from "./d1-shim.js";

function makeEnv(db: D1Database, overrides: Partial<AppEnv> = {}): AppEnv {
  return {
    DB: db,
    CK_CONTAINER: "iCloud.com.movieroulettetuesday.app",
    CK_ENVIRONMENT: "production",
    DAILY_WRITE_LIMIT: "200",
    PEPPER: "test-pepper-routes",
    ...overrides,
  } as AppEnv;
}

async function setupInstall(
  handler: ReturnType<typeof createWorkerHandler>,
  env: AppEnv,
  secret: string
) {
  const res = await handler.fetch(
    new Request("https://mrt.example/v1/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ installHash: await sha256Hex(secret) }),
    }),
    env
  );
  expect(res.status).toBe(201);
  return { "Content-Type": "application/json", Authorization: `Bearer ${secret}` };
}

describe("Worker routes, counters, caching, rate limits, and admin queue", () => {
  it("tracks poll vote upserts, changes, deletes, Cache API, and ETag 304", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db);
    const cache = createMemoryCache();
    const handler = createWorkerHandler({ cache, now: () => 1_760_000_000_000 });

    const auth1 = await setupInstall(handler, env, "a".repeat(64));
    const auth2 = await setupInstall(handler, env, "b".repeat(64));

    const poll = "Buzzsprout-19913482.good-bad";
    // Install 1 votes good, Install 2 votes bad
    const v1 = await handler.fetch(
      new Request(`https://mrt.example/v1/polls/${poll}/vote`, {
        method: "PUT",
        headers: auth1,
        body: JSON.stringify({ option: "good" }),
      }),
      env
    );
    expect(await v1.json()).toEqual({ pollId: poll, option: "good", counts: { good: 1 }, total: 1 });

    await handler.fetch(
      new Request(`https://mrt.example/v1/polls/${poll}/vote`, {
        method: "PUT",
        headers: auth2,
        body: JSON.stringify({ option: "bad" }),
      }),
      env
    );

    // Install 1 switches vote good -> bad
    const v1Switch = await handler.fetch(
      new Request(`https://mrt.example/v1/polls/${poll}/vote`, {
        method: "PUT",
        headers: auth1,
        body: JSON.stringify({ option: "bad" }),
      }),
      env
    );
    expect(await v1Switch.json()).toEqual({
      pollId: poll,
      option: "bad",
      counts: { bad: 2 },
      total: 2,
    });

    // GET poll returns ETag & Cache-Control, and If-None-Match returns 304
    const get1 = await handler.fetch(new Request(`https://mrt.example/v1/polls/${poll}`), env);
    expect(get1.status).toBe(200);
    expect(get1.headers.get("Cache-Control")).toBe("public, max-age=60");
    const etag = get1.headers.get("ETag");
    expect(etag).toBeTruthy();
    expect(await get1.json()).toEqual({ pollId: poll, counts: { bad: 2 }, total: 2 });

    const get304 = await handler.fetch(
      new Request(`https://mrt.example/v1/polls/${poll}`, {
        headers: { "If-None-Match": etag! },
      }),
      env
    );
    expect(get304.status).toBe(304);

    // Install 1 deletes vote
    const del1 = await handler.fetch(
      new Request(`https://mrt.example/v1/polls/${poll}/vote`, {
        method: "DELETE",
        headers: auth1,
      }),
      env
    );
    expect(await del1.json()).toEqual({
      pollId: poll,
      deleted: true,
      counts: { bad: 1 },
      total: 1,
    });
  });

  it("tracks movie ratings, summary endpoint, and DELETE /v1/me isolation", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db);
    const handler = createWorkerHandler({ cache: null, now: () => 1_760_000_000_000 });

    const auth1 = await setupInstall(handler, env, "c".repeat(64));
    const auth2 = await setupInstall(handler, env, "d".repeat(64));

    await handler.fetch(
      new Request("https://mrt.example/v1/movies/jaws-1975/rating", {
        method: "PUT",
        headers: auth1,
        body: JSON.stringify({ halfStars: 8 }),
      }),
      env
    );
    await handler.fetch(
      new Request("https://mrt.example/v1/movies/jaws-1975/rating", {
        method: "PUT",
        headers: auth2,
        body: JSON.stringify({ halfStars: 10 }),
      }),
      env
    );

    const movieRes = await handler.fetch(new Request("https://mrt.example/v1/movies/jaws-1975/ratings"), env);
    expect(await movieRes.json()).toEqual({
      movieId: "jaws-1975",
      count: 2,
      averageHalfStars: 9,
      histogram: [0, 0, 0, 0, 0, 0, 0, 1, 0, 1],
    });

    const summaryRes = await handler.fetch(new Request("https://mrt.example/v1/ratings/summary"), env);
    expect(summaryRes.headers.get("Cache-Control")).toBe("public, max-age=600");
    expect(await summaryRes.json()).toEqual({
      movies: {
        "jaws-1975": {
          count: 2,
          averageHalfStars: 9,
          histogram: [0, 0, 0, 0, 0, 0, 0, 1, 0, 1],
        },
      },
    });

    // Install 1 calls DELETE /v1/me -> Install 2's rating remains intact
    const delMe = await handler.fetch(
      new Request("https://mrt.example/v1/me", { method: "DELETE", headers: auth1 }),
      env
    );
    expect(await delMe.json()).toEqual({ deleted: true, removed: { votes: 0, ratings: 1, inbox: 0 } });

    const afterRes = await handler.fetch(new Request("https://mrt.example/v1/movies/jaws-1975/ratings"), env);
    expect(await afterRes.json()).toEqual({
      movieId: "jaws-1975",
      count: 1,
      averageHalfStars: 10,
      histogram: [0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
    });
  });

  it("enforces 1 per 10 min suggestion/mail cooldown and daily write limit", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db, { DAILY_WRITE_LIMIT: "3" as AppEnv["DAILY_WRITE_LIMIT"] });
    let clock = 1_760_000_000_000;
    const handler = createWorkerHandler({ cache: null, now: () => clock });
    const auth = await setupInstall(handler, env, "e".repeat(64));

    // Write 1: suggestion succeeds
    const s1 = await handler.fetch(
      new Request("https://mrt.example/v1/suggestions", {
        method: "POST",
        headers: auth,
        body: JSON.stringify({ title: "The Thing" }),
      }),
      env
    );
    expect(s1.status).toBe(201);

    // Immediate second suggestion hits 10-min cooldown
    clock += 60_000;
    const s2 = await handler.fetch(
      new Request("https://mrt.example/v1/suggestions", {
        method: "POST",
        headers: auth,
        body: JSON.stringify({ title: "Alien" }),
      }),
      env
    );
    expect(s2.status).toBe(429);
    const s2Json = (await s2.json()) as { error: string; retryAfter: number };
    expect(s2Json.error).toBe("rate_limited");
    expect(s2Json.retryAfter).toBe(540);

    // Write 2 & 3: votes succeed
    for (const opt of ["good", "bad"]) {
      const vr = await handler.fetch(
        new Request("https://mrt.example/v1/polls/Buzzsprout-1.good-bad/vote", {
          method: "PUT",
          headers: auth,
          body: JSON.stringify({ option: opt }),
        }),
        env
      );
      expect(vr.status).toBe(200);
    }

    // Write 4 exceeds daily cap (3)
    const v4 = await handler.fetch(
      new Request("https://mrt.example/v1/polls/Buzzsprout-1.good-bad/vote", {
        method: "PUT",
        headers: auth,
        body: JSON.stringify({ option: "good" }),
      }),
      env
    );
    expect(v4.status).toBe(429);
    const v4Json = (await v4.json()) as { error: string; retryAfter: number };
    expect(v4Json.error).toBe("rate_limited");
    expect(v4Json.retryAfter).toBeGreaterThan(0);

    // DELETE /v1/me is never blocked by daily write limit
    const delMe = await handler.fetch(
      new Request("https://mrt.example/v1/me", { method: "DELETE", headers: auth }),
      env
    );
    expect(delMe.status).toBe(200);
  });

  it("gates /admin/queue behind Cloudflare Access and supports JSON + HTML moderation", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db, {
      CF_ACCESS_ALLOWED_EMAILS: "themrtpodcast@gmail.com",
    });
    const handler = createWorkerHandler({ cache: null, now: () => 1_760_000_000_000 });
    const auth = await setupInstall(handler, env, "f".repeat(64));

    const mailRes = await handler.fetch(
      new Request("https://mrt.example/v1/mail", {
        method: "POST",
        headers: auth,
        body: JSON.stringify({ message: "Love the pod! <script>alert(1)</script>", creditName: "Pat" }),
      }),
      env
    );
    const { id } = (await mailRes.json()) as { id: string };

    // No Access header -> 403
    const noAuth = await handler.fetch(new Request("https://mrt.example/admin/queue"), env);
    expect(noAuth.status).toBe(403);

    // Wrong email -> 403
    const wrongEmail = await handler.fetch(
      new Request("https://mrt.example/admin/queue", {
        headers: { "Cf-Access-Authenticated-User-Email": "intruder@example.com" },
      }),
      env
    );
    expect(wrongEmail.status).toBe(403);

    // Allowed email JSON
    const okJson = await handler.fetch(
      new Request("https://mrt.example/admin/queue?status=new&format=json", {
        headers: { "Cf-Access-Authenticated-User-Email": "themrtpodcast@gmail.com" },
      }),
      env
    );
    expect(okJson.status).toBe(200);
    const q = (await okJson.json()) as { items: Array<{ id: string; kind: string }>; total: number };
    expect(q.total).toBe(1);
    expect(q.items[0]?.id).toBe(id);

    // Allowed email HTML escapes script tags
    const okHtml = await handler.fetch(
      new Request("https://mrt.example/admin/queue?status=new&format=html", {
        headers: { "Cf-Access-Authenticated-User-Email": "themrtpodcast@gmail.com" },
      }),
      env
    );
    const html = await okHtml.text();
    expect(html).not.toContain("<script>");
    expect(html).toContain("&lt;script&gt;alert(1)&lt;/script&gt;");

    // Approve via POST
    const postRes = await handler.fetch(
      new Request(`https://mrt.example/admin/queue/${id}`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Cf-Access-Authenticated-User-Email": "themrtpodcast@gmail.com",
        },
        body: JSON.stringify({ status: "approved" }),
      }),
      env
    );
    expect(postRes.status).toBe(200);
    expect(await postRes.json()).toEqual({ id, status: "approved" });

    // Dropped voice route returns 404
    const voiceRes = await handler.fetch(
      new Request("https://mrt.example/v1/voice", { method: "POST", headers: auth }),
      env
    );
    expect(voiceRes.status).toBe(404);
  });
});
