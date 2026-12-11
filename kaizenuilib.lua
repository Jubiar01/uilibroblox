--[[
	SkyUI v1.2 - standalone Roblox UI library (Luau) + Lucide icons + Inter font

	ICONS   Any `Icon` field accepts a Lucide name ("house"), a candidate list { "house", "home" },
	        an asset id (123456789 / "rbxassetid://..."), a 1-2 char glyph ("★"), or a sprite table
	        { Url=, ImageRectOffset=, ImageRectSize= }.
	        Names are alias-aware: "house" also tries "home", "alert-triangle" <-> "triangle-alert", etc.
	        Lib:UseLucide(true | url | module | function)  -> call BEFORE CreateWindow (or CreateWindow{ Lucide = true })
	        Lib.Debug = true  -> prints icon / font problems to the console.

	FONT    Inter (rbxasset://fonts/families/Inter.json) is verified at load. If it is not available the
	        library warns and uses Gotham so text never breaks. CreateWindow{ FontFamily = "rbxasset://fonts/families/Roboto.json" }
	        replaces the "Inter" slot with any other font family.

	Window  : AddTab, SelectTab, BuildSettings, LoadAutoload, Toggle, Unload, Notify,
	          SetWatermark, SetKeybindList, SetToggleButton, SetScale, SetFont
	Tab     : AddSection{ Name, Icon, Side, Full, NoCollapse, RightText }, AddSubTab{ Name, Icon }
	Section : AddToggle, AddSlider, AddDropdown, AddButton, AddButtonRow (Style = "Primary"), AddLabel,
	          AddKeybind, AddTextbox, AddColorPicker, AddInfoRow, AddTable, AddContainer, AddRow,
	          SetRightText
	Globals : SkyUI.Flags[name] (values), SkyUI.Options[name] (:Set / .Value)

	Lucide is ISC licensed, lucide-roblox (latte-soft) is MIT licensed. Credit them in your project.
]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local TextService = game:GetService("TextService")

local Lib = {
	Flags = {},
	Options = {},
	Debug = false,
	FontFamily = "rbxasset://fonts/families/Inter.json",
	LucideUrl = "https://github.com/latte-soft/lucide-roblox/releases/latest/download/lucide-roblox.luau",
}

local function C(r, g, b) return Color3.fromRGB(r, g, b) end
local function dbg(...) if Lib.Debug then print("[SkyUI]", ...) end end

---------------------------------------------------------------- fonts
local function fontWidth(font)
	local p = Instance.new("GetTextBoundsParams")
	p.Text = "Sphinx of black quartz, judge my vow 0123456789"
	p.Font = font
	p.Size = 14
	p.Width = 100000
	return TextService:GetTextBoundsAsync(p).X
end

-- true when the family really loads (its measured width differs from the Source Sans fallback)
local function fontWorks(family)
	local ok, w = pcall(fontWidth, Font.new(family, Enum.FontWeight.Medium, Enum.FontStyle.Normal))
	if not ok then return false end
	local ok2, ref = pcall(fontWidth, Font.fromEnum(Enum.Font.SourceSans))
	return ok2 and math.abs(w - ref) > 0.5
end

local FontSets = {}
local FontOrder = { "Inter", "Gotham", "Ubuntu", "Source Sans", "Code" }

local function buildFontSets(family)
	local okInter = family ~= nil and family ~= "" and fontWorks(family)
	if okInter then
		FontSets.Inter = {
			Regular = Font.new(family, Enum.FontWeight.Medium, Enum.FontStyle.Normal),
			Bold = Font.new(family, Enum.FontWeight.SemiBold, Enum.FontStyle.Normal),
		}
	else
		warn("[SkyUI] Font family '" .. tostring(family) .. "' is not available here, using Gotham instead.")
		FontSets.Inter = { Regular = Font.fromEnum(Enum.Font.GothamMedium), Bold = Font.fromEnum(Enum.Font.GothamBold) }
	end
	Lib.InterAvailable = okInter and true or false
	FontSets.Gotham = { Regular = Font.fromEnum(Enum.Font.GothamMedium), Bold = Font.fromEnum(Enum.Font.GothamBold) }
	FontSets.Ubuntu = { Regular = Font.fromEnum(Enum.Font.Ubuntu), Bold = Font.fromEnum(Enum.Font.Ubuntu) }
	FontSets["Source Sans"] = { Regular = Font.fromEnum(Enum.Font.SourceSans), Bold = Font.fromEnum(Enum.Font.SourceSansBold) }
	FontSets.Code = { Regular = Font.fromEnum(Enum.Font.Code), Bold = Font.fromEnum(Enum.Font.Code) }
	dbg("Inter available:", Lib.InterAvailable)
end
buildFontSets(Lib.FontFamily)
local CurSet = FontSets.Inter

---------------------------------------------------------------- theme
local function makePreset(accent, o)
	o = o or {}
	return {
		Accent = accent, Outline = C(0, 0, 0), Border = o.Border or C(40, 40, 43), Window = o.Window or C(18, 18, 20),
		Header = o.Header or C(13, 13, 15), Section = o.Section or C(24, 24, 26), Control = o.Control or C(31, 31, 34),
		Text = C(238, 238, 243), DimText = C(178, 178, 186), FaintText = C(112, 112, 120),
	}
end
local Presets = {
	Azure = makePreset(C(100, 149, 237)),
	Cherry = makePreset(C(224, 108, 146)),
	Blossom = makePreset(C(176, 136, 240), { Window = C(20, 18, 24), Header = C(15, 13, 19), Section = C(27, 24, 32), Control = C(34, 31, 40), Border = C(46, 41, 54) }),
	Mint = makePreset(C(94, 208, 160)),
	Amber = makePreset(C(235, 172, 78)),
	Mono = makePreset(C(220, 220, 224)),
}
local PresetOrder = { "Cherry", "Azure", "Blossom", "Mint", "Amber", "Mono" }
local ThemeKeys = { "Accent", "Outline", "Border", "Window", "Header", "Section", "Control", "Text", "DimText", "FaintText" }
local Theme = table.clone(Presets.Azure)

local ThemeFns = {}
local function onTheme(fn) fn() table.insert(ThemeFns, fn) end
local function bind(inst, prop, key) onTheme(function() inst[prop] = Theme[key] end) end
local function bg(inst, key) bind(inst, "BackgroundColor3", key) end
local function applyTheme() for _, fn in ipairs(ThemeFns) do pcall(fn) end end

---------------------------------------------------------------- icons
local Provider = nil
local IconCache = {}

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
	["server"] = "▤", ["layers"] = "≋", ["rocket"] = "➤", ["message-circle"] = "✉",
}

local AliasGroups = {
	{ "house", "home" }, { "alert-triangle", "triangle-alert" }, { "check-circle", "circle-check" },
	{ "x-circle", "circle-x" }, { "sliders-horizontal", "sliders" }, { "layout-grid", "grid" },
	{ "wand-sparkles", "wand-2" }, { "message-circle", "message-square" }, { "layers", "layers-2" },
	{ "rotate-ccw", "undo-2" }, { "swords", "sword" },
}
local AliasOf = {}
for _, g in ipairs(AliasGroups) do for _, n in ipairs(g) do AliasOf[n] = g end end

local function fromProvider(name)
	if not Provider then return nil end
	local cached = IconCache[name]
	if cached ~= nil then return cached or nil end
	local ordered = { name }
	for _, n in ipairs(AliasOf[name] or {}) do if n ~= name then table.insert(ordered, n) end end
	for _, n in ipairs(ordered) do
		local ok, asset = pcall(Provider, n)
		if ok and type(asset) == "table" and asset.Url then
			IconCache[name] = asset
			return asset
		end
	end
	IconCache[name] = false
	if Lib.Debug then warn("[SkyUI] Lucide icon not found: '" .. name .. "' (using glyph fallback)") end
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
	TextLabel = { BackgroundTransparency = 1, BorderSizePixel = 0, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, FontFace = CurSet.Regular },
	TextButton = { AutoButtonColor = false, BorderSizePixel = 0, Text = "", TextSize = 13, FontFace = CurSet.Regular },
	TextBox = { BorderSizePixel = 0, TextSize = 13, FontFace = CurSet.Regular, ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left },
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

-- semibold text that follows the selected font set
local function boldify(inst)
	inst.FontFace = CurSet.Bold
	inst:SetAttribute("SkyBold", true)
	return inst
end

-- returns (instance, colorPropertyName); recolor with inst[prop] = color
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
local function alignH(a)
	if a == "Center" then return Enum.HorizontalAlignment.Center end
	if a == "Right" then return Enum.HorizontalAlignment.Right end
	return Enum.HorizontalAlignment.Left
end
local function alignText(a)
	if a == "Center" then return Enum.TextXAlignment.Center end
	if a == "Right" then return Enum.TextXAlignment.Right end
	return Enum.TextXAlignment.Left
end

local function register(obj, o)
	obj.Name = o.Name
	if o.NoFlag then return end
	obj.Flag = o.Flag or o.Name
	Lib.Flags[obj.Flag] = obj.Value
	Lib.Options[obj.Flag] = obj
end

local KeyAbbr = { RightShift = "RShift", LeftShift = "LShift", RightControl = "RCtrl", LeftControl = "LCtrl", RightAlt = "RAlt", LeftAlt = "LAlt", Return = "Enter" }
local function keyName(k)
	if k == nil or k == Enum.KeyCode.Unknown then return "None" end
	return KeyAbbr[k.Name] or k.Name
end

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

-- a vertical "pane": optional full-width top area + two columns
local function newPane(parent)
	local wrap = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, parent)
	list(wrap, 10)
	local top = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false, LayoutOrder = 1 }, wrap)
	list(top, 10)
	local cols = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 2 }, wrap)
	list(cols, 12, Enum.FillDirection.Horizontal)
	local L = new("Frame", { Size = UDim2.new(0.5, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, cols)
	local R = new("Frame", { Size = UDim2.new(0.5, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, cols)
	list(L, 10); list(R, 10)
	return wrap, { Left = L, Right = R, Top = top, n = 0 }
end

-- mini window thumbnail used by the preset cards
local function buildPreview(parent, p)
	local pv = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = p.Window, ClipsDescendants = true }, parent)
	corner(pv, 4)
	new("Frame", { Size = UDim2.fromScale(0.12, 1), BackgroundColor3 = p.Header }, pv)
	new("Frame", { Position = UDim2.fromScale(0.12, 0), Size = UDim2.fromScale(0.88, 0.13), BackgroundColor3 = p.Header }, pv)
	for i = 1, 4 do
		local d = new("Frame", { Position = UDim2.fromScale(0.035, 0.18 + (i - 1) * 0.16), Size = UDim2.fromScale(0.05, 0.09), BackgroundColor3 = i == 1 and p.Accent or p.FaintText }, pv)
		corner(d, 2)
	end
	local function box(x, w)
		local b = new("Frame", { Position = UDim2.fromScale(x, 0.2), Size = UDim2.fromScale(w, 0.7), BackgroundColor3 = p.Section }, pv)
		corner(b, 3)
		new("UIStroke", { Color = p.Border, Thickness = 1 }, b)
		for i = 1, 4 do
			local line = new("Frame", { Position = UDim2.fromScale(0.08, 0.12 + (i - 1) * 0.2), Size = UDim2.fromScale(0.45, 0.07), BackgroundColor3 = p.FaintText }, b)
			corner(line, 2)
			local pill = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(0.92, 0.1 + (i - 1) * 0.2), Size = UDim2.fromScale(0.24, 0.11), BackgroundColor3 = (i % 2 == 1) and p.Accent or p.Control }, b)
			corner(pill, 99)
		end
	end
	box(0.16, 0.38)
	box(0.57, 0.38)
	return pv
