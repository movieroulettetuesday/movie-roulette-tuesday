import type { AdminStatus, InboxKind } from "./types.js";

export const MS_PER_DAY = 86_400_000;
export const INBOX_COOLDOWN_SECONDS = 600;

export function utcDay(nowMs: number): number {
  return Math.floor(nowMs / MS_PER_DAY);
}

export function secondsUntilNextUtcDay(nowMs: number): number {
  const nextMidnight = (utcDay(nowMs) + 1) * MS_PER_DAY;
  return Math.max(1, Math.ceil((nextMidnight - nowMs) / 1000));
}

export function bumpInstallWriteStmt(
  db: D1Database,
  install: string,
  day: number
): D1PreparedStatement {
  return db
    .prepare(
      "INSERT INTO install_writes (install, day, n) VALUES (?, ?, 1) ON CONFLICT(install, day) DO UPDATE SET n = n + 1"
    )
    .bind(install, day);
}

export async function checkDailyWriteLimit(
  db: D1Database,
  install: string,
  nowMs: number,
  dailyLimit: number
): Promise<{ allowed: true } | { allowed: false; retryAfter: number }> {
  const day = utcDay(nowMs);
  const row = await db
    .prepare("SELECT n FROM install_writes WHERE install = ? AND day = ?")
    .bind(install, day)
    .first<{ n: number }>();
  if (row && row.n >= dailyLimit) {
    return { allowed: false, retryAfter: secondsUntilNextUtcDay(nowMs) };
  }
  return { allowed: true };
}

export async function installExists(db: D1Database, storedHash: string): Promise<boolean> {
  const row = await db
    .prepare("SELECT 1 AS ok FROM installs WHERE hash = ?")
    .bind(storedHash)
    .first<{ ok: number }>();
  return row !== null;
}

export async function registerInstallHash(
  db: D1Database,
  storedHash: string,
  nowMs: number
): Promise<void> {
  await db
    .prepare("INSERT OR IGNORE INTO installs (hash, created) VALUES (?, ?)")
    .bind(storedHash, nowMs)
    .run();
}

export interface PollTally {
  pollId: string;
  counts: Record<string, number>;
  total: number;
}

export async function getPollTally(db: D1Database, pollId: string): Promise<PollTally> {
  const result = await db
    .prepare("SELECT option, n FROM poll_counts WHERE poll_id = ? AND n > 0 ORDER BY option ASC")
    .bind(pollId)
    .all<{ option: string; n: number }>();
  const counts: Record<string, number> = {};
  let total = 0;
  for (const row of result.results) {
    counts[row.option] = row.n;
    total += row.n;
  }
  return { pollId, counts, total };
}

export async function upsertVoteAtomic(
  db: D1Database,
  pollId: string,
  install: string,
  option: string,
  nowMs: number,
  countWrite: boolean
): Promise<void> {
  const existing = await db
    .prepare("SELECT option FROM votes WHERE poll_id = ? AND install = ?")
    .bind(pollId, install)
    .first<{ option: string }>();

  const stmts: D1PreparedStatement[] = [];
  if (!existing) {
    stmts.push(
      db
        .prepare("INSERT INTO votes (poll_id, install, option, updated) VALUES (?, ?, ?, ?)")
        .bind(pollId, install, option, nowMs),
      db
        .prepare(
          "INSERT INTO poll_counts (poll_id, option, n) VALUES (?, ?, 1) ON CONFLICT(poll_id, option) DO UPDATE SET n = n + 1"
        )
        .bind(pollId, option)
    );
  } else if (existing.option !== option) {
    stmts.push(
      db
        .prepare("UPDATE votes SET option = ?, updated = ? WHERE poll_id = ? AND install = ?")
        .bind(option, nowMs, pollId, install),
      db
        .prepare("UPDATE poll_counts SET n = MAX(0, n - 1) WHERE poll_id = ? AND option = ?")
        .bind(pollId, existing.option),
      db
        .prepare("DELETE FROM poll_counts WHERE poll_id = ? AND option = ? AND n <= 0")
        .bind(pollId, existing.option),
      db
        .prepare(
          "INSERT INTO poll_counts (poll_id, option, n) VALUES (?, ?, 1) ON CONFLICT(poll_id, option) DO UPDATE SET n = n + 1"
        )
        .bind(pollId, option)
    );
  } else {
    stmts.push(
      db
        .prepare("UPDATE votes SET updated = ? WHERE poll_id = ? AND install = ?")
        .bind(nowMs, pollId, install)
    );
  }

  if (countWrite) {
    stmts.push(bumpInstallWriteStmt(db, install, utcDay(nowMs)));
  }

  await db.batch(stmts);
}

