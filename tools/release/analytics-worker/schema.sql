CREATE TABLE IF NOT EXISTS reports (
  id TEXT PRIMARY KEY,
  received INTEGER NOT NULL,
  day TEXT NOT NULL,
  mode TEXT NOT NULL CHECK(mode IN ('full','limited')),
  summary TEXT NOT NULL,
  timeline BLOB,
  CHECK(mode='full' OR timeline IS NULL)
);
CREATE INDEX IF NOT EXISTS reports_expiry ON reports(received);
CREATE TABLE IF NOT EXISTS usage_daily (
  day INTEGER PRIMARY KEY,
  reports INTEGER NOT NULL CHECK(reports <= 1000),
  bytes INTEGER NOT NULL CHECK(bytes <= 5000000)
);
-- A duplicate never fires this trigger. Both counters and the report commit together.
CREATE TRIGGER IF NOT EXISTS report_budget AFTER INSERT ON reports BEGIN
  INSERT INTO usage_daily(day,reports,bytes)
  VALUES(NEW.received / 86400, 1, 256 + length(CAST(NEW.summary AS BLOB)) + coalesce(length(NEW.timeline),0))
  ON CONFLICT(day) DO UPDATE SET reports=reports+1, bytes=bytes+excluded.bytes;
END;
