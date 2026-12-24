-- A finished game from the web page or one of the apps, sent only while its
-- player shares their games. Anyone can call this with anything, so it takes
-- at most 200 KB a play, 500 plays a day and 150 MB in all (a database holds
-- 256 MB), and lets go of plays older than 60 days. Nothing typed is
-- kept: the game sends nothing like it, so a log with a name, or a map code
-- that isn't one of the game's, is refused. What it keeps is untrusted: check a
-- log before believing or showing it.
-- @require length($id) BETWEEN 8 AND 64 AND length($build) <= 64 AND $channel IN ('web', 'test', 'store') : That isn't a play.
-- @require length(CAST($log AS BLOB)) <= 200000 : That play is too long to send.
-- @require coalesce(CASE WHEN json_valid($log) THEN length(json_extract($log, '$.settings.seed')) BETWEEN 1 AND 12 AND json_extract($log, '$.settings.seed') NOT GLOB '*[^0-9A-Z]*' AND $log NOT LIKE '%"name"%' END, 0) : That isn't a play.
-- @require (SELECT count(*) FROM plays WHERE at > datetime('now', '-1 day')) < 500 : That's enough for today.
-- @require (SELECT coalesce(sum(size), 0) FROM plays WHERE at > datetime('now', '-60 days')) < 150000000 : There are enough plays.
DELETE FROM plays WHERE at < datetime('now', '-60 days');
INSERT INTO plays (id, build, channel, size, log)
VALUES ($id, $build, $channel, length(CAST($log AS BLOB)), $log)
ON CONFLICT (id) DO NOTHING;
