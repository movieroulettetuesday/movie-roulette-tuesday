// CloudKit Web Services Server-to-Server (S2S) importer for pre-1.4 iOS public DB records.
// Signature per Apple "Composing Web Service Requests":
//   message   = "<ISO8601 date>:<base64(sha256(body))>:<subpath>"
//   signature = base64(DER(ECDSA P-256 / SHA-256 over message))

import { sha256Hex } from "./crypto.js";
import { insertInboxAtomic, upsertRatingAtomic, upsertVoteAtomic } from "./db.js";
import type { AppEnv, RuntimeDeps } from "./types.js";
import { isOptionAllowed, isValidHalfStars, isValidMovieId, isValidPollId } from "./validation.js";

const HEX64_SUFFIX = /-([0-9a-f]{64})$/;
const OID_EC_PUBLIC_KEY = [0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01];
const OID_PRIME256V1 = [0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07];

export interface CloudKitFieldValue {
  value: string | number;
  type?: string;
}

export interface CloudKitQueryRecord {
  recordName: string;
  recordType: string;
  created?: { timestamp?: number };
  modified?: { timestamp?: number };
  fields?: Record<string, CloudKitFieldValue | undefined>;
}

export type MappedCloudKitRecord =
  | { action: "upsert_vote"; pollId: string; install: string; option: string; created: number }
  | { action: "upsert_rating"; movieId: string; install: string; halfStars: number; created: number }
  | {
      action: "insert_inbox";
      id: string;
      install: string;
      kind: "suggestion";
      body: {
        title: string;
        category: string;
        note: string;
        creditName: string;
        appVersion: string;
      };
      created: number;
    }
  | { action: "skip" };

function b64(bytes: ArrayBuffer | Uint8Array): string {
  const u8 = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  let s = "";
  for (const b of u8) s += String.fromCharCode(b);
  return btoa(s);
}

function unb64(text: string): Uint8Array {
  const bin = atob(text);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function derLength(n: number): number[] {
  if (n < 0x80) return [n];
  const bytes: number[] = [];
  let v = n;
  while (v > 0) {
    bytes.unshift(v & 0xff);
    v >>= 8;
  }
  return [0x80 | bytes.length, ...bytes];
}

function der(tag: number, content: Uint8Array | number[]): Uint8Array {
  const c = content instanceof Uint8Array ? [...content] : content;
  return new Uint8Array([tag, ...derLength(c.length), ...c]);
}

/** SEC1 "EC PRIVATE KEY" (openssl ecparam -genkey) -> PKCS#8 for WebCrypto. */
export function sec1ToPkcs8(sec1: Uint8Array): Uint8Array {
  const algorithm = der(0x30, [...OID_EC_PUBLIC_KEY, ...OID_PRIME256V1]);
  return der(0x30, [0x02, 0x01, 0x00, ...algorithm, ...der(0x04, sec1)]);
}

/** Imports ECDSA P-256 PEM private key (SEC1 or PKCS#8; supports literal \n). */
export async function importPrivateKey(pem: string): Promise<CryptoKey> {
  const text = pem.replace(/\\n/g, "\n").trim();
  const label = /-----BEGIN ([A-Z ]+)-----/.exec(text)?.[1] ?? "";
  const body = unb64(text.replace(/-----(BEGIN|END) [A-Z ]+-----/g, "").replace(/\s+/g, ""));
  const pkcs8 = label.startsWith("EC ") ? sec1ToPkcs8(body) : body;
  return crypto.subtle.importKey(
    "pkcs8",
    new Uint8Array(pkcs8),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"]
  );
}

/** WebCrypto ECDSA returns IEEE P1363 (r || s); CloudKit requires ASN.1 DER. */
export function p1363ToDer(sig: Uint8Array): Uint8Array {
  const encodeInt = (bytes: Uint8Array): Uint8Array => {
    let i = 0;
    while (i < bytes.length - 1 && bytes[i] === 0) i++;
    let v = [...bytes.slice(i)];
    if ((v[0] ?? 0) & 0x80) v = [0, ...v];
    return der(0x02, v);
  };
  const half = sig.length / 2;
  return der(0x30, [...encodeInt(sig.slice(0, half)), ...encodeInt(sig.slice(half))]);
}

export function isoDate(d: Date): string {
  return d.toISOString().replace(/\.\d{3}Z$/, "Z");
}

export async function signatureMessage(
  date: string,
  body: string,
  subpath: string
): Promise<string> {
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(body));
  return `${date}:${b64(hash)}:${subpath}`;
}

export async function signMessage(key: CryptoKey, message: string): Promise<string> {
  const raw = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(message)
  );
  return b64(p1363ToDer(new Uint8Array(raw)));
}

export function querySubpath(container: string, environment: string): string {
  return `/database/1/${container}/${environment}/public/records/query`;
}

