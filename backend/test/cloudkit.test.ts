import { createPublicKey, verify } from "node:crypto";
import { describe, expect, it } from "vitest";
import {
  importPrivateKey,
  isoDate,
  querySubpath,
  runCloudKitImport,
  signatureMessage,
  signMessage,
} from "../src/cloudkit.js";
import { getMovieRatings, getPollTally } from "../src/db.js";
import { createWorkerHandler } from "../src/index.js";
import type { AppEnv } from "../src/types.js";
import { createTestD1 } from "./d1-shim.js";

async function generateTestEcKeyPair(): Promise<{ privatePem: string; publicPem: string }> {
  const pair = (await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"]
  )) as CryptoKeyPair;
  const privDer = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
  const pubDer = new Uint8Array((await crypto.subtle.exportKey("spki", pair.publicKey)) as ArrayBuffer);
  const toPem = (bytes: Uint8Array, label: string) => {
    const b64 = Buffer.from(bytes).toString("base64").match(/.{1,64}/g)?.join("\n") ?? "";
    return `-----BEGIN ${label}-----\n${b64}\n-----END ${label}-----`;
  };
  return {
    privatePem: toPem(privDer, "PRIVATE KEY"),
    publicPem: toPem(pubDer, "PUBLIC KEY"),
  };
}

function voteRecord(suffix: string, option: string, pollId = "Buzzsprout-42.good-bad") {
  return {
    recordName: `vote-${pollId}-${suffix.repeat(64)}`,
    recordType: "PollVote",
    created: { timestamp: 1_759_000_001_000 },
    fields: {
      pollId: { value: pollId, type: "STRING" },
      option: { value: option, type: "STRING" },
    },
  };
}

function ratingRecord(suffix: string, halfStars: number | null, stars: number, movieId = "jaws-1975") {
  const fields: Record<string, { value: string | number; type: string }> = {
    movieId: { value: movieId, type: "STRING" },
    stars: { value: stars, type: "INT64" },
  };
  if (halfStars !== null) fields.halfStars = { value: halfStars, type: "INT64" };
  return {
    recordName: `rating-${movieId}-${suffix.repeat(64)}`,
    recordType: "ListenerRating",
    created: { timestamp: 1_759_000_002_000 },
    fields,
  };
}

