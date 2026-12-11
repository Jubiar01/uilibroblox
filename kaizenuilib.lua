--[[
	SkyUI v1.1 - standalone Roblox UI library (Luau) + Lucide icons
	Sidebar tabs, search, collapsible two-column sections, themes, configs, autoload,
	notifications, tab tooltips and a pluggable icon system.

	ICONS
	  Any `Icon` field accepts:
	    "house"                  Lucide icon name (needs Lib:UseLucide, falls back to a glyph if missing)
	    { "check-circle", "circle-check" }   list of candidate names (first one that exists wins)
	    123456789 / "rbxassetid://123456789" raw Roblox image (not recolored if you set LogoTint = false)
	    "★"                      any 1-2 character text glyph
	    { Url=, ImageRectOffset=, ImageRectSize= }   a ready made sprite

	  Lib:UseLucide(true)             -> loads the latte-soft/lucide-roblox single file build
	  Lib:UseLucide("https://...")    -> loads any URL that returns the Lucide module
	  Lib:UseLucide(moduleTable)      -> any table with GetAsset(name, size) or GetAllAssets(size)
	  Lib:UseLucide(function(name) return {Url=, ImageRectOffset=, ImageRectSize=} end)
	  Call it BEFORE CreateWindow (or pass Lucide = true in CreateWindow options).

	Controls : AddToggle, AddSlider, AddDropdown, AddButton, AddButtonRow, AddLabel,
	           AddKeybind, AddTextbox, AddColorPicker, AddRow (custom)
	Window   : AddTab, SelectTab, BuildSettings, LoadAutoload, Toggle, Unload, Notify,
	           SetWatermark, SetKeybindList, SetToggleButton, SetScale, SetFont
	Globals  : SkyUI.Flags[name] (current values), SkyUI.Options[name] (:Set / .Value)

	Lucide icons are ISC licensed, lucide-roblox is MIT licensed. Credit them in your project.
]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local Lib = {
	Flags = {},
	Options = {},
	-- Standard single-file build from the releases page. Verify the URL for your version.
	LucideUrl = "https://github.com/latte-soft/lucide-roblox/releases/latest/download/lucide-roblox.luau",
}

local function C(r, g, b) return Color3.fromRGB(r, g, b) end

---------------------------------------------------------------- fonts
local FontFaces = {}
pcall(function()
	FontFaces.Inter = Font.new("rbxasset://fonts/families/Inter.json", Enum.FontWeight.Medium, Enum.FontStyle.Normal)
end)
FontFaces.Inter = FontFaces.Inter or Font.fromEnum(Enum.Font.GothamMedium)
FontFaces.Gotham = Font.fromEnum(Enum.Font.GothamMedium)
FontFaces.Ubuntu = Font.fromEnum(Enum.Font.Ubuntu)
FontFaces["Source Sans"] = Font.fromEnum(Enum.Font.SourceSans)
FontFaces.Code = Font.fromEnum(Enum.Font.Code)
local FontOrder = { "Inter", "Gotham", "Ubuntu", "Source Sans", "Code" }

---------------------------------------------------------------- theme
local function makePreset(accent)
	return {
		Accent = accent, Outline = C(0, 0, 0), Border = C(40, 40, 43), Window = C(18, 18, 20),
		Header = C(13, 13, 15), Section = C(24, 24, 26), Control = C(31, 31, 34),
		Text = C(238, 238, 243), DimText = C(178, 178, 186), FaintText = C(112, 112, 120),
	}
end
local Presets = {
	Azure = makePreset(C(100, 149, 237)),
	Cherry = makePreset(C(224, 108, 146)),
	Mint = makePreset(C(94, 208, 160)),
	Amber = makePreset(C(235, 172, 78)),
	Mono = makePreset(C(220, 220, 224)),
}
local PresetOrder = { "Azure", "Cherry", "Mint", "Amber", "Mono" }
local ThemeKeys = { "Accent", "Outline", "Border", "Window", "Header", "Section", "Control", "Text", "DimText", "FaintText" }
local Theme = table.clone(Presets.Azure)

local ThemeFns = {}
local function onTheme(fn) fn() table.insert(ThemeFns, fn) end
local function bind(inst, prop, key) onTheme(function() inst[prop] = Theme[key] end) end
local function bg(inst, key) bind(inst, "BackgroundColor3", key) end
local function applyTheme() for _, fn in ipairs(ThemeFns) do pcall(fn) end end

---------------------------------------------------------------- icons
local Provider = nil          -- function(name) -> { Url, ImageRectOffset, ImageRectSize } | nil
local IconCache = {}

-- Offline fallbacks so the UI still looks fine when Lucide is not loaded.
local Glyphs = {
	["house"] = "⌂", ["home"] = "⌂", ["settings"] = "⚙", ["palette"] = "◐", ["search"] = "⌕",
	["chevron-down"] = "▾", ["chevron-right"] = "▸", ["chevron-up"] = "▴", ["menu"] = "≡",
	["info"] = "i", ["check"] = "✓", ["check-circle"] = "✓", ["circle-check"] = "✓",
	["x"] = "✕", ["x-circle"] = "✕", ["circle-x"] = "✕",
	["alert-triangle"] = "!", ["triangle-alert"] = "!", ["folder"] = "▤", ["sparkles"] = "✦",
	["gem"] = "◆", ["star"] = "★", ["eye"] = "◉", ["sword"] = "⚔", ["swords"] = "⚔", ["user"] = "☻",
	["layout-grid"] = "▦", ["keyboard"] = "⌨", ["sliders-horizontal"] = "≣", ["paintbrush"] = "✎",
	["save"] = "▣", ["power"] = "⏻", ["plus"] = "+", ["minus"] = "-", ["monitor"] = "▭",
	["zap"] = "ϟ", ["shield"] = "⛨", ["wrench"] = "⚒", ["globe"] = "◍", ["crosshair"] = "⌖",
}

local function fromProvider(name)
	if not Provider then return nil end
	local cached = IconCache[name]
	if cached ~= nil then return cached or nil end
	local ok, asset = pcall(Provider, name)
	if ok and type(asset) == "table" and asset.Url then
		IconCache[name] = asset
		return asset
	end
	IconCache[name] = false
	return nil
end

local function resolveIcon(icon)
	if icon == nil then return { Glyph = "•" } end
	if type(icon) == "table" then
		if icon.Url or icon.Image then
			return { Image = icon.Url or icon.Image, Offset = icon.ImageRectOffset, Size = icon.ImageRectSize, Raw = true }
		end
		for _, n in ipairs(icon) do
			local r = resolveIcon(n)
			if r.Image then return r end
		end
		return resolveIcon(icon[1])
	end
	local s = tostring(icon)
	if tonumber(s) then return { Image = "rbxassetid://" .. s, Raw = true } end
	if s:find("rbxasset") then return { Image = s, Raw = true } end
	local a = fromProvider(s)
	if a then return { Image = a.Url, Offset = a.ImageRectOffset, Size = a.ImageRectSize } end
	return { Glyph = Glyphs[s] or ((utf8.len(s) or #s) <= 2 and s) or "•" }
end

local Defaults = {
	Frame = { BorderSizePixel = 0 },
	CanvasGroup = { BorderSizePixel = 0 },
	TextLabel = { BackgroundTransparency = 1, BorderSizePixel = 0, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, FontFace = FontFaces.Inter },
	TextButton = { AutoButtonColor = false, BorderSizePixel = 0, Text = "", TextSize = 13, FontFace = FontFaces.Inter },
	TextBox = { BorderSizePixel = 0, TextSize = 13, FontFace = FontFaces.Inter, ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left },
	ImageLabel = { BackgroundTransparency = 1, BorderSizePixel = 0 },
	ScrollingFrame = { BorderSizePixel = 0, BackgroundTransparency = 1, ScrollBarThickness = 3, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y },
}

local function new(class, props, parent)
	local inst = Instance.new(class)
	local d = Defaults[class]
	if d then for k, v in pairs(d) do inst[k] = v end end
	if props then for k, v in pairs(props) do inst[k] = v end end
	if parent then inst.Parent = parent end
	return inst
end

-- Returns (instance, colorPropertyName). Caller recolors with inst[prop] = color.
local function makeIcon(icon, parent, px)
	local r = resolveIcon(icon)
	if r.Image then
		local img = new("ImageLabel", {
			Image = r.Image, Size = UDim2.fromOffset(px, px),
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		}, parent)
		if r.Offset and r.Size then
			img.ImageRectOffset = r.Offset
			img.ImageRectSize = r.Size
		end
		return img, "ImageColor3"
	end
	return new("TextLabel", { Text = r.Glyph, TextSize = px, Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center }, parent), "TextColor3"
end

function Lib:UseLucide(source)
	if source == true then source = Lib.LucideUrl end
	local mod = source
	if type(source) == "string" then
		local ok, res = pcall(function() return loadstring(game:HttpGet(source))() end)
		if not ok then
			warn("[SkyUI] Could not load Lucide icons: " .. tostring(res))
			return false
		end
		mod = res
	end
	if typeof(mod) == "Instance" then
		local ok, res = pcall(require, mod)
		if ok then mod = res end
	end
	local fn
	if type(mod) == "function" then
		fn = mod
	elseif type(mod) == "table" then
		if type(mod.GetAsset) == "function" then
			fn = function(name) return mod.GetAsset(name, 48) end
		elseif type(mod.GetAllAssets) == "function" then
			local all
			fn = function(name)
				all = all or mod.GetAllAssets(48)
				return all[name]
			end
		end
	end
	if not fn then
		warn("[SkyUI] Unsupported Lucide source (needs GetAsset/GetAllAssets or a function).")
		return false
	end
	Provider = fn
	table.clear(IconCache)
	return true
end

function Lib:HasIcon(name) return fromProvider(name) ~= nil end

---------------------------------------------------------------- helpers
local function label(parent, props, key)
	local l = new("TextLabel", props, parent)
	bind(l, "TextColor3", key or "Text")
	return l
end
local function corner(i, r) return new("UICorner", { CornerRadius = UDim.new(0, r) }, i) end
local function pad(i, l, t, r, b)
	return new("UIPadding", { PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t), PaddingRight = UDim.new(0, r), PaddingBottom = UDim.new(0, b) }, i)
end
local function list(i, gap, dir)
	return new("UIListLayout", { Padding = UDim.new(0, gap or 0), SortOrder = Enum.SortOrder.LayoutOrder, FillDirection = dir or Enum.FillDirection.Vertical }, i)
end
local function stroke(i, key)
	local s = new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1 }, i)
	bind(s, "Color", key or "Border")
	return s
end
local function tween(i, props, t)
	TweenService:Create(i, TweenInfo.new(t or 0.12, Enum.EasingStyle.Quad), props):Play()
end
local function lighten(c, a) return c:Lerp(Color3.new(1, 1, 1), a) end
local function hoverable(btn, restKey)
	btn.MouseEnter:Connect(function() tween(btn, { BackgroundColor3 = lighten(Theme[restKey or "Control"], 0.07) }) end)
	btn.MouseLeave:Connect(function() tween(btn, { BackgroundColor3 = Theme[restKey or "Control"] }) end)
end

local function register(obj, o)
	obj.Name = o.Name
	if o.NoFlag then return end
	obj.Flag = o.Flag or o.Name
	Lib.Flags[obj.Flag] = obj.Value
	Lib.Options[obj.Flag] = obj
end

local function keyName(k) return (k == Enum.KeyCode.Unknown or k == nil) and "None" or k.Name end

local function encodeValue(v)
	local t = typeof(v)
	if t == "Color3" then
		return { __t = "c", r = math.floor(v.R * 255 + 0.5), g = math.floor(v.G * 255 + 0.5), b = math.floor(v.B * 255 + 0.5) }
	elseif t == "EnumItem" then
		return { __t = "k", n = v.Name }
	end
	return v
end
local function decodeValue(v)
	if type(v) == "table" then
		if v.__t == "c" then return Color3.fromRGB(v.r, v.g, v.b) end
		if v.__t == "k" then
			local ok, k = pcall(function() return Enum.KeyCode[v.n] end)
			return ok and k or Enum.KeyCode.Unknown
		end
	end
	return v
end

local NotifTypes = {
	info = { icon = "info" },
	success = { icon = { "check-circle", "circle-check", "check" }, color = C(94, 208, 160) },
	warning = { icon = { "alert-triangle", "triangle-alert" }, color = C(235, 172, 78) },
	error = { icon = { "x-circle", "circle-x", "x" }, color = C(224, 92, 92) },
}

---------------------------------------------------------------- window
function Lib:CreateWindow(opts)
	opts = opts or {}
	if opts.Lucide then Lib:UseLucide(opts.Lucide) end

	local Window = { Tabs = {}, Keybinds = {}, MenuKey = opts.MenuKey or Enum.KeyCode.RightShift, _conns = {}, _autoloads = {} }
	local title = opts.Title or "SkyUI"
	local folder = opts.ConfigFolder or "SkyUI"
	local size = opts.Size or Vector2.new(760, 500)
	local SIDE, HEAD, FOOT = 56, 50, 30

	local function track(c) table.insert(Window._conns, c) return c end
	local function isPress(i) return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch end
	local function isMove(i) return i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch end
	local function dragRegion(frame, fn)
		local active = false
		track(frame.InputBegan:Connect(function(i) if isPress(i) then active = true; fn(i.Position) end end))
		track(UIS.InputChanged:Connect(function(i) if active and isMove(i) then fn(i.Position) end end))
		track(UIS.InputEnded:Connect(function(i) if isPress(i) then active = false end end))
	end

	local gui = new("ScreenGui", {
		Name = HttpService:GenerateGUID(false), ResetOnSpawn = false, IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 1000,
	})
	local okParent = pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
	if not okParent or not gui.Parent then gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui") end
	Window.Gui = gui

	local main = new("Frame", {
		Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size.X, size.Y), ClipsDescendants = true,
	}, gui)
	bg(main, "Window"); corner(main, 6); stroke(main, "Outline")
	local uiScale = new("UIScale", { Scale = 1 }, main)

	-- sidebar
	local sidebar = new("Frame", { Size = UDim2.new(0, SIDE, 1, -FOOT) }, main)
	bg(sidebar, "Header")
	local sideLine = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 1, 1, 0) }, sidebar)
	bg(sideLine, "Border")

	local logoHolder = new("Frame", { Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1 }, sidebar)
	local logo, logoProp = makeIcon(opts.Logo or opts.LogoText or "gem", logoHolder, 28)
	local tintLogo = opts.LogoTint
	if tintLogo == nil then
		local lg = opts.Logo and tostring(opts.Logo) or ""
		tintLogo = not (tonumber(lg) or lg:find("rbxasset"))
	end
	if tintLogo then bind(logo, logoProp, "Accent") end

	local tabHolder = new("Frame", { Position = UDim2.fromOffset(0, 56), Size = UDim2.new(1, 0, 1, -56), BackgroundTransparency = 1 }, sidebar)
	local tabList = list(tabHolder, 6)
	tabList.HorizontalAlignment = Enum.HorizontalAlignment.Center

	-- header
	local header = new("Frame", { Position = UDim2.fromOffset(SIDE, 0), Size = UDim2.new(1, -SIDE, 0, HEAD), BackgroundTransparency = 1 }, main)
	local headLine = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1) }, header)
	bg(headLine, "Border")
	local headIconHolder = new("Frame", { Position = UDim2.new(0, 16, 0.5, -11), Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1 }, header)
	local headIcon, headIconProp
	onTheme(function() if headIcon then headIcon[headIconProp] = Theme.Accent end end)
	local titleLbl = label(header, { Position = UDim2.fromOffset(46, 0), Size = UDim2.new(1, -280, 1, 0), Text = title, TextSize = 15 }, "Text")

	local searchBox = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0), Size = UDim2.fromOffset(200, 28) }, header)
	bg(searchBox, "Control"); corner(searchBox, 4); stroke(searchBox, "Border")
	local searchIconHolder = new("Frame", { Position = UDim2.fromOffset(8, 0), Size = UDim2.fromOffset(16, 28), BackgroundTransparency = 1 }, searchBox)
	local sIcon, sProp = makeIcon("search", searchIconHolder, 14)
	bind(sIcon, sProp, "FaintText")
	local search = new("TextBox", { Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -36, 1, 0), BackgroundTransparency = 1, PlaceholderText = "Search", Text = "" }, searchBox)
	bind(search, "TextColor3", "Text"); bind(search, "PlaceholderColor3", "FaintText")

	-- content / footer
	local content = new("Frame", { Position = UDim2.fromOffset(SIDE, HEAD + 1), Size = UDim2.new(1, -SIDE, 1, -HEAD - 1 - FOOT), BackgroundTransparency = 1, ClipsDescendants = true }, main)
	local footer = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, FOOT) }, main)
	bg(footer, "Header")
	local footLine = new("Frame", { Size = UDim2.new(1, 0, 0, 1) }, footer)
	bg(footLine, "Border")
	local function footLink(text, alignRight)
		if not text or text == "" then return end
		local b = new("TextButton", {
			BackgroundTransparency = 1, Text = text, TextSize = 12,
			AnchorPoint = Vector2.new(alignRight and 1 or 0, 0.5),
			Position = alignRight and UDim2.new(1, -30, 0.5, 0) or UDim2.new(0, 14, 0.5, 0),
			Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X,
		}, footer)
		bind(b, "TextColor3", "Accent")
		b.MouseButton1Click:Connect(function() if setclipboard then setclipboard(text) end end)
	end
	footLink(opts.FooterLeft, false)
	footLink(opts.FooterRight, true)
	local grip = new("TextButton", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1), Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1, Text = "◢", TextSize = 11 }, footer)
	bind(grip, "TextColor3", "FaintText")

	-- dragging + resizing
	local dragStart, startPos, resizeStart, startSize, startPosR
	track(header.InputBegan:Connect(function(i)
		if isPress(i) and i.Position.X < searchBox.AbsolutePosition.X then dragStart = i.Position; startPos = main.Position end
	end))
	track(grip.InputBegan:Connect(function(i)
		if isPress(i) then resizeStart = i.Position; startSize = main.AbsoluteSize / uiScale.Scale; startPosR = main.Position end
	end))
	track(UIS.InputChanged:Connect(function(i)
		if not isMove(i) then return end
		if dragStart then
			local d = (i.Position - dragStart) / uiScale.Scale
			main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		elseif resizeStart then
			local d = (i.Position - resizeStart) / uiScale.Scale
			local w, h = math.max(560, startSize.X + d.X), math.max(380, startSize.Y + d.Y)
			main.Size = UDim2.fromOffset(w, h)
			main.Position = UDim2.new(startPosR.X.Scale, startPosR.X.Offset + (w - startSize.X) / 2, startPosR.Y.Scale, startPosR.Y.Offset + (h - startSize.Y) / 2)
		end
	end))
	track(UIS.InputEnded:Connect(function(i) if isPress(i) then dragStart = nil; resizeStart = nil end end))

	-- overlays: watermark, keybind list, toggle button, tab tooltip
	local wm = new("Frame", { Position = UDim2.fromOffset(14, 14), Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, Visible = false }, gui)
	bg(wm, "Window"); corner(wm, 4); stroke(wm, "Border"); pad(wm, 10, 0, 10, 0)
	local wmText = label(wm, { Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, Text = title }, "Text")
	local frames, last = 0, os.clock()
	track(RunService.RenderStepped:Connect(function()
		frames += 1
		local now = os.clock()
		if now - last >= 0.5 then
			wmText.Text = string.format("%s  |  %d fps", title, math.floor(frames / (now - last) + 0.5))
			frames, last = 0, now
		end
	end))

	local kbl = new("Frame", { Position = UDim2.fromOffset(14, 48), Size = UDim2.fromOffset(160, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false }, gui)
	bg(kbl, "Window"); corner(kbl, 4); stroke(kbl, "Border"); list(kbl, 2); pad(kbl, 8, 6, 8, 6)
	local kblEnabled = false
	local function rebuildKeybinds()
		for _, c in ipairs(kbl:GetChildren()) do if c:IsA("TextLabel") then c:Destroy() end end
		local n = 0
		for _, kb in ipairs(Window.Keybinds) do
			if not kb.NoList and kb.Value ~= Enum.KeyCode.Unknown then
				n += 1
				new("TextLabel", { Size = UDim2.new(1, 0, 0, 16), Text = string.format("%s  [%s]", kb.Name or "?", kb.Value.Name), TextSize = 12, TextColor3 = Theme.DimText }, kbl)
			end
		end
		kbl.Visible = kblEnabled and n > 0
	end

	local tbtn = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 14), Size = UDim2.fromOffset(38, 38), Visible = false }, gui)
	bg(tbtn, "Window"); corner(tbtn, 6); stroke(tbtn, "Border")
	local tbIcon, tbProp = makeIcon("menu", tbtn, 20)
	bind(tbIcon, tbProp, "Accent")

	local tip = new("Frame", { Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, Visible = false }, gui)
	bg(tip, "Control"); corner(tip, 4); stroke(tip, "Border"); pad(tip, 8, 0, 8, 0)
	local tipLbl = label(tip, { Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, Text = "", TextSize = 12 }, "Text")

	-- notifications (bottom right)
	local notifHolder = new("Frame", {
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -14, 1, -14),
		Size = UDim2.fromOffset(280, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
	}, gui)
	local nl = list(notifHolder, 8)
	nl.VerticalAlignment = Enum.VerticalAlignment.Bottom
	nl.HorizontalAlignment = Enum.HorizontalAlignment.Right

	--[[ Window:Notify{ Title, Content, Duration = 4, Type = "info"|"success"|"warning"|"error", Icon = optional } ]]
	function Window:Notify(n)
		n = n or {}
		local kind = NotifTypes[n.Type or "info"] or NotifTypes.info
		local accent = kind.color or Theme.Accent
		local duration = n.Duration or 4

		local card = new("CanvasGroup", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, GroupTransparency = 1, BackgroundColor3 = Theme.Section }, notifHolder)
		corner(card, 6)
		new("UIStroke", { Color = Theme.Border, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, card)

		local inner = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, card)
		pad(inner, 12, 10, 12, 14)
		local iconHolder = new("Frame", { Size = UDim2.fromOffset(20, 20), BackgroundTransparency = 1 }, inner)
		local ic, ip = makeIcon(n.Icon or kind.icon, iconHolder, 18)
		ic[ip] = accent
		new("TextLabel", { Position = UDim2.fromOffset(30, 1), Size = UDim2.new(1, -30, 0, 16), Text = n.Title or "Notification", TextSize = 14, TextColor3 = Theme.Text }, inner)
		if n.Content and n.Content ~= "" then
			new("TextLabel", {
				Position = UDim2.fromOffset(30, 20), Size = UDim2.new(1, -30, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
				TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, Text = n.Content, TextSize = 12, TextColor3 = Theme.DimText,
			}, inner)
		end
		local barBg = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = Theme.Control }, card)
		local bar = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = accent }, barBg)

		tween(card, { GroupTransparency = 0 }, 0.2)
		TweenService:Create(bar, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(0, 1) }):Play()
		task.delay(duration, function()
			if not card.Parent then return end
			tween(card, { GroupTransparency = 1 }, 0.25)
			task.wait(0.3)
			card:Destroy()
		end)
	end

	function Window:Toggle() main.Visible = not main.Visible end
	tbtn.MouseButton1Click:Connect(function() Window:Toggle() end)
	function Window:SetWatermark(b) wm.Visible = b and true or false end
	function Window:SetKeybindList(b) kblEnabled = b and true or false; rebuildKeybinds() end
	function Window:SetToggleButton(b) tbtn.Visible = b and true or false end
	function Window:SetScale(pct) uiScale.Scale = math.clamp(pct / 100, 0.5, 1.6) end
	function Window:SetFont(name)
		local face = FontFaces[name]
		if not face then return end
		for _, c in ipairs({ "TextLabel", "TextButton", "TextBox" }) do Defaults[c].FontFace = face end
		for _, d in ipairs(gui:GetDescendants()) do
			if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then d.FontFace = face end
		end
	end
	function Window:Unload()
		for _, c in ipairs(Window._conns) do pcall(function() c:Disconnect() end) end
		table.clear(ThemeFns)
		gui:Destroy()
		table.clear(Lib.Flags)
		table.clear(Lib.Options)
	end

	-- global key handling (menu key, keybind capture, keybind callbacks)
	track(UIS.InputBegan:Connect(function(input, gpe)
		if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
		local kc = input.KeyCode
		for _, kb in ipairs(Window.Keybinds) do
			if kb.Listening then
				kb.Listening = false
				kb:Set((kc == Enum.KeyCode.Escape or kc == Enum.KeyCode.Backspace) and Enum.KeyCode.Unknown or kc)
				return
			end
		end
		if gpe or UIS:GetFocusedTextBox() then return end
		if kc == Window.MenuKey then Window:Toggle(); return end
		for _, kb in ipairs(Window.Keybinds) do
			if kb.Value == kc and kb.Callback then task.spawn(kb.Callback) end
		end
	end))

	-- search
	local function filter(q)
		q = q:lower()
		for _, tab in ipairs(Window.Tabs) do
			for _, sec in ipairs(tab.Sections) do
				local secMatch = q == "" or sec.Name:lower():find(q, 1, true) ~= nil
				local any = secMatch
				for _, it in ipairs(sec.Items) do
					local m = secMatch or it.Name:lower():find(q, 1, true) ~= nil
					it.Frame.Visible = m
					any = any or m
				end
				sec.Frame.Visible = any
			end
		end
	end
	search:GetPropertyChangedSignal("Text"):Connect(function() filter(search.Text) end)

	-------------------------------------------------------------- tabs
	function Window:SelectTab(tab)
		for _, t in ipairs(Window.Tabs) do
			t.Page.Visible = (t == tab)
			t.Selected = (t == tab)
			t.Refresh()
		end
		Window.Active = tab
		titleLbl.Text = tab.Title or tab.Name
		headIconHolder:ClearAllChildren()
		headIcon, headIconProp = makeIcon(tab.Icon, headIconHolder, 20)
		headIcon[headIconProp] = Theme.Accent
		search.Text = ""
	end

	function Window:AddTab(t)
		local Tab = { Name = t.Name or "Tab", Title = t.Title, Icon = t.Icon, Sections = {}, Selected = false }
		local btn = new("TextButton", { Size = UDim2.fromOffset(40, 40) }, tabHolder)
		corner(btn, 6)
		local icon, prop = makeIcon(t.Icon, btn, 20)
		function Tab.Refresh()
			btn.BackgroundColor3 = Theme.Control
			btn.BackgroundTransparency = Tab.Selected and 0 or 1
			icon[prop] = Tab.Selected and Theme.Accent or Theme.DimText
		end
		onTheme(Tab.Refresh)
		btn.MouseEnter:Connect(function()
			if not Tab.Selected then icon[prop] = Theme.Text end
			tipLbl.Text = Tab.Name
			local p = btn.AbsolutePosition
			tip.Position = UDim2.fromOffset(p.X + btn.AbsoluteSize.X + 8, p.Y + btn.AbsoluteSize.Y / 2 - 12)
			tip.Visible = true
		end)
		btn.MouseLeave:Connect(function() tip.Visible = false; Tab.Refresh() end)
		btn.MouseButton1Click:Connect(function() Window:SelectTab(Tab) end)

		local page = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), Visible = false }, content)
		bind(page, "ScrollBarImageColor3", "Border")
		pad(page, 12, 12, 12, 12)
		local cols = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, page)
		list(cols, 12, Enum.FillDirection.Horizontal)
		local Left = new("Frame", { Size = UDim2.new(0.5, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, cols)
		local Right = new("Frame", { Size = UDim2.new(0.5, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, cols)
		list(Left, 10); list(Right, 10)
		Tab.Page = page
		table.insert(Window.Tabs, Tab)
		if #Window.Tabs == 1 then Window:SelectTab(Tab) end

		---------------------------------------------------------- sections
		function Tab:AddSection(s)
			s = s or {}
			local Section = { Name = s.Name or "", Items = {} }
			local col = (s.Side == "Right" or (s.Side == nil and #Tab.Sections % 2 == 1)) and Right or Left
			local frame = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = #Tab.Sections }, col)
			bg(frame, "Section"); corner(frame, 5); stroke(frame, "Border"); list(frame, 0)
			Section.Frame = frame
			table.insert(Tab.Sections, Section)

			local head = new("Frame", { Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, LayoutOrder = 1 }, frame)
			local x = 10
			if s.Icon then
				local holder = new("Frame", { Size = UDim2.fromOffset(16, 16), Position = UDim2.new(0, 10, 0.5, -8), BackgroundTransparency = 1 }, head)
				local ic, ip = makeIcon(s.Icon, holder, 15)
				bind(ic, ip, "Accent")
				x = 32
			end
			label(head, { Size = UDim2.new(1, -x - 34, 1, 0), Position = UDim2.fromOffset(x, 0), Text = Section.Name }, "Text")

			local collapse = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0), Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1 }, head)
			local cIcon, cProp = makeIcon("chevron-down", collapse, 14)
			bind(cIcon, cProp, "DimText")

			local line = new("Frame", { Size = UDim2.new(1, 0, 0, 1), LayoutOrder = 2 }, frame)
			bg(line, "Border")
			local body = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 3 }, frame)
			list(body, 7); pad(body, 10, 8, 10, 10)
			collapse.MouseButton1Click:Connect(function()
				local open = not body.Visible
				body.Visible = open; line.Visible = open
				tween(cIcon, { Rotation = open and 0 or -90 })
			end)

			local function addItem(f, name) table.insert(Section.Items, { Frame = f, Name = name or "" }) end
			local function row(h, name)
				local f = new("Frame", { Size = UDim2.new(1, 0, 0, h), BackgroundTransparency = 1 }, body)
				addItem(f, name)
				return f
			end
			function Section:AddRow(h, name) return row(h, name) end

			------------------------------------------------------ toggle
			function Section:AddToggle(o)
				local f = row(24, o.Name)
				local lx = 0
				if o.Icon then
					local holder = new("Frame", { Size = UDim2.fromOffset(16, 24), BackgroundTransparency = 1 }, f)
					local ic, ip = makeIcon(o.Icon, holder, 14)
					bind(ic, ip, "DimText")
					lx = 22
				end
				label(f, { Position = UDim2.fromOffset(lx, 0), Size = UDim2.new(1, -46 - lx, 1, 0), Text = o.Name }, "Text")
				local track_ = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(34, 18) }, f)
				corner(track_, 9)
				local knob = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 2, 0.5, 0), Size = UDim2.fromOffset(14, 14) }, track_)
				corner(knob, 7)
				local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, f)
				local obj = { Type = "Toggle", Value = o.Default == true }
				local function visual(animate)
					local on = obj.Value
					local tp = { BackgroundColor3 = on and Theme.Accent or lighten(Theme.Control, 0.12) }
					local kp = { Position = on and UDim2.new(1, -16, 0.5, 0) or UDim2.new(0, 2, 0.5, 0), BackgroundColor3 = on and C(255, 255, 255) or Theme.DimText }
					if animate then tween(track_, tp); tween(knob, kp) else for k, v in pairs(tp) do track_[k] = v end for k, v in pairs(kp) do knob[k] = v end end
				end
				function obj:Set(v, silent)
					obj.Value = v and true or false
					if obj.Flag then Lib.Flags[obj.Flag] = obj.Value end
					visual(true)
					if not silent and o.Callback then task.spawn(o.Callback, obj.Value) end
				end
				onTheme(function() visual(false) end)
				hit.MouseButton1Click:Connect(function() obj:Set(not obj.Value) end)
				register(obj, o)
				if obj.Value and o.Callback then task.defer(o.Callback, obj.Value) end
				return obj
			end

			------------------------------------------------------ slider
			function Section:AddSlider(o)
				local min, max, inc = o.Min or 0, o.Max or 100, o.Increment or 1
				local f = row(40, o.Name)
				label(f, { Size = UDim2.new(1, 0, 0, 16), Text = o.Name, TextSize = 12 }, "DimText")
				local bar = new("Frame", { Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 18), ClipsDescendants = true }, f)
				bg(bar, "Control"); corner(bar, 3); stroke(bar, "Border")
				local fill = new("Frame", { Size = UDim2.fromScale(0, 1) }, bar)
				bg(fill, "Accent"); corner(fill, 3)
				local val = label(bar, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, Text = "" }, "Text")
				local obj = { Type = "Slider", Value = math.clamp(o.Default or min, min, max) }
				function obj:Set(v, silent)
					v = math.clamp(math.floor((tonumber(v) or min) / inc + 0.5) * inc, min, max)
					v = tonumber(string.format("%.4f", v))
					obj.Value = v
					if obj.Flag then Lib.Flags[obj.Flag] = v end
					fill.Size = UDim2.fromScale((v - min) / math.max(max - min, 1e-9), 1)
					val.Text = tostring(v) .. (o.Suffix or "")
					if not silent and o.Callback then task.spawn(o.Callback, v) end
				end
				dragRegion(bar, function(pos)
					obj:Set(min + (max - min) * math.clamp((pos.X - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1))
				end)
				register(obj, o)
				obj:Set(obj.Value, true)
				if o.Callback then task.defer(o.Callback, obj.Value) end
				return obj
			end

			------------------------------------------------------ dropdown
			function Section:AddDropdown(o)
				local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, body)
				addItem(f, o.Name)
				list(f, 4)
				label(f, { Size = UDim2.new(1, 0, 0, 14), Text = o.Name, TextSize = 12, LayoutOrder = 1 }, "DimText")
				local btn = new("TextButton", { Size = UDim2.new(1, 0, 0, 24), LayoutOrder = 2 }, f)
				bg(btn, "Control"); corner(btn, 4); stroke(btn, "Border")
				local cur = label(btn, { Size = UDim2.new(1, -28, 1, 0), Position = UDim2.fromOffset(8, 0) }, "Text")
				local arrowHolder = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(12, 12), BackgroundTransparency = 1 }, btn)
				local arrow, arrowProp = makeIcon("chevron-down", arrowHolder, 12)
				bind(arrow, arrowProp, "DimText")
				local drop = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, LayoutOrder = 3 }, f)
				bg(drop, "Control"); corner(drop, 4); stroke(drop, "Border"); list(drop, 0); pad(drop, 0, 2, 0, 2)
				local obj = { Type = "Dropdown", Options = o.Options or {} }
				obj.Value = o.Default or obj.Options[1]
				local function build()
					for _, c in ipairs(drop:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end
					for _, opt in ipairs(obj.Options) do
						local b = new("TextButton", { Size = UDim2.new(1, 0, 0, 22), Text = tostring(opt), TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextColor3 = (opt == obj.Value) and Theme.Accent or Theme.Text }, drop)
						pad(b, 8, 0, 0, 0)
						b.MouseButton1Click:Connect(function()
							drop.Visible = false
							tween(arrow, { Rotation = 0 })
							obj:Set(opt)
						end)
					end
				end
				function obj:Set(v, silent)
					obj.Value = v
					cur.Text = tostring(v)
					if obj.Flag then Lib.Flags[obj.Flag] = v end
					build()
					if not silent and o.Callback then task.spawn(o.Callback, v) end
				end
				function obj:Refresh(options, keep)
					obj.Options = options
					if not keep or not table.find(options, obj.Value) then obj.Value = options[1] end
					obj:Set(obj.Value, true)
				end
				btn.MouseButton1Click:Connect(function()
					drop.Visible = not drop.Visible
					tween(arrow, { Rotation = drop.Visible and 180 or 0 })
				end)
				onTheme(build)
				register(obj, o)
				obj:Set(obj.Value, true)
				if o.Callback and obj.Value ~= nil then task.defer(o.Callback, obj.Value) end
				return obj
			end

			------------------------------------------------------ button(s) / label / textbox
			-- each button: { Name, Callback, Icon = optional }
			function Section:AddButtonRow(buttons)
				local f = row(26, buttons[1] and buttons[1].Name or "")
				list(f, 6, Enum.FillDirection.Horizontal)
				local n = #buttons
				for _, b in ipairs(buttons) do
					local btn = new("TextButton", { Size = UDim2.new(1 / n, -(6 * (n - 1)) / n, 1, 0), Text = b.Name, TextXAlignment = Enum.TextXAlignment.Center }, f)
					bg(btn, "Control"); bind(btn, "TextColor3", "Text"); corner(btn, 4); stroke(btn, "Border"); hoverable(btn)
					if b.Icon then
						local holder = new("Frame", { Size = UDim2.fromOffset(14, 14), Position = UDim2.new(0, 8, 0.5, -7), BackgroundTransparency = 1 }, btn)
						local ic, ip = makeIcon(b.Icon, holder, 14)
						bind(ic, ip, "Accent")
					end
					btn.MouseButton1Click:Connect(function() if b.Callback then task.spawn(b.Callback) end end)
				end
				return f
			end
			function Section:AddButton(o) return Section:AddButtonRow({ o }) end

			function Section:AddLabel(text)
				local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, body)
				addItem(f, text)
				local l = label(f, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true, Text = text, TextYAlignment = Enum.TextYAlignment.Top }, "DimText")
				return { SetText = function(_, t) l.Text = t end }
			end

			function Section:AddTextbox(o)
				local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, body)
				addItem(f, o.Name)
				list(f, 4)
				if o.Name and o.Name ~= "" then label(f, { Size = UDim2.new(1, 0, 0, 14), Text = o.Name, TextSize = 12, LayoutOrder = 1 }, "DimText") end
				local tb = new("TextBox", { Size = UDim2.new(1, 0, 0, 24), LayoutOrder = 2, PlaceholderText = o.Placeholder or "", Text = o.Default or "" }, f)
				bg(tb, "Control"); bind(tb, "TextColor3", "Text"); bind(tb, "PlaceholderColor3", "FaintText"); corner(tb, 4); stroke(tb, "Border"); pad(tb, 8, 0, 8, 0)
				local obj = { Type = "Textbox", Value = o.Default or "" }
				function obj:Set(v, silent)
					obj.Value = tostring(v)
					tb.Text = obj.Value
					if obj.Flag then Lib.Flags[obj.Flag] = obj.Value end
					if not silent and o.Callback then task.spawn(o.Callback, obj.Value) end
				end
				tb.FocusLost:Connect(function() obj:Set(tb.Text) end)
				register(obj, o)
				return obj
			end

			------------------------------------------------------ keybind
			function Section:AddKeybind(o)
				local f = row(24, o.Name)
				label(f, { Size = UDim2.new(1, -80, 1, 0), Text = o.Name }, "Text")
				local btn = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(72, 20), TextSize = 12, Text = "" }, f)
				bg(btn, "Control"); bind(btn, "TextColor3", "Text"); corner(btn, 4); stroke(btn, "Border"); hoverable(btn)
				local obj = { Type = "Keybind", Value = o.Default or Enum.KeyCode.Unknown, Callback = o.Callback, NoList = o.NoList, Listening = false }
				function obj:Set(k, silent)
					obj.Value = k or Enum.KeyCode.Unknown
					btn.Text = keyName(obj.Value)
					if obj.Flag then Lib.Flags[obj.Flag] = obj.Value end
					if not silent and o.Changed then task.spawn(o.Changed, obj.Value) end
					rebuildKeybinds()
				end
				btn.MouseButton1Click:Connect(function() obj.Listening = true; btn.Text = "..." end)
				register(obj, o)
				table.insert(Window.Keybinds, obj)
				obj:Set(obj.Value, true)
				if o.Changed then task.defer(o.Changed, obj.Value) end
				return obj
			end

			------------------------------------------------------ color picker
			function Section:AddColorPicker(o)
				local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, body)
				addItem(f, o.Name)
				list(f, 6)
				local head2 = new("Frame", { Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, LayoutOrder = 1 }, f)
				label(head2, { Size = UDim2.new(1, -44, 1, 0), Text = o.Name }, "Text")
				local sw = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(34, 16) }, head2)
				corner(sw, 4); stroke(sw, "Border")
				local panel = new("Frame", { Size = UDim2.new(1, 0, 0, 96), BackgroundTransparency = 1, Visible = false, LayoutOrder = 2 }, f)
				local sv = new("Frame", { Size = UDim2.new(1, -26, 1, 0), ClipsDescendants = true }, panel)
				corner(sv, 3)
				local white = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1) }, sv)
				new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }) }, white)
				local black = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0) }, sv)
				new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }) }, black)
				local svCur = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(8, 8), BackgroundTransparency = 1 }, sv)
				corner(svCur, 4)
				new("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 1.5 }, svCur)
				local hueBar = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 18, 1, 0), BackgroundColor3 = Color3.new(1, 1, 1) }, panel)
				corner(hueBar, 3)
				local seq = {}
				for i = 0, 6 do table.insert(seq, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i == 6 and 0.9999 or i / 6, 1, 1))) end
				new("UIGradient", { Rotation = 90, Color = ColorSequence.new(seq) }, hueBar)
				local hueCur = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.new(1, 0, 0, 3), BackgroundColor3 = Color3.new(1, 1, 1) }, hueBar)
				local obj = { Type = "ColorPicker" }
				local h, s2, v2 = 0, 1, 1
				local function visual()
					obj.Value = Color3.fromHSV(h, s2, v2)
					sw.BackgroundColor3 = obj.Value
					sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
					svCur.Position = UDim2.fromScale(s2, 1 - v2)
					hueCur.Position = UDim2.fromScale(0, h)
					if obj.Flag then Lib.Flags[obj.Flag] = obj.Value end
				end
				local function fire() if o.Callback then task.spawn(o.Callback, obj.Value) end end
				function obj:Set(c, silent)
					h, s2, v2 = c:ToHSV()
					visual()
					if not silent then fire() end
				end
				dragRegion(sv, function(p)
					s2 = math.clamp((p.X - sv.AbsolutePosition.X) / sv.AbsoluteSize.X, 0, 1)
					v2 = 1 - math.clamp((p.Y - sv.AbsolutePosition.Y) / sv.AbsoluteSize.Y, 0, 1)
					visual(); fire()
				end)
				dragRegion(hueBar, function(p)
					h = math.clamp((p.Y - hueBar.AbsolutePosition.Y) / hueBar.AbsoluteSize.Y, 0, 0.9999)
					visual(); fire()
				end)
				sw.MouseButton1Click:Connect(function() panel.Visible = not panel.Visible end)
				h, s2, v2 = (o.Default or Color3.new(1, 1, 1)):ToHSV()
				visual()
				register(obj, o)
				if o.Callback and not o.NoFlag then task.defer(fire) end
				return obj
			end

			return Section
		end

		return Tab
	end

	-------------------------------------------------------------- configs + settings
	local canFS = writefile and readfile and isfile and isfolder and makefolder and listfiles and delfile

	local function listConfigs(dir)
		local out = {}
		local ok, files = pcall(listfiles, dir)
		if ok and files then
			for _, p in ipairs(files) do
				local n = p:match("([^/\\]+)%.json$")
				if n then table.insert(out, n) end
			end
		end
		table.sort(out)
		return out
	end

	local function buildManager(section, sub, getData, applyData)
		local dir = folder .. "/" .. sub
		if not canFS then
			section:AddLabel("This executor has no file functions, so configs are unavailable.")
			return
		end
		pcall(function()
			if not isfolder(folder) then makefolder(folder) end
			if not isfolder(dir) then makefolder(dir) end
		end)
		local selected
		local holder = section:AddRow(110)
		local scroll = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 0 }, holder)
		bg(scroll, "Control"); corner(scroll, 4); stroke(scroll, "Border"); list(scroll, 2); pad(scroll, 4, 4, 4, 4)
		bind(scroll, "ScrollBarImageColor3", "Border")
		local nameBox = section:AddTextbox({ Placeholder = "Name", NoFlag = true })
		local autoLabel = section:AddLabel("Autoload: None")
		local autoPath = dir .. "/autoload.txt"
		local function refreshAuto()
			local a = "None"
			if isfile(autoPath) then a = readfile(autoPath) end
			autoLabel:SetText("Autoload: " .. a)
		end
		local function refresh()
			for _, c in ipairs(scroll:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end
			for _, n in ipairs(listConfigs(dir)) do
				local b = new("TextButton", { Size = UDim2.new(1, 0, 0, 22), Text = n, TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = Theme.Border, BackgroundTransparency = selected == n and 0 or 1, TextColor3 = selected == n and Theme.Accent or Theme.Text }, scroll)
				corner(b, 3); pad(b, 8, 0, 0, 0)
				b.MouseButton1Click:Connect(function() selected = n; nameBox:Set(n, true); refresh() end)
			end
		end
		local function path(n) return dir .. "/" .. n .. ".json" end
		local function write(n)
			n = (n or ""):gsub("[^%w%-_ ]", "")
			if n == "" then return end
			writefile(path(n), HttpService:JSONEncode(getData()))
			selected = n
			refresh()
			Window:Notify({ Title = "Saved", Content = n, Type = "success", Duration = 2.5 })
		end
		local function load(n)
			if not n or not isfile(path(n)) then return end
			local ok, data = pcall(function() return HttpService:JSONDecode(readfile(path(n))) end)
			if ok and type(data) == "table" then
				applyData(data)
				Window:Notify({ Title = "Loaded", Content = n, Type = "info", Duration = 2.5 })
			end
		end
		section:AddButtonRow({
			{ Name = "Create", Icon = "plus", Callback = function() write(nameBox.Value) end },
			{ Name = "Delete", Icon = "x", Callback = function() if selected and isfile(path(selected)) then delfile(path(selected)); selected = nil; refresh() end end },
		})
		section:AddButtonRow({
			{ Name = "Load", Icon = "folder", Callback = function() load(selected) end },
			{ Name = "Save", Icon = "save", Callback = function() write(selected) end },
		})
		section:AddButtonRow({
			{ Name = "Set Autoload", Callback = function() if selected then writefile(autoPath, selected); refreshAuto() end end },
			{ Name = "Remove Autoload", Callback = function() if isfile(autoPath) then delfile(autoPath) end; refreshAuto() end },
		})
		table.insert(Window._autoloads, function()
			if isfile(autoPath) then load(readfile(autoPath)) end
		end)
		refresh(); refreshAuto()
	end

	function Window:LoadAutoload()
		for _, fn in ipairs(Window._autoloads) do pcall(fn) end
	end

	function Window:BuildSettings()
		-- themes
		local themes = Window:AddTab({ Name = "Themes", Icon = "palette" })
		local pickers = {}
		local function setTheme(tbl)
			for k, v in pairs(tbl) do Theme[k] = v end
			for k, p in pairs(pickers) do p:Set(Theme[k], true) end
			applyTheme()
		end
		local pre = themes:AddSection({ Name = "Presets", Icon = "layout-grid", Side = "Left" })
		for _, name in ipairs(PresetOrder) do
			local r = pre:AddRow(28, name)
			local b = new("TextButton", { Size = UDim2.fromScale(1, 1), Text = "" }, r)
			bg(b, "Control"); corner(b, 4); stroke(b, "Border"); hoverable(b)
			label(b, { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -90, 1, 0), Text = name }, "Text")
			local p = Presets[name]
			for i, key in ipairs({ "Accent", "Section", "Text" }) do
				local dot = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10 - (3 - i) * 18, 0.5, 0), Size = UDim2.fromOffset(12, 12), BackgroundColor3 = p[key] }, b)
				corner(dot, 6)
				new("UIStroke", { Color = Color3.fromRGB(70, 70, 75), Thickness = 1 }, dot)
			end
			b.MouseButton1Click:Connect(function() setTheme(p) end)
		end
		local custom = themes:AddSection({ Name = "Theme", Icon = "paintbrush", Side = "Left" })
		for _, key in ipairs(ThemeKeys) do
			pickers[key] = custom:AddColorPicker({ Name = key, NoFlag = true, Default = Theme[key], Callback = function(c) Theme[key] = c; applyTheme() end })
		end
		custom:AddButton({ Name = "Reset Theme", Icon = "rotate-ccw", Callback = function() setTheme(Presets.Azure) end })
		local tcfg = themes:AddSection({ Name = "Theme Configs", Icon = "folder", Side = "Right" })
		buildManager(tcfg, "themes", function()
			local d = {}
			for _, k in ipairs(ThemeKeys) do d[k] = encodeValue(Theme[k]) end
			return d
		end, function(data)
			local t = {}
			for _, k in ipairs(ThemeKeys) do if data[k] then t[k] = decodeValue(data[k]) end end
			setTheme(t)
		end)

		-- settings
		local settings = Window:AddTab({ Name = "Settings", Icon = "settings" })
		local cfg = settings:AddSection({ Name = "Configs", Icon = "save", Side = "Left" })
		buildManager(cfg, "configs", function()
			local d = {}
			for k, v in pairs(Lib.Flags) do d[k] = encodeValue(v) end
			return d
		end, function(data)
			for k, v in pairs(data) do
				local opt = Lib.Options[k]
				if opt then pcall(function() opt:Set(decodeValue(v)) end) end
			end
		end)
		local menu = settings:AddSection({ Name = "Menu", Icon = "monitor", Side = "Right" })
		menu:AddKeybind({ Name = "Menu Key", Flag = "MenuKey", Default = Window.MenuKey, NoList = true, Changed = function(k) if k ~= Enum.KeyCode.Unknown then Window.MenuKey = k end end })
		menu:AddToggle({ Name = "Watermark", Flag = "Watermark", Callback = function(v) Window:SetWatermark(v) end })
		menu:AddToggle({ Name = "Keybind List", Flag = "KeybindList", Callback = function(v) Window:SetKeybindList(v) end })
		menu:AddToggle({ Name = "Toggle Button", Flag = "ToggleButton", Callback = function(v) Window:SetToggleButton(v) end })
		menu:AddDropdown({ Name = "Font", Flag = "Font", Options = FontOrder, Default = "Inter", Callback = function(v) Window:SetFont(v) end })
		menu:AddSlider({ Name = "Scale", Flag = "Scale", Min = 60, Max = 140, Default = 100, Increment = 5, Suffix = "%", Callback = function(v) Window:SetScale(v) end })
		menu:AddButton({ Name = "Unload", Icon = "power", Callback = function() Window:Unload() end })
	end

	return Window
end

return Lib
