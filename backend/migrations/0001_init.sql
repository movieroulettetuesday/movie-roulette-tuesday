-- Movie Roulette Tuesday Community Backend (Phase A, 1.4+)
-- Strictly $0 Cloudflare D1 schema. No R2, no email sending, no voice notes.

CREATE TABLE IF NOT EXISTS installs (
  hash TEXT PRIMARY KEY,
  created INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS votes (
  poll_id TEXT NOT NULL,
  install TEXT NOT NULL,
  option TEXT NOT NULL,
  updated INTEGER NOT NULL,
  PRIMARY KEY (poll_id, install)
);
CREATE INDEX IF NOT EXISTS idx_votes_install ON votes (install);

CREATE TABLE IF NOT EXISTS ratings (
  movie_id TEXT NOT NULL,
  install TEXT NOT NULL,
  half_stars INTEGER NOT NULL CHECK (half_stars BETWEEN 1 AND 10),
  updated INTEGER NOT NULL,
  PRIMARY KEY (movie_id, install)
);
CREATE INDEX IF NOT EXISTS idx_ratings_install ON ratings (install);

CREATE TABLE IF NOT EXISTS inbox (
  id TEXT PRIMARY KEY,
  install TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('suggestion', 'mail')),
  body TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'approved', 'archived', 'spam')),
  created INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_inbox_install_kind_created ON inbox (install, kind, created DESC);
CREATE INDEX IF NOT EXISTS idx_inbox_status_created ON inbox (status, created DESC);

CREATE TABLE IF NOT EXISTS poll_counts (
  poll_id TEXT NOT NULL,
  option TEXT NOT NULL,
  n INTEGER NOT NULL CHECK (n >= 0),
  PRIMARY KEY (poll_id, option)
);

CREATE TABLE IF NOT EXISTS rating_counts (
  movie_id TEXT NOT NULL,
  half_stars INTEGER NOT NULL CHECK (half_stars BETWEEN 1 AND 10),
  n INTEGER NOT NULL CHECK (n >= 0),
  PRIMARY KEY (movie_id, half_stars)
);

CREATE TABLE IF NOT EXISTS install_writes (
  install TEXT NOT NULL,
  day INTEGER NOT NULL,
  n INTEGER NOT NULL CHECK (n >= 0),
  PRIMARY KEY (install, day)
);
CREATE INDEX IF NOT EXISTS idx_install_writes_day ON install_writes (day);

CREATE TABLE IF NOT EXISTS import_cursors (
  record_type TEXT PRIMARY KEY,
  last_create_time INTEGER NOT NULL,
  updated INTEGER NOT NULL
);
