--!nonstrict
-- Shared kv layout for tern-session-hub's host and window halves.
-- The window half publishes one snapshot per window; the panel reads it and
-- appends commands, which the window half drains on its next tick.

local M = {}

function M.key(raw)
	local k = if type(raw) == "string" and raw ~= "" then raw else "main"
	return k
end

function M.win(k)
	return "win:" .. k
end

function M.cmd(k)
	return "cmd:" .. k
end

function M.done(k)
	return "done:" .. k
end

function M.status(k)
	return "status:" .. k
end

function M.panel(k)
	return "panel:" .. k
end

-- Append one command for the window half that owns `k`.
function M.push(k, item)
	local ck = M.cmd(k)
	local q = tern.kv.get(ck)
	if type(q) ~= "table" or type(q.items) ~= "table" then
		q = { seq = 0, items = {} }
	end
	q.seq = (tonumber(q.seq) or 0) + 1
	item.id = q.seq
	table.insert(q.items, item)
	while #q.items > 64 do
		table.remove(q.items, 1)
	end
	tern.kv.set(ck, q)
	return q.seq
end

-- Commands the window half has not run yet.
function M.pending(k)
	local q = tern.kv.get(M.cmd(k))
	local done = tonumber(tern.kv.get(M.done(k))) or 0
	local out = {}
	if type(q) == "table" and type(q.items) == "table" then
		for _, c in q.items do
			if type(c) == "table" and (tonumber(c.id) or 0) > done then
				table.insert(out, c)
			end
		end
	end
	return out
end

function M.ack(k, id)
	local done = tonumber(tern.kv.get(M.done(k))) or 0
	if id > done then
		tern.kv.set(M.done(k), id)
	end
end

return M
