local Exec = {
	cloneref = cloneref,
	gethui = gethui,
	protect = (syn and syn.protect_gui) or protect_gui,
	clip = setclipboard or toclipboard or (Clipboard and Clipboard.set),
	request = request or http_request or (syn and syn.request) or (http and http.request),
	asset = getcustomasset or getsynasset,
	identify = identifyexecutor,
	load = loadstring,
	isfile = isfile,
	readfile = readfile,
	writefile = writefile,
	delfile = delfile,
	isfolder = isfolder,
	makefolder = makefolder,
	listfiles = listfiles,
	queue = queue_on_teleport or (syn and syn.queue_on_teleport),
}

Exec.fs = type(Exec.isfile) == "function" and type(Exec.readfile) == "function"
	and type(Exec.writefile) == "function" and type(Exec.isfolder) == "function"
	and type(Exec.makefolder) == "function" and type(Exec.listfiles) == "function"

function Exec.get(url)
	if type(Exec.request) == "function" then
		local ok, res = pcall(Exec.request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and type(res.Body) == "string" and (res.StatusCode == nil or res.StatusCode == 200) then
			return res.Body
		end
	end
	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	return ok and body or nil
end

local function svc(name)
	local s = game:GetService(name)
	if Exec.cloneref then
		local ok, c = pcall(Exec.cloneref, s)
		if ok and c then
			return c
		end
	end
	return s
end

local Players = svc("Players")
local UIS = svc("UserInputService")
local TweenService = svc("TweenService")
local RunService = svc("RunService")
local HttpService = svc("HttpService")
local CoreGui = svc("CoreGui")
local MarketplaceService = svc("MarketplaceService")
local StatsService = svc("Stats")
local ContentProvider = svc("ContentProvider")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
	LocalPlayer = Players.LocalPlayer
end

local env = (getgenv and getgenv()) or _G

local Library = {
	Name = "RyZee UI",
	Version = "7.0",
	Flags = {},
	Objects = {},
	Folder = "RyZeeUI",
	NotifyErrors = true,
	AnimScale = 1,
	Icons = nil,
	IconsUrl = "https://raw.githubusercontent.com/SiriusSoftwareLtd/Rayfield/main/icons.lua",
	Log = {},
	Exec = Exec,
	_pending = {},
}

local Theme = {
	Bg = Color3.fromRGB(15, 15, 17),
	Panel = Color3.fromRGB(22, 22, 25),
	Item = Color3.fromRGB(29, 29, 33),
	Hover = Color3.fromRGB(38, 38, 43),
	Stroke = Color3.fromRGB(47, 46, 52),
	Text = Color3.fromRGB(228, 225, 219),
	Dim = Color3.fromRGB(135, 132, 127),
	Accent = Color3.fromRGB(205, 83, 70),
}
Library.Theme = Theme

local KINDS = {
	info = { color = Color3.fromRGB(110, 148, 196), icons = { "info" } },
	success = { color = Color3.fromRGB(104, 172, 122), icons = { "check-circle", "circle-check", "check" } },
	warning = { color = Color3.fromRGB(212, 164, 82), icons = { "alert-triangle", "triangle-alert", "alert-circle" } },
	error = { color = Color3.fromRGB(206, 92, 84), icons = { "x-circle", "circle-x", "x" } },
}

local EASE = Enum.EasingStyle
local DIR = Enum.EasingDirection

local seen, seenN, backlog = {}, 0, {}
local deliver

function Library:Say(text, kind, full)
	kind = kind or "info"
	text = tostring(text)
	table.insert(Library.Log, { text = text, kind = kind, time = os.time() })
	if #Library.Log > 60 then
		table.remove(Library.Log, 1)
	end
	if not Library.NotifyErrors then
		return
	end
	local key = kind .. text
	local now = os.clock()
	if seen[key] and now - seen[key] < 5 then
		return
	end
	if seenN > 80 then
		table.clear(seen)
		seenN = 0
	end
	if not seen[key] then
		seenN += 1
	end
	seen[key] = now
	local entry = { text = text, kind = kind, full = full }
	local win = Library.Window
	if win and win._started then
		deliver(entry)
	elseif #backlog < 6 then
		table.insert(backlog, entry)
	end
end

function Library:Warn(msg)
	Library:Say(msg, "warning")
end

function Library:Error(where, err)
	local msg = tostring(err)
	local first = msg:match("^[^\n]+") or msg
	first = first:gsub("^[^:]*:%d+:%s*", "")
	Library:Say(string.format("%s broke: %s", tostring(where), first), "error", msg)
end

function Library:Copy(text)
	if type(Exec.clip) ~= "function" then
		return false
	end
	return pcall(Exec.clip, tostring(text))
end

deliver = function(e)
	local win = Library.Window
	if not win then
		return
	end
	local action
	if e.full and Exec.clip then
		action = {
			Text = "Copy details",
			Callback = function()
				Library:Copy(e.full)
			end,
		}
	end
	win:Notify({
		Type = (e.kind == "error" or e.kind == "warning") and e.kind or "info",
		Title = "RyZee · " .. e.kind,
		Content = e.text:sub(1, 160),
		Icon = { "bot", "message-circle" },
		Action = action,
		Duration = e.kind == "error" and 8 or 5,
	})
end

local function flushBacklog()
	local list = table.clone(backlog)
	table.clear(backlog)
	task.spawn(function()
		for _, e in list do
			deliver(e)
			task.wait(.2)
		end
	end)
end

local function traceback(e)
	return debug.traceback(tostring(e), 2)
end

local function fire(fn, where, ...)
	if fn == nil then
		return
	end
	if type(fn) ~= "function" then
		Library:Warn(where .. ": callback is not a function")
		return
	end
	local args, n = { ... }, select("#", ...)
	task.spawn(function()
		local ok, err = xpcall(fn, traceback, table.unpack(args, 1, n))
		if not ok then
			Library:Error(where, err)
		end
	end)
end

local Scheduler = { jobs = {}, conn = nil }

local function schedDrop(job)
	local i = table.find(Scheduler.jobs, job)
	if i then
		table.remove(Scheduler.jobs, i)
	end
	if #Scheduler.jobs == 0 and Scheduler.conn then
		Scheduler.conn:Disconnect()
		Scheduler.conn = nil
	end
end

function Scheduler.add(fn)
	local job = { fn = fn }
	table.insert(Scheduler.jobs, job)
	if not Scheduler.conn then
		Scheduler.conn = RunService.Heartbeat:Connect(function(dt)
			local jobs = Scheduler.jobs
			for i = #jobs, 1, -1 do
				local j = jobs[i]
				if j then
					local ok, err = pcall(j.fn, dt)
					if not ok then
						schedDrop(j)
						Library:Error("update loop", err)
					end
				end
			end
		end)
	end
	return function()
		schedDrop(job)
	end
end

function Scheduler.clear()
	table.clear(Scheduler.jobs)
	if Scheduler.conn then
		Scheduler.conn:Disconnect()
		Scheduler.conn = nil
	end
end

local keyHandlers, keyConn = {}, nil

local function onKey(fn)
	table.insert(keyHandlers, fn)
	if not keyConn then
		keyConn = UIS.InputBegan:Connect(function(i, gp)
			for _, h in keyHandlers do
				pcall(h, i, gp)
			end
		end)
	end
	return function()
		local idx = table.find(keyHandlers, fn)
		if idx then
			table.remove(keyHandlers, idx)
		end
	end
end

local function clearKeys()
	if keyConn then
		keyConn:Disconnect()
		keyConn = nil
	end
	table.clear(keyHandlers)
end

local accentFns = {}
local activeScope

local function onAccent(fn)
	table.insert(accentFns, fn)
	if activeScope then
		table.insert(activeScope, {
			Disconnect = function()
				local i = table.find(accentFns, fn)
				if i then
					table.remove(accentFns, i)
				end
			end,
		})
	end
	fn()
end

function Library:SetAccent(color)
	Theme.Accent = color
	for _, fn in table.clone(accentFns) do
		pcall(fn)
	end
end

local function new(class, props, kids)
	local o = Instance.new(class)
	local parent = props.Parent
	props.Parent = nil
	if o:IsA("GuiBase2d") then
		o.AutoLocalize = false
	end
	for k, v in props do
		o[k] = v
	end
	if kids then
		for _, k in kids do
			k.Parent = o
		end
	end
	o.Parent = parent
	return o
end

local function corner(r)
	return new("UICorner", { CornerRadius = UDim.new(0, r or 6) })
end

local function stroke(color)
	return new("UIStroke", {
		Color = color or Theme.Stroke,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function pad(l, t, r, b)
	return new("UIPadding", {
		PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t),
		PaddingRight = UDim.new(0, r), PaddingBottom = UDim.new(0, b),
	})
end

local function tween(o, t, props, style, dir)
	local tw = TweenService:Create(o, TweenInfo.new(t * Library.AnimScale, style or EASE.Cubic, dir or DIR.Out), props)
	tw:Play()
	return tw
end

local function label(parent, txt, props)
	local p = {
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Font = Enum.Font.GothamMedium, TextSize = 13,
		TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left,
		Text = txt, Parent = parent,
	}
	if props then
		for k, v in props do
			p[k] = v
		end
	end
	return new("TextLabel", p)
end

local function toHex(c)
	return string.format("%02X%02X%02X", math.floor(c.R * 255 + .5), math.floor(c.G * 255 + .5), math.floor(c.B * 255 + .5))
end

local function esc(s)
	return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function isPress(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end

local function isMove(i)
	return i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch
end

local function inside(g, p)
	local a, s = g.AbsolutePosition, g.AbsoluteSize
	return p.X >= a.X and p.X <= a.X + s.X and p.Y >= a.Y and p.Y <= a.Y + s.Y
end

local function pickFont(v, fallback)
	if typeof(v) == "EnumItem" then
		return v
	end
	if type(v) == "string" then
		local ok, f = pcall(function()
			return Enum.Font[v]
		end)
		if ok and f then
			return f
		end
		Library:Warn("Unknown font '" .. v .. "', using the default one")
	end
	return fallback
end

local function hover(btn, target)
	local base = target or btn
	btn.MouseEnter:Connect(function()
		tween(base, .14, { BackgroundColor3 = Theme.Hover }, EASE.Sine)
	end)
	btn.MouseLeave:Connect(function()
		tween(base, .2, { BackgroundColor3 = Theme.Item }, EASE.Sine)
	end)
end

local function expander(frame)
	local token = 0
	frame.Size = UDim2.new(1, 0, 0, 0)
	frame.Visible = false
	frame.ClipsDescendants = true
	return function(open, height)
		token += 1
		local my = token
		if open then
			frame.Visible = true
			tween(frame, .24, { Size = UDim2.new(1, 0, 0, height) }, EASE.Cubic, DIR.Out)
		else
			tween(frame, .18, { Size = UDim2.new(1, 0, 0, 0) }, EASE.Cubic, DIR.InOut)
			task.delay(.19, function()
				if token == my then
					frame.Visible = false
				end
			end)
		end
	end
end

local function pulse(target)
	local ring = new("Frame", {
		Size = UDim2.new(1, 4, 1, 4), Position = UDim2.fromOffset(-2, -2),
		BackgroundTransparency = 1, ZIndex = 8, Parent = target,
	}, { corner(8) })
	local st = new("UIStroke", { Color = Theme.Accent, Thickness = 1.5, Transparency = 1, Parent = ring })
	task.spawn(function()
		for _ = 1, 2 do
			tween(st, .28, { Transparency = .1 }, EASE.Sine).Completed:Wait()
			tween(st, .4, { Transparency = .75 }, EASE.Sine).Completed:Wait()
		end
		tween(st, .3, { Transparency = 1 }, EASE.Sine).Completed:Wait()
		ring:Destroy()
	end)
end

local function clock(sec)
	sec = math.max(0, math.floor(sec))
	return string.format("%d:%02d:%02d", sec // 3600, sec % 3600 // 60, sec % 60)
end

local function readPing()
	local ok, v = pcall(function()
		return StatsService.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	return ok and math.floor(v + .5) or 0
end

local function readMemory()
	local ok, v = pcall(function()
		return StatsService:GetTotalMemoryUsageMb()
	end)
	return ok and math.floor(v + .5) or 0
end

local Icons = { lib = nil, state = "idle", queue = {}, cache = {}, warned = {}, dirty = false, saving = false }

local function iconFile()
	return Library.Folder .. "/_icons.json"
end

function Icons.save()
	if not Icons.dirty or not Exec.fs then
		return
	end
	Icons.dirty = false
	pcall(function()
		if not Exec.isfolder(Library.Folder) then
			Exec.makefolder(Library.Folder)
		end
		Exec.writefile(iconFile(), HttpService:JSONEncode(Icons.cache))
	end)
end

function Icons.init()
	if not Icons.cacheLoaded then
		Icons.cacheLoaded = true
		if Exec.fs then
			local ok, data = pcall(function()
				if Exec.isfile(iconFile()) then
					return HttpService:JSONDecode(Exec.readfile(iconFile()))
				end
			end)
			if ok and type(data) == "table" then
				Icons.cache = data
			end
		end
	end
	if type(Library.Icons) == "table" then
		Icons.lib = Library.Icons
		Icons.state = "ready"
	end
end

local function lookup(name)
	local key = string.lower(name):match("^%s*(.-)%s*$")
	local e = Icons.cache[key]
	if e then
		return e
	end
	local sized = Icons.lib and Icons.lib["48px"]
	local raw = sized and sized[key]
	if raw then
		e = { raw[1], raw[2][1], raw[2][2], raw[3][1], raw[3][2] }
		Icons.cache[key] = e
		Icons.dirty = true
		if not Icons.saving then
			Icons.saving = true
			task.delay(2, function()
				Icons.saving = false
				Icons.save()
			end)
		end
		return e
	end
end

local function setIcon(img, ic)
	if type(ic) == "table" then
		local waiting = false
		for _, n in ic do
			local r = setIcon(img, n)
			if r then
				return true
			end
			if r == nil then
				waiting = true
			end
		end
		if waiting then
			return nil
		end
		return false
	end
	if type(ic) == "number" then
		img.Image = "rbxassetid://" .. ic
		return true
	end
	if type(ic) ~= "string" or ic == "" then
		return false
	end
	if ic:find("^rbx") then
		img.Image = ic
		return true
	end
	local e = lookup(ic)
	if e then
		img.Image = "rbxassetid://" .. e[1]
		img.ImageRectSize = Vector2.new(e[2], e[3])
		img.ImageRectOffset = Vector2.new(e[4], e[5])
		return true
	end
	if Icons.state == "ready" or Icons.state == "failed" then
		return false
	end
	return nil
end

function Icons.missing(name)
	if type(name) ~= "string" or name == "" or Icons.warned[name] then
		return
	end
	Icons.warned[name] = true
	if Icons.state == "failed" then
		if not Icons.failedWarned then
			Icons.failedWarned = true
			Library:Warn("Lucide icons could not be loaded, check Library.IconsUrl")
		end
	else
		Library:Warn("Icon '" .. name .. "' is not in the Lucide set")
	end
end

function Icons.start()
	if Icons.state ~= "idle" then
		return
	end
	Icons.state = "loading"
	task.spawn(function()
		local lib = Library.Icons
		if type(lib) ~= "table" then
			local text = Exec.get(Library.IconsUrl)
			local fn = text and Exec.load and Exec.load(text)
			local ok, res = false, nil
			if fn then
				ok, res = pcall(fn)
			end
			lib = (ok and type(res) == "table") and res or false
		end
		Icons.lib = lib or nil
		Icons.state = lib and "ready" or "failed"
		local queue = Icons.queue
		Icons.queue = {}
		for _, q in queue do
			if q.img.Parent then
				local r = setIcon(q.img, q.name)
				if r then
					q.img.Visible = true
				else
					Icons.missing(q.name)
					if q.miss then
						q.miss()
					end
				end
			end
		end
		Icons.save()
	end)
end

local function icon(parent, name, size, color, onMiss)
	local img = new("ImageLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromOffset(size, size),
		ImageColor3 = color or Theme.Text, Visible = false, Parent = parent,
	})
	local r = setIcon(img, name)
	if r then
		img.Visible = true
	elseif r == nil then
		table.insert(Icons.queue, { img = img, name = name, miss = onMiss })
		Icons.start()
	else
		Icons.missing(name)
		if onMiss then
			onMiss()
		end
	end
	return img, r == true
end

local function draggable(handle, target, onState)
	local api = { moved = false }
	local dragging = false
	local startInput, startPos, startAbs
	local cur, goal = Vector2.zero, Vector2.zero
	local chg, fin, stopLoop

	function api.Dragged()
		return api.moved
	end

	local function place()
		target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + cur.X, startPos.Y.Scale, startPos.Y.Offset + cur.Y)
	end

	local function startLoop()
		if stopLoop then
			return
		end
		stopLoop = Scheduler.add(function(dt)
			if not target.Parent then
				stopLoop()
				stopLoop = nil
				return
			end
			cur = cur:Lerp(goal, 1 - math.exp(-dt * 28))
			if not dragging and (cur - goal).Magnitude < .25 then
				cur = goal
				place()
				stopLoop()
				stopLoop = nil
				return
			end
			place()
		end)
	end

	local function release()
		dragging = false
		if chg then
			chg:Disconnect()
			chg = nil
		end
		if fin then
			fin:Disconnect()
			fin = nil
		end
		if onState then
			onState(false)
		end
	end

	handle.InputBegan:Connect(function(i)
		if dragging or not isPress(i) then
			return
		end
		dragging, api.moved = true, false
		startInput, startPos, startAbs = i.Position, target.Position, target.AbsolutePosition
		cur, goal = Vector2.zero, Vector2.zero
		startLoop()
		if onState then
			onState(true)
		end
		chg = UIS.InputChanged:Connect(function(m)
			if not isMove(m) then
				return
			end
			local d = m.Position - startInput
			if not api.moved and Vector2.new(d.X, d.Y).Magnitude < 3 then
				return
			end
			api.moved = true
			local dx, dy = d.X, d.Y
			local parent = target.Parent
			if parent and parent:IsA("GuiBase2d") then
				local pp, ps, ts = parent.AbsolutePosition, parent.AbsoluteSize, target.AbsoluteSize
				dx = math.clamp(dx, pp.X - startAbs.X, pp.X + ps.X - ts.X - startAbs.X)
				dy = math.clamp(dy, pp.Y - startAbs.Y, pp.Y + ps.Y - ts.Y - startAbs.Y)
			end
			goal = Vector2.new(dx, dy)
		end)
		fin = UIS.InputEnded:Connect(function(e)
			if isPress(e) then
				release()
			end
		end)
	end)

	return api
end

local function dragInput(hitFrame, ref, scroller, cb, state)
	local hit = new("TextButton", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 10, Parent = hitFrame,
	})
	local chg, fin
	local function update(pos)
		local px = math.clamp((pos.X - ref.AbsolutePosition.X) / math.max(ref.AbsoluteSize.X, 1), 0, 1)
		local py = math.clamp((pos.Y - ref.AbsolutePosition.Y) / math.max(ref.AbsoluteSize.Y, 1), 0, 1)
		cb(px, py)
	end
	local function stop()
		if chg then
			chg:Disconnect()
			chg = nil
		end
		if fin then
			fin:Disconnect()
			fin = nil
		end
		scroller.ScrollingEnabled = true
		if state then
			state(false)
		end
	end
	hit.InputBegan:Connect(function(i)
		if chg or not isPress(i) then
			return
		end
		scroller.ScrollingEnabled = false
		if state then
			state(true)
		end
		update(i.Position)
		chg = UIS.InputChanged:Connect(function(m)
			if isMove(m) then
				update(m.Position)
			end
		end)
		fin = UIS.InputEnded:Connect(function(e)
			if isPress(e) then
				stop()
			end
		end)
	end)
end

local function encode(v)
	if typeof(v) == "Color3" then
		return { __color = { v.R, v.G, v.B } }
	end
	return v
end

local function decode(v)
	if type(v) == "table" and v.__color then
		return Color3.new(v.__color[1], v.__color[2], v.__color[3])
	end
	return v
end

function Library:ListConfigs()
	local out = {}
	if not Exec.fs or not Exec.isfolder(self.Folder) then
		return out
	end
	for _, p in Exec.listfiles(self.Folder) do
		local n = tostring(p):match("([^/\\]+)%.json$")
		if n and n:sub(1, 1) ~= "_" then
			table.insert(out, n)
		end
	end
	return out
end

function Library:SaveConfig(name)
	if not Exec.fs then
		return false, "Executor has no file functions"
	end
	if type(name) ~= "string" or not name:match("%S") then
		return false, "Enter a config name"
	end
	local data = {}
	for flag, val in self.Flags do
		if flag:sub(1, 1) ~= "_" then
			data[flag] = encode(val)
		end
	end
	local ok, err = pcall(function()
		if not Exec.isfolder(self.Folder) then
			Exec.makefolder(self.Folder)
		end
		Exec.writefile(self.Folder .. "/" .. name .. ".json", HttpService:JSONEncode(data))
	end)
	if not ok then
		self:Warn("SaveConfig failed: " .. tostring(err))
		return false, "Could not write file"
	end
	return true
end

function Library:LoadConfig(name)
	if not Exec.fs then
		return false, "Executor has no file functions"
	end
	if not name then
		return false, "Select a config first"
	end
	local path = self.Folder .. "/" .. tostring(name) .. ".json"
	if not Exec.isfile(path) then
		return false, "Config not found"
	end
	local ok, data = pcall(function()
		return HttpService:JSONDecode(Exec.readfile(path))
	end)
	if not ok or type(data) ~= "table" then
		self:Warn("Config '" .. tostring(name) .. "' is corrupted")
		return false, "Config file is corrupted"
	end
	for flag, val in data do
		local value = decode(val)
		local obj = self.Objects[flag]
		if obj then
			local sok, serr = pcall(obj.Set, obj, value)
			if not sok then
				self:Warn(string.format("Could not apply '%s': %s", flag, tostring(serr)))
			end
		else
			self._pending[flag] = value
		end
	end
	return true
end

function Library:GetAutoload()
	if not Exec.fs then
		return nil
	end
	local p = self.Folder .. "/_autoload.txt"
	if not Exec.isfile(p) then
		return nil
	end
	local ok, txt = pcall(Exec.readfile, p)
	if not ok then
		return nil
	end
	local name = (txt:gsub("^%s+", ""))
	name = (name:gsub("%s+$", ""))
	return name ~= "" and name or nil
end

function Library:SetAutoload(name)
	if not Exec.fs then
		return false, "Executor has no file functions"
	end
	if not name then
		return false, "Select a config first"
	end
	local ok, err = pcall(function()
		if not Exec.isfolder(self.Folder) then
			Exec.makefolder(self.Folder)
		end
		Exec.writefile(self.Folder .. "/_autoload.txt", tostring(name))
	end)
	if not ok then
		self:Warn("SetAutoload failed: " .. tostring(err))
		return false, "Could not write file"
	end
	return true
end

function Library:ClearAutoload()
	if Exec.fs and type(Exec.delfile) == "function" then
		local p = self.Folder .. "/_autoload.txt"
		if Exec.isfile(p) then
			Exec.delfile(p)
			return true
		end
	end
	return false, "No autoload set"
end

function Library:DeleteConfig(name)
	if not name then
		return false, "Select a config first"
	end
	local path = self.Folder .. "/" .. tostring(name) .. ".json"
	if Exec.fs and type(Exec.delfile) == "function" and Exec.isfile(path) then
		Exec.delfile(path)
		if self:GetAutoload() == name then
			self:ClearAutoload()
		end
		return true
	end
	return false, "Cannot delete config"
end

function Library:LoadAutoload(silent)
	local name = self:GetAutoload()
	if not name then
		return false
	end
	local ok, err = self:LoadConfig(name)
	if ok then
		local sel = self.Objects._cfgSel
		if sel then
			pcall(sel.Set, sel, name, true)
		end
	else
		self:Warn(string.format("Autoload '%s' failed: %s", name, tostring(err)))
	end
	local win = self.Window
	if win and not silent then
		task.spawn(function()
			local t0 = os.clock()
			while not win._started and os.clock() - t0 < 3 do
				task.wait()
			end
			if not win._started then
				return
			end
			local hasSettings = win._settings ~= nil
			win:Notify({
				Type = ok and "success" or "warning",
				Title = ok and "Config loaded" or "Autoload failed",
				Content = ok and ("Using \"" .. name .. "\"") or tostring(err),
				Action = hasSettings and {
					Text = "Press here to change",
					Callback = function()
						win:FocusConfig()
					end,
				} or nil,
				Hint = hasSettings and "or pick one in Settings > Config" or nil,
				Duration = 7,
			})
		end)
	end
	return ok, name
end

function Library:Notify(n)
	if Library.Window then
		Library.Window:Notify(n)
	else
		Library:Warn("Notify called before CreateWindow")
	end
end

function Library:QueueOnTeleport(code)
	if type(Exec.queue) ~= "function" then
		return false
	end
	return pcall(Exec.queue, tostring(code))
end

local Elements = {}

local function nextOrder(tab)
	tab._n += 1
	return tab._n
end

local function opts(o, where)
	if o == nil then
		return {}
	end
	if type(o) ~= "table" then
		Library:Warn(where .. " expects a table of options")
		return {}
	end
	if o.Flag ~= nil and type(o.Flag) ~= "string" then
		Library:Warn(where .. ": Flag must be a string, ignoring it")
		o.Flag = nil
	end
	return o
end

local function commit(o, obj, silent)
	if o.Flag then
		Library.Flags[o.Flag] = obj.Value
	end
	if not silent then
		fire(o.Callback, "'" .. tostring(o.Name or o.Flag or "element") .. "' callback", obj.Value)
	end
end

local function register(o, obj)
	if not o.Flag then
		return
	end
	if Library.Objects[o.Flag] then
		Library:Warn(string.format("Flag '%s' is already used, the new element replaces the old one", o.Flag))
	end
	Library.Objects[o.Flag] = obj
	Library.Flags[o.Flag] = obj.Value
	local waiting = Library._pending[o.Flag]
	if waiting ~= nil then
		Library._pending[o.Flag] = nil
		task.defer(function()
			if obj._destroyed then
				return
			end
			local ok, err = pcall(obj.Set, obj, waiting)
			if not ok then
				Library:Warn(string.format("Could not apply saved value to '%s': %s", o.Flag, tostring(err)))
			end
		end)
	end
end

local function makeRow(tab, h, button)
	local p = {
		Size = UDim2.new(1, 0, 0, h or 30), BackgroundColor3 = Theme.Item,
		BorderSizePixel = 0, LayoutOrder = nextOrder(tab), Parent = tab._page,
	}
	if button then
		p.AutoButtonColor = false
		p.Text = ""
	end
	return new(button and "TextButton" or "Frame", p, { corner(6) })
end

local function makeStack(tab)
	return new("Frame", {
		Size = UDim2.new(1, 0, 0, 30), AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1, BorderSizePixel = 0, LayoutOrder = nextOrder(tab), Parent = tab._page,
	}, { new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }) })
