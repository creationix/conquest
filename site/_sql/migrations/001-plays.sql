-- Finished games that players share with Tim, to balance the game and teach
-- the computer lords from real play: https://revision.studio/usage/telemetry.md.
-- A play names nobody. Its id is random and made for that one game; `log` is
-- the JSON that tv/lib/ui/play.dart writes (settings, lords by color, every
-- move with its timing and how it was made, and who won); `size` is its bytes.
CREATE TABLE plays (
  id TEXT PRIMARY KEY,
  at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  build TEXT NOT NULL,
  channel TEXT NOT NULL,
  size INTEGER NOT NULL,
  log TEXT NOT NULL
);
CREATE INDEX plays_at ON plays (at);
