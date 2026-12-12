--!nonstrict
-- tern-session-hub · panel block
-- One table of every session's live agents. The window half publishes the
-- snapshot and runs the commands this panel appends.

return function(store)
	local ui = tern.ui
	local AGENTS = { "omp", "claude", "pi", "codex", "opencode" }
	local RANK = { waiting_input = 0, working = 1, idle = 2, exited = 3 }
	local STATE_LABEL = { waiting_input = "wait", working = "work", idle = "idle", exited = "exit" }
	local STATE_TONE = { waiting_input = "warning", working = "accent", idle = "neutral", exited = "error" }

	local function str(v)
		return if type(v) == "string" then v else ""
	end

	local function trim(s)
		return string.match(s, "^%s*(.-)%s*$") or s
	end

	local function base(p)
		local leaf = string.match(p, "([^/]+)/*$")
		return if leaf and leaf ~= "" then leaf else p
	end

	local function short_path(p)
		local parent, leaf = string.match(p, "/([^/]+)/([^/]+)$")
		return if parent and leaf then "…/" .. parent .. "/" .. leaf else p
	end

	local function clip(s, n)
		if #s > n then
			return string.sub(s, 1, n - 1) .. "…"
		end
		return s
	end

	local function short_model(m)
		local core = trim(string.match(m, "^(.-)%s·") or m)
		local tail = string.match(core, "([^/]+)$")
		if tail ~= nil and tail ~= "" then
			core = tail
		end
		local words = {}
		for w in string.gmatch(core, "%S+") do
			table.insert(words, w)
		end
		if #words > 2 then
			return clip(words[#words - 2] .. " " .. words[#words - 1], 14)
		end
		return clip(core, 14)
	end


	local function with_props(node, props)
		local p = node.p or {}
		for k, v in props do
			p[k] = v
		end
		node.p = p
		return node
	end

	local function alive(cx)
		for _, p in tern.pane.list() do
			if p.pane == cx.pane then
				return true
			end
		end
		return false
	end

	-- UTF-16 cursor helpers: input nodes count cursor in UTF-16 units.
	local function char_len(s, p)
		local c = string.byte(s, p) or 0
		return if c < 0x80 then 1 elseif c < 0xE0 then 2 elseif c < 0xF0 then 3 else 4
	end

	local function cp_units(s, p)
		return if char_len(s, p) == 4 then 2 else 1
	end

	local function u16_to_byte(s, units)
		local p, u = 1, 0
		while p <= #s do
			local w = cp_units(s, p)
			if u + w > units then
				break
			end
			u += w
			p += char_len(s, p)
		end
		return p - 1
	end

	local function byte_to_u16(s, bytes)
		local p, u = 1, 0
		while p < bytes do
			u += cp_units(s, p)
			p += char_len(s, p)
		end
		return u
	end

	local function u16_len(s)
		return byte_to_u16(s, #s + 1)
	end

	local function ins_text(t, cur, txt)
		local b = u16_to_byte(t, cur)
		return string.sub(t, 1, b) .. txt .. string.sub(t, b + 1), cur + u16_len(txt)
	end

	local function del_back(t, cur)
		if cur <= 0 then
			return t, cur
		end
		local b = u16_to_byte(t, cur)
		local p = b - 1
		while p > 1 and (string.byte(t, p) or 0) >= 0x80 and (string.byte(t, p) or 0) < 0xC0 do
			p -= 1
		end
		local w = byte_to_u16(string.sub(t, p, b), b - p + 1)
		return string.sub(t, 1, p - 1) .. string.sub(t, b + 1), cur - w
	end

	-------------------- state --------------------

	local function load(s)
		local raw = tern.kv.get(store.win(s.key))
		if type(raw) == "table" then
			s.rows = if type(raw.rows) == "table" then raw.rows else {}
			s.sessions = if type(raw.sessions) == "table" then raw.sessions else {}
			s.focused_cwd = str(raw.focused_cwd)
			s.at = tonumber(raw.at) or 0
		else
			s.rows, s.sessions, s.focused_cwd, s.at = {}, {}, "", 0
		end
		if s.sel > #s.rows then
			s.sel = math.max(#s.rows, 1)
		end
	end

	local function rank(r)
		return RANK[r.state] or 4
	end

	local function build(s)
		local by = {}
		local order = {}
		for _, r in s.rows do
			local key = if r.sid ~= nil then "s:" .. tostring(r.sid) else "w:" .. str(r.sname)
			local g = by[key]
			if g == nil then
				g = {
					key = key,
					name = if str(r.sname) ~= "" then str(r.sname) else "未命名会话",
					sid = r.sid,
					rows = {},
					rank = 4,
				}
				by[key] = g
				table.insert(order, g)
			end
			table.insert(g.rows, r)
			g.rank = math.min(g.rank, rank(r))
		end

		local current = nil
		for _, g in order do
			for _, ss in s.sessions do
				if ss.current == true and g.sid ~= nil and tostring(ss.id) == tostring(g.sid) then
					current = g
				end
			end
		end

		table.sort(order, function(a, b)
			if a == current then
				return true
			end
			if b == current then
				return false
			end
			if a.rank ~= b.rank then
				return a.rank < b.rank
			end
			return a.name < b.name
		end)
		for _, g in order do
			table.sort(g.rows, function(a, b)
				if rank(a) ~= rank(b) then
					return rank(a) < rank(b)
				end
				return tostring(a.pane) < tostring(b.pane)
			end)
		end
		return order
	end

	local function push(s, item)
		store.push(s.key, item)
	end

	local function activate(s, cx)
		local r = s.vis[s.sel]
		if r == nil then
			return
		end
		push(s, { op = "switch", sid = r.sid, sname = r.sname, pane = r.pane })
	end

	local function cycle_agent(s, dir)
		local d = s.draft
		if d == nil then
			return
		end
		local idx = 1
		for i, a in AGENTS do
			if a == d.agent then
				idx = i
			end
		end
		idx = ((idx - 1 + dir) % #AGENTS) + 1
		d.agent = AGENTS[idx]
	end

	local function open_draft(s, mode, cx)
		local cwd = if s.focused_cwd ~= "" then s.focused_cwd else str(cx.cwd)
		s.draft = { mode = mode, text = "", cursor = 0, cwd = cwd, agent = "omp" }
		cx:render()
		tern.timer(40, function()
			if alive(cx) then
				cx:frame({ { "focus", "layer.draft.field" } })
			end
		end)
	end

	local function submit(s, cx)
		local d = s.draft
		if d == nil then
			return
		end
		if d.mode == "session" then
			local name = trim(d.text)
			if name == "" then
				name = base(d.cwd)
			end
			push(s, { op = "create_session", name = name, cwd = d.cwd })
			cx:toast("info", "Session Hub", "创建会话 " .. name)
		else
			push(s, { op = "new_agent", command = d.agent, cwd = d.cwd, prompt = d.text })
			cx:toast("info", "Session Hub", "新建 " .. d.agent)
		end
		s.draft = nil
		cx:render()
	end

	-------------------- view --------------------

	local function row_node(s, r, idx)
		local name = if str(r.command) ~= "" then str(r.command) else "agent"
		local path = if str(r.cwd) ~= "" then short_path(str(r.cwd)) else str(r.tabTitle)
		local state = str(r.state)
		local items = {
			ui.badge(STATE_LABEL[state] or "idle", STATE_TONE[state] or "neutral"),
			ui.node("text", { spans = { ui.span(name, "strong") } }),
			ui.node("text", {
				grow = 1,
				truncate = "start",
				title = if str(r.tabTitle) ~= "" then str(r.tabTitle) else str(r.cwd),
				spans = { ui.span(path, "muted") },
			}),
		}
		if str(r.model) ~= "" then
			table.insert(items, ui.node("text", { role = "sh-model", spans = { ui.span(short_model(str(r.model)), "muted") } }))
		end
		local children = { ui.node("row", { gap = "sm" }, items) }
		local tab_title = str(r.tabTitle)
		if tab_title ~= "" then
			table.insert(children, ui.node("text", {
				role = "sh-tab",
				truncate = "end",
				spans = { ui.span(tab_title, "muted") },
			}))
		end
		return ui.node("col", {
			key = "r" .. idx,
			gap = "xs",
			role = if idx == s.sel then "sh-row-on" else "sh-row",
			actions = { click = "go" },
		}, children)
	end

	local function draft_layer(s)
		local d = s.draft
		if d == nil then
			return nil
		end
		local body = {}
		if d.mode == "agent" then
			local chips = {}
			for _, a in AGENTS do
				local b = ui.badge(a, if a == d.agent then "accent" else "neutral")
				with_props(b, { actions = { click = "agent=" .. a } })
				table.insert(chips, b)
			end
			table.insert(body, ui.node("row", { key = "agents", gap = "sm", wrap = true }, chips))
		end
		table.insert(body, ui.node("input", {
			key = "field",
			text = d.text,
			cursor = d.cursor,
			placeholder = if d.mode == "session" then "会话名称（空 = 用目录名）" else "首条消息（可空）",
		}))
		table.insert(body, ui.node("text", {
			spans = { ui.span("目录 ", "muted"), ui.span(if d.cwd ~= "" then d.cwd else "?", "path") },
		}))
		table.insert(body, ui.node("row", { key = "foot", gap = "sm", justify = "end" }, {
			ui.button("取消", { variant = "quiet", keys = { "esc" }, actions = { click = "draft-cancel" } }),
			ui.button("创建", { keys = { "enter" }, actions = { click = "draft-ok" } }),
		}))
		return ui.node("overlay", {
			key = "draft",
			icon = "layers",
			head = { ui.span(if d.mode == "session" then "新建会话" else "新建 Agent") },
			size = "md",
			modal = true,
			foot = "layer.draft.foot",
		}, body)
	end

	local def = {
		font = "sans",

		init = function(cx, args, _saved)
			local key = store.key(args and args[1])
			local s = {
				key = key,
				rows = {},
				sessions = {},
				focused_cwd = "",
				at = -1,
				sel = 1,
				vis = {},
				draft = nil,
				err = nil,
			}
			load(s)
			local function tick()
				tern.timer(1000, function()
					if not alive(cx) then
						return
					end
					local prev = s.at
					load(s)
					if s.at ~= prev then
						cx:render()
					end
					tick()
				end)
			end
			tick()
			return s
		end,

		title = function(_s)
			return "Session Hub"
		end,

		view = function(s, cx)
			local order = build(s)
			local list = {}
			s.vis = {}
			local n = 0
			for _, g in order do
				local rank = if g.rank == 0 then "sh-dot-w" elseif g.rank == 1 then "sh-dot-a" else "sh-dot-n"
				table.insert(list, ui.node("row", { key = "h" .. g.key, gap = "sm", role = "sh-group" }, {
					ui.node("text", { role = rank, spans = { ui.span("●") } }),
					ui.node("text", { spans = { ui.span(g.name, "muted") } }),
					ui.node("text", { grow = 1 }),
					ui.node("text", { spans = { ui.span(tostring(#g.rows), "muted") } }),
				}))
				for _, r in g.rows do
					n += 1
					table.insert(s.vis, r)
					table.insert(list, row_node(s, r, n))
				end
			end
			if #order == 0 then
				table.insert(list, ui.node("col", { key = "empty", gap = "xs", role = "sh-empty" }, {
					ui.node("text", { spans = { ui.span("没有运行中的 agent", "muted") } }),
					ui.node("text", { spans = { ui.span("在会话里运行 omp / claude / pi 后出现在这里", "muted") } }),
				}))
			end
			if s.sel > #s.vis then
				s.sel = math.max(#s.vis, 1)
			end

			local head = ui.node("row", { key = "head", gap = "sm", role = "sh-head" }, {
				ui.node("text", { spans = { ui.span(tostring(#s.rows) .. " agent", "strong") } }),
				ui.node("text", { grow = 1 }),
				ui.button("会话", { variant = "quiet", icon = "plus", actions = { click = "new-session" } }),
				ui.button("Agent", { variant = "quiet", icon = "plus", actions = { click = "new-agent" } }),
				ui.button("刷新", { variant = "quiet", icon = "repeat", actions = { click = "refresh" } }),
			})

			local dock = ui.col({
				ui.text({
					ui.span("j/k", "muted"), ui.span(" 移动  ", "muted"),
					ui.span("enter", "key"), ui.span(" 切换  ", "muted"),
					ui.span("n", "key"), ui.span(" 会话  ", "muted"),
					ui.span("a", "key"), ui.span(" agent  ", "muted"),
					ui.span("esc", "key"), ui.span(" 关", "muted"),
				}),
			})

			local main = ui.node("col", { key = "main", gap = "sm" }, {
				head,
				ui.node("col", { key = "list", gap = "md" }, list),
			})
			if s.err ~= nil and s.err ~= "" then
				table.insert(main.c, ui.node("text", { spans = { ui.span("视图错误: " .. s.err, "error") } }))
			end

			local layer_node = draft_layer(s)
			return {
				main = main,
				dock = dock,
				layer = if layer_node ~= nil then ui.col({ layer_node }) else nil,
			}
		end,

		key = function(s, key, cx)
			local d = s.draft
			if d ~= nil then
				if key.name == "escape" then
					s.draft = nil
				elseif key.name == "enter" then
					submit(s, cx)
					return false
				elseif key.name == "left" and d.mode == "agent" then
					cycle_agent(s, -1)
				elseif key.name == "right" and d.mode == "agent" then
					cycle_agent(s, 1)
				elseif key.name == "backspace" then
					d.text, d.cursor = del_back(d.text, d.cursor)
				elseif key.name == "paste" and key.text then
					d.text, d.cursor = ins_text(d.text, d.cursor, string.gsub(key.text, "[\r\n]+", " "))
				elseif key.name == "home" then
					d.cursor = 0
				elseif key.name == "end" then
					d.cursor = u16_len(d.text)
				elseif key.text and #key.text > 0 and not key.ctrl and not key.alt and not key.meta then
					d.text, d.cursor = ins_text(d.text, d.cursor, key.text)
				end
				cx:render()
				return false
			end

			if key.name == "j" or key.name == "down" then
				s.sel = math.min(s.sel + 1, math.max(#s.vis, 1))
			elseif key.name == "k" or key.name == "up" then
				s.sel = math.max(s.sel - 1, 1)
			elseif key.name == "enter" then
				activate(s, cx)
			elseif key.name == "n" then
				open_draft(s, "session", cx)
				return false
			elseif key.name == "a" then
				open_draft(s, "agent", cx)
				return false
			elseif key.name == "r" then
				load(s)
			elseif key.name == "escape" then
				cx:exit(0)
				return false
			else
				return false
			end
			return true
		end,

		event = function(s, ev, cx)
			if ev.ev == "error" then
				s.err = tostring(ev.msg or "")
				return
			end
			if ev.ev ~= "action" then
				return
			end
			local act = tostring(ev.act or "")
			local idx = tonumber(string.match(tostring(ev.id or ""), "%.r(%d+)$"))
			if act == "sel" then
				if idx ~= nil then
					s.sel = idx
				end
			elseif act == "go" then
				if idx ~= nil then
					s.sel = idx
					activate(s, cx)
				end
			elseif act == "new-session" then
				open_draft(s, "session", cx)
			elseif act == "new-agent" then
				open_draft(s, "agent", cx)
			elseif act == "refresh" then
				load(s)
				cx:render()
			elseif act == "draft-cancel" then
				s.draft = nil
				cx:render()
			elseif act == "draft-ok" then
				submit(s, cx)
			elseif string.match(act, "^agent=") then
				if s.draft ~= nil then
					s.draft.agent = string.sub(act, 7)
					cx:render()
				end
			end
		end,

		save = function(s)
			return { sel = s.sel }
		end,
	}

	return def
end