end

local function makeHead(stack, name)
	local head = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = Theme.Item, BorderSizePixel = 0,
		AutoButtonColor = false, Text = "", LayoutOrder = 1, Parent = stack,
	}, { corner(6) })
	local lbl = label(head, name, { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0.5, -10, 1, 0) })
	hover(head)
	return head, lbl
end

local function finalize(tab, obj, scope)
	local root, o = obj._root, obj._o or {}
	obj.Instance = root
	obj.Tab = tab

	function obj:Get()
		return obj.Value
	end

	function obj:SetName(t)
		o.Name = t
		if obj._rename then
			obj._rename(tostring(t))
		elseif obj._nameLbl then
			obj._nameLbl.Text = tostring(t)
		end
	end

	function obj:SetCallback(fn)
		o.Callback = fn
	end

	function obj:SetVisible(b)
		root.Visible = b ~= false
	end

	function obj:Destroy(instant)
		if obj._destroyed then
			return
		end
		obj._destroyed = true
		for _, c in scope do
			c:Disconnect()
		end
		for _, flag in { o.Flag, o.Flag and (o.Flag .. "_Rainbow") or nil } do
			local reg = Library.Objects[flag]
			if reg and (reg == obj or reg._owner == obj) then
				Library.Objects[flag] = nil
				Library.Flags[flag] = nil
			end
		end
		local idx = table.find(tab._items, obj)
		if idx then
			table.remove(tab._items, idx)
		end
		if instant or not root.Visible or not root.Parent then
			root:Destroy()
			return
		end
		root.AutomaticSize = Enum.AutomaticSize.None
		root.Size = UDim2.new(1, 0, 0, root.AbsoluteSize.Y)
		root.ClipsDescendants = true
		tween(root, .2, { Size = UDim2.new(1, 0, 0, 0) }, EASE.Cubic, DIR.InOut)
		task.delay(.22, function()
			root:Destroy()
		end)
	end
end

local function stub()
	return setmetatable({}, { __index = function() return function() end end })
end

local function define(name, fn)
	Elements[name] = function(self, ...)
		local scope, startN = {}, self._n
		activeScope = scope
		local ok, obj = xpcall(fn, traceback, self, ...)
		activeScope = nil
		if not ok or type(obj) ~= "table" then
			Library:Error(name, ok and "builder returned nothing" or obj)
			for _, c in scope do
				c:Disconnect()
			end
			for _, c in self._page:GetChildren() do
				if c:IsA("GuiObject") and c.LayoutOrder > startN then
					c:Destroy()
				end
			end
			return stub()
		end
		finalize(self, obj, scope)
		table.insert(self._items, obj)
		return obj
	end
end

define("AddSection", function(self, name)
	local obj = { Value = tostring(name or "") }
	local l = label(self._page, string.upper(obj.Value), {
		Size = UDim2.new(1, 0, 0, 18), Font = Enum.Font.GothamBold, TextSize = 10,
		TextColor3 = Theme.Dim, LayoutOrder = nextOrder(self),
	})
	obj._root = l
	function obj:Set(t)
		obj.Value = tostring(t)
		l.Text = string.upper(obj.Value)
	end
	obj._rename = function(t)
		obj:Set(t)
	end
	return obj
end)

define("AddLabel", function(self, text)
	local obj = { Value = tostring(text or "") }
	local l = label(self._page, obj.Value, {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true,
		TextColor3 = Theme.Dim, TextSize = 12, LayoutOrder = nextOrder(self),
	})
	obj._root = l
	function obj:Set(t)
		obj.Value = tostring(t)
		l.Text = obj.Value
	end
	obj._rename = function(t)
		obj:Set(t)
	end
	return obj
end)