end

---------------------------------------------------------------- window
function Lib:CreateWindow(opts)
	opts = opts or {}
	if opts.Lucide then Lib:UseLucide(opts.Lucide) end
	if opts.FontFamily then
		buildFontSets(opts.FontFamily)
		CurSet = FontSets.Inter
		for _, c in ipairs({ "TextLabel", "TextButton", "TextBox" }) do Defaults[c].FontFace = CurSet.Regular end
	end

	local Window = { Tabs = {}, Keybinds = {}, MenuKey = opts.MenuKey or Enum.KeyCode.RightShift, _conns = {}, _autoloads = {} }
	local title = opts.Title or "SkyUI"
	local folder = opts.ConfigFolder or "SkyUI"
	local size = opts.Size or Vector2.new(740, 540)
	local SIDE, HEAD, FOOT = 64, 56, 32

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
	bg(main, "Window"); corner(main, 8); stroke(main, "Outline")
	local uiScale = new("UIScale", { Scale = 1 }, main)

	-- sidebar
	local sidebar = new("Frame", { Size = UDim2.new(0, SIDE, 1, -FOOT) }, main)
	bg(sidebar, "Header")
	local sideLine = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 1, 1, 0) }, sidebar)
	bg(sideLine, "Border")

	local logoHolder = new("Frame", { Size = UDim2.new(1, 0, 0, 64), BackgroundTransparency = 1 }, sidebar)
	local tintLogo = opts.LogoTint
	if tintLogo == nil then
		local lg = opts.Logo and tostring(opts.Logo) or ""
		tintLogo = not (tonumber(lg) or lg:find("rbxasset"))
	end
	local logo, logoProp = makeIcon(opts.Logo or opts.LogoText or "gem", logoHolder, tintLogo and 28 or 40)
	if tintLogo then bind(logo, logoProp, "Accent") end

	local tabHolder = new("Frame", { Position = UDim2.fromOffset(0, 68), Size = UDim2.new(1, 0, 1, -68), BackgroundTransparency = 1 }, sidebar)
	local tabList = list(tabHolder, 8)
	tabList.HorizontalAlignment = Enum.HorizontalAlignment.Center

	-- header
	local header = new("Frame", { Position = UDim2.fromOffset(SIDE, 0), Size = UDim2.new(1, -SIDE, 0, HEAD), BackgroundTransparency = 1 }, main)
	local headLine = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1) }, header)
	bg(headLine, "Border")
	local headIconHolder = new("Frame", { Position = UDim2.new(0, 16, 0.5, -12), Size = UDim2.fromOffset(24, 24), BackgroundTransparency = 1 }, header)
	local headIcon, headIconProp
	onTheme(function() if headIcon then headIcon[headIconProp] = Theme.Accent end end)
	local titleLbl = boldify(label(header, { Position = UDim2.fromOffset(52, 0), Size = UDim2.new(1, -290, 1, 0), Text = title, TextSize = 16 }, "Text"))

	local searchBox = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(210, 30) }, header)
	bg(searchBox, "Control"); corner(searchBox, 5); stroke(searchBox, "Border")
	local searchIconHolder = new("Frame", { Position = UDim2.fromOffset(9, 0), Size = UDim2.fromOffset(16, 30), BackgroundTransparency = 1 }, searchBox)
	local sIcon, sProp = makeIcon("search", searchIconHolder, 14)
	bind(sIcon, sProp, "FaintText")
	local search = new("TextBox", { Position = UDim2.fromOffset(32, 0), Size = UDim2.new(1, -38, 1, 0), BackgroundTransparency = 1, PlaceholderText = "Search", Text = "" }, searchBox)
	bind(search, "TextColor3", "Text"); bind(search, "PlaceholderColor3", "FaintText")

	-- content / footer
	local content = new("Frame", { Position = UDim2.fromOffset(SIDE, HEAD + 1), Size = UDim2.new(1, -SIDE, 1, -HEAD - 1 - FOOT), BackgroundTransparency = 1, ClipsDescendants = true }, main)
	local footer = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, FOOT) }, main)
	bg(footer, "Header")
	local footLine = new("Frame", { Size = UDim2.new(1, 0, 0, 1) }, footer)
	bg(footLine, "Border")
	local function footLink(text, icon, alignRight)
		if not text or text == "" then return end
		local b = new("TextButton", {
			BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22),
			AnchorPoint = Vector2.new(alignRight and 1 or 0, 0.5),
			Position = alignRight and UDim2.new(1, -34, 0.5, 0) or UDim2.new(0, 14, 0.5, 0),
		}, footer)
		local fl = list(b, 6, Enum.FillDirection.Horizontal)
		fl.VerticalAlignment = Enum.VerticalAlignment.Center
		if icon then
			local holder = new("Frame", { Size = UDim2.fromOffset(16, 16), BackgroundTransparency = 1, LayoutOrder = 1 }, b)
			local ic, ip = makeIcon(icon, holder, 15)
			bind(ic, ip, "Accent")
		end
		boldify(label(b, { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), Text = text, TextSize = 12, LayoutOrder = 2 }, "Accent"))
		b.MouseButton1Click:Connect(function() if setclipboard then setclipboard(text) end end)
	end
	footLink(opts.FooterLeft, opts.FooterLeftIcon, false)
	footLink(opts.FooterRight, opts.FooterRightIcon, true)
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
			local w, h = math.max(600, startSize.X + d.X), math.max(400, startSize.Y + d.Y)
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
				new("TextLabel", { Size = UDim2.new(1, 0, 0, 16), Text = string.format("%s  [%s]", kb.Name or "?", keyName(kb.Value)), TextSize = 12, TextColor3 = Theme.DimText }, kbl)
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
		boldify(new("TextLabel", { Position = UDim2.fromOffset(30, 1), Size = UDim2.new(1, -30, 0, 16), Text = n.Title or "Notification", TextSize = 14, TextColor3 = Theme.Text }, inner))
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
		local set = FontSets[name]
		if not set then return end
		CurSet = set
		for _, c in ipairs({ "TextLabel", "TextButton", "TextBox" }) do Defaults[c].FontFace = set.Regular end
		for _, d in ipairs(gui:GetDescendants()) do
			if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
				d.FontFace = d:GetAttribute("SkyBold") and set.Bold or set.Regular
			end
		end
	end
	function Window:Unload()
		for _, c in ipairs(Window._conns) do pcall(function() c:Disconnect() end) end
		table.clear(ThemeFns)
		gui:Destroy()
		table.clear(Lib.Flags)
		table.clear(Lib.Options)
	end

	-- global key handling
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
		headIcon, headIconProp = makeIcon(tab.Icon, headIconHolder, 22)
		headIcon[headIconProp] = Theme.Accent
		search.Text = ""
	end

	function Window:AddTab(t)
		local Tab = { Name = t.Name or "Tab", Title = t.Title, Icon = t.Icon, Sections = {}, Subs = {}, Selected = false }
		local btn = new("TextButton", { Size = UDim2.fromOffset(44, 44) }, tabHolder)
		corner(btn, 8)
		local icon, prop = makeIcon(t.Icon, btn, 24)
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
		local holder = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, page)
		list(holder, 10)
		local subBar = new("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, Visible = false, LayoutOrder = 1 }, holder)
		list(subBar, 8, Enum.FillDirection.Horizontal)
		local wrap0, Default = newPane(holder)
		wrap0.LayoutOrder = 2
		Tab.Page = page
		table.insert(Window.Tabs, Tab)
		if #Window.Tabs == 1 then Window:SelectTab(Tab) end

		---------------------------------------------------------- sections
		local function addSection(container, s)
			s = s or {}
			local Section = { Name = s.Name or "", Items = {} }
			container.n += 1
			local parent
			if s.Full then
				parent = container.Top
				container.Top.Visible = true
			else
				parent = (s.Side == "Right" or (s.Side == nil and container.n % 2 == 0)) and container.Right or container.Left
			end
			local frame = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = container.n }, parent)
			bg(frame, "Section"); corner(frame, 6); stroke(frame, "Border"); list(frame, 0)
			Section.Frame = frame
			table.insert(Tab.Sections, Section)

			local head = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = 1 }, frame)
			local x = 12
			if s.Icon then
				local holder_ = new("Frame", { Size = UDim2.fromOffset(18, 18), Position = UDim2.new(0, 11, 0.5, -9), BackgroundTransparency = 1 }, head)
				local ic, ip = makeIcon(s.Icon, holder_, 16)
				bind(ic, ip, "Accent")
				x = 34
			end
			boldify(label(head, { Size = UDim2.new(1, -x - 40, 1, 0), Position = UDim2.fromOffset(x, 0), Text = Section.Name, TextSize = 14 }, "Text"))

			local rightText = new("TextLabel", {
				AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, s.NoCollapse and -12 or -34, 0.5, 0),
				Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, Text = s.RightText or "",
				TextXAlignment = Enum.TextXAlignment.Right, TextSize = 12,
			}, head)
			bind(rightText, "TextColor3", "FaintText")
			function Section:SetRightText(t) rightText.Text = t or "" end

			local line = new("Frame", { Size = UDim2.new(1, 0, 0, 1), LayoutOrder = 2 }, frame)
			bg(line, "Border")
			local body = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 3 }, frame)
			list(body, 7); pad(body, 12, 9, 12, 11)

			if not s.NoCollapse then
				local collapse = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0), Size = UDim2.fromOffset(24, 24), BackgroundTransparency = 1, Text = "−", TextSize = 18 }, head)
				bind(collapse, "TextColor3", "DimText")
				collapse.MouseButton1Click:Connect(function()
					local open = not body.Visible
					body.Visible = open; line.Visible = open
					collapse.Text = open and "−" or "+"
				end)
			end

			local function addItem(f, name) table.insert(Section.Items, { Frame = f, Name = name or "" }) end
			local function row(h, name)
				local f = new("Frame", { Size = UDim2.new(1, 0, 0, h), BackgroundTransparency = 1 }, body)
				addItem(f, name)
				return f
			end
			function Section:AddRow(h, name) return row(h, name) end
			function Section:AddContainer(name)
				local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, body)
				addItem(f, name or "")
				return f
			end

			------------------------------------------------------ toggle
			function Section:AddToggle(o)
				local f = row(24, o.Name)
				local lx = 0
				if o.Icon then
					local h_ = new("Frame", { Size = UDim2.fromOffset(16, 24), BackgroundTransparency = 1 }, f)
					local ic, ip = makeIcon(o.Icon, h_, 14)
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
				local f = row(42, o.Name)
				label(f, { Size = UDim2.new(1, 0, 0, 16), Text = o.Name, TextSize = 12 }, "DimText")
				local bar = new("Frame", { Position = UDim2.fromOffset(0, 21), Size = UDim2.new(1, 0, 0, 20), ClipsDescendants = true }, f)
				bg(bar, "Control"); corner(bar, 4); stroke(bar, "Border")
				local fill = new("Frame", { Size = UDim2.fromScale(0, 1) }, bar)
				bg(fill, "Accent"); corner(fill, 4)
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
				local btn = new("TextButton", { Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 2 }, f)
				bg(btn, "Control"); corner(btn, 5); stroke(btn, "Border")
				local cur = label(btn, { Size = UDim2.new(1, -28, 1, 0), Position = UDim2.fromOffset(9, 0) }, "Text")
				local arrowHolder = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(12, 12), BackgroundTransparency = 1 }, btn)
				local arrow, arrowProp = makeIcon("chevron-down", arrowHolder, 12)
				bind(arrow, arrowProp, "DimText")
				local drop = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, LayoutOrder = 3 }, f)
				bg(drop, "Control"); corner(drop, 5); stroke(drop, "Border"); list(drop, 0); pad(drop, 0, 2, 0, 2)
				local obj = { Type = "Dropdown", Options = o.Options or {} }
				obj.Value = o.Default or obj.Options[1]
				local function build()
					for _, c in ipairs(drop:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end
					for _, opt in ipairs(obj.Options) do
						local b = new("TextButton", { Size = UDim2.new(1, 0, 0, 24), Text = tostring(opt), TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextColor3 = (opt == obj.Value) and Theme.Accent or Theme.Text }, drop)
						pad(b, 9, 0, 0, 0)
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

			------------------------------------------------------ buttons / label / textbox
			-- each button: { Name, Callback, Icon = optional, Style = "Primary" | nil }
			function Section:AddButtonRow(buttons)
				local f = row(28, buttons[1] and buttons[1].Name or "")
				list(f, 6, Enum.FillDirection.Horizontal)
				local n = #buttons
				for _, b in ipairs(buttons) do
					local primary = b.Style == "Primary"
					local btn = new("TextButton", { Size = UDim2.new(1 / n, -(6 * (n - 1)) / n, 1, 0), Text = b.Name, TextXAlignment = Enum.TextXAlignment.Center }, f)
					corner(btn, 5)
					if primary then
						bg(btn, "Accent"); btn.TextColor3 = C(255, 255, 255); stroke(btn, "Accent"); hoverable(btn, "Accent")
						boldify(btn)
					else
						bg(btn, "Control"); bind(btn, "TextColor3", "Text"); stroke(btn, "Border"); hoverable(btn)
					end
					if b.Icon then
						local h_ = new("Frame", { Size = UDim2.fromOffset(14, 14), Position = UDim2.new(0, 9, 0.5, -7), BackgroundTransparency = 1 }, btn)
						local ic, ip = makeIcon(b.Icon, h_, 14)
						if primary then ic[ip] = C(255, 255, 255) else bind(ic, ip, "Accent") end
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

			-- "Players   6 / 8" style rows. obj:SetValue(text, color?) ; Tint = true colors the name too
			function Section:AddInfoRow(o)
				local f = row(20, o.Name)
				local nameW = o.NameWidth or 68
				local n = new("TextLabel", { Size = UDim2.new(0, nameW, 1, 0), Text = o.Name }, f)
				local v = new("TextLabel", { Position = UDim2.fromOffset(nameW, 0), Size = UDim2.new(1, -nameW, 1, 0), Text = tostring(o.Value or "") }, f)
				local obj = { Type = "Info", Color = o.ValueColor }
				local function paint()
					v.TextColor3 = obj.Color or Theme.Text
					n.TextColor3 = (o.Tint and obj.Color) or Theme.DimText
				end
				function obj:SetValue(text, color)
					v.Text = tostring(text)
					obj.Color = color
					paint()
				end
				onTheme(paint)
				return obj
			end

			function Section:AddTextbox(o)
				local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, body)
				addItem(f, o.Name)
				list(f, 4)
				if o.Name and o.Name ~= "" then label(f, { Size = UDim2.new(1, 0, 0, 14), Text = o.Name, TextSize = 12, LayoutOrder = 1 }, "DimText") end
				local tb = new("TextBox", { Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 2, PlaceholderText = o.Placeholder or "", Text = o.Default or "" }, f)
				bg(tb, "Control"); bind(tb, "TextColor3", "Text"); bind(tb, "PlaceholderColor3", "FaintText"); corner(tb, 5); stroke(tb, "Border"); pad(tb, 9, 0, 9, 0)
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
				local btn = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(60, 20), TextSize = 12, Text = "" }, f)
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
				local sw = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(30, 16) }, head2)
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

			------------------------------------------------------ table (sortable + paged)
			--[[ AddTable{
				Columns = { { Name = "Server", Width = 0.45 }, { Name = "Players", Width = 0.3, Align = "Center", Sortable = true }, { Name = "Ping", Width = 0.25, Align = "Right", Sortable = true } },
				Rows = { {"01502e4d", "8 / 8", 52}, ... },
				PageSize = 12, RowHeight = 24, SortColumn = 2, SortAscending = false,
				Format = function(colIndex, value, row) return text, color end,
				OnSelect = function(row) end,
			}  -> obj:SetRows(rows) :GetSelected() :SetPage(n) :Sort(col, asc) ]]
			function Section:AddTable(o)
				local colsDef = o.Columns or {}
				local pageSize, rh = o.PageSize or 10, o.RowHeight or 24
				local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, body)
				addItem(f, o.Name or "")
				list(f, 4)
				local head = new("Frame", { Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, LayoutOrder = 1 }, f)
				local rowsFrame = new("Frame", { Size = UDim2.new(1, 0, 0, pageSize * rh), BackgroundTransparency = 1, LayoutOrder = 2 }, f)
				list(rowsFrame, 0)

				local totalW = 0
				for _, c in ipairs(colsDef) do totalW += (c.Width or 1) end
				local xs, ws, acc = {}, {}, 0
				for i, c in ipairs(colsDef) do
					xs[i] = acc / totalW
					ws[i] = (c.Width or 1) / totalW
					acc += (c.Width or 1)
				end

				local obj = { Type = "Table", Rows = o.Rows or {} }
				local view, page, selected = {}, 1, nil
				local sortCol, sortAsc = o.SortColumn, o.SortAscending == true
				local fmt = o.Format or function(_, v) return tostring(v), nil end
				local render

				local heads = {}
				local function resort()
					view = table.clone(obj.Rows)
					if sortCol then
						table.sort(view, function(a, b)
							local x, y = a[sortCol], b[sortCol]
							if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
							if x == y then return false end
							if sortAsc then return x < y end
							return x > y
						end)
					end
					render()
				end

				for i, c in ipairs(colsDef) do
					local hb = new("TextButton", { Position = UDim2.fromScale(xs[i], 0), Size = UDim2.fromScale(ws[i], 1), BackgroundTransparency = 1 }, head)
					pad(hb, 6, 0, 6, 0)
					local hl = list(hb, 4, Enum.FillDirection.Horizontal)
					hl.HorizontalAlignment = alignH(c.Align)
					hl.VerticalAlignment = Enum.VerticalAlignment.Center
					local t = new("TextLabel", { Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, Text = c.Name, TextSize = 12, LayoutOrder = 1 }, hb)
					local ah = new("Frame", { Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1, LayoutOrder = 2, Visible = false }, hb)
					local ai, ap = makeIcon("chevron-down", ah, 10)
					heads[i] = { Label = t, Holder = ah, Arrow = ai, Prop = ap }
					if c.Sortable then
						hb.MouseButton1Click:Connect(function()
							if sortCol == i then sortAsc = not sortAsc else sortCol = i; sortAsc = false end
							resort()
						end)
					end
				end

				local lines = {}
				for i = 1, pageSize do
					local fr = new("TextButton", { Size = UDim2.new(1, 0, 0, rh), BackgroundColor3 = Theme.Control, BackgroundTransparency = 1, LayoutOrder = i }, rowsFrame)
					corner(fr, 4)
					local cells = {}
					for ci, c in ipairs(colsDef) do
						cells[ci] = new("TextLabel", { Position = UDim2.fromScale(xs[ci], 0), Size = UDim2.fromScale(ws[ci], 1), Text = "", TextXAlignment = alignText(c.Align) }, fr)
						pad(cells[ci], 6, 0, 6, 0)
					end
					local line = { Frame = fr, Cells = cells }
					lines[i] = line
					fr.MouseEnter:Connect(function() if line.Row and line.Row ~= selected then fr.BackgroundTransparency = 0.55 end end)
					fr.MouseLeave:Connect(function() if line.Row ~= selected then fr.BackgroundTransparency = 1 end end)
					fr.MouseButton1Click:Connect(function()
						if not line.Row then return end
						selected = line.Row
						render()
						if o.OnSelect then task.spawn(o.OnSelect, selected) end
					end)
				end

				local pager = new("Frame", { Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, LayoutOrder = 3 }, f)
				local function pbtn(txt, right)
					local b = new("TextButton", {
						AnchorPoint = Vector2.new(right and 1 or 0, 0), Position = UDim2.fromScale(right and 1 or 0, 0),
						Size = UDim2.new(0.27, 0, 1, 0), Text = txt, TextXAlignment = Enum.TextXAlignment.Center,
					}, pager)
					bg(b, "Control"); bind(b, "TextColor3", "Text"); corner(b, 5); stroke(b, "Border"); hoverable(b)
					return b
				end
				local prev, nxt = pbtn("<", false), pbtn(">", true)
				local pageLbl = label(pager, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, Text = "" }, "DimText")
				local function pages() return math.max(1, math.ceil(#view / pageSize)) end
				prev.MouseButton1Click:Connect(function() page = math.max(1, page - 1); render() end)
				nxt.MouseButton1Click:Connect(function() page = math.min(pages(), page + 1); render() end)

				function render()
					page = math.clamp(page, 1, pages())
					for i = 1, pageSize do
						local r = view[(page - 1) * pageSize + i]
						local line = lines[i]
						if r then
							line.Frame.Visible = true
							line.Row = r
							for ci = 1, #colsDef do
								local text, color = fmt(ci, r[ci], r)
								line.Cells[ci].Text = tostring(text)
								line.Cells[ci].TextColor3 = color or Theme.Text
							end
							line.Frame.BackgroundColor3 = Theme.Control
							line.Frame.BackgroundTransparency = (r == selected) and 0 or 1
						else
							line.Frame.Visible = false
							line.Row = nil
						end
					end
					for i, h in ipairs(heads) do
						local active = sortCol == i
						h.Holder.Visible = active
						h.Arrow.Rotation = sortAsc and 180 or 0
						h.Arrow[h.Prop] = Theme.Text
						h.Label.TextColor3 = active and Theme.Text or Theme.FaintText
					end
					pageLbl.Text = string.format("Page %d / %d", page, pages())
				end

				function obj:SetRows(rows)
					obj.Rows = rows or {}
					selected = nil
					resort()
				end
				function obj:GetSelected() return selected end
				function obj:SetPage(n) page = n; render() end
				function obj:Sort(col, asc) sortCol = col; sortAsc = asc == true; resort() end
				function obj:Count() return #obj.Rows end

				onTheme(render)
				resort()
				return obj
			end

			return Section
		end

		function Tab:AddSection(s) return addSection(Default, s) end

		---------------------------------------------------------- sub tabs (pill buttons inside a tab)
		function Tab:AddSubTab(st)
			subBar.Visible = true
			wrap0.Visible = false
			local Sub = { Name = st.Name or "Sub", Icon = st.Icon }
			local sbtn = new("TextButton", { Size = UDim2.fromOffset(0, 32), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = #Tab.Subs + 1 }, subBar)
			corner(sbtn, 6); pad(sbtn, 11, 0, 13, 0)
			local sl = list(sbtn, 7, Enum.FillDirection.Horizontal)
			sl.VerticalAlignment = Enum.VerticalAlignment.Center
			local ih = new("Frame", { Size = UDim2.fromOffset(16, 16), BackgroundTransparency = 1, LayoutOrder = 1 }, sbtn)
			local sic, sip = makeIcon(st.Icon, ih, 15)
			local stxt = boldify(new("TextLabel", { Size = UDim2.fromOffset(0, 32), AutomaticSize = Enum.AutomaticSize.X, Text = Sub.Name, TextSize = 13, LayoutOrder = 2 }, sbtn))

			local wrap, container = newPane(holder)
			wrap.LayoutOrder = 3
			wrap.Visible = false
			Sub.Wrap = wrap
			table.insert(Tab.Subs, Sub)

			function Sub.Refresh()
				local sel = Tab.ActiveSub == Sub
				sbtn.BackgroundColor3 = Theme.Control
				sbtn.BackgroundTransparency = sel and 0 or 1
				sic[sip] = sel and Theme.Accent or Theme.DimText
				stxt.TextColor3 = sel and Theme.Text or Theme.DimText
			end
			onTheme(Sub.Refresh)
			sbtn.MouseButton1Click:Connect(function() Tab:SelectSub(Sub) end)
			function Sub:AddSection(s) return addSection(container, s) end

			if #Tab.Subs == 1 then Tab:SelectSub(Sub) end
			return Sub
		end

		function Tab:SelectSub(sub)
			Tab.ActiveSub = sub
			for _, s in ipairs(Tab.Subs) do
				s.Wrap.Visible = (s == sub)
				s.Refresh()
			end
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
		bg(scroll, "Control"); corner(scroll, 5); stroke(scroll, "Border"); list(scroll, 2); pad(scroll, 4, 4, 4, 4)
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
			{ Name = "Create", Callback = function() write(nameBox.Value) end },
			{ Name = "Delete", Callback = function() if selected and isfile(path(selected)) then delfile(path(selected)); selected = nil; refresh() end end },
		})
		section:AddButtonRow({
			{ Name = "Load", Callback = function() load(selected) end },
			{ Name = "Save", Callback = function() write(selected) end },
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
		---------------------------------------------------------- Themes tab
		local themes = Window:AddTab({ Name = "Themes", Icon = "palette" })
		local pickers = {}
		local selectedPreset = "Azure"
		local cards = {}
		local function refreshCards()
			for name, c in pairs(cards) do c.SetSelected(name == selectedPreset) end
		end
		local function setTheme(tbl, name)
			for k, v in pairs(tbl) do Theme[k] = v end
			for k, p in pairs(pickers) do p:Set(Theme[k], true) end
			selectedPreset = name
			applyTheme()
			refreshCards()
		end

		local defaultsTab = themes:AddSubTab({ Name = "Defaults", Icon = "layout-grid" })
		local customTab = themes:AddSubTab({ Name = "Custom", Icon = "sliders-horizontal" })

		local pre = defaultsTab:AddSection({ Name = "Presets", Icon = "layers", Full = true, NoCollapse = true })
		local grid = pre:AddContainer("presets")
		new("UIGridLayout", {
			CellPadding = UDim2.fromOffset(8, 8), CellSize = UDim2.new(1 / 3, -16 / 3, 0, 144),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, grid)

		local themeDir = folder .. "/themes"
		local function saveThemeFile(name, colors)
			if not canFS then return end
			pcall(function()
				if not isfolder(folder) then makefolder(folder) end
				if not isfolder(themeDir) then makefolder(themeDir) end
				local d = {}
				for _, k in ipairs(ThemeKeys) do d[k] = encodeValue(colors[k]) end
				writefile(themeDir .. "/" .. name .. ".json", HttpService:JSONEncode(d))
			end)
		end

		local order = 0
		local function makeCard(name, p, deletable)
			order += 1
			local card = new("TextButton", { LayoutOrder = order }, grid)
			bg(card, "Control"); corner(card, 7)
			local st = new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1 }, card)
			local pvHolder = new("Frame", { Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 0, 100), BackgroundTransparency = 1 }, card)
			buildPreview(pvHolder, p)
			boldify(label(card, { Position = UDim2.fromOffset(10, 112), Size = UDim2.new(1, -70, 0, 26), Text = name, TextSize = 14 }, "Text"))
			for i, key in ipairs({ "Accent", "Section", "Text" }) do
				local dot = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10 - (3 - i) * 16, 0, 125), Size = UDim2.fromOffset(11, 11), BackgroundColor3 = p[key] }, card)
				corner(dot, 6)
				new("UIStroke", { Color = Color3.fromRGB(70, 70, 75), Thickness = 1 }, dot)
			end
			local selected = false
			local function paintStroke() st.Color = selected and Theme.Accent or Theme.Border end
			onTheme(paintStroke)
			cards[name] = { Frame = card, SetSelected = function(v) selected = v; paintStroke() end }
			card.MouseButton1Click:Connect(function() setTheme(p, name) end)
			if deletable then
				local x = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 10), Size = UDim2.fromOffset(20, 20), ZIndex = 5 }, card)
				bg(x, "Window"); corner(x, 10)
				local xi, xp = makeIcon("x", x, 12)
				xi.ZIndex = 6
				bind(xi, xp, "DimText")
				x.MouseButton1Click:Connect(function()
					if canFS then pcall(function() delfile(themeDir .. "/" .. name .. ".json") end) end
					card:Destroy()
					cards[name] = nil
					if selectedPreset == name then selectedPreset = nil end
				end)
			end
			return card
		end

		for _, name in ipairs(PresetOrder) do makeCard(name, Presets[name], false) end

		-- saved custom themes (shared with the Theme Configs list)
		if canFS then
			pcall(function()
				if isfolder(themeDir) then
					for _, n in ipairs(listConfigs(themeDir)) do
						local ok, data = pcall(function() return HttpService:JSONDecode(readfile(themeDir .. "/" .. n .. ".json")) end)
						if ok and type(data) == "table" then
							local colors = table.clone(Presets.Azure)
							for _, k in ipairs(ThemeKeys) do if data[k] then colors[k] = decodeValue(data[k]) end end
							makeCard(n, colors, true)
						end
					end
				end
			end)
		end

		-- "New Theme" card
		local newCard = new("TextButton", { LayoutOrder = 10000 }, grid)
		bg(newCard, "Control"); corner(newCard, 7); stroke(newCard, "Border")
		local circle = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 30), Size = UDim2.fromOffset(38, 38), BackgroundTransparency = 1 }, newCard)
		corner(circle, 19); stroke(circle, "Accent")
		local plus, plusProp = makeIcon("plus", circle, 18)
		bind(plus, plusProp, "Accent")
		boldify(label(newCard, { Position = UDim2.new(0, 0, 0, 82), Size = UDim2.new(1, 0, 0, 20), Text = "New Theme", TextSize = 14, TextXAlignment = Enum.TextXAlignment.Center }, "DimText"))
		label(newCard, { Position = UDim2.new(0, 0, 0, 102), Size = UDim2.new(1, 0, 0, 16), Text = "Save your current colours", TextSize = 12, TextXAlignment = Enum.TextXAlignment.Center }, "FaintText")
		newCard.MouseButton1Click:Connect(function()
			local i = 1
			while cards["Custom " .. i] do i += 1 end
			local name = "Custom " .. i
			local colors = {}
			for _, k in ipairs(ThemeKeys) do colors[k] = Theme[k] end
			saveThemeFile(name, colors)
			makeCard(name, colors, true)
			selectedPreset = name
			refreshCards()
			Window:Notify({ Title = "Theme saved", Content = name, Type = "success", Duration = 2.5 })
		end)
		refreshCards()

		local custom = customTab:AddSection({ Name = "Theme", Icon = "palette", Side = "Left" })
		for _, key in ipairs(ThemeKeys) do
			pickers[key] = custom:AddColorPicker({ Name = key, NoFlag = true, Default = Theme[key], Callback = function(c)
				Theme[key] = c
				selectedPreset = nil
				applyTheme()
				refreshCards()
			end })
		end
		custom:AddButton({ Name = "Reset Theme", Callback = function() setTheme(Presets.Azure, "Azure") end })
		local tcfg = customTab:AddSection({ Name = "Theme Configs", Icon = "save", Side = "Right" })
		buildManager(tcfg, "themes", function()
			local d = {}
			for _, k in ipairs(ThemeKeys) do d[k] = encodeValue(Theme[k]) end
			return d
		end, function(data)
			local t = {}
			for _, k in ipairs(ThemeKeys) do if data[k] then t[k] = decodeValue(data[k]) end end
			setTheme(t, nil)
		end)

		---------------------------------------------------------- Settings tab
		local settings = Window:AddTab({ Name = "Settings", Icon = "settings" })
		local cfg = settings:AddSection({ Name = "Configs", Icon = "folder", Side = "Left" })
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
		local menu = settings:AddSection({ Name = "Menu", Icon = "settings", Side = "Right" })
		menu:AddKeybind({ Name = "Menu Key", Flag = "MenuKey", Default = Window.MenuKey, NoList = true, Changed = function(k) if k ~= Enum.KeyCode.Unknown then Window.MenuKey = k end end })
		menu:AddToggle({ Name = "Watermark", Flag = "Watermark", Callback = function(v) Window:SetWatermark(v) end })
		menu:AddToggle({ Name = "Keybind List", Flag = "KeybindList", Callback = function(v) Window:SetKeybindList(v) end })
		menu:AddToggle({ Name = "Toggle Button", Flag = "ToggleButton", Callback = function(v) Window:SetToggleButton(v) end })
		menu:AddDropdown({ Name = "Font", Flag = "Font", Options = FontOrder, Default = "Inter", Callback = function(v) Window:SetFont(v) end })
		menu:AddSlider({ Name = "Scale", Flag = "Scale", Min = 60, Max = 140, Default = 100, Increment = 5, Suffix = "%", Callback = function(v) Window:SetScale(v) end })
		menu:AddButton({ Name = "Unload", Callback = function() Window:Unload() end })
	end

	return Window
end

return Lib
