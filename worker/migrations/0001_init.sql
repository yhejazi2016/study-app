-- Money is in millionths of a US dollar.
CREATE TABLE spend (
  month TEXT PRIMARY KEY,
  micro INTEGER NOT NULL
);

-- Lessons per person. `who` is d:<device id> or a:<hashed address>, and
-- `period` a day or a month.
CREATE TABLE usage (
  period TEXT NOT NULL,
  who TEXT NOT NULL,
  n INTEGER NOT NULL,
  PRIMARY KEY (period, who)
);

-- What each lesson cost. Nothing about the student or the material.
CREATE TABLE lessons (
  id INTEGER PRIMARY KEY,
  at TEXT NOT NULL,
  kind TEXT NOT NULL,
  input_tokens INTEGER NOT NULL,
  output_tokens INTEGER NOT NULL,
  micro INTEGER NOT NULL,
  result TEXT NOT NULL
);