define("AddToggle", function(self, o)
	o = opts(o, "AddToggle")
	local obj = { Value = false, _o = o }
	local r = makeRow(self, 30, true)
	hover(r)
	obj._root = r
	obj._nameLbl = label(r, o.Name or "Toggle", { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -44, 1, 0) })
	local bst = stroke()
	local box = new("Frame", {
		Size = UDim2.fromOffset(18, 18), AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -8, .5, 0),
		BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = r,
	}, { corner(5), bst })
	local chk = icon(box, "check", 12, Color3.new(1, 1, 1))
	chk.AnchorPoint = Vector2.new(.5, .5)
	chk.Position = UDim2.fromScale(.5, .5)
	chk.Size = UDim2.fromOffset(8, 8)
	chk.ImageTransparency = 1

	local function paint()
		local on = obj.Value
		tween(box, .16, { BackgroundColor3 = on and Theme.Accent or Theme.Panel }, EASE.Sine)
		tween(bst, .16, { Color = on and Theme.Accent or Theme.Stroke }, EASE.Sine)
		tween(chk, on and .18 or .12, {
			Size = on and UDim2.fromOffset(12, 12) or UDim2.fromOffset(8, 8),
			ImageTransparency = on and 0 or 1,
		}, EASE.Sine)
	end

	function obj:Set(v, silent)
		obj.Value = v and true or false
		paint()
		commit(o, obj, silent)
	end

	function obj:Toggle()
		obj:Set(not obj.Value)
	end

	onAccent(paint)
	r.MouseButton1Click:Connect(function()
		obj:Set(not obj.Value)
	end)
	obj:Set(o.Default == true, o.Default == nil)
	register(o, obj)
	return obj
end)

define("AddButton", function(self, o)
	o = opts(o, "AddButton")
	local obj = { _o = o }
	local r = makeRow(self, 30, true)
	hover(r)
	obj._root = r
	obj._nameLbl = label(r, o.Name or "Button", { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
	if o.Icon then
		local img = icon(r, o.Icon, 14, Theme.Dim)
		img.AnchorPoint = Vector2.new(1, .5)
		img.Position = UDim2.new(1, -10, .5, 0)
	end

	function obj:SetText(t)
		obj:SetName(t)
	end

	function obj:Fire()
		fire(o.Callback, "'" .. tostring(o.Name or "button") .. "' callback")
	end

	r.MouseButton1Click:Connect(function()
		r.BackgroundColor3 = Theme.Stroke
		tween(r, .3, { BackgroundColor3 = Theme.Hover }, EASE.Sine)
		obj:Fire()
	end)
	return obj
end)

define("AddInput", function(self, o)
	o = opts(o, "AddInput")
	local obj = { Value = "", _o = o }
	local r = makeRow(self, 30)
	obj._root = r
	obj._nameLbl = label(r, o.Name or "Input", { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -110, 1, 0) })
	local st = stroke()
	local box = new("TextBox", {
		AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -6, .5, 0), Size = UDim2.fromOffset(92, 22),
		BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Font = Enum.Font.Gotham, TextSize = 12,
		TextColor3 = Theme.Text, PlaceholderText = o.Placeholder or "...", PlaceholderColor3 = Theme.Dim,
		Text = "", ClearTextOnFocus = false, TextTruncate = Enum.TextTruncate.AtEnd, Parent = r,
	}, { corner(5), pad(6, 0, 6, 0), st })

	function obj:Set(v, silent)
		if o.Numeric then
			local n = tonumber(v)
			if n == nil and v ~= nil and v ~= "" then
				Library:Warn(string.format("Input '%s': '%s' is not a number", tostring(o.Name), tostring(v)))
			end
			v = n or obj.Value
		end
		obj.Value = v == nil and "" or v
		box.Text = tostring(obj.Value)
		commit(o, obj, silent)
	end

	function obj:SetPlaceholder(t)
		box.PlaceholderText = tostring(t)
	end

	box.Focused:Connect(function()
		tween(st, .15, { Color = Theme.Accent }, EASE.Sine)
		tween(box, .15, { BackgroundColor3 = Theme.Bg }, EASE.Sine)
	end)
	box.FocusLost:Connect(function()
		tween(st, .22, { Color = Theme.Stroke }, EASE.Sine)
		tween(box, .22, { BackgroundColor3 = Theme.Panel }, EASE.Sine)
		obj:Set(box.Text)
	end)
	obj:Set(o.Default or (o.Numeric and 0 or ""), true)
	register(o, obj)
	return obj
end)

define("AddSlider", function(self, o)
	o = opts(o, "AddSlider")
	local min, max, inc = o.Min or 0, o.Max or 100, o.Increment or 1
	if max <= min then
		Library:Warn(string.format("Slider '%s': Max must be bigger than Min", tostring(o.Name)))
		max = min + 1
	end
	if inc <= 0 then
		inc = 1
	end
	local obj = { Value = min, _o = o }
	local r = makeRow(self, 42)
	obj._root = r
	obj._nameLbl = label(r, o.Name or "Slider", { Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -80, 0, 16) })
	local val = label(r, "", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 4), Size = UDim2.fromOffset(60, 16),
		TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Theme.Dim, TextSize = 12,
	})
	local bar = new("Frame", {
		Position = UDim2.new(0, 10, 0, 28), Size = UDim2.new(1, -20, 0, 6),
		BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = r,
	}, { corner(3) })
	local fill = new("Frame", {
		Size = UDim2.fromScale(0, 1), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, Parent = bar,
	}, { corner(3) })
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(1, .5), Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 2, Parent = fill,
	}, { corner(7) })
	onAccent(function()
		fill.BackgroundColor3 = Theme.Accent
	end)

	function obj:Set(v, silent, instant)
		v = min + math.round(((tonumber(v) or min) - min) / inc) * inc
		v = math.floor(math.clamp(v, min, max) * 1e4 + .5) / 1e4
		obj.Value = v
		val.Text = tostring(v) .. (o.Suffix or "")
		local size = UDim2.fromScale((v - min) / (max - min), 1)
		if instant then
			fill.Size = size
		else
			tween(fill, .16, { Size = size })
		end
		commit(o, obj, silent)
	end

	function obj:SetRange(newMin, newMax, newInc)
		min, max = newMin or min, newMax or max
		inc = (newInc and newInc > 0) and newInc or inc
		if max <= min then
			Library:Warn("Slider SetRange: Max must be bigger than Min")
			max = min + 1
		end
		obj:Set(obj.Value, true)
	end

	local zone = new("Frame", {
		Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 1, -18), BackgroundTransparency = 1, Parent = r,
	})
	dragInput(zone, bar, self._page, function(px)
		obj:Set(min + (max - min) * px, false, true)
	end, function(on)
		tween(knob, .14, { Size = on and UDim2.fromOffset(14, 14) or UDim2.fromOffset(10, 10) }, EASE.Sine)
		tween(val, .14, { TextColor3 = on and Theme.Text or Theme.Dim }, EASE.Sine)
	end)
	obj:Set(o.Default or min, true)
	register(o, obj)
	return obj
end)

define("AddDropdown", function(self, o)
	o = opts(o, "AddDropdown")
	local name = tostring(o.Name or "Dropdown")
	local multi = o.Multi == true
	local options = {}
	local obj = { Value = multi and {} or nil, _o = o }
	local open, listH = false, 8
	local buttons, lbls, marks = {}, {}, {}
	local searchOn, shownN, query = false, 0, ""
	local SH = 32

	local stack = makeStack(self)
	obj._root = stack
	local head, nameLbl = makeHead(stack, name)
	obj._head, obj._nameLbl = head, nameLbl
	local cur = label(head, "", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -28, 0, 0), Size = UDim2.new(0.5, -30, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Theme.Dim, TextSize = 12,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local arrow = icon(head, "chevron-down", 14, Theme.Dim)
	arrow.AnchorPoint = Vector2.new(1, .5)
	arrow.Position = UDim2.new(1, -8, .5, 0)

	local list = new("Frame", {
		BackgroundColor3 = Theme.Item, BorderSizePixel = 0, LayoutOrder = 2, Parent = stack,
	}, { corner(6) })
	local sst = stroke()
	local sbox = new("TextBox", {
		Position = UDim2.fromOffset(6, 5), Size = UDim2.new(1, -12, 0, 22), BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = Theme.Text,
		PlaceholderText = "Search...", PlaceholderColor3 = Theme.Dim, Text = "", ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left, Visible = false, Parent = list,
	}, { corner(5), pad(8, 0, 8, 0), sst })
	local scroll = new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
		ScrollBarImageColor3 = Theme.Stroke, AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(), Parent = list,
	}, { pad(4, 4, 4, 4), new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }) })
	local empty = label(scroll, "No results", {
		Size = UDim2.new(1, 0, 0, 24), TextSize = 12, TextColor3 = Theme.Dim,
		TextXAlignment = Enum.TextXAlignment.Center, Visible = false, LayoutOrder = 99999,
	})
	local setOpen = expander(list)

	local function selected(v)
		if multi then
			return table.find(obj.Value, v) ~= nil
		end
		return obj.Value == v
	end

	local function refreshText()
		if multi then
			local names = {}
			for _, v in obj.Value do
				table.insert(names, tostring(v))
			end
			cur.Text = #names > 0 and table.concat(names, ", ") or "None"
		else
			cur.Text = obj.Value ~= nil and tostring(obj.Value) or "None"
		end
		for v, l in lbls do
			local on = selected(v)
			tween(l, .16, { TextColor3 = on and Theme.Accent or Theme.Text }, EASE.Sine)
			tween(marks[v], .16, { ImageTransparency = on and 0 or 1 }, EASE.Sine)
		end
	end
	onAccent(refreshText)

	local function applyFilter()
		local q = string.lower(query)
		shownN = 0
		for _, v in options do
			local b = buttons[v]
			if b then
				local show = q == "" or string.find(string.lower(tostring(v)), q, 1, true) ~= nil
				b.Visible = show
				if show then
					shownN += 1
				end
			end
		end
		empty.Visible = shownN == 0
		local sy = searchOn and SH or 0
		scroll.Position = UDim2.fromOffset(0, sy)
		scroll.Size = UDim2.new(1, 0, 1, -sy)
		listH = math.min(math.max(shownN, 1) * 26 + 8, 134) + sy
		if open then
			tween(list, .18, { Size = UDim2.new(1, 0, 0, listH) }, EASE.Cubic)
		end
	end

	sbox:GetPropertyChangedSignal("Text"):Connect(function()
		query = sbox.Text
		applyFilter()
	end)
	sbox.Focused:Connect(function()
		tween(sst, .15, { Color = Theme.Accent }, EASE.Sine)
	end)
	sbox.FocusLost:Connect(function()
		tween(sst, .22, { Color = Theme.Stroke }, EASE.Sine)
	end)

	local function setPanel(s)
		open = s
		tween(arrow, .2, { Rotation = s and 180 or 0 }, EASE.Cubic)
		if not s and query ~= "" then
			sbox.Text = ""
		end
		setOpen(s, listH)
	end
	head.MouseButton1Click:Connect(function()
		setPanel(not open)
	end)

	function obj:Set(v, silent)
		if multi then
			obj.Value = type(v) == "table" and table.clone(v) or {}
		else
			obj.Value = v
		end
		refreshText()
		commit(o, obj, silent)
	end

	function obj:SetOptions(newOptions)
		if type(newOptions) ~= "table" then
			Library:Warn(string.format("Dropdown '%s': SetOptions expects a table", name))
			newOptions = {}
		end
		options = table.clone(newOptions)
		for _, b in buttons do
			b:Destroy()
		end
		table.clear(buttons)
		table.clear(lbls)
		table.clear(marks)
		for i, v in options do
			local b = new("TextButton", {
				Size = UDim2.new(1, 0, 0, 24), BackgroundColor3 = Theme.Hover, BackgroundTransparency = 1,
				AutoButtonColor = false, Text = "", LayoutOrder = i, Parent = scroll,
			}, { corner(4) })
			lbls[v] = label(b, tostring(v), {
				Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -30, 1, 0), Font = Enum.Font.Gotham, TextSize = 12,
			})
			local mark = icon(b, "check", 12, Theme.Accent)
			mark.AnchorPoint = Vector2.new(1, .5)
			mark.Position = UDim2.new(1, -8, .5, 0)
			mark.ImageTransparency = 1
			marks[v] = mark
			buttons[v] = b
			b.MouseEnter:Connect(function()
				tween(b, .12, { BackgroundTransparency = 0 }, EASE.Sine)
			end)
			b.MouseLeave:Connect(function()
				tween(b, .18, { BackgroundTransparency = 1 }, EASE.Sine)
			end)
			b.MouseButton1Click:Connect(function()
				if multi then
					local idx = table.find(obj.Value, v)
					if idx then
						table.remove(obj.Value, idx)
					else
						table.insert(obj.Value, v)
					end
					obj:Set(obj.Value)
				else
					obj:Set(v)
					setPanel(false)
				end
			end)
		end
		local changed = false
		if multi then
			for i = #obj.Value, 1, -1 do
				if not table.find(options, obj.Value[i]) then
					table.remove(obj.Value, i)
					changed = true
				end
			end
		elseif obj.Value ~= nil and not table.find(options, obj.Value) then
			obj.Value = nil
			changed = true
		end
		searchOn = o.Search == true or (o.Search ~= false and #options > 6)
		sbox.Visible = searchOn
		applyFilter()
		refreshText()
		if changed then
			commit(o, obj)
		end
	end

	function obj:AddOption(v)
		if table.find(options, v) then
			return
		end
		local nextList = table.clone(options)
		table.insert(nextList, v)
		obj:SetOptions(nextList)
	end

	function obj:RemoveOption(v)
		local idx = table.find(options, v)
		if not idx then
			Library:Warn(string.format("Dropdown '%s': option '%s' does not exist", name, tostring(v)))
			return
		end
		local nextList = table.clone(options)
		table.remove(nextList, idx)
		obj:SetOptions(nextList)
	end

	function obj:Clear()
		obj:SetOptions({})
	end

	function obj:GetOptions()
		return table.clone(options)
	end

	if o.Options == nil then
		Library:Warn(string.format("Dropdown '%s' has no Options yet, use :SetOptions() later", name))
	end
	obj:SetOptions(o.Options or {})
	if o.Default ~= nil and not multi and not table.find(options, o.Default) then
		Library:Warn(string.format("Dropdown '%s': Default '%s' is not in Options", name, tostring(o.Default)))
	end
	obj:Set(o.Default or (multi and {} or nil), true)
	register(o, obj)
	return obj
end)