export async function deleteVoteAtomic(
  db: D1Database,
  pollId: string,
  install: string,
  nowMs: number
): Promise<boolean> {
  const existing = await db
    .prepare("SELECT option FROM votes WHERE poll_id = ? AND install = ?")
    .bind(pollId, install)
    .first<{ option: string }>();

  const day = utcDay(nowMs);
  if (!existing) {
    await db.batch([bumpInstallWriteStmt(db, install, day)]);
    return false;
  }

  await db.batch([
    db.prepare("DELETE FROM votes WHERE poll_id = ? AND install = ?").bind(pollId, install),
    db
      .prepare("UPDATE poll_counts SET n = MAX(0, n - 1) WHERE poll_id = ? AND option = ?")
      .bind(pollId, existing.option),
    db
      .prepare("DELETE FROM poll_counts WHERE poll_id = ? AND option = ? AND n <= 0")
      .bind(pollId, existing.option),
    bumpInstallWriteStmt(db, install, day),
  ]);
  return true;
}

export interface MovieRatingsSummary {
  count: number;
  averageHalfStars: number | null;
  histogram: number[];
}

function aggregateHistogram(rows: Array<{ half_stars: number; n: number }>): MovieRatingsSummary {
  const histogram = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  let count = 0;
  let weightedSum = 0;
  for (const row of rows) {
    if (row.half_stars >= 1 && row.half_stars <= 10 && row.n > 0) {
      histogram[row.half_stars - 1] = row.n;
      count += row.n;
      weightedSum += row.half_stars * row.n;
    }
  }
  const averageHalfStars = count === 0 ? null : Number((weightedSum / count).toFixed(4));
  return { count, averageHalfStars, histogram };
}

export async function getMovieRatings(
  db: D1Database,
  movieId: string
): Promise<MovieRatingsSummary & { movieId: string }> {
  const result = await db
    .prepare("SELECT half_stars, n FROM rating_counts WHERE movie_id = ? AND n > 0")
    .bind(movieId)
    .all<{ half_stars: number; n: number }>();
  return { movieId, ...aggregateHistogram(result.results) };
}

export async function getAllRatingsSummary(
  db: D1Database
): Promise<Record<string, MovieRatingsSummary>> {
  const result = await db
    .prepare(
      "SELECT movie_id, half_stars, n FROM rating_counts WHERE n > 0 ORDER BY movie_id ASC, half_stars ASC"
    )
    .all<{ movie_id: string; half_stars: number; n: number }>();

  const grouped = new Map<string, Array<{ half_stars: number; n: number }>>();
  for (const row of result.results) {
    let list = grouped.get(row.movie_id);
    if (!list) {
      list = [];
      grouped.set(row.movie_id, list);
    }
    list.push({ half_stars: row.half_stars, n: row.n });
  }

  const movies: Record<string, MovieRatingsSummary> = {};
  for (const [movieId, rows] of grouped.entries()) {
    movies[movieId] = aggregateHistogram(rows);
  }
  return movies;
}

