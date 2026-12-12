--!nonstrict
-- tern-session-hub · window half
-- Collects this window's sessions and live agents into tern.kv, and runs the
-- commands the panel appends. The panel itself lives in the host half.

local store = require("./lib/store")

local KIND = "tern-session-hub.panel"

local last_sig = nil
local last_status = nil
local cur_key = "main"

local function str(v)
	return if type(v) == "string" then v else ""
end

local function collect(cx)
	local key = store.key(cx:window_key())
	cur_key = key

	local sessions = cx.sessions:list()
	local panes = cx.session:panes()
	local tabs = cx.session:tabs()
	local agents = cx.agents:list()

	local tab_meta = {}
	for _, t in tabs do
		local tid = t.tab or t.id
		if tid ~= nil then
			tab_meta[tid] = { session = t.session, title = str(t.title) }
		end
	end

	local pane_meta = {}
	for _, p in panes do
		pane_meta[p.pane] = p
	end

	local sess_meta = {}
	local sess_out = {}
	for _, s in sessions do
		sess_meta[s.id] = s
		table.insert(sess_out, {
			id = s.id,
			name = str(s.name),
			current = s.current == true,
			locked = s.locked == true,
			note = str(s.note),
		})
	end

	local focused = cx.session:focused()
	local focused_cwd = ""
	if focused ~= nil and pane_meta[focused] ~= nil then
		focused_cwd = str(pane_meta[focused].cwd)
	end

	local rows = {}
	local seen = {}
	for _, a in agents do
		local pm = pane_meta[a.pane]
		local tab = if pm ~= nil then pm.tab else nil
		local tm = if tab ~= nil then tab_meta[tab] else nil
		local sid = if tm ~= nil then tm.session else nil
		local sm = if sid ~= nil then sess_meta[sid] else nil
		local command = str(a.command)
		local program = if pm ~= nil then str(pm.program) else ""
		seen[a.pane] = true
		table.insert(rows, {
			pane = a.pane,
			command = if command ~= "" then command else program,
			model = str(a.model),
			cwd = str(a.cwd),
			state = str(a.state),
			last = str(a.last_message),
			sid = sid,
			sname = if sm ~= nil then str(sm.name) else "",
			tab = tab,
			tabTitle = if tm ~= nil then tm.title else "",
			busy = if pm ~= nil then pm.busy == true else false,
		})
	end

	-- Tern only tracks agent blocks and shells running omp. Other agents (pi,
	-- claude, …) announce themselves through the pane title they set, so they
	-- are added here with a state inferred from the pane's busy flag.
	local TITLE_AGENTS = { "π", "pi", "claude", "codex", "opencode", "gemini", "aider" }
	for _, p in panes do
		if p.kind ~= "plugin" and not seen[p.pane] then
			local title = str(p.title)
			local lower = string.lower(title)
			local name = nil
			for _, a in TITLE_AGENTS do
				if string.sub(lower, 1, #a) == a then
					name = if a == "π" then "pi" else a
					break
				end
			end
			if name ~= nil and string.sub(lower, 1) ~= "/" then
				local pm = pane_meta[p.pane]
				local tab = if pm ~= nil then pm.tab else nil
				local tm = if tab ~= nil then tab_meta[tab] else nil
				local sid = if tm ~= nil then tm.session else nil
				local sm = if sid ~= nil then sess_meta[sid] else nil
				seen[p.pane] = true
				table.insert(rows, {
					pane = p.pane,
					command = name,
					model = "",
					cwd = str(p.cwd),
					state = if p.busy then "working" else "idle",
					last = "",
					sid = sid,
					sname = if sm ~= nil then str(sm.name) else "",
					tab = tab,
					tabTitle = title,
					busy = p.busy == true,
					inferred = true,
				})
			end
		end
	end

	return {
		key = key,
		at = tern.now(),
		rows = rows,
		sessions = sess_out,
		focused = focused,
		focused_cwd = focused_cwd,
	}
end

local function exec(cx, c)
	local op = str(c.op)
	if op == "switch" then
		local ok = pcall(function()
			if c.sid ~= nil then
				cx.sessions:switch(c.sid)
			elseif str(c.sname) ~= "" then
				cx.sessions:switch(c.sname)
			end
		end)
		if c.pane ~= nil then
			pcall(function()
				cx.layout:focus(c.pane)
			end)
		end
		if not ok then
			cx:toast("error", "Session Hub", "切换会话失败")
		end
	elseif op == "create_session" then
		local name = str(c.name)
		local cwd = str(c.cwd)
		local made = cx.sessions:create({
			name = if name ~= "" then name else nil,
			cwd = if cwd ~= "" then cwd else nil,
		})
		if made ~= nil and made.id ~= nil then
			cx.sessions:switch(made.id)
		end
	elseif op == "new_agent" then
		local opts = {
			prompt = str(c.prompt),
			cwd = if str(c.cwd) ~= "" then c.cwd else nil,
			how = "split",
		}
		if str(c.command) ~= "" then
			opts.command = c.command
		end
		local pane = cx.agents:start(opts)
		if pane == nil then
			cx:toast("error", "Session Hub", "无法新建 agent")
		end
	end
end

local function drain(cx)
	local key = store.key(cx:window_key())
	for _, c in store.pending(key) do
		local ok, err = pcall(exec, cx, c)
		if not ok and err ~= nil then
			pcall(cx.toast, cx, "error", "Session Hub", tostring(err))
		end
		pcall(store.ack, key, tonumber(c.id) or 0)
	end
end

local function tick(cx)
	if cx == nil then
		return
	end
	local ok, err = pcall(function()
		local snap = collect(cx)
		local sig = tern.json.encode(snap)
		if sig ~= last_sig then
			last_sig = sig
			tern.kv.set(store.win(snap.key), snap)
		end

		local working, waiting, idle = 0, 0, 0
		for _, r in snap.rows do
			if r.state == "working" then
				working += 1
			elseif r.state == "waiting_input" then
				waiting += 1
			else
				idle += 1
			end
		end
		local st = { working = working, waiting = waiting, idle = idle, total = #snap.rows, at = snap.at }
		local ssig = tern.json.encode(st)
		if ssig ~= last_status then
			last_status = ssig
			tern.kv.set(store.status(snap.key), st)
			tern.chrome.refresh()
		end

		drain(cx)
	end)
	if not ok then
		print("session-hub: tick failed: " .. tostring(err))
	end
	tern.timer(1000, tick)
end

tern.command({
	id = "open",
	title = "Session Hub: 会话与 Agent 总览",
	icon = "layers",
	keys = { "ctrl+alt+shift+h" },
	run = function(cx)
		local key = store.key(cx:window_key())
		local saved = tern.kv.get(store.panel(key))
		for _, p in cx.session:panes() do
			if p.kind == "plugin" and (p.pane == saved or p.title == "Session Hub") then
				cx.layout:focus(p.pane)
				return
			end
		end
		local pane = cx:new_block(KIND, { key }, "beside", { ratio = 0.32, dir = "right" })
		if pane == nil then
			cx:toast("error", "Session Hub", "无法打开面板")
		else
			tern.kv.set(store.panel(key), pane)
		end
	end,
})

local function summary()
	local st = tern.kv.get(store.status(cur_key))
	local working = if type(st) == "table" then tonumber(st.working) or 0 else 0
	local waiting = if type(st) == "table" then tonumber(st.waiting) or 0 else 0
	local idle = if type(st) == "table" then tonumber(st.idle) or 0 else 0
	local parts = {}
	if working > 0 then
		table.insert(parts, tostring(working) .. " working")
	end
	if waiting > 0 then
		table.insert(parts, tostring(waiting) .. " waiting")
	end
	if idle > 0 then
		table.insert(parts, tostring(idle) .. " idle")
	end
	local text = if #parts == 0 then "hub" else table.concat(parts, " · ")
	return text, if waiting > 0 then "warning" elseif working > 0 then "accent" else "neutral"
end

local function base(p)
	local leaf = string.match(p, "([^/]+)/*$")
	return if leaf and leaf ~= "" then leaf else p
end

local function snapshot()
	local snap = tern.kv.get(store.win(cur_key))
	if type(snap) == "table" and type(snap.rows) == "table" then
		return snap
	end
	return nil
end

-- One segment only: per-agent entries live in the panel and in the widget's
-- hover card, not in the status bar.
tern.chrome.status(function(_pane)
	local text, tone = summary()
	return {
		{
			text = text,
			icon = "layers",
			tone = tone,
			command = "plugin.tern-session-hub.open",
		},
	}
end)

tern.chrome.widget("hub", {
	name = "Session Hub",
	description = "会话与 agent 总览",
	icon = "layers",
	styles = { "text" },
	render = function(_pane)
		local text, tone = summary()
		local card = {}
		local snap = snapshot()
		if snap ~= nil then
			for i, r in snap.rows do
				if i > 12 then
					break
				end
				local name = str(r.command)
				local state = str(r.state)
				local where = if str(r.cwd) ~= "" then base(str(r.cwd)) else ""
				table.insert(card, {
					id = tostring(r.pane),
					label = if state == "working" then "work" elseif state == "waiting_input" then "wait" else "idle",
					text = if where ~= "" then where .. "/" .. name else name,
					tone = if state == "waiting_input" then "warn" elseif state == "working" then "accent" else "muted",
					actions = { { id = "focus", label = "切到" } },
				})
			end
		end
		return {
			text = text,
			icon = "layers",
			tone = tone,
			title = "打开 Session Hub",
			command = "plugin.tern-session-hub.open",
			card = card,
		}
	end,
})

tern.on("widget_action", function(ev, cx)
	if ev.widget ~= "hub" or ev.act ~= "focus" then
		return nil
	end
	local pane = tonumber(ev.row)
	if pane == nil then
		return nil
	end
	local sid = nil
	local snap = snapshot()
	if snap ~= nil then
		for _, r in snap.rows do
			if r.pane == pane then
				sid = r.sid
				break
			end
		end
	end
	if sid ~= nil then
		pcall(function()
			cx.sessions:switch(sid)
		end)
	end
	pcall(function()
		cx.layout:focus(pane)
	end)
	return true
end)

tern.timer(100, tick)
