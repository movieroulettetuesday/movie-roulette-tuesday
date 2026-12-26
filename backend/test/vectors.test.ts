import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { mapCloudKitRecord, type CloudKitQueryRecord } from "../src/cloudkit.js";
import { sha256Hex } from "../src/crypto.js";
import { createWorkerHandler } from "../src/index.js";
import type { AppEnv } from "../src/types.js";
import { createTestD1 } from "./d1-shim.js";

const vectors = JSON.parse(
  readFileSync(new URL("../contract/vectors.json", import.meta.url), "utf8")
);

function makeEnv(db: D1Database): AppEnv {
  return {
    DB: db,
    CK_CONTAINER: "iCloud.com.movieroulettetuesday.app",
    CK_ENVIRONMENT: "production",
    DAILY_WRITE_LIMIT: "200",
    PEPPER: "test-pepper-do-not-use-in-prod",
  } as AppEnv;
}

async function registerSecret(
  handler: ReturnType<typeof createWorkerHandler>,
  env: AppEnv,
  secret: string
): Promise<void> {
  const installHash = await sha256Hex(secret);
  const res = await handler.fetch(
    new Request("https://mrt.example/v1/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ installHash }),
    }),
    env
  );
  expect(res.status).toBe(201);
}

describe("Shared contract vectors (contract/vectors.json)", () => {
  it("runs all register vectors", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db);
    const handler = createWorkerHandler({ cache: null, now: () => 1_760_000_000_000 });

    for (const v of vectors.register) {
      const res = await handler.fetch(
        new Request("https://mrt.example/v1/register", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(v.body),
        }),
        env
      );
      expect(res.status, v.name).toBe(v.expectedStatus);
      const json = (await res.json()) as Record<string, unknown>;
      if (v.expectedBody) expect(json, v.name).toEqual(v.expectedBody);
      if (v.expectedError) expect(json.error, v.name).toBe(v.expectedError);
    }
  });

  it("runs all auth vectors", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db);
    const handler = createWorkerHandler({ cache: null, now: () => 1_760_000_000_000 });

    for (const v of vectors.auth) {
      const headers: Record<string, string> = { "Content-Type": "application/json", ...(v.headers ?? {}) };
      if (v.bearerSecret) headers.Authorization = `Bearer ${v.bearerSecret}`;
      const res = await handler.fetch(
        new Request("https://mrt.example" + v.path, {
          method: v.method,
          headers,
          body: v.body ? JSON.stringify(v.body) : undefined,
        }),
        env
      );
      expect(res.status, v.name).toBe(v.expectedStatus);
      const json = (await res.json()) as Record<string, unknown>;
      expect(json.error, v.name).toBe(v.expectedError);
    }
  });

  it("runs all pollOptions vectors", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db);
    const handler = createWorkerHandler({ cache: null, now: () => 1_760_000_000_000 });
    const secret = "1".repeat(64);
    await registerSecret(handler, env, secret);

    for (const v of vectors.pollOptions) {
      const res = await handler.fetch(
        new Request(`https://mrt.example/v1/polls/${encodeURIComponent(v.pollId)}/vote`, {
          method: "PUT",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${secret}`,
          },
          body: JSON.stringify({ option: v.option }),
        }),
        env
      );
      expect(res.status, `${v.pollId} -> ${v.option}`).toBe(v.expectedStatus);
      if (v.expectedError) {
        const json = (await res.json()) as Record<string, unknown>;
        expect(json.error).toBe(v.expectedError);
      }
    }
  });

  it("runs all ratings vectors", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db);
    const handler = createWorkerHandler({ cache: null, now: () => 1_760_000_000_000 });
    const secret = "2".repeat(64);
    await registerSecret(handler, env, secret);

    for (const v of vectors.ratings) {
      const res = await handler.fetch(
        new Request(`https://mrt.example/v1/movies/${encodeURIComponent(v.movieId)}/rating`, {
          method: "PUT",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${secret}`,
          },
          body: JSON.stringify({ halfStars: v.halfStars }),
        }),
        env
      );
      expect(res.status, `halfStars=${String(v.halfStars)}`).toBe(v.expectedStatus);
      if (v.expectedError) {
        const json = (await res.json()) as Record<string, unknown>;
        expect(json.error).toBe(v.expectedError);
      }
    }
  });

  it("runs all suggestions vectors", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db);
    let clock = 1_760_000_000_000;
    const handler = createWorkerHandler({ cache: null, now: () => clock });
    const secret = "3".repeat(64);
    await registerSecret(handler, env, secret);

    for (const v of vectors.suggestions) {
      clock += 700_000;
      const res = await handler.fetch(
        new Request("https://mrt.example/v1/suggestions", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${secret}`,
          },
          body: JSON.stringify(v.body),
        }),
        env
      );
      expect(res.status, v.name).toBe(v.expectedStatus);
      if (v.expectedError) {
        const json = (await res.json()) as Record<string, unknown>;
        expect(json.error, v.name).toBe(v.expectedError);
      }
    }
  });

  it("runs all mail vectors", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db);
    let clock = 1_760_000_000_000;
    const handler = createWorkerHandler({ cache: null, now: () => clock });
    const secret = "4".repeat(64);
    await registerSecret(handler, env, secret);

    for (const v of vectors.mail) {
      clock += 700_000;
      const res = await handler.fetch(
        new Request("https://mrt.example/v1/mail", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${secret}`,
          },
          body: JSON.stringify(v.body),
        }),
        env
      );
      expect(res.status, v.name).toBe(v.expectedStatus);
      if (v.expectedError) {
        const json = (await res.json()) as Record<string, unknown>;
        expect(json.error, v.name).toBe(v.expectedError);
      }
    }
  });

  it("runs the deleteMe vector", async () => {
    const { db } = createTestD1();
    const env = makeEnv(db);
    const handler = createWorkerHandler({ cache: null, now: () => 1_760_000_000_000 });
    const secret = "5".repeat(64);
    await registerSecret(handler, env, secret);
    const auth = { "Content-Type": "application/json", Authorization: `Bearer ${secret}` };

    for (const vote of vectors.deleteMe.setup.votes) {
      const r = await handler.fetch(
        new Request(`https://mrt.example/v1/polls/${vote.pollId}/vote`, {
          method: "PUT",
          headers: auth,
          body: JSON.stringify({ option: vote.option }),
        }),
        env
      );
      expect(r.status).toBe(200);
    }
    for (const rating of vectors.deleteMe.setup.ratings) {
      const r = await handler.fetch(
        new Request(`https://mrt.example/v1/movies/${rating.movieId}/rating`, {
          method: "PUT",
          headers: auth,
          body: JSON.stringify({ halfStars: rating.halfStars }),
        }),
        env
      );
      expect(r.status).toBe(200);
    }
    const sugRes = await handler.fetch(
      new Request("https://mrt.example/v1/suggestions", {
        method: "POST",
        headers: auth,
        body: JSON.stringify(vectors.deleteMe.setup.suggestion),
      }),
      env
    );
    expect(sugRes.status).toBe(201);

    const delRes = await handler.fetch(
      new Request("https://mrt.example/v1/me", { method: "DELETE", headers: auth }),
      env
    );
    expect(delRes.status).toBe(200);
    expect(await delRes.json()).toEqual({
      deleted: true,
      removed: vectors.deleteMe.expectedRemoved,
    });

    // Post-delete auth must fail with 401
    const afterRes = await handler.fetch(
      new Request("https://mrt.example/v1/me", { method: "DELETE", headers: auth }),
      env
    );
    expect(afterRes.status).toBe(vectors.deleteMe.postDeleteAuthStatus);
  });

  it("runs all cloudkitImport vectors", async () => {
    for (const v of vectors.cloudkitImport) {
      const mapped = await mapCloudKitRecord(v.record as CloudKitQueryRecord, 1_760_000_000_000);
      expect(mapped.action, v.name).toBe(v.expected.action);
      if (mapped.action === "upsert_vote") {
        expect(mapped.pollId).toBe(v.expected.pollId);
        expect(mapped.install).toBe(v.expected.install);
        expect(mapped.option).toBe(v.expected.option);
      } else if (mapped.action === "upsert_rating") {
        expect(mapped.movieId).toBe(v.expected.movieId);
        expect(mapped.install).toBe(v.expected.install);
        expect(mapped.halfStars).toBe(v.expected.halfStars);
      } else if (mapped.action === "insert_inbox") {
        expect(mapped.id).toBe(v.expected.id);
        expect(mapped.kind).toBe(v.expected.kind);
        expect(mapped.body.title).toBe(v.expected.title);
      }
    }
  });
});