describe("CloudKit S2S signing, import cron, and install_writes pruning", () => {
  it("produces a valid ASN.1 DER ECDSA P-256 signature verifiable by the public key", async () => {
    const { privatePem, publicPem } = await generateTestEcKeyPair();
    const key = await importPrivateKey(privatePem);
    const subpath = querySubpath("iCloud.com.movieroulettetuesday.app", "production");
    const date = isoDate(new Date("2026-12-26T12:00:00.000Z"));
    const body = JSON.stringify({ query: { recordType: "PollVote" } });
    const msg = await signatureMessage(date, body, subpath);
    const sigB64 = await signMessage(key, msg);

    const ok = verify(
      "sha256",
      Buffer.from(msg, "utf8"),
      createPublicKey(publicPem),
      Buffer.from(sigB64, "base64")
    );
    expect(ok).toBe(true);
  });

  it("skips gracefully when CK_KEY_ID / CK_PRIVATE_KEY are not configured", async () => {
    const { db } = createTestD1();
    const env = {
      DB: db,
      CK_CONTAINER: "iCloud.com.movieroulettetuesday.app",
      CK_ENVIRONMENT: "production",
      DAILY_WRITE_LIMIT: "200",
    } as AppEnv;
    const summary = await runCloudKitImport(env);
    expect(summary.skipped).toBe(true);
  });

  it("queries without ___createTime filter/sort, pages continuationMarker, and re-imports idempotently", async () => {
    const { db, sqlite } = createTestD1();
    const { privatePem, publicPem } = await generateTestEcKeyPair();
    const nowMs = 1_760_000_000_000;

    const oldDay = Math.floor(nowMs / 86_400_000) - 5;
    sqlite.prepare("INSERT INTO install_writes (install, day, n) VALUES (?, ?, ?)").run("old-inst", oldDay, 12);

    const payloads: Array<Record<string, unknown>> = [];
    const mockFetch: typeof fetch = async (input, init) => {
      const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
      const body = String(init?.body ?? "");
      const headers = new Headers(init?.headers);
      const date = headers.get("X-Apple-CloudKit-Request-ISO8601Date")!;
      const sig = headers.get("X-Apple-CloudKit-Request-SignatureV1")!;
      expect(headers.get("X-Apple-CloudKit-Request-KeyID")).toBe("test-ck-key-id");

      const subpath = new URL(url).pathname;
      const msg = await signatureMessage(date, body, subpath);
      const ok = verify(
        "sha256",
        Buffer.from(msg, "utf8"),
        createPublicKey(publicPem),
        Buffer.from(sig, "base64")
      );
      expect(ok).toBe(true);

      const reqJson = JSON.parse(body) as {
        query: { recordType: string; filterBy?: unknown; sortBy?: unknown };
        continuationMarker?: string;
      };
      payloads.push(reqJson as unknown as Record<string, unknown>);
      expect(reqJson.query.filterBy).toBeUndefined();
      expect(reqJson.query.sortBy).toBeUndefined();
      expect(body).not.toContain("___createTime");

      if (reqJson.query.recordType === "PollVote") {
        if (!reqJson.continuationMarker) {
          return Response.json({
            records: [voteRecord("a", "good")],
            continuationMarker: "poll-page-2",
          });
        }
        expect(reqJson.continuationMarker).toBe("poll-page-2");
        return Response.json({ records: [voteRecord("c", "bad")] });
      }
      if (reqJson.query.recordType === "ListenerRating") {
        if (!reqJson.continuationMarker) {
          return Response.json({
            records: [ratingRecord("b", null, 4)],
            continuationMarker: "rating-page-2",
          });
        }
        expect(reqJson.continuationMarker).toBe("rating-page-2");
        return Response.json({ records: [ratingRecord("d", 9, 5)] });
      }
      return Response.json({
        records: [
          {
            recordName: "suggestion-UUID-1",
            recordType: "Suggestion",
            created: { timestamp: 1_759_000_003_000 },
            fields: {
              title: { value: "Tremors", type: "STRING" },
              note: { value: "Classic", type: "STRING" },
              creditName: { value: "Burt", type: "STRING" },
              appVersion: { value: "1.1 (5)", type: "STRING" },
            },
          },
        ],
      });
    };

    const env = {
      DB: db,
      CK_CONTAINER: "iCloud.com.movieroulettetuesday.app",
      CK_ENVIRONMENT: "production",
      DAILY_WRITE_LIMIT: "200",
      CK_KEY_ID: "test-ck-key-id",
      CK_PRIVATE_KEY: privatePem,
    } as AppEnv;

    const handler = createWorkerHandler({ now: () => nowMs, fetchImpl: mockFetch });
    const ctx = { waitUntil: (_p: Promise<unknown>) => {} } as unknown as ExecutionContext;
    await handler.scheduled({} as ScheduledController, env, ctx);
    await handler.scheduled({} as ScheduledController, env, ctx);

    expect(payloads.length).toBe(10);
    expect(payloads.some((p) => p.continuationMarker === "poll-page-2")).toBe(true);
    expect(payloads.some((p) => p.continuationMarker === "rating-page-2")).toBe(true);

    expect(await getPollTally(db, "Buzzsprout-42.good-bad")).toEqual({
      pollId: "Buzzsprout-42.good-bad",
      counts: { bad: 1, good: 1 },
      total: 2,
    });
    expect(await getMovieRatings(db, "jaws-1975")).toEqual({
      movieId: "jaws-1975",
      count: 2,
      averageHalfStars: 8.5,
      histogram: [0, 0, 0, 0, 0, 0, 0, 1, 1, 0],
    });

    const inboxRows = sqlite.prepare("SELECT id, kind, status FROM inbox").all();
    expect(inboxRows).toEqual([{ id: "ck:suggestion-UUID-1", kind: "suggestion", status: "new" }]);

    const cursors = sqlite
      .prepare(
        "SELECT record_type, updated, imported_count, skipped_count, last_status FROM import_cursors ORDER BY record_type"
      )
      .all();
    expect(cursors).toEqual([
      { record_type: "ListenerRating", updated: nowMs, imported_count: 2, skipped_count: 0, last_status: "ok" },
      { record_type: "PollVote", updated: nowMs, imported_count: 2, skipped_count: 0, last_status: "ok" },
      { record_type: "Suggestion", updated: nowMs, imported_count: 1, skipped_count: 0, last_status: "ok" },
    ]);

    const oldWrites = sqlite.prepare("SELECT * FROM install_writes WHERE install = 'old-inst'").all();
    expect(oldWrites.length).toBe(0);
  });

  it("continues PollVote and ListenerRating import when Suggestion returns HTTP 403", async () => {
    const { db, sqlite } = createTestD1();
    const { privatePem } = await generateTestEcKeyPair();
    const nowMs = 1_760_000_100_000;

    const mockFetch: typeof fetch = async (_input, init) => {
      const reqJson = JSON.parse(String(init?.body ?? "")) as { query: { recordType: string } };
      if (reqJson.query.recordType === "Suggestion") {
        return Response.json(
          { reason: "User does not have READ access", serverErrorCode: "ACCESS_DENIED" },
          { status: 403 }
        );
      }
      if (reqJson.query.recordType === "PollVote") {
        return Response.json({ records: [voteRecord("a", "good")] });
      }
      return Response.json({ records: [ratingRecord("b", 7, 4)] });
    };

    const env = {
      DB: db,
      CK_CONTAINER: "iCloud.com.movieroulettetuesday.app",
      CK_ENVIRONMENT: "production",
      DAILY_WRITE_LIMIT: "200",
      CK_KEY_ID: "test-ck-key-id",
      CK_PRIVATE_KEY: privatePem,
    } as AppEnv;

    const summary = await runCloudKitImport(env, { now: () => nowMs, fetchImpl: mockFetch });
    expect(summary.skipped).toBe(false);
    expect(summary.imported).toEqual({ PollVote: 1, ListenerRating: 1, Suggestion: 0 });
    expect(summary.types.Suggestion?.status).toBe("forbidden");
    expect(summary.warnings.some((w) => w.includes("Suggestion") && w.includes("403"))).toBe(true);

    expect(await getPollTally(db, "Buzzsprout-42.good-bad")).toEqual({
      pollId: "Buzzsprout-42.good-bad",
      counts: { good: 1 },
      total: 1,
    });
    expect(await getMovieRatings(db, "jaws-1975")).toEqual({
      movieId: "jaws-1975",
      count: 1,
      averageHalfStars: 7,
      histogram: [0, 0, 0, 0, 0, 0, 1, 0, 0, 0],
    });
    expect(sqlite.prepare("SELECT COUNT(*) AS n FROM inbox").get()).toEqual({ n: 0 });

    const suggestionCursor = sqlite
      .prepare("SELECT last_status, imported_count, updated FROM import_cursors WHERE record_type = 'Suggestion'")
      .get();
    expect(suggestionCursor).toEqual({ last_status: "forbidden", imported_count: 0, updated: 0 });
  });

  it("adjusts counters when a re-imported vote or rating changes, without double counting", async () => {
    const { db } = createTestD1();
    const { privatePem } = await generateTestEcKeyPair();
    let option = "good";
    let halfStars = 6;

    const mockFetch: typeof fetch = async (_input, init) => {
      const reqJson = JSON.parse(String(init?.body ?? "")) as { query: { recordType: string } };
      if (reqJson.query.recordType === "PollVote") {
        return Response.json({ records: [voteRecord("a", option)] });
      }
      if (reqJson.query.recordType === "ListenerRating") {
        return Response.json({ records: [ratingRecord("b", halfStars, 3)] });
      }
      return Response.json({ records: [] });
    };

    const env = {
      DB: db,
      CK_CONTAINER: "iCloud.com.movieroulettetuesday.app",
      CK_ENVIRONMENT: "production",
      DAILY_WRITE_LIMIT: "200",
      CK_KEY_ID: "test-ck-key-id",
      CK_PRIVATE_KEY: privatePem,
    } as AppEnv;

    await runCloudKitImport(env, { now: () => 1_760_000_000_000, fetchImpl: mockFetch });
    option = "bad";
    halfStars = 10;
    await runCloudKitImport(env, { now: () => 1_760_000_100_000, fetchImpl: mockFetch });

    expect(await getPollTally(db, "Buzzsprout-42.good-bad")).toEqual({
      pollId: "Buzzsprout-42.good-bad",
      counts: { bad: 1 },
      total: 1,
    });
    expect(await getMovieRatings(db, "jaws-1975")).toEqual({
      movieId: "jaws-1975",
      count: 1,
      averageHalfStars: 10,
      histogram: [0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
    });
  });
});