async function extractCloudKitInstallId(recordName: string): Promise<string> {
  const match = HEX64_SUFFIX.exec(recordName);
  if (match?.[1]) return `ck:${match[1]}`;
  return `ck:${await sha256Hex(recordName)}`;
}

function stringField(record: CloudKitQueryRecord, key: string): string | null {
  const v = record.fields?.[key]?.value;
  return typeof v === "string" ? v : null;
}

function intField(record: CloudKitQueryRecord, key: string): number | null {
  const v = record.fields?.[key]?.value;
  return typeof v === "number" && Number.isInteger(v) ? v : null;
}

export async function mapCloudKitRecord(
  record: CloudKitQueryRecord,
  fallbackNowMs: number
): Promise<MappedCloudKitRecord> {
  const created =
    typeof record.created?.timestamp === "number" ? record.created.timestamp : fallbackNowMs;

  if (record.recordType === "PollVote") {
    const pollId = stringField(record, "pollId");
    const option = stringField(record, "option");
    if (!pollId || !option || !isValidPollId(pollId) || !isOptionAllowed(pollId, option)) {
      return { action: "skip" };
    }
    const install = await extractCloudKitInstallId(record.recordName);
    return { action: "upsert_vote", pollId, install, option, created };
  }

  if (record.recordType === "ListenerRating") {
    const movieId = stringField(record, "movieId");
    if (!movieId || !isValidMovieId(movieId)) return { action: "skip" };
    const halfRaw = intField(record, "halfStars");
    const starsRaw = intField(record, "stars");
    let halfStars: number | null = null;
    if (halfRaw !== null && isValidHalfStars(halfRaw)) {
      halfStars = halfRaw;
    } else if (starsRaw !== null && starsRaw >= 1 && starsRaw <= 5) {
      halfStars = starsRaw * 2;
    }
    if (halfStars === null) return { action: "skip" };
    const install = await extractCloudKitInstallId(record.recordName);
    return { action: "upsert_rating", movieId, install, halfStars, created };
  }

  if (record.recordType === "Suggestion") {
    const title = (stringField(record, "title") ?? "").trim();
    if (!title) return { action: "skip" };
    const category = (stringField(record, "category") ?? "").trim();
    const note = (stringField(record, "note") ?? "").trim();
    const creditName = (stringField(record, "creditName") ?? "").trim();
    const appVersion = (stringField(record, "appVersion") ?? "").trim();
    return {
      action: "insert_inbox",
      id: `ck:${record.recordName}`,
      install: "ck:suggestion",
      kind: "suggestion",
      body: { title, category, note, creditName, appVersion },
      created,
    };
  }

  return { action: "skip" };
}

export interface ImportTypeResult {
  imported: number;
  skipped: number;
  pages: number;
  status: "ok" | "forbidden" | "incomplete";
  warning?: string;
}

export interface ImportSummary {
  skipped: boolean;
  imported: { PollVote: number; ListenerRating: number; Suggestion: number };
  skippedRecords: { PollVote: number; ListenerRating: number; Suggestion: number };
  warnings: string[];
  types: Partial<Record<(typeof IMPORT_TYPES)[number], ImportTypeResult>>;
}

const IMPORT_TYPES = ["PollVote", "ListenerRating", "Suggestion"] as const;
const MAX_PAGES_PER_TYPE = 20;
const RESULTS_LIMIT = 200;

async function saveImportCursor(
  db: D1Database,
  recordType: string,
  lastCreateTime: number,
  updated: number,
  importedCount: number,
  skippedCount: number,
  lastStatus: string
): Promise<void> {
  await db
    .prepare(
      `INSERT INTO import_cursors (
         record_type, last_create_time, updated, imported_count, skipped_count, last_status
       ) VALUES (?, ?, ?, ?, ?, ?)
       ON CONFLICT(record_type) DO UPDATE SET
         last_create_time = excluded.last_create_time,
         updated = CASE WHEN excluded.last_status = 'ok' THEN excluded.updated ELSE import_cursors.updated END,
         imported_count = excluded.imported_count,
         skipped_count = excluded.skipped_count,
         last_status = excluded.last_status`
    )
    .bind(recordType, lastCreateTime, updated, importedCount, skippedCount, lastStatus)
    .run();
}