export async function upsertRatingAtomic(
  db: D1Database,
  movieId: string,
  install: string,
  halfStars: number,
  nowMs: number,
  countWrite: boolean
): Promise<void> {
  const existing = await db
    .prepare("SELECT half_stars FROM ratings WHERE movie_id = ? AND install = ?")
    .bind(movieId, install)
    .first<{ half_stars: number }>();

  const stmts: D1PreparedStatement[] = [];
  if (!existing) {
    stmts.push(
      db
        .prepare("INSERT INTO ratings (movie_id, install, half_stars, updated) VALUES (?, ?, ?, ?)")
        .bind(movieId, install, halfStars, nowMs),
      db
        .prepare(
          "INSERT INTO rating_counts (movie_id, half_stars, n) VALUES (?, ?, 1) ON CONFLICT(movie_id, half_stars) DO UPDATE SET n = n + 1"
        )
        .bind(movieId, halfStars)
    );
  } else if (existing.half_stars !== halfStars) {
    stmts.push(
      db
        .prepare("UPDATE ratings SET half_stars = ?, updated = ? WHERE movie_id = ? AND install = ?")
        .bind(halfStars, nowMs, movieId, install),
      db
        .prepare(
          "UPDATE rating_counts SET n = MAX(0, n - 1) WHERE movie_id = ? AND half_stars = ?"
        )
        .bind(movieId, existing.half_stars),
      db
        .prepare("DELETE FROM rating_counts WHERE movie_id = ? AND half_stars = ? AND n <= 0")
        .bind(movieId, existing.half_stars),
      db
        .prepare(
          "INSERT INTO rating_counts (movie_id, half_stars, n) VALUES (?, ?, 1) ON CONFLICT(movie_id, half_stars) DO UPDATE SET n = n + 1"
        )
        .bind(movieId, halfStars)
    );
  } else {
    stmts.push(
      db
        .prepare("UPDATE ratings SET updated = ? WHERE movie_id = ? AND install = ?")
        .bind(nowMs, movieId, install)
    );
  }

  if (countWrite) {
    stmts.push(bumpInstallWriteStmt(db, install, utcDay(nowMs)));
  }

  await db.batch(stmts);
}

export async function deleteRatingAtomic(
  db: D1Database,
  movieId: string,
  install: string,
  nowMs: number
): Promise<boolean> {
  const existing = await db
    .prepare("SELECT half_stars FROM ratings WHERE movie_id = ? AND install = ?")
    .bind(movieId, install)
    .first<{ half_stars: number }>();

  const day = utcDay(nowMs);
  if (!existing) {
    await db.batch([bumpInstallWriteStmt(db, install, day)]);
    return false;
  }

  await db.batch([
    db.prepare("DELETE FROM ratings WHERE movie_id = ? AND install = ?").bind(movieId, install),
    db
      .prepare("UPDATE rating_counts SET n = MAX(0, n - 1) WHERE movie_id = ? AND half_stars = ?")
      .bind(movieId, existing.half_stars),
    db
      .prepare("DELETE FROM rating_counts WHERE movie_id = ? AND half_stars = ? AND n <= 0")
      .bind(movieId, existing.half_stars),
    bumpInstallWriteStmt(db, install, day),
  ]);
  return true;
}

export async function checkInboxCooldown(
  db: D1Database,
  install: string,
  kind: InboxKind,
  nowMs: number,
  cooldownSeconds: number = INBOX_COOLDOWN_SECONDS
): Promise<{ allowed: true } | { allowed: false; retryAfter: number }> {
  const row = await db
    .prepare("SELECT MAX(created) AS last_created FROM inbox WHERE install = ? AND kind = ?")
    .bind(install, kind)
    .first<{ last_created: number | null }>();
  if (row?.last_created !== null && row?.last_created !== undefined) {
    const elapsedMs = nowMs - row.last_created;
    const windowMs = cooldownSeconds * 1000;
    if (elapsedMs >= 0 && elapsedMs < windowMs) {
      return { allowed: false, retryAfter: Math.max(1, Math.ceil((windowMs - elapsedMs) / 1000)) };
    }
  }
  return { allowed: true };
}

export async function insertInboxAtomic(
  db: D1Database,
  id: string,
  install: string,
  kind: InboxKind,
  bodyJson: string,
  nowMs: number,
  countWrite: boolean
): Promise<void> {
  const stmts: D1PreparedStatement[] = [
    db
      .prepare(
        countWrite
          ? "INSERT INTO inbox (id, install, kind, body, status, created) VALUES (?, ?, ?, ?, 'new', ?)"
          : "INSERT OR IGNORE INTO inbox (id, install, kind, body, status, created) VALUES (?, ?, ?, ?, 'new', ?)"
      )
      .bind(id, install, kind, bodyJson, nowMs),
  ];
  if (countWrite) {
    stmts.push(bumpInstallWriteStmt(db, install, utcDay(nowMs)));
  }
  await db.batch(stmts);
}

