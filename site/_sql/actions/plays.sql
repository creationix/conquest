-- The shared games, for Tim and his agents, a hundred at a time: read them with
-- node agent.mjs --sql conquest plays '{"after": 0}', then again with the last one's n.
-- @owner
SELECT rowid AS n, * FROM plays WHERE rowid > $after ORDER BY rowid LIMIT 100;