export async function runCloudKitImport(
  env: AppEnv,
  deps: RuntimeDeps = {}
): Promise<ImportSummary> {
  const empty = { PollVote: 0, ListenerRating: 0, Suggestion: 0 };
  if (!env.CK_KEY_ID || !env.CK_PRIVATE_KEY) {
    return {
      skipped: true,
      imported: { ...empty },
      skippedRecords: { ...empty },
      warnings: [],
      types: {},
    };
  }

  const nowMs = deps.now ? deps.now() : Date.now();
  const fetchImpl = deps.fetchImpl ?? fetch;
  const apiBase = env.CK_API_BASE ?? "https://api.apple-cloudkit.com";
  const subpath = querySubpath(env.CK_CONTAINER, env.CK_ENVIRONMENT);
  const key = await importPrivateKey(env.CK_PRIVATE_KEY);

  const imported = { ...empty };
  const skippedRecords = { ...empty };
  const warnings: string[] = [];
  const types: ImportSummary["types"] = {};

  for (const recordType of IMPORT_TYPES) {
    const cursorRow = await env.DB.prepare(
      "SELECT last_create_time, updated FROM import_cursors WHERE record_type = ?"
    )
      .bind(recordType)
      .first<{ last_create_time: number; updated: number }>();

    let maxCreateTime = cursorRow?.last_create_time ?? 0;
    let continuationMarker: string | undefined;
    let pages = 0;
    let typeImported = 0;
    let typeSkipped = 0;
    let forbidden = false;
    let incomplete = false;

    for (let page = 0; page < MAX_PAGES_PER_TYPE; page++) {
      // Production does not mark ___createTime QUERYABLE on PollVote/ListenerRating.
      // Query the record type with no filter/sort and page with continuationMarker.
      const payload: Record<string, unknown> = {
        query: { recordType },
        resultsLimit: RESULTS_LIMIT,
      };
      if (continuationMarker) payload.continuationMarker = continuationMarker;

      const body = JSON.stringify(payload);
      const date = isoDate(new Date(nowMs));
      const signature = await signMessage(key, await signatureMessage(date, body, subpath));

      const res = await fetchImpl(apiBase + subpath, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Apple-CloudKit-Request-KeyID": env.CK_KEY_ID,
          "X-Apple-CloudKit-Request-ISO8601Date": date,
          "X-Apple-CloudKit-Request-SignatureV1": signature,
        },
        body,
      });

      if (res.status === 403) {
        forbidden = true;
        const warning = `CloudKit query forbidden for ${recordType}: HTTP 403`;
        warnings.push(warning);
        console.warn(JSON.stringify({ message: "cloudkit_import_forbidden", recordType, status: 403 }));
        break;
      }

      if (!res.ok) {
        throw new Error(`CloudKit query failed for ${recordType}: HTTP ${res.status}`);
      }

      pages++;
      const data = (await res.json()) as {
        records?: CloudKitQueryRecord[];
        continuationMarker?: string;
      };
      const records = data.records ?? [];

      for (const rec of records) {
        const ts = rec.created?.timestamp;
        if (typeof ts === "number" && ts > maxCreateTime) maxCreateTime = ts;

        const mapped = await mapCloudKitRecord(rec, nowMs);
        if (mapped.action === "upsert_vote") {
          await upsertVoteAtomic(env.DB, mapped.pollId, mapped.install, mapped.option, mapped.created, false);
          typeImported++;
        } else if (mapped.action === "upsert_rating") {
          await upsertRatingAtomic(env.DB, mapped.movieId, mapped.install, mapped.halfStars, mapped.created, false);
          typeImported++;
        } else if (mapped.action === "insert_inbox") {
          await insertInboxAtomic(
            env.DB,
            mapped.id,
            mapped.install,
            mapped.kind,
            JSON.stringify(mapped.body),
            mapped.created,
            false
          );
          typeImported++;
        } else {
          typeSkipped++;
        }
      }

      continuationMarker = data.continuationMarker;
      if (!continuationMarker || records.length === 0) {
        continuationMarker = undefined;
        break;
      }
      if (page === MAX_PAGES_PER_TYPE - 1 && continuationMarker) {
        incomplete = true;
        const warning = `CloudKit import for ${recordType} stopped at the ${MAX_PAGES_PER_TYPE}-page cap with more records remaining`;
        warnings.push(warning);
      }
    }

    imported[recordType] = typeImported;
    skippedRecords[recordType] = typeSkipped;

    const status: ImportTypeResult["status"] = forbidden ? "forbidden" : incomplete ? "incomplete" : "ok";
    const result: ImportTypeResult = {
      imported: typeImported,
      skipped: typeSkipped,
      pages,
      status,
    };
    if (forbidden) result.warning = `CloudKit query forbidden for ${recordType}: HTTP 403`;
    if (incomplete) result.warning = `CloudKit import for ${recordType} hit the page cap`;
    types[recordType] = result;

    const previousUpdated = cursorRow?.updated ?? 0;
    await saveImportCursor(
      env.DB,
      recordType,
      maxCreateTime,
      status === "ok" ? nowMs : previousUpdated,
      typeImported,
      typeSkipped,
      status
    );
  }

  return { skipped: false, imported, skippedRecords, warnings, types };
}
