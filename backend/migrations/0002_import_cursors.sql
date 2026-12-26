-- Persist per-type CloudKit import results without relying on ___createTime queries.
ALTER TABLE import_cursors ADD COLUMN imported_count INTEGER NOT NULL DEFAULT 0;
ALTER TABLE import_cursors ADD COLUMN skipped_count INTEGER NOT NULL DEFAULT 0;
ALTER TABLE import_cursors ADD COLUMN last_status TEXT NOT NULL DEFAULT 'ok';