define("AddColorPicker", function(self, o)
	o = opts(o, "AddColorPicker")
	local obj = { Value = typeof(o.Default) == "Color3" and o.Default or Color3.new(1, 1, 1), _o = o }
	local h, s, v = obj.Value:ToHSV()
	local open, rainbow = false, false
	local speed = o.RainbowSpeed or 0.2
	local scope = activeScope

	local stack = makeStack(self)
	obj._root = stack
	local head, nameLbl = makeHead(stack, o.Name or "Color")
	obj._nameLbl = nameLbl
	local swatch = new("Frame", {
		AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -8, .5, 0), Size = UDim2.fromOffset(30, 16),
		BackgroundColor3 = obj.Value, BorderSizePixel = 0, Parent = head,
	}, { corner(5), stroke() })

	local panel = new("Frame", {
		BackgroundColor3 = Theme.Item, BorderSizePixel = 0, LayoutOrder = 2, Parent = stack,
	}, { corner(6) })
	local setOpen = expander(panel)

	local sv = new("Frame", {
		Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -38, 0, 100),
		BackgroundColor3 = Color3.fromHSV(h, 1, 1), BorderSizePixel = 0, Parent = panel,
	}, { corner(5) })
	new("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = sv,
	}, { corner(5), new("UIGradient", { Transparency = NumberSequence.new(0, 1) }) })
	new("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Parent = sv,
	}, { corner(5), new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }) })
	local svCur = new("Frame", {
		AnchorPoint = Vector2.new(.5, .5), Size = UDim2.fromOffset(10, 10), BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0, ZIndex = 3, Parent = sv,
	}, { corner(5), stroke(Color3.new(0, 0, 0)) })

	local seq = {}
	for i = 0, 6 do
		table.insert(seq, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV((i / 6) % 1, 1, 1)))
	end
	local rainbowSeq = ColorSequence.new(seq)

	local hue = new("Frame", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 8), Size = UDim2.fromOffset(16, 100),
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = panel,
	}, { corner(5), new("UIGradient", { Rotation = 90, Color = rainbowSeq }) })
	local hueCur = new("Frame", {
		AnchorPoint = Vector2.new(.5, .5), Size = UDim2.new(1, 4, 0, 4), BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0, ZIndex = 3, Parent = hue,
	}, { corner(2), stroke(Color3.new(0, 0, 0)) })

	local hst = stroke()
	local hex = new("TextBox", {
		Position = UDim2.fromOffset(8, 114), Size = UDim2.new(1, -16, 0, 24), BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = Theme.Text, Text = "",
		PlaceholderText = "#RRGGBB", PlaceholderColor3 = Theme.Dim, ClearTextOnFocus = false, Parent = panel,
	}, { corner(5), hst })

	local rbtn = new("TextButton", {
		Position = UDim2.fromOffset(8, 146), Size = UDim2.new(1, -16, 0, 22),
		BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, AutoButtonColor = false, Text = "", Parent = panel,
	}, { corner(5), stroke() })
	local flowFill = new("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = .86, BorderSizePixel = 0, Parent = rbtn,
	}, { corner(5) })
	local flowGrad = new("UIGradient", { Parent = flowFill })
	local function paintFlow(phase)
		local ks = {}
		for i = 0, 6 do
			table.insert(ks, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV((i / 6 + phase) % 1, .65, 1)))
		end
		flowGrad.Color = ColorSequence.new(ks)
	end
	paintFlow(0)
	local rlbl = label(rbtn, "Rainbow", {
		Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, TextSize = 12, ZIndex = 2,
		TextColor3 = Theme.Dim, TextStrokeColor3 = Color3.new(0, 0, 0), TextStrokeTransparency = 1,
	})

	local function render()
		obj.Value = Color3.fromHSV(h, s, v)
		swatch.BackgroundColor3 = obj.Value
		if open then
			sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
			svCur.Position = UDim2.fromScale(s, 1 - v)
			hueCur.Position = UDim2.fromScale(.5, h)
			if not hex:IsFocused() then
				hex.Text = "#" .. toHex(obj.Value)
			end
		end
	end

	function obj:Set(c, silent)
		if typeof(c) ~= "Color3" then
			Library:Warn(string.format("ColorPicker '%s': Set expects a Color3", tostring(o.Name)))
			return
		end
		h, s, v = c:ToHSV()
		render()
		commit(o, obj, silent)
	end

	local flow, phase, sinceFire, stopLoop = 0, 0, 0, nil

	local function loop(dt)
		local target = rainbow and 1 or 0
		if flow ~= target then
			flow += (target - flow) * (1 - math.exp(-dt * 5))
			if math.abs(target - flow) < .003 then
				flow = target
			end
		end
		if flow > 0 then
			phase = (phase + dt * .3 * flow) % 1
			if open then
				paintFlow(phase)
			end
		end
		if rainbow then
			h = (h + dt * speed) % 1
			render()
			sinceFire += dt
			if sinceFire >= 0.04 then
				sinceFire = 0
				commit(o, obj)
			else
				commit(o, obj, true)
			end
		elseif flow == 0 then
			stopLoop()
			stopLoop = nil
		end
	end

	table.insert(scope, {
		Disconnect = function()
			if stopLoop then
				stopLoop()
				stopLoop = nil
			end
		end,
	})

	function obj:SetRainbow(on, silent)
		rainbow = on and true or false
		obj.Rainbow = rainbow
		tween(flowFill, .3, { BackgroundTransparency = rainbow and .3 or .86 }, EASE.Sine)
		tween(rlbl, .25, {
			TextColor3 = rainbow and Color3.new(1, 1, 1) or Theme.Dim,
			TextStrokeTransparency = rainbow and .7 or 1,
		}, EASE.Sine)
		if o.Flag then
			Library.Flags[o.Flag .. "_Rainbow"] = rainbow
		end
		if rainbow and not stopLoop then
			stopLoop = Scheduler.add(loop)
		end
		if not silent and o.OnRainbow then
			fire(o.OnRainbow, "'" .. tostring(o.Name or "color") .. "' OnRainbow", rainbow)
		end
	end

	dragInput(sv, sv, self._page, function(px, py)
		s, v = px, 1 - py
		render()
		commit(o, obj)
	end, function(on)
		tween(svCur, .14, { Size = on and UDim2.fromOffset(14, 14) or UDim2.fromOffset(10, 10) }, EASE.Sine)
	end)
	dragInput(hue, hue, self._page, function(_, py)
		if rainbow then
			obj:SetRainbow(false)
		end
		h = py
		render()
		commit(o, obj)
	end)
	hex.Focused:Connect(function()
		tween(hst, .15, { Color = Theme.Accent }, EASE.Sine)
	end)
	hex.FocusLost:Connect(function()
		tween(hst, .22, { Color = Theme.Stroke }, EASE.Sine)
		local txt = (hex.Text:gsub("#", ""))
		local n = #txt == 6 and tonumber(txt, 16)
		if n then
			obj:SetRainbow(false)
			obj:Set(Color3.fromRGB(math.floor(n / 65536), math.floor(n / 256) % 256, n % 256))
		else
			render()
		end
	end)
	rbtn.MouseButton1Click:Connect(function()
		obj:SetRainbow(not rainbow)
	end)
	head.MouseButton1Click:Connect(function()
		open = not open
		if open then
			render()
		end
		setOpen(open, 176)
	end)

	obj:SetRainbow(o.Rainbow == true, true)
	register(o, obj)
	if o.Flag then
		local rbObj = { _owner = obj, Value = rainbow }
		function rbObj:Set(on, silent)
			obj:SetRainbow(on, silent)
			rbObj.Value = rainbow
		end
		Library.Objects[o.Flag .. "_Rainbow"] = rbObj
		Library.Flags[o.Flag .. "_Rainbow"] = rainbow
		local waiting = Library._pending[o.Flag .. "_Rainbow"]
		if waiting ~= nil then
			Library._pending[o.Flag .. "_Rainbow"] = nil
			task.defer(function()
				if not obj._destroyed then
					pcall(rbObj.Set, rbObj, waiting)
				end
			end)
		end
	end
	return obj
end)

define("AddKeybind", function(self, o)
	o = opts(o, "AddKeybind")
	local obj = { Value = "None", _o = o }
	local listening = false
	local r = makeRow(self, 30)
	obj._root = r
	obj._nameLbl = label(r, o.Name or "Keybind", { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -90, 1, 0) })
	local kst = stroke()
	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -6, .5, 0), Size = UDim2.fromOffset(70, 22),
		BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, AutoButtonColor = false,
		Font = Enum.Font.GothamMedium, TextSize = 12, TextColor3 = Theme.Dim, Text = "None", Parent = r,
	}, { corner(5), kst })

	local function idle()
		tween(kst, .2, { Color = Theme.Stroke }, EASE.Sine)
		tween(btn, .2, { TextColor3 = Theme.Dim }, EASE.Sine)
	end

	function obj:Set(k, silent)
		if typeof(k) == "EnumItem" then
			k = k.Name
		end
		if k ~= nil and k ~= "None" and not Enum.KeyCode:FromName(tostring(k)) then
			Library:Warn(string.format("Keybind '%s': '%s' is not a valid KeyCode", tostring(o.Name), tostring(k)))
			k = "None"
		end
		obj.Value = k or "None"
		btn.Text = obj.Value
		if o.Flag then
			Library.Flags[o.Flag] = obj.Value
		end
		if not silent then
			fire(o.OnChanged, "'" .. tostring(o.Name or "keybind") .. "' OnChanged", obj.Value)
		end
	end

	btn.MouseButton1Click:Connect(function()
		listening = true
		Library._binding = true
		btn.Text = "..."
		tween(kst, .18, { Color = Theme.Accent }, EASE.Sine)
		tween(btn, .18, { TextColor3 = Theme.Accent }, EASE.Sine)
	end)

	local remove = onKey(function(i, gp)
		if listening then
			if i.UserInputType == Enum.UserInputType.Keyboard then
				listening = false
				obj:Set(i.KeyCode == Enum.KeyCode.Escape and "None" or i.KeyCode)
				idle()
				task.defer(function()
					Library._binding = false
				end)
			end
		elseif not gp and obj.Value ~= "None" and i.KeyCode.Name == obj.Value then
			fire(o.Callback, "'" .. tostring(o.Name or "keybind") .. "' callback")
			tween(kst, .08, { Color = Theme.Accent }, EASE.Sine)
			task.delay(.1, idle)
		end
	end)
	table.insert(activeScope, { Disconnect = remove })

	obj:Set(o.Default, true)
	register(o, obj)
	return obj
end)

define("AddDivider", function(self)
	local obj = {}
	local r = new("Frame", {
		Size = UDim2.new(1, 0, 0, 12), BackgroundTransparency = 1, LayoutOrder = nextOrder(self), Parent = self._page,
	})
	new("Frame", {
		AnchorPoint = Vector2.new(0, .5), Position = UDim2.fromScale(0, .5), Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Theme.Stroke, BorderSizePixel = 0, Parent = r,
	})
	obj._root = r
	return obj
end)

define("AddParagraph", function(self, o)
	o = opts(o, "AddParagraph")
	local obj = { Value = tostring(o.Content or ""), _o = o }
	local r = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = Theme.Item,
		BorderSizePixel = 0, LayoutOrder = nextOrder(self), Parent = self._page,
	}, { corner(6), pad(10, 8, 10, 9), new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }) })
	obj._root = r
	obj._nameLbl = label(r, tostring(o.Title or "Info"), {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true,
		Font = Enum.Font.GothamBold, LayoutOrder = 1,
	})
	local body = label(r, obj.Value, {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true,
		TextSize = 12, TextColor3 = Theme.Dim, LayoutOrder = 2,
	})
	function obj:Set(t)
		obj.Value = tostring(t)
		body.Text = obj.Value
	end
	return obj
end)

define("AddInfo", function(self, o)
	o = opts(o, "AddInfo")
	local obj = { Value = tostring(o.Value or ""), _o = o }
	local secret = o.Secret == true
	local copyable = o.Copy == true
	local r = makeRow(self, 30, true)
	if secret or copyable then
		hover(r)
	end
	obj._root = r
	obj._nameLbl = label(r, o.Name or "Info", { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0.4, -10, 1, 0) })
	local val = label(r, "", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0), Size = UDim2.new(0.6, -10, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Theme.Dim, TextSize = 12,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local shown, token = false, 0

	local function paint()
		if secret and not shown then
			val.Text = string.rep("•", 8)
			tween(val, .15, { TextColor3 = Theme.Dim }, EASE.Sine)
		else
			val.Text = obj.Value
			tween(val, .15, { TextColor3 = secret and Theme.Text or Theme.Dim }, EASE.Sine)
		end
	end

	function obj:Set(t)
		obj.Value = tostring(t)
		paint()
	end

	r.MouseButton1Click:Connect(function()
		if secret then
			shown = not shown
			token += 1
			local my = token
			paint()
			if shown then
				task.delay(8, function()
					if token == my and shown then
						shown = false
						paint()
					end
				end)
			end
		elseif copyable then
			if Library:Copy(o.Full or obj.Value) then
				Library:Notify({ Type = "success", Title = "Copied", Content = tostring(o.Name or "Value"), Duration = 2 })
			else
				Library:Warn("Your executor has no clipboard function")
			end
		end
	end)

	paint()
	return obj
end)

function Elements:SetName(name)
	if self._lbl then
		self._lbl.Text = tostring(name)
	end
	if self._dockTxt then
		self._dockTxt.Text = string.upper(string.sub(tostring(name), 1, 1))
	end
end

function Elements:SetIcon(ic)
	if not self._img then
		return
	end
	local r = setIcon(self._img, ic)
	if r then
		self._img.Visible = true
	elseif r == nil then
		table.insert(Icons.queue, { img = self._img, name = ic })
		Icons.start()
	else
		Library:Warn("Tab:SetIcon, icon not found: " .. tostring(ic))
	end
	if self._dockImg then
		local d = setIcon(self._dockImg, ic)
		if d then
			self._dockImg.Visible = true
		elseif d == nil then
			table.insert(Icons.queue, { img = self._dockImg, name = ic })
			Icons.start()
		end
	end
end

function Elements:Clear(instant)
	for _, it in table.clone(self._items) do
		it:Destroy(instant)
	end
end

function Elements:Destroy()
	if self._settings then
		return
	end
	self._win:RemoveTab(self)
end

function Elements:Select()
	self._win:SelectTab(self)
end

local function mount(gui)
	if Exec.protect then
		pcall(Exec.protect, gui)
	end
	local ok = false
	if Exec.gethui then
		ok = pcall(function()
			gui.Parent = Exec.gethui()
		end)
	end
	if not ok or not gui.Parent then
		ok = pcall(function()
			gui.Parent = CoreGui
		end)
	end
	if not ok or not gui.Parent then
		gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	end
end

local function platformName()
	if UIS.TouchEnabled and not UIS.KeyboardEnabled then
		return "Mobile"
	end
	if UIS.GamepadEnabled and not UIS.KeyboardEnabled then
		return "Console"
	end
	return "PC"
end

local function shortId(id)
	if #id <= 16 then
		return id
	end
	return id:sub(1, 8) .. "..." .. id:sub(-4)
end

local function itemName(obj)
	local o = obj._o
	local n = o and (o.Name or o.Title)
	if n == nil and type(obj.Value) == "string" then
		n = obj.Value
	end
	return n ~= nil and tostring(n) or nil
end

local TABS_H = 28
local POS = {
	["Bottom left"] = { Vector2.new(0, 1), UDim2.new(0, 12, 1, -12) },
	["Bottom right"] = { Vector2.new(1, 1), UDim2.new(1, -12, 1, -12) },
	["Top left"] = { Vector2.new(0, 0), UDim2.new(0, 12, 0, 12) },
	["Top right"] = { Vector2.new(1, 0), UDim2.new(1, -12, 0, 12) },
}