export async function deleteMeAtomic(
  db: D1Database,
  install: string
): Promise<{ votes: number; ratings: number; inbox: number }> {
  const [votesRes, ratingsRes, inboxCountRow] = await Promise.all([
    db
      .prepare("SELECT poll_id, option FROM votes WHERE install = ?")
      .bind(install)
      .all<{ poll_id: string; option: string }>(),
    db
      .prepare("SELECT movie_id, half_stars FROM ratings WHERE install = ?")
      .bind(install)
      .all<{ movie_id: string; half_stars: number }>(),
    db
      .prepare("SELECT COUNT(*) AS c FROM inbox WHERE install = ?")
      .bind(install)
      .first<{ c: number }>(),
  ]);

  const stmts: D1PreparedStatement[] = [];
  for (const v of votesRes.results) {
    stmts.push(
      db
        .prepare("UPDATE poll_counts SET n = MAX(0, n - 1) WHERE poll_id = ? AND option = ?")
        .bind(v.poll_id, v.option),
      db
        .prepare("DELETE FROM poll_counts WHERE poll_id = ? AND option = ? AND n <= 0")
        .bind(v.poll_id, v.option)
    );
  }
  for (const r of ratingsRes.results) {
    stmts.push(
      db
        .prepare("UPDATE rating_counts SET n = MAX(0, n - 1) WHERE movie_id = ? AND half_stars = ?")
        .bind(r.movie_id, r.half_stars),
      db
        .prepare("DELETE FROM rating_counts WHERE movie_id = ? AND half_stars = ? AND n <= 0")
        .bind(r.movie_id, r.half_stars)
    );
  }

  stmts.push(
    db.prepare("DELETE FROM votes WHERE install = ?").bind(install),
    db.prepare("DELETE FROM ratings WHERE install = ?").bind(install),
    db.prepare("DELETE FROM inbox WHERE install = ?").bind(install),
    db.prepare("DELETE FROM install_writes WHERE install = ?").bind(install),
    db.prepare("DELETE FROM installs WHERE hash = ?").bind(install)
  );

  await db.batch(stmts);
  return {
    votes: votesRes.results.length,
    ratings: ratingsRes.results.length,
    inbox: inboxCountRow?.c ?? 0,
  };
}

export interface AdminInboxRow {
  id: string;
  kind: InboxKind;
  body: string;
  status: AdminStatus;
  created: number;
}

export async function listInbox(
  db: D1Database,
  opts: { status: AdminStatus | "all"; kind: InboxKind | "all"; limit: number }
): Promise<AdminInboxRow[]> {
  const clauses: string[] = [];
  const binds: unknown[] = [];
  if (opts.status !== "all") {
    clauses.push("status = ?");
    binds.push(opts.status);
  }
  if (opts.kind !== "all") {
    clauses.push("kind = ?");
    binds.push(opts.kind);
  }
  const where = clauses.length > 0 ? `WHERE ${clauses.join(" AND ")}` : "";
  const sql = `SELECT id, kind, body, status, created FROM inbox ${where} ORDER BY created DESC LIMIT ?`;
  binds.push(opts.limit);
  const res = await db.prepare(sql).bind(...binds).all<AdminInboxRow>();
  return res.results;
}

export async function updateInboxStatus(
  db: D1Database,
  id: string,
  status: AdminStatus
): Promise<boolean> {
  const res = await db
    .prepare("UPDATE inbox SET status = ? WHERE id = ?")
    .bind(status, id)
    .run();
  return (res.meta?.changes ?? 0) > 0;
}

export async function pruneOldInstallWrites(db: D1Database, nowMs: number): Promise<number> {
  const cutoffDay = utcDay(nowMs) - 2;
  const res = await db
    .prepare("DELETE FROM install_writes WHERE day < ?")
    .bind(cutoffDay)
    .run();
  return res.meta?.changes ?? 0;
}
