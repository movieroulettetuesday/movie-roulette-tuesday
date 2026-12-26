import { ApiError, type AdminStatus } from "./types.js";

const HEX64 = /^[0-9a-f]{64}$/;
const SAFE_POLL_ID = /^[A-Za-z0-9._-]+$/;
// eslint-disable-next-line no-control-regex
const CONTROL_CHARS = /[\u0000-\u001f\u007f]/;

export const LIMITS = {
  id: 200,
  title: 120,
  note: 280,
  creditName: 60,
  category: 120,
  appVersion: 40,
  mailMessage: 2000,
  mailSubject: 120,
  bearerMin: 32,
  bearerMax: 128,
} as const;

export const VALID_ADMIN_STATUSES: readonly AdminStatus[] = [
  "new",
  "approved",
  "archived",
  "spam",
];

function codePointLength(s: string): number {
  return [...s].length;
}

export function isValidInstallHash(value: unknown): value is string {
  return typeof value === "string" && HEX64.test(value);
}

export function isValidBearerSecret(value: string): boolean {
  return (
    value.length >= LIMITS.bearerMin &&
    value.length <= LIMITS.bearerMax &&
    !CONTROL_CHARS.test(value) &&
    !/\s/.test(value)
  );
}

export function isValidPollId(pollId: string): boolean {
  return pollId.length > 0 && pollId.length <= LIMITS.id && SAFE_POLL_ID.test(pollId);
}

export function isValidMovieId(movieId: string): boolean {
  return movieId.length > 0 && movieId.length <= LIMITS.id && !CONTROL_CHARS.test(movieId);
}

/**
 * Mirrors iOS MRTCore PollFactory + Android relay validation:
 * - *.good-bad  -> good | bad
 * - *.recommend -> yes | no
 * - *.argument  -> tie | host-1..host-99
 * - overrides   -> opt-1..opt-99
 */
export function isOptionAllowed(pollId: string, option: string): boolean {
  if (pollId.endsWith(".good-bad")) return option === "good" || option === "bad";
  if (pollId.endsWith(".recommend")) return option === "yes" || option === "no";
  if (pollId.endsWith(".argument")) return option === "tie" || /^host-[1-9][0-9]?$/.test(option);
  return /^opt-[1-9][0-9]?$/.test(option);
}

export function isValidHalfStars(value: unknown): value is number {
  return typeof value === "number" && Number.isInteger(value) && value >= 1 && value <= 10;
}

export interface ValidatedSuggestion {
  title: string;
  category: string;
  note: string;
  creditName: string;
  appVersion: string;
}

export function validateSuggestionBody(raw: unknown): ValidatedSuggestion {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new ApiError(400, "bad_request", "Request body must be a JSON object.");
  }
  const obj = raw as Record<string, unknown>;
  if (typeof obj.title !== "string") {
    throw new ApiError(400, "bad_request", "title must be a string.");
  }
  const title = obj.title.trim();
  const category = typeof obj.category === "string" ? obj.category.trim() : "";
  const note = typeof obj.note === "string" ? obj.note.trim() : "";
  const creditName = typeof obj.creditName === "string" ? obj.creditName.trim() : "";
  const appVersion = typeof obj.appVersion === "string" ? obj.appVersion.trim() : "";

  if (obj.category !== undefined && typeof obj.category !== "string") {
    throw new ApiError(400, "bad_request", "category must be a string.");
  }
  if (obj.note !== undefined && typeof obj.note !== "string") {
    throw new ApiError(400, "bad_request", "note must be a string.");
  }
  if (obj.creditName !== undefined && typeof obj.creditName !== "string") {
    throw new ApiError(400, "bad_request", "creditName must be a string.");
  }
  if (obj.appVersion !== undefined && typeof obj.appVersion !== "string") {
    throw new ApiError(400, "bad_request", "appVersion must be a string.");
  }

  if (codePointLength(title) === 0 || codePointLength(title) > LIMITS.title) {
    throw new ApiError(400, "bad_request", "title must be 1..120 characters.");
  }
  if (codePointLength(note) > LIMITS.note) {
    throw new ApiError(400, "bad_request", "note must be at most 280 characters.");
  }
  if (codePointLength(creditName) > LIMITS.creditName) {
    throw new ApiError(400, "bad_request", "creditName must be at most 60 characters.");
  }
  if (codePointLength(category) > LIMITS.category) {
    throw new ApiError(400, "bad_request", "category must be at most 120 characters.");
  }
  if (codePointLength(appVersion) > LIMITS.appVersion) {
    throw new ApiError(400, "bad_request", "appVersion must be at most 40 characters.");
  }

  return { title, category, note, creditName, appVersion };
}

export interface ValidatedMail {
  message: string;
  subject: string;
  creditName: string;
  appVersion: string;
}

export function validateMailBody(raw: unknown): ValidatedMail {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new ApiError(400, "bad_request", "Request body must be a JSON object.");
  }
  const obj = raw as Record<string, unknown>;
  if (typeof obj.message !== "string") {
    throw new ApiError(400, "bad_request", "message must be a string.");
  }
  if (obj.subject !== undefined && typeof obj.subject !== "string") {
    throw new ApiError(400, "bad_request", "subject must be a string.");
  }
  if (obj.creditName !== undefined && typeof obj.creditName !== "string") {
    throw new ApiError(400, "bad_request", "creditName must be a string.");
  }
  if (obj.appVersion !== undefined && typeof obj.appVersion !== "string") {
    throw new ApiError(400, "bad_request", "appVersion must be a string.");
  }

  const message = obj.message.trim();
  const subject = typeof obj.subject === "string" ? obj.subject.trim() : "";
  const creditName = typeof obj.creditName === "string" ? obj.creditName.trim() : "";
  const appVersion = typeof obj.appVersion === "string" ? obj.appVersion.trim() : "";

  if (codePointLength(message) === 0 || codePointLength(message) > LIMITS.mailMessage) {
    throw new ApiError(400, "bad_request", "message must be 1..2000 characters.");
  }
  if (codePointLength(subject) > LIMITS.mailSubject) {
    throw new ApiError(400, "bad_request", "subject must be at most 120 characters.");
  }
  if (codePointLength(creditName) > LIMITS.creditName) {
    throw new ApiError(400, "bad_request", "creditName must be at most 60 characters.");
  }
  if (codePointLength(appVersion) > LIMITS.appVersion) {
    throw new ApiError(400, "bad_request", "appVersion must be at most 40 characters.");
  }

  return { message, subject, creditName, appVersion };
}

export function isValidAdminStatus(value: unknown): value is AdminStatus {
  return typeof value === "string" && (VALID_ADMIN_STATUSES as readonly string[]).includes(value);
}