function Library:CreateWindow(o)
	o = opts(o, "CreateWindow")
	for _, key in { "__RyZeeUI", "__MiniUI" } do
		local old = env[key]
		if old then
			pcall(function()
				old:Destroy()
			end)
		end
	end

	local Window = { _tabs = {}, Key = o.Key or Enum.KeyCode.RightShift }
	env.__RyZeeUI = Window
	Library.Window = Window
	Library.Folder = o.ConfigFolder or Library.Folder
	Library.NotifyErrors = o.ErrorNotify ~= false
	if o.Icons then
		Library.Icons = o.Icons
	end
	if o.Accent then
		Theme.Accent = o.Accent
	end
	Icons.init()

	local visible, minimized, walk = true, false, false
	local settingsOpen, searchOpen = false, false
	local shown, token, settingsToken, searchToken, walkToken = nil, 0, 0, 0, 0
	local openSettings, closeSettings, openSearch, closeSearch

	local gui = new("ScreenGui", {
		Name = HttpService:GenerateGUID(false), ResetOnSpawn = false, AutoLocalize = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, IgnoreGuiInset = false, DisplayOrder = 999,
	})
	mount(gui)
	gui.DescendantAdded:Connect(function(d)
		if d:IsA("GuiBase2d") and d.AutoLocalize then
			d.AutoLocalize = false
		end
	end)

	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
	local W = math.min(o.Width or 240, vp.X - 16)
	local H = math.min(o.Height or 300, vp.Y - 60)
	local TOP, FOOT = 33, o.Footer and 28 or 0
	local home = UDim2.new(.5, -W / 2, .5, -H / 2)

	local mainStroke = stroke()
	mainStroke.Transparency = 1
	local main = new("CanvasGroup", {
		Size = UDim2.fromOffset(W, H), Position = home + UDim2.fromOffset(0, 8), GroupTransparency = 1,
		BackgroundColor3 = Theme.Bg, BorderSizePixel = 0, Active = true, Parent = gui,
	}, { corner(9), mainStroke })

	local top = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, Parent = main })
	local mark = new("Frame", {
		Size = UDim2.fromOffset(34, 2), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, Parent = main,
	})
	onAccent(function()
		mark.BackgroundColor3 = Theme.Accent
	end)
	local divider = new("Frame", {
		Position = UDim2.fromOffset(0, 32), Size = UDim2.new(0, 0, 0, 1),
		BackgroundColor3 = Theme.Stroke, BorderSizePixel = 0, Parent = main,
	})
	local title = label(top, "", {
		Position = UDim2.fromOffset(12, 1), Size = UDim2.new(1, -96, 1, -1), RichText = true,
		Font = pickFont(o.TitleFont, Enum.Font.GothamBold), TextSize = 14, TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local function refreshTitle()
		local sub = o.Subtitle and ('  <font color="#8A8782">' .. esc(o.Subtitle) .. "</font>") or ""
		title.Text = esc(o.Title or "RyZee UI") .. sub
	end
	refreshTitle()

	local function topBtn(name, fallback, x, active)
		local b = new("TextButton", {
			AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, x, .5, 1), Size = UDim2.fromOffset(24, 24),
			BackgroundTransparency = 1, Text = "", Font = Enum.Font.GothamBold, TextSize = 16,
			TextColor3 = Theme.Dim, Parent = top,
		})
		local img = icon(b, name, 16, Theme.Dim, function()
			b.Text = fallback
		end)
		img.AnchorPoint = Vector2.new(.5, .5)
		img.Position = UDim2.fromScale(.5, .5)
		b.MouseEnter:Connect(function()
			tween(img, .14, { ImageColor3 = Theme.Text }, EASE.Sine)
			tween(b, .14, { TextColor3 = Theme.Text }, EASE.Sine)
		end)
		b.MouseLeave:Connect(function()
			local c = (active and active()) and Theme.Accent or Theme.Dim
			tween(img, .2, { ImageColor3 = c }, EASE.Sine)
			tween(b, .2, { TextColor3 = c }, EASE.Sine)
		end)
		return b, img
	end
	local gearBtn, gearImg = topBtn("settings", "*", -60, function()
		return settingsOpen
	end)
	local minBtn, minImg = topBtn("minus", "–", -34)
	local closeBtn, closeImg = topBtn("x", "×", -8)
	draggable(top, main, function(on)
		tween(mainStroke, .18, { Color = on and Color3.fromRGB(78, 76, 84) or Theme.Stroke }, EASE.Sine)
	end)

	local dock = new("Frame", {
		AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 38, .5, 1), Size = UDim2.fromOffset(0, 24),
		AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, Visible = false, Parent = top,
	}, {
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4),
			VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})

	local logoSrc = o.Image
	if logoSrc == nil then
		logoSrc = "layout-grid"
	end
	if type(logoSrc) == "string" and logoSrc:match("^%d+$") then
		logoSrc = tonumber(logoSrc)
	end
	local logo = new("ImageButton", {
		AnchorPoint = Vector2.new(.5, .5), Position = UDim2.new(0, 20, .5, 1), Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1, AutoButtonColor = false, ImageTransparency = 1, Visible = false, Parent = top,
	}, { corner(5) })
	local tinted = type(logoSrc) == "string" and not logoSrc:find("^rbx") and not logoSrc:find("^https?://")
		and not logoSrc:find("%.%a+$")
	if tinted then
		onAccent(function()
			logo.ImageColor3 = Theme.Accent
		end)
	end

	local function resolveLogo()
		local src = logoSrc
		if type(src) ~= "string" or src:find("^rbx") then
			return src
		end
		if src:find("^https?://") then
			if not (Exec.asset and Exec.fs) then
				return false
			end
			local body = Exec.get(src)
			if not body then
				return false
			end
			local path = Library.Folder .. "/_logo.png"
			local wrote = pcall(function()
				if not Exec.isfolder(Library.Folder) then
					Exec.makefolder(Library.Folder)
				end
				Exec.writefile(path, body)
			end)
			if not wrote then
				return false
			end
			local ok, asset = pcall(Exec.asset, path)
			return ok and asset or false
		end
		if src:find("%.%a+$") then
			if Exec.asset and Exec.fs and Exec.isfile(src) then
				local ok, asset = pcall(Exec.asset, src)
				return ok and asset or false
			end
			return false
		end
		return src
	end

	if logoSrc ~= false then
		task.spawn(function()
			local src = resolveLogo()
			local ok = src ~= false and setIcon(logo, src)
			if src ~= false and ok == nil then
				local t0 = os.clock()
				while Icons.state == "loading" and os.clock() - t0 < 8 do
					task.wait(.05)
				end
				ok = setIcon(logo, src)
			end
			if ok then
				local status
				pcall(function()
					ContentProvider:PreloadAsync({ logo }, function(_, s)
						status = s
					end)
				end)
				ok = status == Enum.AssetFetchStatus.Success or (status == nil and logo.IsLoaded)
			end
			if Window._dead then
				return
			end
			if not ok then
				logo:Destroy()
				if o.Image ~= nil then
					Library:Warn("Window Image could not be loaded, it was left out")
				end
				return
			end
			Window._hasLogo = true
			logo.Visible = true
			tween(logo, .3, { ImageTransparency = 0 }, EASE.Sine)
			tween(title, .3, { Position = UDim2.fromOffset(38, 1), Size = UDim2.new(1, -122, 1, -1) }, EASE.Cubic)
		end)
		logo.MouseButton1Down:Connect(function()
			tween(logo, .1, { Size = UDim2.fromOffset(17, 17) }, EASE.Sine)
		end)
		local function logoUp()
			tween(logo, .3, { Size = UDim2.fromOffset(22, 22) }, EASE.Back)
		end
		logo.MouseButton1Up:Connect(logoUp)
		logo.MouseLeave:Connect(logoUp)
		logo.MouseButton1Click:Connect(function()
			Window:SetWalkMode()
		end)
	end

	local body = new("Frame", {
		Position = UDim2.fromOffset(0, TOP), Size = UDim2.fromOffset(W, H - TOP),
		BackgroundTransparency = 1, ClipsDescendants = true, Parent = main,
	})
	local holder = new("Frame", {
		Size = UDim2.new(1, 0, 0, TABS_H), BackgroundTransparency = 1, ClipsDescendants = true, Parent = body,
	})
	new("Frame", {
		Position = UDim2.fromOffset(0, TABS_H - 1), Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Theme.Stroke, BorderSizePixel = 0, Parent = holder,
	})
	local tabsBar = new("ScrollingFrame", {
		Size = UDim2.new(1, -34, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0,
		ScrollingDirection = Enum.ScrollingDirection.X, AutomaticCanvasSize = Enum.AutomaticSize.X,
		CanvasSize = UDim2.new(), Parent = holder,
	}, {
		pad(6, 3, 4, 3),
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 2),
			VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	local searchBtn = new("TextButton", {
		AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -5, .5, -1), Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1, Text = "", Font = Enum.Font.GothamBold, TextSize = 14,
		TextColor3 = Theme.Dim, Parent = holder,
	})
	local searchImg = icon(searchBtn, "search", 15, Theme.Dim, function()
		searchBtn.Text = "?"
	end)
	searchImg.AnchorPoint = Vector2.new(.5, .5)
	searchImg.Position = UDim2.fromScale(.5, .5)
	searchBtn.MouseEnter:Connect(function()
		tween(searchImg, .14, { ImageColor3 = Theme.Text }, EASE.Sine)
		tween(searchBtn, .14, { TextColor3 = Theme.Text }, EASE.Sine)
	end)
	searchBtn.MouseLeave:Connect(function()
		tween(searchImg, .2, { ImageColor3 = Theme.Dim }, EASE.Sine)
		tween(searchBtn, .2, { TextColor3 = Theme.Dim }, EASE.Sine)
	end)
	local underline = new("Frame", {
		Position = UDim2.fromOffset(0, TABS_H - 3), Size = UDim2.fromOffset(0, 2),
		BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, Parent = holder,
	}, { corner(1) })

	local pages = new("CanvasGroup", {
		Position = UDim2.fromOffset(0, TABS_H), Size = UDim2.new(1, 0, 1, -(TABS_H + FOOT)),
		BackgroundTransparency = 1, Parent = body,
	})

	local footerLbl
	if o.Footer then
		new("Frame", {
			AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -FOOT), Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = Theme.Stroke, BorderSizePixel = 0, Parent = body,
		})
		footerLbl = label(body, tostring(o.Footer), {
			AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, FOOT),
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = pickFont(o.FooterFont, pickFont("BuilderSansBold", Enum.Font.GothamBold)),
			TextSize = o.FooterSize or 14, TextColor3 = o.FooterColor or Theme.Text,
		})
	end

	local settingsOv = new("CanvasGroup", {
		Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, 0, 1, -FOOT), BackgroundColor3 = Theme.Bg,
		BorderSizePixel = 0, GroupTransparency = 1, Visible = false, ZIndex = 5, Parent = body,
	})
	local backBtn = new("TextButton", {
		Position = UDim2.fromOffset(8, 3), Size = UDim2.fromOffset(0, 22), AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Theme.Item, BorderSizePixel = 0, AutoButtonColor = false, Text = "", Parent = settingsOv,
	}, {
		corner(6), pad(6, 0, 10, 0),
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4),
			VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	local backImg = icon(backBtn, "chevron-left", 14, Theme.Dim)
	backImg.LayoutOrder = 1
	label(backBtn, "Settings", {
		AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), TextSize = 12,
		TextColor3 = Theme.Text, LayoutOrder = 2,
	})
	hover(backBtn)
	local settingsPage = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 1, -28), BackgroundTransparency = 1,
		BorderSizePixel = 0, ScrollBarThickness = 2, ScrollBarImageColor3 = Theme.Stroke,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = settingsOv,
	}, { pad(8, 4, 8, 8), new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })
	local settingsTab = setmetatable(
		{ _n = 0, _items = {}, _win = Window, _page = settingsPage, _settings = true },
		{ __index = Elements }
	)

	local searchOv = new("CanvasGroup", {
		Size = UDim2.new(1, 0, 1, -FOOT), BackgroundColor3 = Theme.Bg, BorderSizePixel = 0,
		GroupTransparency = 1, Visible = false, ZIndex = 6, Parent = body,
	})
	local dismissBtn = new("TextButton", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 1, Parent = searchOv,
	})
	local barStroke = stroke()
	local bar = new("Frame", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 4), Size = UDim2.fromOffset(26, 26),
		BackgroundColor3 = Theme.Item, BorderSizePixel = 0, ClipsDescendants = true, ZIndex = 2, Parent = searchOv,
	}, { corner(7), barStroke })
	local barIcon = icon(bar, "search", 15, Theme.Accent, nil)
	barIcon.Position = UDim2.fromOffset(6, 5)
	local box = new("TextBox", {
		Position = UDim2.fromOffset(28, 0), Size = UDim2.new(1, -58, 1, 0), BackgroundTransparency = 1,
		BorderSizePixel = 0, Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = Theme.Text,
		PlaceholderText = "Search every tab...", PlaceholderColor3 = Theme.Dim, Text = "",
		ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = bar,
	})
	local clearBtn = new("TextButton", {
		AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -3, .5, 0), Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1, Text = "", Font = Enum.Font.GothamBold, TextSize = 14,
		TextColor3 = Theme.Dim, Parent = bar,
	})
	local clearImg = icon(clearBtn, "x", 13, Theme.Dim, function()
		clearBtn.Text = "×"
	end)
	clearImg.AnchorPoint = Vector2.new(.5, .5)
	clearImg.Position = UDim2.fromScale(.5, .5)
	local resList = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 36), Size = UDim2.new(1, 0, 1, -36), BackgroundTransparency = 1,
		BorderSizePixel = 0, ScrollBarThickness = 2, ScrollBarImageColor3 = Theme.Stroke,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ZIndex = 2, Parent = searchOv,
	}, { pad(8, 2, 8, 8), new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }) })
	local hint = label(searchOv, "", {
		Position = UDim2.fromOffset(0, 70), Size = UDim2.new(1, 0, 0, 20), TextSize = 12,
		TextColor3 = Theme.Dim, TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 2,
	})

	local rows, ROWS = {}, 14
	local goTo

	local function buildRows()
		if #rows > 0 then
			return
		end
		for i = 1, ROWS do
			local b = new("TextButton", {
				Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = Theme.Item, BorderSizePixel = 0,
				AutoButtonColor = false, Text = "", LayoutOrder = i, Visible = false, Parent = resList,
			}, { corner(6) })
			local img = new("ImageLabel", {
				AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 9, .5, 0), Size = UDim2.fromOffset(14, 14),
				BackgroundTransparency = 1, ImageColor3 = Theme.Dim, Parent = b,
			})
			local nm = label(b, "", {
				Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -104, 1, 0), RichText = true,
				TextSize = 12, TextTruncate = Enum.TextTruncate.AtEnd,
			})
			local tg = label(b, "", {
				AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -9, 0, 0), Size = UDim2.fromOffset(64, 30),
				TextXAlignment = Enum.TextXAlignment.Right, TextSize = 10, TextColor3 = Theme.Dim,
				Font = Enum.Font.Gotham, TextTruncate = Enum.TextTruncate.AtEnd,
			})
			hover(b)
			local row = { btn = b, img = img, nm = nm, tg = tg, item = nil }
			b.MouseButton1Click:Connect(function()
				if row.item then
					goTo(row.item)
				end
			end)
			rows[i] = row
		end
	end

	local function runSearch(raw)
		local q = (raw:gsub("^%s+", ""))
		q = string.lower((q:gsub("%s+$", "")))
		local hits = {}
		if q ~= "" then
			local function scan(tab)
				for _, obj in tab._items do
					local name = itemName(obj)
					local root = obj._root
					if name and root and root.Parent and root.Visible ~= false then
						local lower = string.lower(name)
						local s, e = string.find(lower, q, 1, true)
						if s then
							local score = s == 1 and 3 or (lower:sub(s - 1, s - 1):match("%s") and 2 or 1)
							table.insert(hits, { obj = obj, tab = tab, name = name, s = s, e = e, score = score })
						end
					end
				end
			end
			for _, t in Window._tabs do
				scan(t)
			end
			scan(settingsTab)
			table.sort(hits, function(a, b)
				if a.score ~= b.score then
					return a.score > b.score
				end
				return a.name < b.name
			end)
		end
		local hex = toHex(Theme.Accent)
		for i = 1, ROWS do
			local r, h = rows[i], hits[i]
			if h then
				r.item = h
				r.nm.Text = esc(h.name:sub(1, h.s - 1)) .. '<font color="#' .. hex .. '">'
					.. esc(h.name:sub(h.s, h.e)) .. "</font>" .. esc(h.name:sub(h.e + 1))
				local src = h.tab._settings and gearImg or h.tab._img
				if src and src.Visible then
					r.img.Image = src.Image
					r.img.ImageRectSize = src.ImageRectSize
					r.img.ImageRectOffset = src.ImageRectOffset
					r.img.Visible = true
				else
					r.img.Visible = false
				end
				r.tg.Text = h.tab._settings and "Settings" or (h.tab._lbl and h.tab._lbl.Text or "")
				r.btn.Visible = true
			else
				r.item = nil
				r.btn.Visible = false
			end
		end
		if q == "" then
			hint.Text = "Type to search every tab"
		else
			hint.Text = "Nothing found"
		end
		hint.Visible = #hits == 0
	end

	box:GetPropertyChangedSignal("Text"):Connect(function()
		if searchOpen then
			runSearch(box.Text)
		end
	end)
	box.Focused:Connect(function()
		tween(barStroke, .15, { Color = Theme.Accent }, EASE.Sine)
	end)
	box.FocusLost:Connect(function(enter)
		tween(barStroke, .22, { Color = Theme.Stroke }, EASE.Sine)
		if enter and rows[1] and rows[1].item then
			goTo(rows[1].item)
		end
	end)
	box.InputBegan:Connect(function(i)
		if i.KeyCode == Enum.KeyCode.Escape then
			closeSearch()
		end
	end)
	clearBtn.MouseButton1Click:Connect(function()
		if box.Text ~= "" then
			box.Text = ""
			box:CaptureFocus()
		else
			closeSearch()
		end
	end)
	dismissBtn.MouseButton1Click:Connect(function()
		closeSearch()
	end)

	local function moveUnderline(instant)
		local t = Window._current
		if not t or not t._btn.Parent then
			return
		end
		local bx = t._btn.AbsolutePosition.X - holder.AbsolutePosition.X
		local bw = t._btn.AbsoluteSize.X
		if bw <= 0 then
			return
		end
		local pos = UDim2.fromOffset(bx + 5, TABS_H - 3)
		local size = UDim2.fromOffset(math.max(bw - 10, 0), 2)
		if instant then
			underline.Position, underline.Size = pos, size
		else
			tween(underline, .3, { Position = pos, Size = size }, EASE.Cubic)
		end
	end
	tabsBar:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		moveUnderline(true)
	end)

	local function paintTabs()
		for _, t in Window._tabs do
			local on = t == Window._current
			local c = on and Theme.Accent or Theme.Dim
			tween(t._lbl, .18, { TextColor3 = c }, EASE.Sine)
			tween(t._img, .18, { ImageColor3 = c }, EASE.Sine)
			tween(t._dockImg, .18, { ImageColor3 = c }, EASE.Sine)
			tween(t._dock, .18, { BackgroundColor3 = on and Theme.Item or Theme.Bg }, EASE.Sine)
			if t._dockTxt then
				tween(t._dockTxt, .18, { TextColor3 = c }, EASE.Sine)
			end
		end
		underline.BackgroundColor3 = Theme.Accent
	end
	onAccent(paintTabs)

	openSettings = function()
		if settingsOpen then
			return
		end
		closeSearch()
		settingsOpen = true
		settingsToken += 1
		settingsOv.Position = UDim2.fromOffset(16, 0)
		settingsOv.Visible = true
		tween(settingsOv, .28, { Position = UDim2.new(), GroupTransparency = 0 }, EASE.Cubic)
		tween(gearImg, .34, { Rotation = 90, ImageColor3 = Theme.Accent }, EASE.Cubic)
		tween(pages, .24, { GroupTransparency = .6 }, EASE.Sine)
	end

	closeSettings = function()
		if not settingsOpen then
			return
		end
		settingsOpen = false
		settingsToken += 1
		local my = settingsToken
		tween(settingsOv, .2, { Position = UDim2.fromOffset(16, 0), GroupTransparency = 1 }, EASE.Sine, DIR.In)
		tween(gearImg, .3, { Rotation = 0, ImageColor3 = Theme.Dim }, EASE.Cubic)
		tween(pages, .24, { GroupTransparency = 0 }, EASE.Sine)
		task.delay(.21, function()
			if settingsToken == my then
				settingsOv.Visible = false
			end
		end)
	end

	openSearch = function()
		if searchOpen then
			return
		end
		closeSettings()
		buildRows()
		searchOpen = true
		searchToken += 1
		box.Text = ""
		runSearch("")
		bar.Size = UDim2.fromOffset(26, 26)
		resList.Position = UDim2.fromOffset(0, 46)
		box.TextTransparency = 1
		searchOv.Visible = true
		tween(searchOv, .22, { GroupTransparency = 0 }, EASE.Sine)
		tween(bar, .36, { Size = UDim2.new(1, -16, 0, 26) }, EASE.Cubic)
		tween(resList, .4, { Position = UDim2.fromOffset(0, 36) }, EASE.Cubic)
		tween(box, .3, { TextTransparency = 0 }, EASE.Sine)
		tween(searchImg, .2, { ImageColor3 = Theme.Accent }, EASE.Sine)
		task.defer(function()
			if searchOpen then
				box:CaptureFocus()
			end
		end)
	end

	closeSearch = function()
		if not searchOpen then
			return
		end
		searchOpen = false
		searchToken += 1
		local my = searchToken
		box:ReleaseFocus()
		tween(bar, .24, { Size = UDim2.fromOffset(26, 26) }, EASE.Cubic, DIR.InOut)
		tween(searchOv, .24, { GroupTransparency = 1 }, EASE.Sine, DIR.In)
		tween(searchImg, .2, { ImageColor3 = Theme.Dim }, EASE.Sine)
		task.delay(.25, function()
			if searchToken == my then
				searchOv.Visible = false
			end
		end)
	end

	goTo = function(item)
		closeSearch()
		local tab, obj = item.tab, item.obj
		if tab._settings then
			Window:OpenSettings()
		else
			Window:SelectTab(tab)
		end
		task.spawn(function()
			task.wait(.06)
			local page, root = tab._page, obj._root
			if not (page.Parent and root and root.Parent) then
				return
			end
			local y = root.AbsolutePosition.Y - page.AbsolutePosition.Y + page.CanvasPosition.Y - 10
			local maxY = math.max(page.AbsoluteCanvasSize.Y - page.AbsoluteWindowSize.Y, 0)
			tween(page, .32, { CanvasPosition = Vector2.new(0, math.clamp(y, 0, maxY)) }, EASE.Cubic, DIR.InOut)
			task.wait(.22)
			if root.Parent then
				pulse(root)
			end
		end)
	end

	function Window:OpenSettings()
		if walk then
			Window:SetWalkMode(false)
		end
		if minimized then
			Window:Minimize(false)
		end
		openSettings()
	end

	function Window:CloseSettings()
		closeSettings()
	end

	function Window:ToggleSettings()
		if settingsOpen then
			closeSettings()
		else
			Window:OpenSettings()
		end
	end

	function Window:OpenSearch()
		if walk then
			Window:SetWalkMode(false)
		end
		if minimized then
			Window:Minimize(false)
		end
		openSearch()
	end

	function Window:CloseSearch()
		closeSearch()
	end

	gearBtn.MouseButton1Click:Connect(function()
		Window:ToggleSettings()
	end)
	backBtn.MouseButton1Click:Connect(function()
		closeSettings()
	end)
	searchBtn.MouseButton1Click:Connect(function()
		Window:OpenSearch()
	end)

	function Window:SetTitle(t, sub)
		o.Title = t or o.Title
		if sub ~= nil then
			o.Subtitle = sub
		end
		refreshTitle()
	end

	function Window:SetFooter(t, font)
		if not footerLbl then
			Library:Warn("SetFooter: this window was created without a Footer")
			return
		end
		footerLbl.Text = tostring(t)
		if font then
			footerLbl.Font = pickFont(font, footerLbl.Font)
		end
	end

	function Window:SelectTab(t)
		if t and t._settings then
			Window:OpenSettings()
			return
		end
		if walk then
			Window:SetWalkMode(false)
		end
		closeSettings()
		closeSearch()
		if Window._current == t then
			return
		end
		Window._current = t
		for _, x in Window._tabs do
			x._page.Visible = x == t
		end
		paintTabs()
		task.defer(moveUnderline, not Window._started)
		if Window._started and t then
			pages.GroupTransparency = .65
			t._page.Position = UDim2.fromOffset(0, 8)
			tween(pages, .24, { GroupTransparency = 0 }, EASE.Sine)
			tween(t._page, .28, { Position = UDim2.new() }, EASE.Cubic)
		end
	end

	function Window:AddTab(name, ic)
		local tab = setmetatable({ _n = 0, _items = {}, _win = Window }, { __index = Elements })
		tab._page = new("ScrollingFrame", {
			Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
			ScrollBarImageColor3 = Theme.Stroke, AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasSize = UDim2.new(), Visible = false, Parent = pages,
		}, { pad(8, 4, 8, 8), new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })

		local btn = new("TextButton", {
			Size = UDim2.fromOffset(0, 22), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
			AutoButtonColor = false, Text = "", BorderSizePixel = 0, Parent = tabsBar,
		}, {
			pad(8, 0, 8, 0),
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 5),
				VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
			}),
		})
		local img = icon(btn, ic, 14, Theme.Dim)
		img.LayoutOrder = 1
		local lbl = label(btn, tostring(name or "Tab"), {
			AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), TextSize = 12,
			TextColor3 = Theme.Dim, LayoutOrder = 2,
		})

		local dockBtn = new("TextButton", {
			Size = UDim2.fromOffset(24, 24), BackgroundColor3 = Theme.Bg, AutoButtonColor = false, Text = "",
			BorderSizePixel = 0, Parent = dock,
		}, { corner(6) })
		local dockImg = icon(dockBtn, ic, 16, Theme.Dim, function()
			tab._dockTxt = label(dockBtn, string.upper(string.sub(tostring(name or "T"), 1, 1)), {
				Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center,
				Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Theme.Dim,
			})
		end)
		dockImg.AnchorPoint = Vector2.new(.5, .5)
		dockImg.Position = UDim2.fromScale(.5, .5)
		tab._btn, tab._img, tab._lbl = btn, img, lbl
		tab._dock, tab._dockImg = dockBtn, dockImg

		btn.MouseEnter:Connect(function()
			if Window._current ~= tab then
				tween(lbl, .14, { TextColor3 = Theme.Text }, EASE.Sine)
				tween(img, .14, { ImageColor3 = Theme.Text }, EASE.Sine)
			end
		end)
		btn.MouseLeave:Connect(function()
			if Window._current ~= tab then
				tween(lbl, .2, { TextColor3 = Theme.Dim }, EASE.Sine)
				tween(img, .2, { ImageColor3 = Theme.Dim }, EASE.Sine)
			end
		end)
		btn:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			if Window._current == tab then
				moveUnderline(true)
			end
		end)
		dockBtn.MouseEnter:Connect(function()
			tween(dockBtn, .14, { BackgroundColor3 = Theme.Hover }, EASE.Sine)
		end)
		dockBtn.MouseLeave:Connect(function()
			tween(dockBtn, .2, { BackgroundColor3 = Window._current == tab and Theme.Item or Theme.Bg }, EASE.Sine)
		end)
		btn.MouseButton1Click:Connect(function()
			Window:SelectTab(tab)
		end)
		dockBtn.MouseButton1Click:Connect(function()
			Window:SelectTab(tab)
		end)

		table.insert(Window._tabs, tab)
		if #Window._tabs == 1 then
			Window:SelectTab(tab)
		end
		return tab
	end

	function Window:RemoveTab(tab)
		local idx = table.find(Window._tabs, tab)
		if not idx then
			return
		end
		tab:Clear(true)
		table.remove(Window._tabs, idx)
		tab._page:Destroy()
		tab._btn:Destroy()
		tab._dock:Destroy()
		if Window._home == tab then
			Window._home = nil
		end
		if Window._current == tab then
			Window._current = nil
			local nxt = Window._tabs[math.max(idx - 1, 1)]
			if nxt then
				Window:SelectTab(nxt)
			end
		end
		task.defer(moveUnderline, true)
	end

	local function walkWidth()
		local n = #Window._tabs
		local dockW = n > 0 and (n * 24 + (n - 1) * 4) or 0
		return math.min(W, (Window._hasLogo and 38 or 12) + dockW + 40)
	end

	local function applySize()
		tween(main, .34, {
			Size = UDim2.fromOffset(walk and walkWidth() or W, (walk or minimized) and TOP or H),
		}, EASE.Cubic, DIR.InOut)
	end

	function Window:Minimize(state)
		if state == nil then
			state = not minimized
		end
		minimized = state
		if state then
			closeSettings()
			closeSearch()
		end
		applySize()
	end

	local function fadeButton(b, img, a, t)
		tween(img, t, { ImageTransparency = a }, EASE.Sine)
		tween(b, t, { TextTransparency = a }, EASE.Sine)
	end

	function Window:SetWalkMode(state)
		if state == nil then
			state = not walk
		end
		state = state and true or false
		if state == walk or not Window._started then
			return
		end
		walk = state
		walkToken += 1
		local my = walkToken
		dock.Position = UDim2.new(0, Window._hasLogo and 38 or 12, .5, 1)
		if state then
			closeSettings()
			closeSearch()
			dock.Visible = true
			for i, t in Window._tabs do
				t._dockImg.Size = UDim2.fromOffset(8, 8)
				t._dockImg.ImageTransparency = 1
				if t._dockTxt then
					t._dockTxt.TextTransparency = 1
				end
				task.delay(.12 + (i - 1) * .05, function()
					if walkToken ~= my or not t._dock.Parent then
						return
					end
					tween(t._dockImg, .32, { Size = UDim2.fromOffset(16, 16), ImageTransparency = 0 }, EASE.Back)
					if t._dockTxt then
						tween(t._dockTxt, .25, { TextTransparency = 0 }, EASE.Sine)
					end
				end)
			end
			tween(title, .16, { TextTransparency = 1 }, EASE.Sine)
			tween(divider, .2, { BackgroundTransparency = 1 }, EASE.Sine)
			tween(pages, .18, { GroupTransparency = 1 }, EASE.Sine)
			if footerLbl then
				tween(footerLbl, .18, { TextTransparency = 1 }, EASE.Sine)
			end
			fadeButton(minBtn, minImg, 1, .14)
			fadeButton(closeBtn, closeImg, 1, .14)
			tween(gearBtn, .34, { Position = UDim2.new(1, -8, .5, 1) }, EASE.Cubic, DIR.InOut)
			task.delay(.16, function()
				if walkToken == my then
					minBtn.Visible = false
					closeBtn.Visible = false
				end
			end)
		else
			minBtn.Visible = true
			closeBtn.Visible = true
			fadeButton(minBtn, minImg, 0, .24)
			fadeButton(closeBtn, closeImg, 0, .24)
			for _, t in Window._tabs do
				tween(t._dockImg, .12, { ImageTransparency = 1 }, EASE.Sine)
				if t._dockTxt then
					tween(t._dockTxt, .12, { TextTransparency = 1 }, EASE.Sine)
				end
			end
			tween(gearBtn, .34, { Position = UDim2.new(1, -60, .5, 1) }, EASE.Cubic, DIR.InOut)
			task.delay(.14, function()
				if walkToken ~= my then
					return
				end
				dock.Visible = false
				tween(title, .24, { TextTransparency = 0 }, EASE.Sine)
				tween(divider, .24, { BackgroundTransparency = 0 }, EASE.Sine)
				tween(pages, .24, { GroupTransparency = 0 }, EASE.Sine)
				if footerLbl then
					tween(footerLbl, .24, { TextTransparency = 0 }, EASE.Sine)
				end
				moveUnderline(true)
			end)
		end
		applySize()
	end

	function Window:Toggle(s)
		if s == nil then
			s = not visible
		end
		if s == visible then
			return
		end
		visible = s
		token += 1
		local my = token
		if Window._fabState then
			Window._fabState(s)
		end
		if s then
			main.Position = shown + UDim2.fromOffset(0, 6)
			main.Visible = true
			tween(main, .26, { Position = shown, GroupTransparency = 0 }, EASE.Cubic)
			tween(mainStroke, .26, { Transparency = 0 }, EASE.Cubic)
		else
			shown = main.Position
			tween(main, .17, { Position = shown + UDim2.fromOffset(0, 6), GroupTransparency = 1 }, EASE.Sine, DIR.In)
			tween(mainStroke, .17, { Transparency = 1 }, EASE.Sine, DIR.In)
			task.delay(.18, function()
				if token == my then
					main.Visible = false
				end
			end)
		end
	end

	function Window:Destroy()
		if Window._dead then
			return
		end
		Window._dead = true
		Scheduler.clear()
		clearKeys()
		table.clear(accentFns)
		gui:Destroy()
		if Library.Window == Window then
			Library.Window = nil
		end
		if env.__RyZeeUI == Window then
			env.__RyZeeUI = nil
		end
	end

	function Window:Close()
		tween(main, .2, { Position = main.Position + UDim2.fromOffset(0, 8), GroupTransparency = 1 }, EASE.Sine, DIR.In)
		tween(mainStroke, .2, { Transparency = 1 }, EASE.Sine, DIR.In)
		task.delay(.22, function()
			Window:Destroy()
		end)
	end

	minBtn.MouseButton1Click:Connect(function()
		Window:Minimize()
	end)
	closeBtn.MouseButton1Click:Connect(function()
		Window:Close()
	end)
	onKey(function(i, gp)
		if gp or Library._binding then
			return
		end
		if i.KeyCode == Window.Key then
			Window:Toggle()
		elseif i.KeyCode == Enum.KeyCode.F and visible
			and (UIS:IsKeyDown(Enum.KeyCode.LeftControl) or UIS:IsKeyDown(Enum.KeyCode.RightControl)) then
			Window:OpenSearch()
		end
	end)

	local useFab = o.FloatingButton
	if useFab == nil then
		useFab = UIS.TouchEnabled
	end
	if useFab then
		local fst = stroke(Theme.Accent)
		local fab = new("TextButton", {
			AnchorPoint = Vector2.new(.5, .5), Size = UDim2.fromOffset(38, 38), Position = UDim2.fromOffset(30, 92),
			BackgroundColor3 = Theme.Panel, AutoButtonColor = false, Text = "", Parent = gui,
		}, { corner(19), fst })

		local function glyph(name, fallback)
			local g = {}
			g.frame = new("Frame", {
				AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(.5, .5),
				Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1, Parent = fab,
			})
			g.img = icon(g.frame, name, 18, Theme.Accent, function()
				g.txt = label(g.frame, fallback, {
					Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center,
					Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = Theme.Accent,
				})
			end)
			g.img.AnchorPoint = Vector2.new(.5, .5)
			g.img.Position = UDim2.fromScale(.5, .5)
			g.img.Size = UDim2.fromScale(1, 1)
			return g
		end
		local gVisible = glyph(o.IconVisible or "eye", "O")
		local gHidden = glyph(o.IconHidden or "eye-off", "-")

		local function alpha(g, a, t)
			tween(g.img, t, { ImageTransparency = a }, EASE.Sine)
			if g.txt then
				tween(g.txt, t, { TextTransparency = a }, EASE.Sine)
			end
		end

		onAccent(function()
			for _, g in { gVisible, gHidden } do
				g.img.ImageColor3 = Theme.Accent
				if g.txt then
					g.txt.TextColor3 = Theme.Accent
				end
			end
		end)

		local function setFab(isVisible, instant)
			local t = instant and 0 or .22
			local showG, hideG = gVisible, gHidden
			if not isVisible then
				showG, hideG = gHidden, gVisible
			end
			if not instant then
				showG.frame.Size = UDim2.fromOffset(12, 12)
			end
			tween(showG.frame, t, { Size = UDim2.fromOffset(18, 18) }, EASE.Sine)
			tween(hideG.frame, t, { Size = UDim2.fromOffset(12, 12) }, EASE.Sine)
			alpha(showG, 0, t)
			alpha(hideG, 1, t)
			tween(fst, t, { Color = isVisible and Theme.Accent or Theme.Stroke }, EASE.Sine)
		end
		Window._fabState = setFab
		setFab(true, true)

		fab.MouseButton1Down:Connect(function()
			tween(fab, .1, { Size = UDim2.fromOffset(34, 34) }, EASE.Sine)
		end)
		local function release()
			tween(fab, .16, { Size = UDim2.fromOffset(38, 38) }, EASE.Sine)
		end
		fab.MouseButton1Up:Connect(release)
		fab.MouseLeave:Connect(release)

		local drag = draggable(fab, fab)
		fab.MouseButton1Click:Connect(function()
			if not drag.Dragged() then
				Window:Toggle()
			end
		end)
	end

	local toasts = new("Frame", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12), Size = UDim2.new(0, 224, 1, -24),
		BackgroundTransparency = 1, Parent = gui,
	}, {
		new("UIListLayout", {
			Padding = UDim.new(0, 0), VerticalAlignment = Enum.VerticalAlignment.Bottom,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	local toastN, active = 0, {}
	local mouseHover = UIS.MouseEnabled

	local function enforce()
		local limit = toasts.AbsoluteSize.Y
		if limit < 60 then
			return
		end
		local total = 0
		for _, r in active do
			total += r.height()
		end
		while total > limit and #active > 1 do
			local r = table.remove(active, 1)
			total -= r.height()
			r.dismiss()
		end
	end

	local function buildToast(n)
		if type(n) == "string" then
			n = { Title = n }
		elseif type(n) ~= "table" then
			Library:Warn("Notify expects a table or a string")
			return
		end
		local st = KINDS[n.Type or "info"]
		if not st then
			Library:Warn("Notify: unknown Type '" .. tostring(n.Type) .. "', use info, success, warning or error")
			st = KINDS.info
		end
		local action = (type(n.Action) == "table" and n.Action.Text) and n.Action or nil
		local dur = tonumber(n.Duration) or (action and 7 or 4)
		toastN += 1

		local grow = Instance.new("NumberValue")
		local wrap = new("Frame", {
			Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, ClipsDescendants = true,
			LayoutOrder = toastN, Parent = toasts,
		})
		local cst = stroke()
		cst.Transparency = 1
		local card = new("CanvasGroup", {
			AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 24, 1, 0), Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y, GroupTransparency = 1, BackgroundColor3 = Theme.Panel,
			BorderSizePixel = 0, Parent = wrap,
		}, { corner(8), cst })
		local inner = new("Frame", {
			Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = card,
		}, { pad(12, 10, 12, 11) })
		icon(inner, n.Icon or st.icons, 16, st.color, function()
			new("Frame", {
				Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(4, 4),
				BackgroundColor3 = st.color, BorderSizePixel = 0, Parent = inner,
			}, { corner(4) })
		end)
		local txt = new("Frame", {
			Position = UDim2.fromOffset(24, 0), Size = UDim2.new(1, -24, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1, Parent = inner,
		}, { new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }) })
		label(txt, tostring(n.Title or "Notice"), {
			Size = UDim2.new(1, 0, 0, 16), Font = Enum.Font.GothamBold, TextTruncate = Enum.TextTruncate.AtEnd, LayoutOrder = 1,
		})
		if n.Content and n.Content ~= "" then
			label(txt, tostring(n.Content), {
				Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true,
				TextSize = 12, TextColor3 = Theme.Dim, LayoutOrder = 2,
			})
		end
		local actionBtn
		if action then
			actionBtn = new("TextButton", {
				Size = UDim2.fromOffset(0, 18), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
				BorderSizePixel = 0, Font = Enum.Font.GothamMedium, TextSize = 11, RichText = true,
				Text = "<u>" .. esc(action.Text) .. "</u>", TextColor3 = Theme.Accent,
				TextXAlignment = Enum.TextXAlignment.Left, AutoButtonColor = false, LayoutOrder = 3, Parent = txt,
			})
			actionBtn.MouseEnter:Connect(function()
				tween(actionBtn, .14, { TextColor3 = Theme.Text }, EASE.Sine)
			end)
			actionBtn.MouseLeave:Connect(function()
				tween(actionBtn, .2, { TextColor3 = Theme.Accent }, EASE.Sine)
			end)
		end
		if n.Hint and n.Hint ~= "" then
			label(txt, tostring(n.Hint), {
				Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true,
				TextSize = 10, TextColor3 = Theme.Dim, TextTransparency = .15, LayoutOrder = 4,
			})
		end
		local bar = new("Frame", {
			AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 2),
			BackgroundColor3 = st.color, BackgroundTransparency = .6, BorderSizePixel = 0, Parent = card,
		})

		local dead, entered, dragging, hovering = false, false, false, false
		local timer, cardTw, strokeTw, rec
		local dx, dragX0, lastX, lastT, vel = 0, 0, 0, 0, 0
		local dragChg, dragEnd

		local function fit()
			if wrap.Parent then
				wrap.Size = UDim2.new(1, 0, 0, math.floor((card.AbsoluteSize.Y + 6) * grow.Value + .5))
			end
		end
		grow.Changed:Connect(fit)
		card:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			fit()
			if not dead then
				enforce()
			end
		end)

		local function syncTimer()
			if not timer or dead then
				return
			end
			if hovering or dragging then
				timer:Pause()
			else
				timer:Play()
			end
		end

		local function stopDrag()
			if dragChg then
				dragChg:Disconnect()
				dragChg = nil
			end
			if dragEnd then
				dragEnd:Disconnect()
				dragEnd = nil
			end
		end

		local function dismiss(swipe)
			if dead then
				return
			end
			dead = true
			stopDrag()
			if timer then
				timer:Cancel()
			end
			if cardTw then
				cardTw:Cancel()
			end
			if strokeTw then
				strokeTw:Cancel()
			end
			local idx = table.find(active, rec)
			if idx then
				table.remove(active, idx)
			end
			if swipe then
				tween(card, .24, { Position = UDim2.new(0, card.AbsoluteSize.X + 30, 1, 0), GroupTransparency = 1 }, EASE.Cubic, DIR.In)
			else
				tween(card, .2, { Position = UDim2.new(0, 14, 1, 0), GroupTransparency = 1 }, EASE.Sine, DIR.In)
			end
			tween(cst, .22, { Transparency = 1 }, EASE.Sine, DIR.In)
			task.delay(.08, function()
				tween(grow, .26, { Value = 0 }, EASE.Cubic, DIR.InOut)
			end)
			task.delay(.38, function()
				wrap:Destroy()
				grow:Destroy()
			end)
		end

		rec = {
			dismiss = dismiss,
			height = function()
				return card.AbsoluteSize.Y + 6
			end,
		}
		table.insert(active, rec)

		if actionBtn then
			actionBtn.MouseButton1Click:Connect(function()
				fire(action.Callback, "Notify action")
				dismiss()
			end)
		end

		if mouseHover then
			card.MouseEnter:Connect(function()
				hovering = true
				syncTimer()
			end)
			card.MouseLeave:Connect(function()
				hovering = false
				syncTimer()
			end)
		end

		card.InputBegan:Connect(function(i)
			if not entered or dead or dragging or not isPress(i) then
				return
			end
			if actionBtn and inside(actionBtn, i.Position) then
				return
			end
			if cardTw then
				cardTw:Cancel()
			end
			if strokeTw then
				strokeTw:Cancel()
			end
			dragging = true
			dx, vel = 0, 0
			dragX0, lastX, lastT = i.Position.X, i.Position.X, os.clock()
			syncTimer()
			dragChg = UIS.InputChanged:Connect(function(m)
				if not isMove(m) then
					return
				end
				local now = os.clock()
				if now > lastT then
					vel = (m.Position.X - lastX) / (now - lastT)
				end
				lastX, lastT = m.Position.X, now
				local x = m.Position.X - dragX0
				dx = x < 0 and x * .2 or x
				card.Position = UDim2.new(0, dx, 1, 0)
				local a = math.clamp(dx / 200, 0, .75)
				card.GroupTransparency = a
				cst.Transparency = a
			end)
			dragEnd = UIS.InputEnded:Connect(function(e)
				if not isPress(e) then
					return
				end
				stopDrag()
				dragging = false
				if dx > 70 or (dx > 20 and vel > 700) then
					dismiss(true)
				else
					cardTw = tween(card, .24, { Position = UDim2.new(0, 0, 1, 0), GroupTransparency = 0 }, EASE.Cubic)
					strokeTw = tween(cst, .24, { Transparency = 0 }, EASE.Cubic)
					syncTimer()
				end
			end)
		end)

		tween(grow, .3, { Value = 1 }, EASE.Cubic)
		task.delay(.03, function()
			if not dead then
				cardTw = tween(card, .3, { Position = UDim2.new(0, 0, 1, 0), GroupTransparency = 0 }, EASE.Cubic)
				strokeTw = tween(cst, .3, { Transparency = 0 }, EASE.Cubic)
			end
		end)
		task.delay(.36, function()
			entered = true
		end)
		timer = TweenService:Create(bar, TweenInfo.new(dur, EASE.Linear), { Size = UDim2.new(0, 0, 0, 2) })
		timer:Play()
		timer.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed then
				dismiss()
			end
		end)
		syncTimer()
		task.defer(enforce)
	end

	function Window:Notify(n)
		local ok, err = xpcall(buildToast, traceback, n)
		if not ok then
			table.insert(Library.Log, { text = "Notify failed: " .. tostring(err), kind = "error", time = os.time() })
		end
	end


	local hud = { on = false, o = {
		graph = true, info = true, compact = false, metric = "FPS", rate = 5, opacity = 80, scale = 1, pos = "Bottom left",
	} }
	do
		local COLS, GH = 33, 18
		local GOOD, MID, BAD = KINDS.success.color, KINDS.warning.color, KINDS.error.color
		local DIMHEX = "8A8782"
		local uiscale = new("UIScale", { Scale = 1 })
		local group = new("CanvasGroup", {
			AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 12, 1, -12), Size = UDim2.fromOffset(148, 60),
			BackgroundTransparency = 1, GroupTransparency = 1, Visible = false, Parent = gui,
		}, { uiscale })
		local bg = new("Frame", {
			Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.Bg, BackgroundTransparency = .2,
			BorderSizePixel = 0, Parent = group,
		}, { corner(4) })
		local edge = new("Frame", {
			Position = UDim2.fromOffset(0, 4), Size = UDim2.new(0, 2, 1, -8), BackgroundColor3 = GOOD,
			BorderSizePixel = 0, Parent = bg,
		})
		local fpsLbl = label(group, "", {
			Position = UDim2.fromOffset(9, 4), Size = UDim2.fromOffset(72, 18), Font = Enum.Font.Code,
			TextSize = 15, RichText = true,
		})
		local msLbl = label(group, "", {
			AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 4), Size = UDim2.fromOffset(72, 18),
			TextXAlignment = Enum.TextXAlignment.Right, Font = Enum.Font.Code, TextSize = 15, RichText = true,
		})
		local infoLbl = label(group, "", {
			Position = UDim2.fromOffset(9, 23), Size = UDim2.new(1, -17, 0, 13), Font = Enum.Font.Code,
			TextSize = 10, TextColor3 = Theme.Dim,
		})
		local graph = new("Frame", {
			Position = UDim2.fromOffset(9, 40), Size = UDim2.new(1, -17, 0, GH), BackgroundTransparency = 1,
			ClipsDescendants = true, Parent = group,
		}, {
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder,
				VerticalAlignment = Enum.VerticalAlignment.Bottom, Padding = UDim.new(0, 1),
			}),
		})
		local bars = {}
		for i = 1, COLS do
			bars[i] = new("Frame", {
				Size = UDim2.fromOffset(3, 2), BackgroundColor3 = Theme.Stroke, BackgroundTransparency = .5,
				BorderSizePixel = 0, LayoutOrder = i, Parent = graph,
			})
		end
		local gN = 0

		local function resetBars()
			gN = 0
			for i, b in bars do
				b.Size = UDim2.fromOffset(3, 2)
				b.BackgroundColor3 = Theme.Stroke
				b.BackgroundTransparency = .5
				b.LayoutOrder = i
			end
		end

		local function push(value, ref, color)
			gN += 1
			local b = bars[(gN - 1) % COLS + 1]
			b.LayoutOrder = COLS + gN
			b.Size = UDim2.fromOffset(3, math.max(2, math.floor(math.clamp(value / ref, 0, 1) * GH + .5)))
			b.BackgroundColor3 = color
			b.BackgroundTransparency = .25
		end

		local function relayout()
			local c = hud.o
			local showInfo = c.info and not c.compact
			local showGraph = c.graph and not c.compact
			infoLbl.Visible = showInfo
			graph.Visible = showGraph
			local h = showInfo and 40 or 26
			local gy = showInfo and 40 or 28
			if showGraph then
				h = gy + GH + 6
			end
			graph.Position = UDim2.fromOffset(9, gy)
			tween(group, .25, { Size = UDim2.fromOffset(c.compact and 126 or 148, h) }, EASE.Cubic)
		end

		local hist = table.create(COLS, 60)
		local hi, acc, frames, infoT = 0, 0, 0, 1
		local lastFps, lastMs = -1, -1

		local function sample(dt)
			acc += dt
			frames += 1
			infoT += dt
			local c = hud.o
			if acc < 1 / c.rate then
				return
			end
			local fps = frames / acc
			local ms = acc / frames * 1000
			acc, frames = 0, 0
			hi = hi % COLS + 1
			hist[hi] = fps
			local fi = math.floor(fps + .5)
			local mi = math.floor(ms * 10 + .5) / 10
			local q = fps >= 55 and GOOD or (fps >= 30 and MID or BAD)
			if fi ~= lastFps then
				lastFps = fi
				fpsLbl.Text = string.format('<font color="#%s">%d</font><font size="10" color="#%s"> fps</font>', toHex(q), fi, DIMHEX)
				edge.BackgroundColor3 = q
			end
			if mi ~= lastMs then
				lastMs = mi
				msLbl.Text = string.format('%.1f<font size="10" color="#%s"> ms</font>', mi, DIMHEX)
			end
			if graph.Visible then
				if c.metric == "MS" then
					push(ms, 50, ms <= 18 and GOOD or (ms <= 33 and MID or BAD))
				else
					push(fps, 120, q)
				end
			end
			if infoLbl.Visible and infoT >= 1 then
				infoT = 0
				infoLbl.Text = string.format("ping %d  mem %d", readPing(), readMemory())
			end
		end

		local stopJob, tk = nil, 0

		function hud.Place()
			local p = POS[hud.o.pos] or POS["Bottom left"]
			group.AnchorPoint = p[1]
			group.Position = p[2]
		end

		function hud.Set(state)
			state = state and true or false
			if state == hud.on then
				return
			end
			hud.on = state
			tk += 1
			local my = tk
			if state then
				group.Visible = true
				relayout()
				infoT = 1
				tween(group, .3, { GroupTransparency = 0 }, EASE.Cubic)
				if not stopJob then
					stopJob = Scheduler.add(sample)
				end
			else
				tween(group, .2, { GroupTransparency = 1 }, EASE.Sine, DIR.In)
				task.delay(.21, function()
					if tk == my then
						group.Visible = false
						if stopJob then
							stopJob()
							stopJob = nil
						end
					end
				end)
			end
		end

		function hud.Apply(field, v)
			hud.o[field] = v
			if field == "opacity" then
				bg.BackgroundTransparency = 1 - v / 100
			elseif field == "scale" then
				tween(uiscale, .2, { Scale = v }, EASE.Cubic)
			elseif field == "pos" then
				hud.Place()
			elseif field == "metric" then
				resetBars()
			elseif field ~= "rate" then
				relayout()
			end
		end

		draggable(group, group)
	end

	function Window:SetStats(state)
		hud.Set(state)
		local t = Library.Objects.UI_Stats
		if t and t.Value ~= (state and true or false) then
			t:Set(state, true)
		end
	end

	function Window:AddHome(h)
		if Window._home then
			return Window._home
		end
		h = type(h) == "table" and h or {}
		local tab = Window:AddTab(h.Name or "Home", h.Icon or "home")
		tab._btn.LayoutOrder = -1
		tab._dock.LayoutOrder = -1
		Window._home = tab
		if h.Select ~= false then
			Window:SelectTab(tab)
		end

		local head = new("Frame", {
			Size = UDim2.new(1, 0, 0, 58), BackgroundColor3 = Theme.Item, BorderSizePixel = 0,
			LayoutOrder = nextOrder(tab), Parent = tab._page,
		}, { corner(8) })
		local iconBox = new("Frame", {
			Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(42, 42), BackgroundColor3 = Theme.Panel,
			BorderSizePixel = 0, Parent = head,
		}, { corner(8), stroke() })
		if game.GameId ~= 0 then
			new("ImageLabel", {
				Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
				Image = string.format("rbxthumb://type=GameIcon&id=%d&w=150&h=150", game.GameId), Parent = iconBox,
			}, { corner(8) })
		else
			local g = icon(iconBox, "gamepad-2", 20, Theme.Dim)
			g.AnchorPoint = Vector2.new(.5, .5)
			g.Position = UDim2.fromScale(.5, .5)
		end
		local nameLbl = label(head, game.Name, {
			Position = UDim2.fromOffset(58, 10), Size = UDim2.new(1, -66, 0, 18), Font = Enum.Font.GothamBold,
			TextSize = 14, TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local byLbl = label(head, "Loading...", {
			Position = UDim2.fromOffset(58, 30), Size = UDim2.new(1, -66, 0, 16), TextSize = 11,
			TextColor3 = Theme.Dim, Font = Enum.Font.Gotham, TextTruncate = Enum.TextTruncate.AtEnd,
		})

		tab:AddSection("About game")
		local about = tab:AddParagraph({ Title = "Description", Content = "Loading..." })

		tab:AddSection("Server")
		tab:AddInfo({ Name = "Place ID", Value = tostring(game.PlaceId), Copy = true })
		tab:AddInfo({ Name = "Game ID", Value = tostring(game.GameId), Copy = true })
		local jobId = game.JobId
		tab:AddInfo({
			Name = "Server ID", Value = jobId ~= "" and shortId(jobId) or "Studio", Full = jobId, Copy = jobId ~= "",
		})
		local playersRow = tab:AddInfo({ Name = "Players", Value = "-" })
		local uptimeRow = tab:AddInfo({ Name = "Server time", Value = "-" })
		local pingRow = tab:AddInfo({ Name = "Ping", Value = "-" })
		tab:AddInfo({ Name = "Version", Value = tostring(game.PlaceVersion) })
		local updatedRow = tab:AddInfo({ Name = "Updated", Value = "-" })

		tab:AddSection("You")
		tab:AddInfo({ Name = "Name", Value = string.format("%s (@%s)", LocalPlayer.DisplayName, LocalPlayer.Name), Secret = true })
		tab:AddInfo({ Name = "Account age", Value = LocalPlayer.AccountAge .. " days" })
		tab:AddInfo({ Name = "Device", Value = platformName() })
		local okE, exec = pcall(function()
			return Exec.identify and Exec.identify()
		end)
		if okE and exec then
			tab:AddInfo({ Name = "Executor", Value = tostring(exec) })
		end

		local function refresh()
			playersRow:Set(string.format("%d / %d", #Players:GetPlayers(), Players.MaxPlayers))
			uptimeRow:Set(clock(workspace.DistributedGameTime))
			pingRow:Set(readPing() .. " ms")
		end
		refresh()

		local acc, stopJob = 0, nil
		stopJob = Scheduler.add(function(dt)
			if not tab._page.Parent then
				stopJob()
				return
			end
			acc += dt
			if acc < 1 then
				return
			end
			acc = 0
			if Window._current == tab and visible and not settingsOpen and not minimized then
				refresh()
			end
		end)

		task.spawn(function()
			local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, game.PlaceId)
			if not ok or type(info) ~= "table" then
				byLbl.Text = "Info unavailable"
				about:Set("Game info could not be loaded")
				Library:Warn("Game info could not be loaded")
				return
			end
			if not head.Parent then
				return
			end
			nameLbl.Text = tostring(info.Name or game.Name)
			local creator = type(info.Creator) == "table" and info.Creator.Name or nil
			byLbl.Text = creator and ("by " .. tostring(creator)) or ""
			local desc = tostring(info.Description or "")
			if desc:match("^%s*$") then
				desc = "No description"
			end
			local cut = utf8.offset(desc, 261)
			if cut then
				desc = desc:sub(1, cut - 1) .. "..."
			end
			about:Set(desc)
			updatedRow:Set(tostring(info.Updated or "-"):sub(1, 10))
		end)

		return tab
	end


	function Window:AddSettings()
		return settingsTab
	end

	function Window:FocusConfig()
		local s = Window._settings
		if not s then
			return
		end
		if not visible then
			Window:Toggle(true)
		end
		Window:OpenSettings()
		task.delay(.3, function()
			local page, head, sec = s.tab._page, s.dropdown._head, s.section.Instance
			if not (page.Parent and head.Parent and sec.Parent) then
				return
			end
			local viewH = page.AbsoluteWindowSize.Y
			local relTop = sec.AbsolutePosition.Y - page.AbsolutePosition.Y
			local relBottom = head.AbsolutePosition.Y - page.AbsolutePosition.Y + head.AbsoluteSize.Y
			if relTop < 0 or relBottom > viewH then
				local y = sec.AbsolutePosition.Y - page.AbsolutePosition.Y + page.CanvasPosition.Y - 8
				local maxY = math.max(page.AbsoluteCanvasSize.Y - viewH, 0)
				tween(page, .38, { CanvasPosition = Vector2.new(0, math.clamp(y, 0, maxY)) }, EASE.Cubic, DIR.InOut)
				task.wait(.34)
			end
			pulse(head)
		end)
	end

	local function buildSettings()
		local t = settingsTab
		local function report(ok, err, msg)
			Window:Notify({
				Type = ok and "success" or "error",
				Title = ok and "Config" or "Config error",
				Content = ok and msg or tostring(err),
			})
		end

		local section = t:AddSection("Config")
		t:AddInput({ Name = "Name", Placeholder = "default", Flag = "_cfgName" })
		local dd = t:AddDropdown({ Name = "Configs", Options = Library:ListConfigs(), Flag = "_cfgSel" })
		local auto = t:AddLabel("Autoload: " .. (Library:GetAutoload() or "none"))
		local function selected()
			return Library.Flags._cfgSel
		end
		t:AddButton({ Name = "Save", Callback = function()
			local n = Library.Flags._cfgName
			if not n or n == "" then
				n = selected()
			end
			local ok, err = Library:SaveConfig(n)
			report(ok, err, "Saved " .. tostring(n))
			dd:SetOptions(Library:ListConfigs())
		end })
		t:AddButton({ Name = "Load", Callback = function()
			local ok, err = Library:LoadConfig(selected())
			report(ok, err, "Loaded " .. tostring(selected()))
		end })
		t:AddButton({ Name = "Delete", Callback = function()
			local ok, err = Library:DeleteConfig(selected())
			report(ok, err, "Deleted " .. tostring(selected()))
			dd:SetOptions(Library:ListConfigs())
			dd:Set(nil, true)
			auto:Set("Autoload: " .. (Library:GetAutoload() or "none"))
		end })
		t:AddButton({ Name = "Set as autoload", Callback = function()
			local ok, err = Library:SetAutoload(selected())
			report(ok, err, "Autoload: " .. tostring(selected()))
			auto:Set("Autoload: " .. (Library:GetAutoload() or "none"))
		end })
		t:AddButton({ Name = "Clear autoload", Callback = function()
			local ok, err = Library:ClearAutoload()
			report(ok, err, "Autoload cleared")
			auto:Set("Autoload: " .. (Library:GetAutoload() or "none"))
		end })

		t:AddSection("Interface")
		t:AddColorPicker({ Name = "Accent", Default = Theme.Accent, Flag = "UI_Accent", Callback = function(c)
			Library:SetAccent(c)
		end })
		t:AddDropdown({
			Name = "Animations", Options = { "Smooth", "Fast", "Off" }, Default = "Smooth", Flag = "UI_Anim",
			Callback = function(v)
				Library.AnimScale = v == "Off" and 0 or (v == "Fast" and .5 or 1)
			end,
		})
		t:AddKeybind({ Name = "Menu key", Default = Window.Key, Flag = "_menuKey", OnChanged = function(k)
			if k ~= "None" then
				Window.Key = Enum.KeyCode[k]
			end
		end })

		t:AddSection("Monitor")
		t:AddToggle({ Name = "Show monitor", Default = true, Flag = "UI_Stats", Callback = function(v)
			hud.Set(v)
		end })
		t:AddToggle({ Name = "Graph", Default = true, Flag = "UI_StatsGraph", Callback = function(v)
			hud.Apply("graph", v)
		end })
		t:AddToggle({ Name = "Ping and memory", Default = true, Flag = "UI_StatsInfo", Callback = function(v)
			hud.Apply("info", v)
		end })
		t:AddToggle({ Name = "Compact", Default = false, Flag = "UI_StatsCompact", Callback = function(v)
			hud.Apply("compact", v)
		end })
		t:AddDropdown({
			Name = "Graph shows", Options = { "FPS", "MS" }, Default = "FPS", Flag = "UI_StatsMetric",
			Callback = function(v)
				hud.Apply("metric", v)
			end,
		})
		t:AddSlider({
			Name = "Update rate", Min = 2, Max = 10, Default = 5, Suffix = " Hz", Flag = "UI_StatsRate",
			Callback = function(v)
				hud.Apply("rate", v)
			end,
		})
		t:AddSlider({
			Name = "Opacity", Min = 20, Max = 100, Default = 80, Suffix = "%", Flag = "UI_StatsOpacity",
			Callback = function(v)
				hud.Apply("opacity", v)
			end,
		})
		t:AddSlider({
			Name = "Scale", Min = .8, Max = 1.4, Increment = .1, Default = 1, Flag = "UI_StatsScale",
			Callback = function(v)
				hud.Apply("scale", v)
			end,
		})
		t:AddDropdown({
			Name = "Position", Options = { "Bottom left", "Bottom right", "Top left", "Top right" },
			Default = "Bottom left", Flag = "UI_StatsPos",
			Callback = function(v)
				hud.Apply("pos", v)
			end,
		})
		t:AddButton({ Name = "Reset monitor position", Callback = function()
			hud.Place()
		end })
		t:AddButton({ Name = "Unload UI", Icon = "trash-2", Callback = function()
			Window:Close()
		end })

		Window._settings = { tab = t, section = section, dropdown = dd }
	end

	buildSettings()
	if o.Home ~= false then
		Window:AddHome(type(o.Home) == "table" and o.Home or nil)
	end

	task.defer(function()
		Window._started = true
		shown = home
		tween(main, .38, { Position = home, GroupTransparency = 0 }, EASE.Cubic)
		tween(mainStroke, .38, { Transparency = 0 }, EASE.Cubic)
		tween(divider, .5, { Size = UDim2.new(1, 0, 0, 1) }, EASE.Cubic)
		if footerLbl then
			footerLbl.TextTransparency = 1
			tween(footerLbl, .35, { TextTransparency = 0 }, EASE.Sine)
		end
		moveUnderline(true)
		flushBacklog()
	end)

	return Window
end

return Library
