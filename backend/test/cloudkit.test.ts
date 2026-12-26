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

  it("imports PollVote, ListenerRating, and Suggestion idempotently with cursoring and prunes old install_writes", async () => {
    const { db, sqlite } = createTestD1();
    const { privatePem, publicPem } = await generateTestEcKeyPair();
    const nowMs = 1_760_000_000_000;

    // Seed an old install_writes row (5 days ago) to verify cron pruning
    const oldDay = Math.floor(nowMs / 86_400_000) - 5;
    sqlite.prepare("INSERT INTO install_writes (install, day, n) VALUES (?, ?, ?)").run("old-inst", oldDay, 12);

    const verifiedHeaders: string[] = [];
    const mockFetch: typeof fetch = async (input, init) => {
      const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
      const body = String(init?.body ?? "");
      const headers = new Headers(init?.headers);
      const date = headers.get("X-Apple-CloudKit-Request-ISO8601Date")!;
      const sig = headers.get("X-Apple-CloudKit-Request-SignatureV1")!;
      const keyId = headers.get("X-Apple-CloudKit-Request-KeyID")!;
      expect(keyId).toBe("test-ck-key-id");

      const subpath = new URL(url).pathname;
      const msg = await signatureMessage(date, body, subpath);
      const ok = verify(
        "sha256",
        Buffer.from(msg, "utf8"),
        createPublicKey(publicPem),
        Buffer.from(sig, "base64")
      );
      expect(ok).toBe(true);
      verifiedHeaders.push(subpath);

      const reqJson = JSON.parse(body) as { query: { recordType: string }; continuationMarker?: string };
      if (reqJson.query.recordType === "PollVote") {
        return Response.json({
          records: [
            {
              recordName: "vote-Buzzsprout-42.good-bad-" + "a".repeat(64),
              recordType: "PollVote",
              created: { timestamp: 1_759_000_001_000 },
              fields: {
                pollId: { value: "Buzzsprout-42.good-bad", type: "STRING" },
                option: { value: "good", type: "STRING" },
              },
            },
          ],
        });
      }
      if (reqJson.query.recordType === "ListenerRating") {
        return Response.json({
          records: [
            {
              recordName: "rating-jaws-1975-" + "b".repeat(64),
              recordType: "ListenerRating",
              created: { timestamp: 1_759_000_002_000 },
              fields: {
                movieId: { value: "jaws-1975", type: "STRING" },
                stars: { value: 4, type: "INT64" },
              },
            },
          ],
        });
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
    // Run a second time with the same records -> must remain idempotent (no double counts!)
    await handler.scheduled({} as ScheduledController, env, ctx);

    expect(verifiedHeaders.length).toBe(6);
    expect(await getPollTally(db, "Buzzsprout-42.good-bad")).toEqual({
      pollId: "Buzzsprout-42.good-bad",
      counts: { good: 1 },
      total: 1,
    });
    expect(await getMovieRatings(db, "jaws-1975")).toEqual({
      movieId: "jaws-1975",
      count: 1,
      averageHalfStars: 8,
      histogram: [0, 0, 0, 0, 0, 0, 0, 1, 0, 0],
    });

    const inboxRows = sqlite.prepare("SELECT id, kind, status FROM inbox").all() as Array<{
      id: string;
      kind: string;
      status: string;
    }>;
    expect(inboxRows).toEqual([{ id: "ck:suggestion-UUID-1", kind: "suggestion", status: "new" }]);

    // Old install_writes row must have been pruned
    const oldWrites = sqlite.prepare("SELECT * FROM install_writes WHERE install = 'old-inst'").all();
    expect(oldWrites.length).toBe(0);
  });
});
