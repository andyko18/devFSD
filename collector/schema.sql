CREATE TABLE IF NOT EXISTS defects (
  component TEXT NOT NULL,
  kind      TEXT NOT NULL,
  line      INTEGER NOT NULL,
  version   TEXT NOT NULL,
  os        TEXT NOT NULL,
  count     INTEGER NOT NULL,
  first_day TEXT NOT NULL,
  last_day  TEXT NOT NULL,
  PRIMARY KEY (component, kind, line, version, os)
);
CREATE INDEX IF NOT EXISTS defects_first_day ON defects (first_day);
