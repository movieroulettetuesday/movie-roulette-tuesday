export type ErrorCode =
  | "bad_request"
  | "unauthorized"
  | "forbidden"
  | "not_found"
  | "method_not_allowed"
  | "invalid_option"
  | "invalid_stars"
  | "rate_limited"
  | "internal_error";

export interface ApiErrorBody {
  error: ErrorCode;
  message: string;
  retryAfter?: number;
}

export type InboxKind = "suggestion" | "mail";
export type AdminStatus = "new" | "approved" | "archived" | "spam";

export interface AppEnv extends Env {
  PEPPER?: string;
  CK_KEY_ID?: string;
  CK_PRIVATE_KEY?: string;
  CK_API_BASE?: string;
  CF_ACCESS_TEAM_DOMAIN?: string;
  CF_ACCESS_AUD?: string;
  CF_ACCESS_ALLOWED_EMAILS?: string;
}

export interface RuntimeDeps {
  now?: () => number;
  fetchImpl?: typeof fetch;
  cache?: Cache | null;
  verifyAccessJwt?: (jwt: string, env: AppEnv) => Promise<string | null>;
}

export class ApiError extends Error {
  constructor(
    public readonly status: number,
    public readonly code: ErrorCode,
    message: string,
    public readonly retryAfter?: number
  ) {
    super(message);
  }
}
