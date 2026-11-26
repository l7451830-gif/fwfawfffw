--[[
    BBC HUB - loader

    Paste this whole file into your executor and run it.

    There is nothing to install and nothing to configure: the window opens,
    asks for a key, and closes when the key is accepted. The one thing worth
    changing is CONFIG.Endpoint, near the bottom of this file. Empty means
    offline mode - every key of at least 8 characters is accepted. Set it to
    your own URL and the window posts the key there instead.

    What is in the file:

      1. the 19 UI modules, recovered from the protected script
      2. the runtime the bytecode used to provide (context, provider, tooltip)
      3. CONFIG and the entry point

    See output/ui/ for one file per module, and output/ui.lua for the same
    modules as a library with no entry point.

    19 modules, 9266 lines.
]]


-- The modules were written against hoisted stdlib names. One survives here.
local table_pack = table.pack

-- --------------------------------------------------------------------------
-- ThreadIdentity
-- thread identity, task helpers, profiler hooks
-- --------------------------------------------------------------------------
local function buildThreadIdentity(VM)
	local l = 8
	local F = getfenv()
	local function z(T)
		local a = F[T]
		return type(a) == "function" and a or nil
	end
	local F, T =
		z("setthreadidentity") or z("setidentity") or z("set_thread_identity"), {}
	T.Supported = F ~= nil
	T.Profiler = nil
	T.Elevate = function(z)
		if not F then
			return false
		end
		local a = T.Profiler
		if
			(if a then not a.Enabled else not a)
			or not a.Available
			or not a.Detailed
		then
			return (pcall(F, z or l))
		end
		local R, c = a.Begin("BBC:Thread.Elevate")
		local H = pcall(F, z or l)
		a.End(R, c)
		return H
	end
	T.Profile = function(l, F)
		local z, a
		local function R(...)
			local c = T.Profiler
			if c then
				if c.Enabled then
					if not c.Available then
						return F(...)
					end
				else
					return F(...)
				end
			else
				return F(...)
			end
			if c ~= z then
				z = c
				a = c.Wrap(l, F)
			end
			c = a
			return c(...)
		end
		return R
	end
	T.Wrap = function(l, F)
		local function z(...)
			T.Elevate()
			l(...)
		end
		return T.Profile(F or "BBC:UI:Event", z)
	end
	T.Spawn = function(l, ...)
		return task.spawn(T.Wrap(l, "BBC:UI:Spawn"), ...)
	end
	T.Defer = function(l, ...)
		return task.defer(T.Wrap(l, "BBC:UI:Deferred"), ...)
	end
	T.Delay = function(l, F, ...)
		return task.delay(l, T.Wrap(F, "BBC:UI:Timer"), ...)
	end
	T.Yield = function(l, ...)
		local F = T.Profiler
		if F then
			return F.Yield(l, ...)
		end
		return l(...)
	end
	T.Wait = function(l)
		return T.Yield(l.Wait, l)
	end
	return T
end

-- --------------------------------------------------------------------------
-- Profiler
-- coroutine-aware debug.profilebegin wrapper
-- --------------------------------------------------------------------------
local function buildProfiler(VM)
	local l = { Enabled = false }
	l.Available = type(debug.profilebegin) == "function"
		and type(debug.profileend) == "function"
	l.Runtime = nil
	l.PoolLimit = 32
	l._pending = false
	l._depth = 0
	l._commitQueued = false
	local F, z = setmetatable, { __mode = "k" }
	local T, a, R, c = F({}, z), {}, setmetatable, { __mode = "k" }
	local F, z = R({}, c), false
	local function R()
		z = false
		for c, H in pairs(F) do
			H.Active = false
			F[c] = nil
		end
	end
	l.BeginNative = function(c)
		local H = coroutine.running()
		local M = F[H]
		if if M then not M.Active else not M then
			M = { Active = true }
			F[H] = M
			if not z then
				z = true
				task.defer(R)
			end
		else
		end
		debug.profilebegin(c)
		return M
	end
	l.EndNative = function(z)
		if z then
			if z.Active then
				if F[coroutine.running()] == z then
					debug.profileend()
				end
			end
		end
	end
	l.InvalidateNative = function()
		local z = F[coroutine.running()]
		if z then
			z.Active = false
		end
	end
	l.Begin = function(F)
		if l.Runtime then
			return l.Runtime.Begin(F)
		end
		if l.Enabled then
			if not l.Available then
				return nil
			end
		else
			return nil
		end
		local z = coroutine.running()
		local R = T[z]
		if R then
		else
			R = a[#a]
			if R then
				a[#a] = nil
			else
				R = { Labels = {}, NativeScopes = {}, Depth = 0, Paused = 0 }
			end
			T[z] = R
		end
		R.Depth = R.Depth + 1
		R.Labels[R.Depth] = F
		l._depth = l._depth + 1
		if R.Paused == 0 then
			R.NativeScopes[R.Depth] = l.BeginNative(F)
		end
		return R, R.Depth
	end
	l.End = function(F, z)
		if l.Runtime then
			return l.Runtime.End(F, z)
		end
		local R = coroutine.running()
		F = F or T[R]
		if F then
			if F ~= T[R] then
				return
			elseif F.Depth == 0 then
				return
			end
		else
			return
		end
		R = z or F.Depth
		while F.Depth >= R and F.Depth > 0 do
			if F.Paused == 0 then
				l.EndNative(F.NativeScopes[F.Depth])
			end
			F.NativeScopes[F.Depth] = nil
			F.Labels[F.Depth] = nil
			F.Depth = F.Depth - 1
			l._depth = l._depth - 1
		end
		if F.Depth == 0 then
			if F.Paused == 0 then
				T[coroutine.running()] = nil
				if #a < l.PoolLimit then
					a[#a + 1] = F
				end
			end
		end
		if l._depth == 0 then
			l.Commit()
		end
	end
	local function F(z, a, R, ...)
		if not R then
			l.InvalidateNative()
		end
		l.End(z, a)
		if not R then
			error(..., 0)
		end
		return ...
	end
	l.Call = function(z, a, ...)
		if l.Runtime then
			return l.Runtime.Call(z, a, ...)
		end
		if l.Enabled then
			if not l.Available then
				return a(...)
			end
		else
			return a(...)
		end
		local R, c = l.Begin(z)
		return F(R, c, pcall(a, ...))
	end
	l.Wrap = function(F, z)
		return function(...)
			return l.Call(F, z, ...)
		end
	end
	local function F(z, a, ...)
		z.Paused = z.Paused - 1
		if a and z.Paused == 0 and l.Enabled then
			for R = 1, z.Depth, 1 do
				z.NativeScopes[R] = l.BeginNative(z.Labels[R])
			end
		end
		if not a then
			error(..., 0)
		end
		return ...
	end
	l.Yield = function(z, ...)
		if l.Runtime then
			return l.Runtime.Yield(z, ...)
		end
		local a = T[coroutine.running()]
		if a then
			if a.Depth == 0 then
				return z(...)
			end
		else
			return z(...)
		end
		if a.Paused == 0 then
			for T = a.Depth, 1, -1 do
				l.EndNative(a.NativeScopes[T])
				a.NativeScopes[T] = nil
			end
		end
		a.Paused = a.Paused + 1
		return F(a, pcall(z, ...))
	end
	l.SetEnabled = function(F)
		if l.Runtime then
			if l.Runtime.SetEnabled then
				l.Runtime.SetEnabled(F)
			else
				l.Runtime.Enabled = F == true
			end
			return
		end
		l._pending = F == true
		if l._pending == l.Enabled then
			return
		elseif l._commitQueued then
			return
		end
		l._commitQueued = true
		task.defer(function()
			l._commitQueued = false
			l.Commit()
		end)
	end
	l.IsEnabled = function()
		if l.Runtime then
			if l.Runtime.IsEnabled then
				return l.Runtime.IsEnabled()
			end
			return l.Runtime.Enabled == true
		end
		return l._pending
	end
	l.Commit = function()
		if l._pending ~= l.Enabled then
			if l._depth == 0 then
				l.Enabled = l._pending
			end
		end
	end
	return l
end

-- --------------------------------------------------------------------------
-- TypeCoercion
-- Color3 / Vector / UDim coercion
-- --------------------------------------------------------------------------
local function buildTypeCoercion(VM)
	local l, F = {}, "__BBCLibType"
	l.ToColor3 = function(z)
		if typeof(z) == "Color3" then
			return z
		end
		if type(z) ~= "table" then
			return nil
		elseif z[F] ~= nil then
			if z[F] ~= "Color3" then
				return nil
			end
		end
		local T, a, R, c = z.H ~= nil or z.S ~= nil or z.V ~= nil
		if T then
			a, R = tonumber(z.H), tonumber(z.S)
			c = tonumber(z.V)
		else
			a, R = tonumber(z.R or z.r or z[1]), tonumber(z.G or z.g or z[2])
			c = tonumber(z.B or z.b or z[3])
		end
		if a then
			if R then
				if not c then
					return nil
				end
			else
				return nil
			end
		else
			return nil
		end
		z = { a, R, c }
		for H, H in z, nil, nil do
			if H ~= H then
				return nil
			elseif H < 0 then
				return nil
			elseif H == 1 / 0 then
				return nil
			end
		end
		z = math.max(a, R, c)
		if T then
			if z > 1 then
				return nil
			end
			return Color3.fromHSV(a, R, c)
		end
		if z > 255 then
			return nil
		end
		return z > 1 and Color3.fromRGB(a, R, c) or Color3.new(a, R, c)
	end
	local function z(T, a)
		local R = typeof(T)
		if R == "Color3" then
			return { [F] = "Color3", R = T.R, G = T.G, B = T.B }
		elseif R == "Vector2" then
			return { [F] = "Vector2", X = T.X, Y = T.Y }
		elseif R == "Vector3" then
			return { [F] = "Vector3", X = T.X, Y = T.Y, Z = T.Z }
		elseif R == "UDim" then
			return { [F] = "UDim", Scale = T.Scale, Offset = T.Offset }
		elseif R == "UDim2" then
			return {
				[F] = "UDim2",
				XScale = T.X.Scale,
				XOffset = T.X.Offset,
				YScale = T.Y.Scale,
				YOffset = T.Y.Offset,
			}
		elseif R == "EnumItem" then
			return {
				[F] = "EnumItem",
				EnumType = tostring(T.EnumType):gsub("^Enum%.", ""),
				Name = T.Name,
			}
		elseif R == "CFrame" then
			return { [F] = "CFrame", Components = { T:GetComponents() } }
		elseif R == "table" then
			if a[T] then
				error("Cannot serialize a cyclic table")
			end
			a[T] = true
			local c = {}
			for H, M in pairs(T) do
				c[H] = z(M, a)
			end
			a[T] = nil
			return c
		elseif R == "string" then
			return T
		elseif R == "number" then
			return T
		elseif R == "boolean" then
			return T
		elseif T == nil then
			return T
		end
		error(string.format("Unsupported config value type: %s", tostring(R)))
	end
	local function T(a)
		if type(a) ~= "table" then
			return a
		end
		local R = a[F]
		if type(R) == "string" then
			local F, c = pcall(function()
				if R == "Color3" then
					return Color3.new(a.R, a.G, a.B)
				elseif R == "Vector2" then
					return Vector2.new(a.X, a.Y)
				elseif R == "Vector3" then
					return Vector3.new(a.X, a.Y, a.Z)
				elseif R == "UDim" then
					return UDim.new(a.Scale, a.Offset)
				elseif R == "UDim2" then
					return UDim2.new(
						a.XScale or a.XS,
						a.XOffset or a.XO,
						a.YScale or a.YS,
						a.YOffset or a.YO
					)
				elseif R == "EnumItem" then
					local H = a.EnumType or tostring(a.Enum):match("^Enum%.(.+)$")
					local M = H and Enum[H]
					return M and M[a.Name] or nil
				elseif R == "CFrame" then
					return CFrame.new(table.unpack(a.Components))
				end
				return nil
			end)
			if F then
				if c ~= nil then
					return c
				end
			end
		end
		local F = {}
		for R, c in pairs(a) do
			F[R] = T(c)
		end
		return F
	end
	l.Encode = function(F)
		return z(F, {})
	end
	l.Decode = function(F)
		return T(F)
	end
	return l
end

-- --------------------------------------------------------------------------
-- CleanupRegistry
-- Maid: collects connections, threads, instances
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
-- --------------------------------------------------------------------------
local function buildCleanupRegistry(VM, ctx)
	local l, z = ctx.ThreadIdentity, {}
	z.__index = z
	z.new = function()
		return setmetatable({ _tasks = {}, _destroyed = false }, z)
	end
	local function F(T)
		local a = typeof(T)
		if a == "RBXScriptConnection" then
			T:Disconnect()
		elseif a == "Instance" then
			T:Destroy()
		elseif a == "thread" then
			task.cancel(T)
		elseif type(T) == "function" then
			T()
		elseif type(T) == "table" then
			if type(T.Destroy) == "function" then
				T:Destroy()
			elseif type(T.Disconnect) == "function" then
				T:Disconnect()
			end
		end
	end
	z.Give = function(T, a)
		if a == nil then
			return nil
		end
		if T._destroyed then
			l.Elevate()
			F(a)
			return a
		end
		table.insert(T._tasks, a)
		return a
	end
	z.Remove = function(T, a)
		local R = table.find(T._tasks, a)
		if R then
			table.remove(T._tasks, R)
		end
	end
	z.Clean = function(T)
		l.Elevate()
		for a = #T._tasks, 1, -1 do
			local R = T._tasks[a]
			T._tasks[a] = nil
			local T, a = pcall(F, R)
			if not T then
				warn("BBC Library cleanup failed:", a)
			end
		end
	end
	z.Destroy = function(F)
		if F._destroyed then
			return
		end
		F._destroyed = true
		F:Clean()
	end
	z.Clean = l.Profile("BBC:UI:Cleanup", z.Clean)
	return z
end

-- --------------------------------------------------------------------------
-- ThemeDefaults
-- built-in theme palettes
-- --------------------------------------------------------------------------
local function buildThemeDefaults(VM)
	return {
		Default = {
			Transparency = 0,
			Main = Color3.fromRGB(0, 0, 0),
			Second = Color3.fromRGB(255, 144, 0),
			Accent = Color3.fromRGB(255, 255, 255),
			Text = Color3.fromRGB(255, 255, 255),
			SecondText = Color3.fromRGB(120, 120, 120),
			Stroke = Color3.fromRGB(40, 40, 40),
			HoverStroke = Color3.fromRGB(255, 255, 255),
			BackgroundSection = Color3.fromRGB(15, 15, 15),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Monochrome = {
			Transparency = 0,
			Main = Color3.fromRGB(0, 0, 0),
			Second = Color3.fromRGB(255, 255, 255),
			Accent = Color3.fromRGB(255, 255, 255),
			Text = Color3.fromRGB(255, 255, 255),
			SecondText = Color3.fromRGB(145, 145, 145),
			Stroke = Color3.fromRGB(45, 45, 45),
			HoverStroke = Color3.fromRGB(255, 255, 255),
			BackgroundSection = Color3.fromRGB(12, 12, 12),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Dark = {
			Transparency = 0,
			Main = Color3.fromRGB(20, 20, 20),
			Second = Color3.fromRGB(100, 130, 255),
			Accent = Color3.fromRGB(255, 255, 255),
			Text = Color3.fromRGB(245, 245, 245),
			SecondText = Color3.fromRGB(160, 160, 160),
			Stroke = Color3.fromRGB(50, 50, 50),
			HoverStroke = Color3.fromRGB(100, 130, 255),
			BackgroundSection = Color3.fromRGB(30, 30, 30),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Light = {
			Transparency = 0,
			Main = Color3.fromRGB(245, 245, 245),
			Second = Color3.fromRGB(0, 120, 255),
			Accent = Color3.fromRGB(0, 0, 0),
			Text = Color3.fromRGB(20, 20, 20),
			SecondText = Color3.fromRGB(90, 90, 90),
			Stroke = Color3.fromRGB(210, 210, 210),
			HoverStroke = Color3.fromRGB(150, 150, 150),
			BackgroundSection = Color3.fromRGB(255, 255, 255),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Ocean = {
			Transparency = 0,
			Main = Color3.fromRGB(15, 25, 40),
			Second = Color3.fromRGB(0, 170, 255),
			Accent = Color3.fromRGB(255, 255, 255),
			Text = Color3.fromRGB(240, 248, 255),
			SecondText = Color3.fromRGB(130, 160, 200),
			Stroke = Color3.fromRGB(30, 50, 80),
			HoverStroke = Color3.fromRGB(0, 170, 255),
			BackgroundSection = Color3.fromRGB(20, 35, 60),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Amber = {
			Transparency = 0,
			Main = Color3.fromRGB(18, 14, 6),
			Second = Color3.fromRGB(255, 190, 36),
			Accent = Color3.fromRGB(255, 255, 255),
			Text = Color3.fromRGB(255, 246, 228),
			SecondText = Color3.fromRGB(158, 140, 104),
			Stroke = Color3.fromRGB(56, 44, 18),
			HoverStroke = Color3.fromRGB(255, 190, 36),
			BackgroundSection = Color3.fromRGB(29, 23, 10),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Halloween = {
			Transparency = 0,
			Main = Color3.fromRGB(19, 12, 23),
			Second = Color3.fromRGB(255, 126, 32),
			Accent = Color3.fromRGB(255, 223, 182),
			Text = Color3.fromRGB(255, 243, 228),
			SecondText = Color3.fromRGB(173, 143, 124),
			Stroke = Color3.fromRGB(67, 39, 36),
			HoverStroke = Color3.fromRGB(255, 159, 65),
			BackgroundSection = Color3.fromRGB(31, 20, 32),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
			Icon = "rbxassetid://126078925184812",
			CornerDecoration = "rbxassetid://80036402451052",
		},
		Crimson = {
			Transparency = 0,
			Main = Color3.fromRGB(19, 8, 10),
			Second = Color3.fromRGB(240, 62, 78),
			Accent = Color3.fromRGB(255, 255, 255),
			Text = Color3.fromRGB(255, 237, 239),
			SecondText = Color3.fromRGB(162, 116, 122),
			Stroke = Color3.fromRGB(58, 24, 30),
			HoverStroke = Color3.fromRGB(240, 62, 78),
			BackgroundSection = Color3.fromRGB(31, 14, 18),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Citrus = {
			Transparency = 0,
			Main = Color3.fromRGB(17, 17, 6),
			Second = Color3.fromRGB(246, 232, 64),
			Accent = Color3.fromRGB(255, 255, 255),
			Text = Color3.fromRGB(252, 252, 232),
			SecondText = Color3.fromRGB(152, 150, 106),
			Stroke = Color3.fromRGB(54, 52, 18),
			BackgroundSection = Color3.fromRGB(28, 27, 10),
			HoverStroke = Color3.fromRGB(246, 232, 64),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Rose = {
			Transparency = 0,
			Main = Color3.fromRGB(20, 9, 16),
			Second = Color3.fromRGB(255, 96, 172),
			Accent = Color3.fromRGB(255, 255, 255),
			Text = Color3.fromRGB(255, 238, 247),
			SecondText = Color3.fromRGB(168, 120, 145),
			Stroke = Color3.fromRGB(62, 26, 46),
			HoverStroke = Color3.fromRGB(255, 96, 172),
			BackgroundSection = Color3.fromRGB(33, 15, 26),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Forest = {
			Transparency = 0,
			Main = Color3.fromRGB(7, 18, 13),
			Second = Color3.fromRGB(54, 211, 118),
			Accent = Color3.fromRGB(234, 255, 243),
			Text = Color3.fromRGB(235, 250, 241),
			SecondText = Color3.fromRGB(118, 158, 136),
			Stroke = Color3.fromRGB(24, 58, 40),
			HoverStroke = Color3.fromRGB(54, 211, 118),
			BackgroundSection = Color3.fromRGB(12, 31, 21),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
		Amethyst = {
			Transparency = 0,
			Main = Color3.fromRGB(15, 9, 24),
			Second = Color3.fromRGB(164, 102, 255),
			Accent = Color3.fromRGB(250, 242, 255),
			Text = Color3.fromRGB(247, 239, 255),
			SecondText = Color3.fromRGB(150, 126, 174),
			Stroke = Color3.fromRGB(48, 30, 70),
			HoverStroke = Color3.fromRGB(164, 102, 255),
			BackgroundSection = Color3.fromRGB(25, 15, 38),
			FontFace = Font.fromName("Arimo", Enum.FontWeight.SemiBold),
		},
	}
end

-- --------------------------------------------------------------------------
-- LocaleEN
-- English strings
-- --------------------------------------------------------------------------
local function buildLocaleEN(VM)
	return {
		Logo = "Logo",
		["Choose an animated cube or the BBC HUB logo."] = "Choose an animated cube or the BBC HUB logo.",
		["Add an outline around the text."] = "Add an outline around the text.",
		["Text Position"] = "Text Position",
		["Top Outside"] = "Top Outside",
		["Bottom Outside"] = "Bottom Outside",
		["Left Outside"] = "Left Outside",
		["Right Outside"] = "Right Outside",
		["Left Inside"] = "Left Inside",
		["Right Inside"] = "Right Inside",
		["Vertical Alignment"] = "Vertical Alignment",
		["Align this text to the top, middle or bottom of the box."] = "Align this text to the top, middle or bottom of the box.",
		["Place the text inside or outside the box."] = "Place the text inside or outside the box.",
		["Animation Mode"] = "Animation Mode",
		["Use a different color when hidden."] = "Use a different color when hidden.",
		["Show an outline around the bar."] = "Show an outline around the bar.",
		["Preview visible and hidden colors."] = "Preview visible and hidden colors.",
		Cube = "Cube",
		["Logo Style"] = "Logo Style",
		Classic = "Classic",
		["Choose the classic logo or a cube beside BBC HUB."] = "Choose the classic logo or a cube beside BBC HUB.",
		["Show the animated cube."] = "Show the animated cube.",
		["Static Borders"] = "Static Borders",
		["Use the selected border color without gradients or animation."] = "Use the selected border color without gradients or animation.",
		Curve = "Curve",
		Progress = "Progress",
		Response = "Response",
		Preview = "Preview",
		Soft = "Soft",
		Fast = "Fast",
		["S-Curve"] = "S-Curve",
		["Drag the points to shape the curve."] = "Drag the points to shape the curve.",
		["Config Name"] = "Config Name",
		["Select Config"] = "Select Config",
		["Save Config"] = "Save Config",
		["Load Config"] = "Load Config",
		["Delete Config"] = "Delete Config",
		["Reset Values"] = "Reset Values",
		["Reset Keybinds"] = "Reset Keybinds",
		["Overwrite Config"] = "Overwrite Config",
		["Replace Saved Settings?"] = "Replace Saved Settings?",
		["Replace Current Settings?"] = "Replace Current Settings?",
		["Delete This Config?"] = "Delete This Config?",
		["Restore Default Settings?"] = "Restore Default Settings?",
		["Clear All Keybinds?"] = "Clear All Keybinds?",
		Apply = "Apply",
		Cancel = "Cancel",
		Save = "Save",
		Load = "Load",
		Delete = "Delete",
		Reset = "Reset",
		["Default Settings Restored"] = "Default Settings Restored",
		["Keybinds Cleared"] = "Keybinds Cleared",
		["No Configs Found"] = "No Configs Found",
		Background = "Background",
		["Background Fade"] = "Background Fade",
		Display = "Display",
		["Adjust background transparency."] = "Adjust background transparency.",
		["Interactive Background"] = "Interactive Background",
		["Show an interactive pattern behind the main window controls."] = "Show an interactive pattern behind the main window controls.",
		Pattern = "Pattern",
		Hexagons = "Hexagons",
		Squares = "Squares",
		Triangles = "Triangles",
		["Cell Size"] = "Cell Size",
		["Dot Size"] = "Dot Size",
		["Line Width"] = "Line Width",
		Opacity = "Opacity",
		["Hover Radius"] = "Hover Radius",
		Strength = "Strength",
		["Wave Speed"] = "Wave Speed",
		Drift = "Drift",
		["Cursor Links"] = "Cursor Links",
		["Click Waves"] = "Click Waves",
		["Custom Color"] = "Custom Color",
		["Use your own background color instead of the theme color."] = "Use your own background color instead of the theme color.",
		["Choose the color used when Custom Color is enabled."] = "Choose the color used when Custom Color is enabled.",
		["Set background opacity: 0% hides it, 100% makes the grid solid."] = "Set background opacity: 0% hides it, 100% makes the grid solid.",
		["Choose hexagons, squares or triangles."] = "Choose hexagons, squares or triangles.",
		["Change grid spacing. Larger cells show fewer shapes."] = "Change grid spacing. Larger cells show fewer shapes.",
		["Change dot diameter. Set 0 to hide the dots."] = "Change dot diameter. Set 0 to hide the dots.",
		["Change the thickness of grid lines and cursor links."] = "Change the thickness of grid lines and cursor links.",
		["Change how far the background reacts to the cursor."] = "Change how far the background reacts to the cursor.",
		["Change how strongly the cursor pushes the grid."] = "Change how strongly the cursor pushes the grid.",
		["Change how fast click waves travel."] = "Change how fast click waves travel.",
		["Let the grid slowly move across the background."] = "Let the grid slowly move across the background.",
		["Draw connections from nearby points to the cursor."] = "Draw connections from nearby points to the cursor.",
		["Send an expanding wave from each click or tap."] = "Send an expanding wave from each click or tap.",
		["Cursor Keybind"] = "Cursor Keybind",
		["Hold to unlock the cursor without opening the menu."] = "Hold to unlock the cursor without opening the menu.",
		["Free Cursor"] = "Free Cursor",
		["Show and unlock the cursor while the menu is open."] = "Show and unlock the cursor while the menu is open.",
		["The keybind menu is open. Press Next to learn its buttons."] = "The keybind menu is open. Press Next to learn its buttons.",
		["Add key assigns a keyboard key, mouse button or gamepad button. Toggle switches on/off, Hold works while pressed, and Click runs once. Assigning a key is optional for this tour."] = "Add key assigns a keyboard key, mouse button or gamepad button. Toggle switches on/off, Hold works while pressed, and Click runs once. Assigning a key is optional for this tour.",
		["Pin adds this action to the keybind list even without an assigned key. Press the highlighted pin to try it with the tutorial action."] = "Pin adds this action to the keybind list even without an assigned key. Press the highlighted pin to try it with the tutorial action.",
		["Pinned. This action can appear in the keybind list without a keyboard key. Press Next to try Run action."] = "Pinned. This action can appear in the keybind list without a keyboard key. Press Next to try Run action.",
		["Run action activates the bind once without pressing its assigned key. Press the highlighted button to run the tutorial action."] = "Run action activates the bind once without pressing its assigned key. Press the highlighted button to run the tutorial action.",
		["The action ran once. You can use Run action on a phone without assigning a keyboard key."] = "The action ran once. You can use Run action on a phone without assigning a keyboard key.",
		["Hold one spot on the highlighted row without moving your finger to open the keybind menu. To read a tooltip instead, hold and move your finger slightly."] = "Hold one spot on the highlighted row without moving your finger to open the keybind menu. To read a tooltip instead, hold and move your finger slightly.",
		["Add key assigns a key. Toggle switches on/off, Hold works while pressed, and Click runs once. Run action runs the control immediately. Pin keeps it in the keybind list even without an assigned key."] = "Add key assigns a key. Toggle switches on/off, Hold works while pressed, and Click runs once. Run action runs the control immediately. Pin keeps it in the keybind list even without an assigned key.",
		["Keybind list"] = "Keybind list",
		["Enable the highlighted KEYBIND LIST switch to show actions outside the main menu."] = "Enable the highlighted KEYBIND LIST switch to show actions outside the main menu.",
		["The keybind list is enabled. Press Next to continue."] = "The keybind list is enabled. Press Next to continue.",
		["Enable Show Unpinned to include assigned binds that are not pinned. The temporary Tutorial action has an example bind."] = "Enable Show Unpinned to include assigned binds that are not pinned. The temporary Tutorial action has an example bind.",
		["Unpinned binds are visible. Next, try the temporary action in the list."] = "Unpinned binds are visible. Next, try the temporary action in the list.",
		["Try the keybind list"] = "Try the keybind list",
		["Press Tutorial action in the keybind list. It only shows a success notification. The main menu is hidden for this step so it does not cover the list."] = "Press Tutorial action in the keybind list. It only shows a success notification. The main menu is hidden for this step so it does not cover the list.",
		["Success. You ran the test action from the keybind list. The temporary action is removed when the tour ends."] = "Success. You ran the test action from the keybind list. The temporary action is removed when the tour ends.",
		["Hold the highlighted element and move your finger slightly while keeping it on the row to read its tooltip. Holding one spot opens the keybind menu. Read the tooltip for two seconds."] = "Hold the highlighted element and move your finger slightly while keeping it on the row to read its tooltip. Holding one spot opens the keybind menu. Read the tooltip for two seconds.",
		["Tutorial action"] = "Tutorial action",
		["A temporary action used only during the tour."] = "A temporary action used only during the tour.",
		["Test action pressed successfully."] = "Test action pressed successfully.",
		["Preview Settings"] = "Preview Settings",
		["Preview Visibility"] = "Preview Visibility",
		Visible = "Visible",
		Hidden = "Hidden",
		["Preview the visible or hidden Highlight colors."] = "Preview the visible or hidden Highlight colors.",
		["Adjust the preview rig and rotation."] = "Adjust the preview rig and rotation.",
		["Visibility Origin"] = "Visibility Origin",
		Camera = "Camera",
		Head = "Head",
		["Check visibility from the camera or your head."] = "Check visibility from the camera or your head.",
		["Change On Visibility"] = "Change On Visibility",
		["Switch fill and outline colors when hidden."] = "Switch fill and outline colors when hidden.",
		["Outline Visible"] = "Outline Visible",
		["Outline Hidden"] = "Outline Hidden",
		["Skeleton Style"] = "Skeleton Style",
		Detailed = "Detailed",
		Simple = "Simple",
		["Choose the skeleton silhouette."] = "Choose the skeleton silhouette.",
		["Head Circle"] = "Head Circle",
		["Hollow Lines"] = "Hollow Lines",
		["Show the head as a circle."] = "Show the head as a circle.",
		["Draw hollow skeleton lines."] = "Draw hollow skeleton lines.",
		Skeleton = "Skeleton",
		["Preview Rig"] = "Preview Rig",
		["Choose the preview character."] = "Choose the preview character.",
		["Freeze current preview values."] = "Freeze current preview values.",
		Snow = "Snow",
		["Toggle preview snow."] = "Toggle preview snow.",
		["Done. The feature's settings are open. Close this panel or press Next to continue."] = "Done. The feature's settings are open. Close this panel or press Next to continue.",
		["Close this panel or press Next to continue."] = "Close this panel or press Next to continue.",
		["Hover over the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "Hover over the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step.",
		["Hold your finger on the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "Hold your finger on the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step.",
		["Done. You have read the tooltip and its marks. Press Next to continue."] = "Done. You have read the tooltip and its marks. Press Next to continue.",
		["Hover over the highlighted element and pause briefly to see its tooltip. Descriptions and warning marks explain the feature and its risks."] = "Hover over the highlighted element and pause briefly to see its tooltip. Descriptions and warning marks explain the feature and its risks.",
		["Keep a finger on the highlighted element briefly to see its tooltip. A longer hold opens keybind settings. Descriptions and warning marks explain the feature and its risks."] = "Keep a finger on the highlighted element briefly to see its tooltip. A longer hold opens keybind settings. Descriptions and warning marks explain the feature and its risks.",
		["Using any scripts may lead to a ban, as games actively fight their use. A moderator or anti-cheat system may ban you for conspicuous behavior and using cheats.\n\nIt is best to use the script on an alternate account.\n\nVisit our Discord server and read the game guides and menu tooltips before using features."] = "Using any scripts may lead to a ban, as games actively fight their use. A moderator or anti-cheat system may ban you for conspicuous behavior and using cheats.\n\nIt is best to use the script on an alternate account.\n\nVisit our Discord server and read the game guides and menu tooltips before using features.",
		["Tap the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "Tap the highlighted settings button to open this feature's submenu. You do not need to enable the feature.",
		["Click the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "Click the highlighted settings button to open this feature's submenu. You do not need to enable the feature.",
		["Settings are open. This panel contains options for this feature. Tap or click outside to close it; Next continues the tour."] = "Settings are open. This panel contains options for this feature. Tap or click outside to close it; Next continues the tour.",
		["Almost any control can have a keybind. Hold the empty area of this highlighted row for half a second to open its keybind menu."] = "Almost any control can have a keybind. Hold the empty area of this highlighted row for half a second to open its keybind menu.",
		["Almost any control can have a keybind. Right-click the empty area of this highlighted row to open its keybind menu."] = "Almost any control can have a keybind. Right-click the empty area of this highlighted row to open its keybind menu.",
		["You opened the keybind menu. Add key assigns a key. Toggle switches on/off; Hold works while pressed; Click runs once. Assigning a key is optional for this tour."] = "You opened the keybind menu. Add key assigns a key. Toggle switches on/off; Hold works while pressed; Click runs once. Assigning a key is optional for this tour.",
		["Tap this floating button to hide the menu, then tap it again to bring the menu back. You can drag it; Mobile Button Static locks its position."] = "Tap this floating button to hide the menu, then tap it again to bring the menu back. You can drag it; Mobile Button Static locks its position.",
		["Press the key shown below to hide the menu, then press it again to bring the menu back. Click the highlighted key field if you want to change it."] = "Press the key shown below to hide the menu, then press it again to bring the menu back. Click the highlighted key field if you want to change it.",
		["No menu key is assigned. Click the highlighted field and press a key, or continue with Next."] = "No menu key is assigned. Click the highlighted field and press a key, or continue with Next.",
		["Menu key"] = "Menu key",
		["Well done. You can now hide and reopen the menu whenever you need."] = "Well done. You can now hide and reopen the menu whenever you need.",
		["The menu is hidden. Tap the floating button again to reopen it."] = "The menu is hidden. Tap the floating button again to reopen it.",
		["The menu is hidden. Press the same menu key again to reopen it."] = "The menu is hidden. Press the same menu key again to reopen it.",
		["These are the feature's settings. Tap this gear to open or close its submenu. Tapping outside also closes it."] = "These are the feature's settings. Tap this gear to open or close its submenu. Tapping outside also closes it.",
		["These are the feature's settings. Click this gear to open or close its submenu. Clicking outside also closes it."] = "These are the feature's settings. Click this gear to open or close its submenu. Clicking outside also closes it.",
		["Keybind settings are open. Tap Add key to assign a key, then choose Toggle, Hold, or Click. Hold a row to open this panel again."] = "Keybind settings are open. Tap Add key to assign a key, then choose Toggle, Hold, or Click. Hold a row to open this panel again.",
		["Keybind settings are open. Click Add key to assign a key, then choose Toggle, Hold, or Click. Right-click a row to open this panel again."] = "Keybind settings are open. Click Add key to assign a key, then choose Toggle, Hold, or Click. Right-click a row to open this panel again.",
		["Modal Window"] = "Modal Window",
		Confirm = "Confirm",
		Yes = "Yes",
		No = "No",
		Next = "Next",
		Back = "Back",
		Skip = "Skip",
		Finish = "Finish",
		["Choose a language to continue."] = "Choose a language to continue.",
		["Before you start"] = "Before you start",
		["Using this script may result in a ban. This is expected: games do not allow unauthorized scripts.\n\nPlease visit our Discord server and read the game guides and menu tooltips before using features."] = "Using this script may result in a ban. This is expected: games do not allow unauthorized scripts.\n\nPlease visit our Discord server and read the game guides and menu tooltips before using features.",
		["Quick tour"] = "Quick tour",
		["Would you like a quick tour of the menu?"] = "Would you like a quick tour of the menu?",
		["Replay tutorial"] = "Replay tutorial",
		["Take a guided tour of the menu."] = "Take a guided tour of the menu.",
		Navigation = "Navigation",
		["The sidebar switches between game tools. Each page groups related features into sections."] = "The sidebar switches between game tools. Each page groups related features into sections.",
		Submenus = "Submenus",
		["Tap this gear to open the feature's settings. Tap outside its submenu to close it."] = "Tap this gear to open the feature's settings. Tap outside its submenu to close it.",
		["Click this gear to open the feature's settings. Click outside its submenu to close it."] = "Click this gear to open the feature's settings. Click outside its submenu to close it.",
		["Hold the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "Hold the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click.",
		["Right-click the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "Right-click the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click.",
		["This gear opens library settings, including language, appearance and menu controls."] = "This gear opens library settings, including language, appearance and menu controls.",
		["Open this list to change the interface language at any time."] = "Open this list to change the interface language at any time.",
		["Menu button"] = "Menu button",
		["Tap this button to show or hide the menu. Drag it to move it; Mobile Button Static locks its position."] = "Tap this button to show or hide the menu. Drag it to move it; Mobile Button Static locks its position.",
		["Click the key label, then press the key you want to use to show or hide the menu."] = "Click the key label, then press the key you want to use to show or hide the menu.",
		Search = "Search",
		["Use search to find a feature by its name without browsing every section."] = "Use search to find a feature by its name without browsing every section.",
		Tooltips = "Tooltips",
		["Read feature descriptions and warning marks before enabling a feature. They explain its behavior and risks."] = "Read feature descriptions and warning marks before enabling a feature. They explain its behavior and risks.",
		["You can start this tour again from GENERAL in library settings."] = "You can start this tour again from GENERAL in library settings.",
		["Gradient Colors"] = "Colors",
		["Gradient Code"] = "Code",
		Palette = "Palette",
		Recent = "Recent",
		["Click: color · Drag: move"] = "Click: color · Drag: move",
		["Click the strip to add a point."] = "Click the strip to add a point.",
		["Copy this code into another gradient."] = "Copy this code into another gradient.",
		["Copy gradient code."] = "Copy gradient code.",
		Copied = "Copied",
		["Gradient Preset"] = "Gradient Preset",
		Linear = "Linear",
		Mirrored = "Mirrored",
		Band = "Band",
		Spectrum = "Spectrum",
		Gradient = "Gradient",
		["Point Color"] = "Point Color",
		["Point Position"] = "Point Position",
		["Point Opacity"] = "Point Opacity",
		["Remove Point"] = "Remove Point",
		["Click the strip to add a point. Drag a point to move it."] = "Click the strip to add a point. Drag a point to move it.",
		["Edit the gradient colors and animation."] = "Edit the gradient colors and animation.",
		Angle = "Angle",
		Animation = "Animation",
		Still = "Still",
		["Solid Color"] = "Still",
		["Choose the selected point's color."] = "Choose the selected point's color.",
		Rotate = "Rotate",
		Wave = "Wave",
		Swing = "Swing",
		["Animation Speed"] = "Animation Speed",
		Sync = "Sync",
		Reverse = "Reverse",
		["Swing Range"] = "Swing Range",
		["Wave Travel"] = "Wave Travel",
		["One Direction"] = "One Direction",
		["Keep the wave moving in one direction."] = "Keep the wave moving in one direction.",
		["BBC TIP"] = "BBC TIP",
		Loading = "Loading",
		["Your saved settings are applied automatically."] = "Your saved settings are applied automatically.",
		["Building interface"] = "Building interface",
		["Initializing controls"] = "Applying settings",
		Preparing = "Preparing",
		Ready = "Ready",
		["You can hover unavailable features to see why they are locked."] = "Hover an unavailable feature to see why it is locked.",
		WATERMARK = "WATERMARK",
		Position = "Position",
		["Top Right"] = "Top Right",
		["Top Left"] = "Top Left",
		["Bottom Right"] = "Bottom Right",
		["Bottom Left"] = "Bottom Left",
		["Edge Margin"] = "Edge Margin",
		["Visible Fields"] = "Visible Fields",
		["Script Name"] = "Script Name",
		FPS = "FPS",
		Ping = "Ping",
		Clock = "Clock",
		Scale = "Scale",
		["Custom Accent"] = "Custom Accent",
		["Show the BBC HUB info bar."] = "Show the BBC HUB info bar.",
		["Locks the watermark in place."] = "Locks the watermark in place.",
		["Choose the watermark's screen corner."] = "Choose the watermark's screen corner.",
		["Distance from the screen edges."] = "Distance from the screen edges.",
		["Show the script name beside the logo."] = "Show the script name beside the logo.",
		["Show frames per second."] = "Show frames per second.",
		["Show network latency in milliseconds."] = "Show network latency in milliseconds.",
		["Show your local time."] = "Show your local time.",
		["Resize the whole watermark."] = "Resize the whole watermark.",
		["Add a soft shadow beneath the watermark."] = "Add a soft shadow beneath the watermark.",
		["Use your own accent instead of the theme color."] = "Use your own accent instead of the theme color.",
		Configs = "Configs",
		["Search..."] = "Search...",
		["+  Add key"] = "+  Add key",
		["Run action"] = "Run action",
		["Also trigger when the game handles this key."] = "Also trigger when the game handles this key.",
		["Pin to keybind list"] = "Pin to keybind list",
		["Unpin from keybind list"] = "Unpin from keybind list",
		["Bunny Hop"] = "Bunny Hop",
		["Noob Mode"] = "Noob Mode",
		["Crouch Assist"] = "Crouch Assist",
		["Third Person"] = "Third Person",
		["Show Target"] = "Show Target",
		["Team Check"] = "Team Check",
		["Fov Circle"] = "Fov Circle",
		["World Preset"] = "World Preset",
		["Apply World Preset"] = "Apply World Preset",
		["Custom Lighting"] = "Custom Lighting",
		["WORLD SETTINGS"] = "WORLD SETTINGS",
		Bloom = "Bloom",
		["Sun Rays"] = "Sun Rays",
		Blur = "Blur",
		["Depth Of Field"] = "Depth Of Field",
		["Color Correction"] = "Color Correction",
		["Player Light"] = "Player Light",
		GENERAL = "GENERAL",
		APPEARANCE = "APPEARANCE",
		["Hexagon Background"] = "Hexagon Background",
		["Show interactive hexagons behind the main window controls."] = "Show interactive hexagons behind the main window controls.",
		["KEYBIND LIST"] = "KEYBIND LIST",
		DEBUG = "DEBUG",
		Language = "Language",
		["UI Keybind"] = "UI Keybind",
		["Hide Controls"] = "Hide Controls",
		["Mobile Button Static"] = "Mobile Button Static",
		["Log Out"] = "Log Out",
		["Log Out Failed"] = "Log Out Failed",
		Theme = "Theme",
		Font = "Font",
		Shadow = "Shadow",
		Color = "Color",
		["Blur Radius"] = "Blur Radius",
		Transparency = "Transparency",
		["Offset X"] = "Offset X",
		["Offset Y"] = "Offset Y",
		["Spread X"] = "Spread X",
		["Spread Y"] = "Spread Y",
		["Theme Colors"] = "Theme Colors",
		["Show Mode"] = "Bind Mode",
		["Show Settings"] = "Settings Icons",
		["Show Unpinned"] = "Unpinned Binds",
		Static = "Static",
		Width = "Width",
		["Max Height"] = "Max Height",
		["Background Transparency"] = "Background Transparency",
		["Text Transparency"] = "Text Transparency",
		["Stroke Transparency"] = "Stroke Transparency",
		["Corner Radius"] = "Corner Radius",
		Colors = "Colors",
		["Background Color"] = "Background Color",
		["Stroke Color"] = "Stroke Color",
		["Text Color"] = "Text Color",
		["Inactive Color"] = "Inactive Color",
		["Active Color"] = "Active Color",
		["Debug Mode"] = "Debug Mode",
		["Profiler Labels"] = "Profiler Labels",
		["Log Stats"] = "Log Stats",
		Keybinds = "Keybinds",
		None = "None",
		Enabled = "Enabled",
		Disabled = "Disabled",
		Toggle = "Toggle",
		Hold = "Hold",
		Click = "Click",
		["Press a key..."] = "Press a key...",
		Settings = "Settings",
		Home = "Home",
		Combat = "Combat",
		Visuals = "Visuals",
		Player = "Player",
		Skins = "Skins",
		World = "World",
		Misc = "Misc",
		COMBAT = "COMBAT",
		VISUALS = "VISUALS",
		PLAYER = "PLAYER",
		SKINS = "SKINS",
		WORLD = "WORLD",
		MISC = "MISC",
		Main = "Main",
		Second = "Second",
		Accent = "Accent",
		Text = "Text",
		SecondText = "SecondText",
		Stroke = "Stroke",
		HoverStroke = "HoverStroke",
		BackgroundSection = "BackgroundSection",
		Default = "Default",
		Custom = "Custom",
		Dark = "Dark",
		Light = "Light",
		Risky = "Risky",
		Costly = "Costly",
		Premium = "Premium",
		Unavailable = "Unavailable",
		["Change key"] = "Change key",
		["Change activation mode"] = "Change activation mode",
		["Change slider action"] = "Change slider action",
		["Change selection action"] = "Change selection action",
		["Choose values for this key"] = "Choose values for this key",
		["Toggle selection"] = "Toggle",
		Add = "Add",
		Remove = "Remove",
		Set = "Set",
		Values = "Values",
		Decrease = "Decrease",
		Increase = "Increase",
		Amount = "Amount",
		Value = "Value",
		["Set the slider to this value."] = "Set the slider to this value.",
		["Change the slider by this amount."] = "Change the slider by this amount.",
		["Remove key"] = "Remove key",
		["Add key"] = "Add key",
		["Select saved config"] = "Select saved config",
		["Change config name"] = "Change config name",
		["Save current values"] = "Save current values",
		["Load selected config"] = "Load selected config",
		["Delete selected config"] = "Delete selected config",
		["Reset all values"] = "Reset all values",
		["Clear all keybinds"] = "Clear all keybinds",
		["Hide controls that are not available in the current context."] = "Hide unavailable controls.",
		["For example premium features on free version"] = "For example premium features on free version",
		["Locks the mobile menu button in place so it cannot be dragged"] = "Fix the menu button in place.",
		["Forget the saved loader key and fully unload BBC Hub. The loader will open on the next execution."] = "Clear the saved key and close the menu. Sign in again next launch.",
		["Adds a native shadow below the main window"] = "Add a shadow below the window.",
		["Locks the Keybind List in place so it cannot be dragged"] = "Fix the keybind list in place.",
		["This function may get you banned."] = "This function may get you banned.",
		["This function uses a lot of resources and may cause lag. Use it wisely."] = "May reduce FPS.",
		["This function requires BBC Premium."] = "This function requires BBC Premium.",
		["Your executor does not support the functions required by this feature."] = "Your executor does not support this feature.",
		["Master switch for every diagnostic below."] = "Enable diagnostic tools.",
		["leave it off during normal play, the profiler labels are not free"] = "Keep off during normal play.",
		["Emit MicroProfiler labels for hover scans, theme passes, sounds, config saves and every element callback and render."] = "Show performance markers.",
		["needs Debug Mode on"] = "Requires Debug Mode.",
		["Print pointer, theme and element counts."] = "Print interface statistics.",
		["read Targets and Largest Bucket first when hover starts costing frame time"] = "read Targets and Largest Bucket first when hover starts costing frame time",
		["Show how each bind activates."] = "Show how each bind activates.",
		["Show settings icons for controls with a submenu."] = "Show settings icons for controls with a submenu.",
		["Include binds not pinned to this list."] = "Include binds not pinned to this list.",
	}
end

-- --------------------------------------------------------------------------
-- LocaleES
-- Spanish strings
-- --------------------------------------------------------------------------
local function buildLocaleES(VM)
	return {
		Logo = "Logotipo",
		["Choose an animated cube or the BBC HUB logo."] = "Elige un cubo animado o el logotipo de BBC HUB.",
		["Add an outline around the text."] = "Añade un contorno al texto.",
		["Text Position"] = "Posición del texto",
		["Top Outside"] = "Fuera, arriba",
		["Bottom Outside"] = "Fuera, abajo",
		["Left Outside"] = "Fuera, a la izquierda",
		["Right Outside"] = "Fuera, a la derecha",
		["Left Inside"] = "Dentro, a la izquierda",
		["Right Inside"] = "Dentro, a la derecha",
		["Vertical Alignment"] = "Alineación vertical",
		["Align this text to the top, middle or bottom of the box."] = "Coloca este texto arriba, en el centro o abajo del recuadro.",
		["Place the text inside or outside the box."] = "Coloca el texto dentro o fuera del recuadro.",
		["Animation Mode"] = "Tipo de animación",
		["Use a different color when hidden."] = "Usa otro color cuando el objeto está oculto.",
		["Show an outline around the bar."] = "Muestra un contorno alrededor de la barra.",
		["Preview visible and hidden colors."] = "Muestra los colores de los objetos visibles y ocultos.",
		Cube = "Cubo",
		["Logo Style"] = "Estilo del logotipo",
		Classic = "Clásico",
		["Choose the classic logo or a cube beside BBC HUB."] = "Elige el logotipo clásico o un cubo junto a BBC HUB.",
		["Show the animated cube."] = "Muestra el cubo animado.",
		["Solid Color"] = "Fijo",
		["Choose the selected point's color."] = "Elige el color del punto seleccionado.",
		["Static Borders"] = "Bordes estáticos",
		["Use the selected border color without gradients or animation."] = "Usa el color de borde elegido, sin degradados ni animación.",
		Curve = "Curva",
		Progress = "Progreso",
		Response = "Respuesta",
		Preview = "Vista previa",
		Soft = "Suave",
		Fast = "Rápida",
		["S-Curve"] = "Curva S",
		["Drag the points to shape the curve."] = "Arrastra los puntos para dar forma a la curva.",
		["Config Name"] = "Nombre del Config",
		["Select Config"] = "Seleccionar Config",
		["Save Config"] = "Guardar Config",
		["Load Config"] = "Cargar Config",
		["Delete Config"] = "Eliminar Config",
		["Reset Values"] = "Restablecer Valores",
		["Reset Keybinds"] = "Restablecer Atajos",
		["Overwrite Config"] = "Sobrescribir Config",
		["Replace Saved Settings?"] = "¿Reemplazar los ajustes guardados?",
		["Replace Current Settings?"] = "¿Reemplazar los ajustes actuales?",
		["Delete This Config?"] = "¿Eliminar esta configuración?",
		["Restore Default Settings?"] = "¿Restaurar los ajustes predeterminados?",
		["Clear All Keybinds?"] = "¿Borrar todos los atajos?",
		Apply = "Aplicar",
		Cancel = "Cancelar",
		Save = "Guardar",
		Load = "Cargar",
		Delete = "Eliminar",
		Reset = "Restablecer",
		["Default Settings Restored"] = "Ajustes predeterminados restaurados",
		["Keybinds Cleared"] = "Atajos borrados",
		["No Configs Found"] = "No se encontraron configuraciones",
		Background = "Fondo",
		["Background Fade"] = "Transp. fondo",
		Display = "Mostrar",
		["Adjust background transparency."] = "Ajusta la transparencia del fondo.",
		["Interactive Background"] = "Fondo interactivo",
		["Show an interactive pattern behind the main window controls."] = "Muestra un patrón interactivo detrás de los controles del menú.",
		Pattern = "Patrón",
		Hexagons = "Hexágonos",
		Squares = "Cuadrados",
		Triangles = "Triángulos",
		["Cell Size"] = "Tamaño de celda",
		["Dot Size"] = "Tamaño de puntos",
		["Line Width"] = "Grosor de líneas",
		Opacity = "Opacidad",
		["Hover Radius"] = "Radio de reacción",
		Strength = "Intensidad",
		["Wave Speed"] = "Velocidad de onda",
		Drift = "Movimiento",
		["Cursor Links"] = "Enlaces al cursor",
		["Click Waves"] = "Ondas al pulsar",
		["Custom Color"] = "Color propio",
		["Use your own background color instead of the theme color."] = "Usa un color propio para el fondo en lugar del color del tema.",
		["Choose the color used when Custom Color is enabled."] = "Elige el color que se usa al activar Color propio.",
		["Set background opacity: 0% hides it, 100% makes the grid solid."] = "Opacidad del fondo: 0% lo oculta y 100% hace opaca la cuadrícula.",
		["Choose hexagons, squares or triangles."] = "Elige hexágonos, cuadrados o triángulos.",
		["Change grid spacing. Larger cells show fewer shapes."] = "Cambia el tamaño de las celdas. Las celdas grandes muestran menos figuras.",
		["Change dot diameter. Set 0 to hide the dots."] = "Cambia el diámetro de los puntos. El valor 0 los oculta.",
		["Change the thickness of grid lines and cursor links."] = "Cambia el grosor de las líneas y de los enlaces al cursor.",
		["Change how far the background reacts to the cursor."] = "Cambia el radio en el que el fondo reacciona al cursor.",
		["Change how strongly the cursor pushes the grid."] = "Cambia la fuerza con la que el cursor desplaza la cuadrícula.",
		["Change how fast click waves travel."] = "Cambia la velocidad de las ondas al pulsar.",
		["Let the grid slowly move across the background."] = "Activa el movimiento suave de la cuadrícula.",
		["Draw connections from nearby points to the cursor."] = "Conecta los puntos cercanos con el cursor.",
		["Send an expanding wave from each click or tap."] = "Crea una onda expansiva con cada clic o toque.",
		["Cursor Keybind"] = "Tecla del cursor",
		["Hold to unlock the cursor without opening the menu."] = "Mantén pulsado para liberar el cursor sin abrir el menú.",
		["Free Cursor"] = "Cursor libre",
		["Show and unlock the cursor while the menu is open."] = "Muestra y libera el cursor mientras el menú está abierto.",
		["The keybind menu is open. Press Next to learn its buttons."] = "El menú de atajos está abierto. Pulsa Siguiente para conocer sus botones.",
		["Add key assigns a keyboard key, mouse button or gamepad button. Toggle switches on/off, Hold works while pressed, and Click runs once. Assigning a key is optional for this tour."] = "Add key asigna una tecla del teclado, un botón del ratón o del mando. Toggle alterna, Hold funciona al mantener pulsado y Click ejecuta una vez. Asignar una tecla es opcional en este tutorial.",
		["Pin adds this action to the keybind list even without an assigned key. Press the highlighted pin to try it with the tutorial action."] = "Pin fija la acción en la lista incluso sin tecla asignada. Pulsa el pin resaltado para probarlo con la acción del tutorial.",
		["Pinned. This action can appear in the keybind list without a keyboard key. Press Next to try Run action."] = "Fijado. La acción puede aparecer en la lista sin tecla. Pulsa Siguiente para probar Run action.",
		["Run action activates the bind once without pressing its assigned key. Press the highlighted button to run the tutorial action."] = "Run action ejecuta el atajo una vez sin pulsar su tecla asignada. Pulsa el botón resaltado para ejecutar la acción del tutorial.",
		["The action ran once. You can use Run action on a phone without assigning a keyboard key."] = "La acción se ejecutó una vez. Puedes usar Run action en el móvil sin asignar una tecla.",
		["Hold one spot on the highlighted row without moving your finger to open the keybind menu. To read a tooltip instead, hold and move your finger slightly."] = "Mantén el dedo quieto sobre la fila resaltada para abrir los atajos. Para leer la ayuda, mantén pulsado y mueve un poco el dedo.",
		["Add key assigns a key. Toggle switches on/off, Hold works while pressed, and Click runs once. Run action runs the control immediately. Pin keeps it in the keybind list even without an assigned key."] = "Add key asigna una tecla. Toggle alterna, Hold funciona al mantener pulsado y Click ejecuta una vez. Run action ejecuta la acción al instante. Pin la fija en la lista incluso sin tecla.",
		["Keybind list"] = "Lista de atajos",
		["Enable the highlighted KEYBIND LIST switch to show actions outside the main menu."] = "Activa el interruptor resaltado de la lista de atajos para mostrar acciones fuera del menú principal.",
		["The keybind list is enabled. Press Next to continue."] = "La lista está activada. Pulsa Siguiente.",
		["Enable Show Unpinned to include assigned binds that are not pinned. The temporary Tutorial action has an example bind."] = "Activa Show Unpinned para mostrar atajos asignados sin fijar. La acción temporal del tutorial ya tiene un atajo de ejemplo.",
		["Unpinned binds are visible. Next, try the temporary action in the list."] = "Los atajos sin fijar están visibles. Ahora prueba la acción temporal de la lista.",
		["Try the keybind list"] = "Prueba la lista de atajos",
		["Press Tutorial action in the keybind list. It only shows a success notification. The main menu is hidden for this step so it does not cover the list."] = "Pulsa Acción de prueba en la lista de atajos. Solo aparecerá una notificación de éxito. El menú principal se oculta durante este paso para no tapar la lista.",
		["Success. You ran the test action from the keybind list. The temporary action is removed when the tour ends."] = "¡Listo! Ejecutaste la acción de prueba desde la lista. La acción temporal se eliminará al finalizar el tutorial.",
		["Hold the highlighted element and move your finger slightly while keeping it on the row to read its tooltip. Holding one spot opens the keybind menu. Read the tooltip for two seconds."] = "Mantén pulsado el elemento y mueve ligeramente el dedo sin salir de la fila para leer la ayuda. Mantenerlo quieto abre los atajos. Lee la ayuda durante dos segundos.",
		["Tutorial action"] = "Acción de prueba",
		["A temporary action used only during the tour."] = "Una acción temporal para el tutorial.",
		["Test action pressed successfully."] = "La acción de prueba se pulsó correctamente.",
		["Preview Settings"] = "Ajustes de vista previa",
		["Preview Visibility"] = "Visibilidad de vista previa",
		Visible = "Visible",
		Hidden = "Oculto",
		["Preview the visible or hidden Highlight colors."] = "Muestra los colores de resaltado para personajes visibles u ocultos.",
		["Adjust the preview rig and rotation."] = "Ajusta el personaje y el giro de la vista previa.",
		["Visibility Origin"] = "Origen de visibilidad",
		Camera = "Cámara",
		Head = "Cabeza",
		["Check visibility from the camera or your head."] = "Comprueba la visibilidad desde la cámara o la cabeza de tu personaje.",
		["Change On Visibility"] = "Cambiar según visibilidad",
		["Switch fill and outline colors when hidden."] = "Cambia los colores del relleno y el contorno cuando está oculto.",
		["Outline Visible"] = "Contorno visible",
		["Outline Hidden"] = "Contorno oculto",
		["Skeleton Style"] = "Estilo del esqueleto",
		Detailed = "Detallado",
		Simple = "Simple",
		["Choose the skeleton silhouette."] = "Elige la silueta del esqueleto.",
		["Head Circle"] = "Cabeza circular",
		["Hollow Lines"] = "Líneas huecas",
		["Show the head as a circle."] = "Muestra la cabeza como un círculo.",
		["Draw hollow skeleton lines."] = "Dibuja las líneas del esqueleto con el interior vacío.",
		Skeleton = "Esqueleto",
		["Preview Rig"] = "Tipo de personaje",
		["Choose the preview character."] = "Elige el personaje de la vista previa.",
		["Freeze current preview values."] = "Congela los valores actuales de la vista previa.",
		Snow = "Nieve",
		["Toggle preview snow."] = "Activa la nieve en la vista previa.",
		["Done. The feature's settings are open. Close this panel or press Next to continue."] = "Listo. Los ajustes de la función están abiertos. Cierra este panel o pulsa Siguiente para continuar.",
		["Close this panel or press Next to continue."] = "Cierra este panel o pulsa Siguiente para continuar.",
		["Hover over the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "Coloca el cursor sobre el elemento resaltado para leer la ayuda y las marcas, como Risky. Mantén la ayuda visible dos segundos para completar este paso.",
		["Hold your finger on the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "Mantén el dedo sobre el elemento resaltado para leer la ayuda y las marcas, como Risky. Mantén la ayuda visible dos segundos para completar este paso.",
		["Done. You have read the tooltip and its marks. Press Next to continue."] = "Listo. Has leído la ayuda y sus marcas. Pulsa Siguiente para continuar.",
		["Hover over the highlighted element and pause briefly to see its tooltip. Descriptions and warning marks explain the feature and its risks."] = "Para ver la ayuda, coloca el cursor sobre el elemento resaltado y espera un momento. La descripción y las advertencias explican la función y sus riesgos.",
		["Keep a finger on the highlighted element briefly to see its tooltip. A longer hold opens keybind settings. Descriptions and warning marks explain the feature and its risks."] = "Para ver la ayuda, mantén el dedo un momento sobre el elemento resaltado. Una pulsación más larga abre los atajos. La descripción y las advertencias explican la función y sus riesgos.",
		["Using any scripts may lead to a ban, as games actively fight their use. A moderator or anti-cheat system may ban you for conspicuous behavior and using cheats.\n\nIt is best to use the script on an alternate account.\n\nVisit our Discord server and read the game guides and menu tooltips before using features."] = "Usar cualquier script puede provocar un baneo, ya que los juegos combaten su uso. Un moderador o el sistema antitrampas pueden banearte por un comportamiento demasiado evidente y por usar trampas.\n\nEs mejor usar el script en una cuenta alternativa.\n\nVisita nuestro servidor de Discord y lee las guías de los juegos y las ayudas del menú antes de usar las funciones.",
		["Tap the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "Toca el botón de ajustes resaltado para abrir el submenú de esta función. No hace falta activarla.",
		["Click the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "Haz clic en el botón de ajustes resaltado para abrir el submenú de esta función. No hace falta activarla.",
		["Settings are open. This panel contains options for this feature. Tap or click outside to close it; Next continues the tour."] = "Los ajustes están abiertos. Este panel contiene las opciones de la función. Toca o haz clic fuera para cerrarlo; Siguiente continúa el recorrido.",
		["Almost any control can have a keybind. Hold the empty area of this highlighted row for half a second to open its keybind menu."] = "Casi cualquier control admite atajos. Mantén pulsada medio segundo la zona vacía de esta fila resaltada para abrir su menú de atajos.",
		["Almost any control can have a keybind. Right-click the empty area of this highlighted row to open its keybind menu."] = "Casi cualquier control admite atajos. Haz clic derecho en la zona vacía de esta fila resaltada para abrir su menú de atajos.",
		["You opened the keybind menu. Add key assigns a key. Toggle switches on/off; Hold works while pressed; Click runs once. Assigning a key is optional for this tour."] = "Abriste el menú de atajos. Añadir tecla asigna una tecla. Toggle alterna; Hold funciona mientras pulsas; Click ejecuta una vez. No es obligatorio asignar una tecla en este recorrido.",
		["Tap this floating button to hide the menu, then tap it again to bring the menu back. You can drag it; Mobile Button Static locks its position."] = "Toca este botón flotante para ocultar el menú y tócalo de nuevo para mostrarlo. Puedes arrastrarlo; Botón móvil fijo bloquea su posición.",
		["Press the key shown below to hide the menu, then press it again to bring the menu back. Click the highlighted key field if you want to change it."] = "Pulsa la tecla indicada abajo para ocultar el menú y vuelve a pulsarla para mostrarlo. Haz clic en el campo resaltado si quieres cambiarla.",
		["No menu key is assigned. Click the highlighted field and press a key, or continue with Next."] = "No hay tecla asignada al menú. Haz clic en el campo resaltado y pulsa una tecla, o continúa con Siguiente.",
		["Menu key"] = "Tecla del menú",
		["Well done. You can now hide and reopen the menu whenever you need."] = "Listo. Ya sabes cómo ocultar y volver a abrir el menú cuando lo necesites.",
		["The menu is hidden. Tap the floating button again to reopen it."] = "El menú está oculto. Toca de nuevo el botón flotante para abrirlo.",
		["The menu is hidden. Press the same menu key again to reopen it."] = "El menú está oculto. Vuelve a pulsar la misma tecla para abrirlo.",
		["These are the feature's settings. Tap this gear to open or close its submenu. Tapping outside also closes it."] = "Estos son los ajustes de la función. Toca este engranaje para abrir o cerrar el submenú. Tocar fuera también lo cierra.",
		["These are the feature's settings. Click this gear to open or close its submenu. Clicking outside also closes it."] = "Estos son los ajustes de la función. Haz clic en este engranaje para abrir o cerrar el submenú. Hacer clic fuera también lo cierra.",
		["Keybind settings are open. Tap Add key to assign a key, then choose Toggle, Hold, or Click. Hold a row to open this panel again."] = "Los ajustes de atajos están abiertos. Toca Añadir tecla y elige alternar, mantener o pulsar. Mantén pulsada una fila para volver a abrir este panel.",
		["Keybind settings are open. Click Add key to assign a key, then choose Toggle, Hold, or Click. Right-click a row to open this panel again."] = "Los ajustes de atajos están abiertos. Haz clic en Añadir tecla y elige alternar, mantener o pulsar. Haz clic derecho en una fila para volver a abrir este panel.",
		["Modal Window"] = "Ventana modal",
		Confirm = "Confirmar",
		Yes = "Sí",
		No = "No",
		Next = "Siguiente",
		Back = "Atrás",
		Skip = "Omitir",
		Finish = "Terminar",
		["Choose a language to continue."] = "Elige un idioma para continuar.",
		["Before you start"] = "Antes de empezar",
		["Using this script may result in a ban. This is expected: games do not allow unauthorized scripts.\n\nPlease visit our Discord server and read the game guides and menu tooltips before using features."] = "Usar este script puede provocar un bloqueo. Es de esperar: los juegos no permiten scripts no autorizados.\n\nVisita nuestro servidor de Discord y lee las guías de los juegos y las descripciones del menú antes de activar funciones.",
		["Quick tour"] = "Recorrido rápido",
		["Would you like a quick tour of the menu?"] = "¿Quieres un recorrido rápido por el menú?",
		["Replay tutorial"] = "Repetir tutorial",
		["Take a guided tour of the menu."] = "Ver un recorrido guiado del menú.",
		Navigation = "Navegación",
		["The sidebar switches between game tools. Each page groups related features into sections."] = "La barra lateral cambia entre herramientas. Cada página agrupa las funciones relacionadas en secciones.",
		Submenus = "Submenús",
		["Tap this gear to open the feature's settings. Tap outside its submenu to close it."] = "Toca este engranaje para abrir los ajustes de la función. Toca fuera del submenú para cerrarlo.",
		["Click this gear to open the feature's settings. Click outside its submenu to close it."] = "Haz clic en este engranaje para abrir los ajustes de la función. Haz clic fuera del submenú para cerrarlo.",
		["Hold the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "Mantén pulsada una zona libre de esta fila para configurar atajos. Elige una tecla y el modo: alternar, mantener o pulsar.",
		["Right-click the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "Haz clic derecho en una zona libre de esta fila para configurar atajos. Elige una tecla y el modo: alternar, mantener o pulsar.",
		["This gear opens library settings, including language, appearance and menu controls."] = "Este engranaje abre los ajustes de la biblioteca: idioma, apariencia y controles del menú.",
		["Open this list to change the interface language at any time."] = "Abre esta lista para cambiar el idioma de la interfaz cuando quieras.",
		["Menu button"] = "Botón del menú",
		["Tap this button to show or hide the menu. Drag it to move it; Mobile Button Static locks its position."] = "Toca este botón para mostrar u ocultar el menú. Arrástralo para moverlo; el ajuste de botón estático fija su posición.",
		["Click the key label, then press the key you want to use to show or hide the menu."] = "Haz clic en la etiqueta de la tecla y pulsa la tecla que quieras usar para mostrar u ocultar el menú.",
		Search = "Buscar",
		["Use search to find a feature by its name without browsing every section."] = "Usa la búsqueda para encontrar una función por su nombre sin revisar todas las secciones.",
		Tooltips = "Descripciones",
		["Read feature descriptions and warning marks before enabling a feature. They explain its behavior and risks."] = "Lee las descripciones y advertencias antes de activar una función. Explican su comportamiento y sus riesgos.",
		["You can start this tour again from GENERAL in library settings."] = "Puedes repetir este recorrido desde GENERAL en los ajustes de la biblioteca.",
		["Gradient Colors"] = "Colores",
		["Gradient Code"] = "Código",
		Palette = "Paleta",
		Recent = "Recientes",
		["Click: color · Drag: move"] = "Clic: color · Arrastrar: mover",
		["Click the strip to add a point."] = "Haz clic en la barra para añadir un punto.",
		["Copy this code into another gradient."] = "Copia este código en otro degradado.",
		["Copy gradient code."] = "Copiar el código del degradado.",
		Copied = "Copiado",
		["Gradient Preset"] = "Plantilla",
		Linear = "Lineal",
		Mirrored = "Reflejado",
		Band = "Banda",
		Spectrum = "Arcoíris",
		Gradient = "Degradado",
		["Point Color"] = "Color del punto",
		["Point Position"] = "Posición del punto",
		["Point Opacity"] = "Opacidad",
		["Remove Point"] = "Quitar punto",
		["Click the strip to add a point. Drag a point to move it."] = "Haz clic en la barra para añadir un punto. Arrastra los puntos para moverlos.",
		["Edit the gradient colors and animation."] = "Ajustar los colores y la animación del degradado.",
		Angle = "Ángulo",
		Animation = "Animación",
		Still = "Sin animación",
		Rotate = "Rotación",
		Wave = "Onda",
		Swing = "Oscilación",
		["Animation Speed"] = "Velocidad",
		Sync = "Sincronizar",
		Reverse = "Invertir",
		["Swing Range"] = "Amplitud",
		["Wave Travel"] = "Recorrido",
		["One Direction"] = "Una dirección",
		["Keep the wave moving in one direction."] = "La onda avanza en una sola dirección.",
		["BBC TIP"] = "CONSEJO",
		Loading = "Cargando",
		["Your saved settings are applied automatically."] = "Tus ajustes guardados se aplican automáticamente.",
		["Building interface"] = "Preparando interfaz",
		["Initializing controls"] = "Aplicando ajustes",
		Preparing = "Preparando",
		Ready = "Listo",
		["You can hover unavailable features to see why they are locked."] = "Pon el cursor sobre una función no disponible para ver el motivo.",
		WATERMARK = "MARCA DE AGUA",
		Position = "Posición",
		["Top Right"] = "Arriba derecha",
		["Top Left"] = "Arriba izquierda",
		["Bottom Right"] = "Abajo derecha",
		["Bottom Left"] = "Abajo izquierda",
		["Edge Margin"] = "Margen del borde",
		["Visible Fields"] = "Campos visibles",
		["Script Name"] = "Nombre del script",
		FPS = "FPS",
		Ping = "Latencia",
		Clock = "Reloj",
		Scale = "Escala",
		["Custom Accent"] = "Acento propio",
		["Show the BBC HUB info bar."] = "Muestra la barra de información de BBC HUB.",
		["Locks the watermark in place."] = "Fija la posición de la marca de agua.",
		["Choose the watermark's screen corner."] = "Elige la esquina para la marca de agua.",
		["Distance from the screen edges."] = "Distancia desde los bordes de la pantalla.",
		["Show the script name beside the logo."] = "Muestra el nombre del script junto al logo.",
		["Show frames per second."] = "Muestra los fotogramas por segundo.",
		["Show network latency in milliseconds."] = "Muestra la latencia de red en milisegundos.",
		["Show your local time."] = "Muestra tu hora local.",
		["Resize the whole watermark."] = "Cambia el tamaño de la marca de agua.",
		["Add a soft shadow beneath the watermark."] = "Añade una sombra suave bajo la marca de agua.",
		["Use your own accent instead of the theme color."] = "Usa un color de acento personalizado.",
		Configs = "Perfiles",
		["Search..."] = "Buscar...",
		["+  Add key"] = "+  Añadir tecla",
		["Run action"] = "Ejecutar acción",
		["Also trigger when the game handles this key."] = "Activa el atajo aunque el juego ya haya procesado la tecla.",
		["Pin to keybind list"] = "Fijar en la lista de atajos",
		["Unpin from keybind list"] = "Quitar de la lista de atajos",
		["Bunny Hop"] = "Saltos continuos",
		["Noob Mode"] = "Modo principiante",
		["Crouch Assist"] = "Ayuda al agacharse",
		["Third Person"] = "Tercera persona",
		["Show Target"] = "Mostrar objetivo",
		["Team Check"] = "Filtrar compañeros",
		["Fov Circle"] = "Círculo de FOV",
		["World Preset"] = "Preajuste del mundo",
		["Apply World Preset"] = "Aplicar preajuste del mundo",
		["Custom Lighting"] = "Iluminación personalizada",
		["WORLD SETTINGS"] = "AJUSTES DEL MUNDO",
		Bloom = "Resplandor",
		["Sun Rays"] = "Rayos de sol",
		Blur = "Desenfoque",
		["Depth Of Field"] = "Profundidad de campo",
		["Color Correction"] = "Corrección de color",
		["Player Light"] = "Luz del jugador",
		GENERAL = "GENERAL",
		APPEARANCE = "APARIENCIA",
		["KEYBIND LIST"] = "LISTA DE ATAJOS",
		DEBUG = "DEPURACIÓN",
		Language = "Idioma",
		["UI Keybind"] = "Tecla del menú",
		["Hide Controls"] = "Ocultar controles",
		["Mobile Button Static"] = "Fijar botón móvil",
		["Log Out"] = "Cerrar sesión",
		["Log Out Failed"] = "Error al cerrar sesión",
		Theme = "Tema",
		Font = "Fuente",
		Shadow = "Sombra",
		Color = "Color",
		["Blur Radius"] = "Desenfoque",
		Transparency = "Transparencia",
		["Offset X"] = "Desplazamiento X",
		["Offset Y"] = "Desplazamiento Y",
		["Spread X"] = "Extensión X",
		["Spread Y"] = "Extensión Y",
		["Theme Colors"] = "Colores del tema",
		["Show Mode"] = "Mostrar modo",
		["Show Settings"] = "Iconos de ajustes",
		["Show Unpinned"] = "Atajos sin fijar",
		Static = "Fijo",
		Width = "Ancho",
		["Max Height"] = "Altura máxima",
		["Background Transparency"] = "Transp. del fondo",
		["Text Transparency"] = "Transp. del texto",
		["Stroke Transparency"] = "Transp. del borde",
		["Corner Radius"] = "Redondeo",
		Colors = "Colores",
		["Background Color"] = "Color del fondo",
		["Stroke Color"] = "Color del borde",
		["Text Color"] = "Color del texto",
		["Inactive Color"] = "Color inactivo",
		["Active Color"] = "Color activo",
		["Debug Mode"] = "Modo de depuración",
		["Profiler Labels"] = "Marcas de perfil",
		["Log Stats"] = "Mostrar datos",
		Keybinds = "Atajos",
		None = "Ninguno",
		Enabled = "Activado",
		Disabled = "Desactivado",
		Toggle = "Alternar",
		Hold = "Mantener",
		Click = "Clic",
		["Press a key..."] = "Pulsa una tecla...",
		Settings = "Ajustes",
		Home = "Inicio",
		Combat = "Combate",
		Visuals = "Visuales",
		Player = "Jugador",
		Skins = "Aspectos",
		World = "Mundo",
		Misc = "Varios",
		COMBAT = "COMBATE",
		VISUALS = "VISUALES",
		PLAYER = "JUGADOR",
		SKINS = "ASPECTOS",
		WORLD = "MUNDO",
		MISC = "VARIOS",
		Main = "Principal",
		Second = "Secundario",
		Accent = "Acento",
		Text = "Texto",
		SecondText = "Texto secundario",
		Stroke = "Borde",
		HoverStroke = "Borde al pasar",
		BackgroundSection = "Fondo de sección",
		Default = "Predeterminado",
		Custom = "Personalizado",
		Dark = "Oscuro",
		Light = "Claro",
		Risky = "Arriesgado",
		Costly = "Alto consumo",
		Premium = "Premium",
		Unavailable = "No disponible",
		["Change key"] = "Cambiar tecla",
		["Change activation mode"] = "Cambiar modo de activación",
		["Change slider action"] = "Cambiar acción del deslizador",
		["Change selection action"] = "Cambiar acción de selección",
		["Choose values for this key"] = "Elegir valores para esta tecla",
		["Toggle selection"] = "Alternar",
		Add = "Añadir",
		Remove = "Quitar",
		Set = "Establecer",
		Values = "Valores",
		Decrease = "Reducir",
		Increase = "Aumentar",
		Amount = "Cantidad",
		Value = "Valor",
		["Set the slider to this value."] = "Fija el deslizador en este valor.",
		["Change the slider by this amount."] = "Cambia el valor del deslizador en esta cantidad.",
		["Remove key"] = "Quitar tecla",
		["Add key"] = "Añadir tecla",
		["Select saved config"] = "Elegir configuración guardada",
		["Change config name"] = "Cambiar nombre de configuración",
		["Save current values"] = "Guardar valores actuales",
		["Load selected config"] = "Cargar configuración seleccionada",
		["Delete selected config"] = "Eliminar configuración seleccionada",
		["Reset all values"] = "Restablecer todos los valores",
		["Clear all keybinds"] = "Borrar todos los atajos",
		["Hide controls that are not available in the current context."] = "Oculta los controles no disponibles.",
		["For example premium features on free version"] = "Por ejemplo, funciones premium en la versión gratuita",
		["Locks the mobile menu button in place so it cannot be dragged"] = "Fija la posición del botón del menú móvil.",
		["Forget the saved loader key and fully unload BBC Hub. The loader will open on the next execution."] = "Borra la clave guardada y cierra BBC Hub. Inicia sesión de nuevo al ejecutarlo.",
		["Adds a native shadow below the main window"] = "Añade una sombra bajo la ventana.",
		["Locks the Keybind List in place so it cannot be dragged"] = "Fija la posición de la lista de atajos.",
		["This function may get you banned."] = "Esta función puede provocar un bloqueo de tu cuenta.",
		["This function uses a lot of resources and may cause lag. Use it wisely."] = "Consume muchos recursos y puede reducir los FPS.",
		["This function requires BBC Premium."] = "Esta función requiere BBC Premium.",
		["Your executor does not support the functions required by this feature."] = "Tu ejecutor no es compatible con esta función.",
		["Master switch for every diagnostic below."] = "Activa las herramientas de diagnóstico.",
		["leave it off during normal play, the profiler labels are not free"] = "Déjalo desactivado durante el juego normal.",
		["Emit MicroProfiler labels for hover scans, theme passes, sounds, config saves and every element callback and render."] = "Muestra marcadores de rendimiento.",
		["needs Debug Mode on"] = "Requiere el modo de depuración.",
		["Print pointer, theme and element counts."] = "Imprime estadísticas de la interfaz.",
		["read Targets and Largest Bucket first when hover starts costing frame time"] = "Consulta Targets y Largest Bucket si pasar el cursor reduce el rendimiento.",
		["Show how each bind activates."] = "Muestra cómo se activa cada atajo.",
		["Show settings icons for controls with a submenu."] = "Muestra iconos de ajustes en controles con submenú.",
		["Include binds not pinned to this list."] = "Incluye atajos no fijados en esta lista.",
	}
end

-- --------------------------------------------------------------------------
-- LocalePTBR
-- Brazilian Portuguese strings
-- --------------------------------------------------------------------------
local function buildLocalePTBR(VM)
	return {
		Logo = "Logotipo",
		["Choose an animated cube or the BBC HUB logo."] = "Escolha um cubo animado ou o logotipo BBC HUB.",
		["Add an outline around the text."] = "Adiciona um contorno ao texto.",
		["Text Position"] = "Posição do texto",
		["Top Outside"] = "Fora, em cima",
		["Bottom Outside"] = "Fora, embaixo",
		["Left Outside"] = "Fora, à esquerda",
		["Right Outside"] = "Fora, à direita",
		["Left Inside"] = "Dentro, à esquerda",
		["Right Inside"] = "Dentro, à direita",
		["Vertical Alignment"] = "Alinhamento vertical",
		["Align this text to the top, middle or bottom of the box."] = "Posiciona este texto no topo, no meio ou na base da caixa.",
		["Place the text inside or outside the box."] = "Posiciona o texto dentro ou fora da caixa.",
		["Animation Mode"] = "Tipo de animação",
		["Use a different color when hidden."] = "Usa outra cor quando o objeto está oculto.",
		["Show an outline around the bar."] = "Mostra um contorno ao redor da barra.",
		["Preview visible and hidden colors."] = "Mostra as cores dos objetos visíveis e ocultos.",
		Cube = "Cubo",
		["Logo Style"] = "Estilo do logotipo",
		Classic = "Clássico",
		["Choose the classic logo or a cube beside BBC HUB."] = "Escolha o logotipo clássico ou um cubo ao lado de BBC HUB.",
		["Show the animated cube."] = "Mostra o cubo animado.",
		["Solid Color"] = "Fixa",
		["Choose the selected point's color."] = "Escolha a cor do ponto selecionado.",
		["Static Borders"] = "Bordas estáticas",
		["Use the selected border color without gradients or animation."] = "Usa a cor de borda escolhida, sem degradês nem animação.",
		Curve = "Curva",
		Progress = "Progresso",
		Response = "Resposta",
		Preview = "Prévia",
		Soft = "Suave",
		Fast = "Rápida",
		["S-Curve"] = "Curva S",
		["Drag the points to shape the curve."] = "Arraste os pontos para ajustar a curva.",
		["Config Name"] = "Nome da Configuração",
		["Select Config"] = "Selecionar Configuração",
		["Save Config"] = "Salvar Configuração",
		["Load Config"] = "Carregar Configuração",
		["Delete Config"] = "Excluir Configuração",
		["Reset Values"] = "Restaurar Valores",
		["Reset Keybinds"] = "Restaurar Atalhos",
		["Overwrite Config"] = "Sobrescrever Configuração",
		["Replace Saved Settings?"] = "Substituir as configurações salvas?",
		["Replace Current Settings?"] = "Substituir as configurações atuais?",
		["Delete This Config?"] = "Excluir esta configuração?",
		["Restore Default Settings?"] = "Restaurar as configurações padrão?",
		["Clear All Keybinds?"] = "Remover todos os atalhos?",
		Apply = "Aplicar",
		Cancel = "Cancelar",
		Save = "Salvar",
		Load = "Carregar",
		Delete = "Excluir",
		Reset = "Redefinir",
		["Default Settings Restored"] = "Configurações padrão restauradas",
		["Keybinds Cleared"] = "Atalhos removidos",
		["No Configs Found"] = "Nenhuma configuração encontrada",
		Background = "Fundo",
		["Background Fade"] = "Transp. fundo",
		Display = "Exibir",
		["Adjust background transparency."] = "Ajusta a transparência do fundo.",
		["Interactive Background"] = "Fundo interativo",
		["Show an interactive pattern behind the main window controls."] = "Mostra um padrão interativo atrás dos controles do menu.",
		Pattern = "Padrão",
		Hexagons = "Hexágonos",
		Squares = "Quadrados",
		Triangles = "Triângulos",
		["Cell Size"] = "Tamanho da célula",
		["Dot Size"] = "Tamanho dos pontos",
		["Line Width"] = "Espessura das linhas",
		Opacity = "Opacidade",
		["Hover Radius"] = "Raio de reação",
		Strength = "Intensidade",
		["Wave Speed"] = "Velocidade da onda",
		Drift = "Movimento",
		["Cursor Links"] = "Ligações ao cursor",
		["Click Waves"] = "Ondas ao clicar",
		["Custom Color"] = "Cor própria",
		["Use your own background color instead of the theme color."] = "Usa uma cor própria no fundo em vez da cor do tema.",
		["Choose the color used when Custom Color is enabled."] = "Escolhe a cor usada quando Cor própria está ativada.",
		["Set background opacity: 0% hides it, 100% makes the grid solid."] = "Opacidade do fundo: 0% o oculta e 100% deixa a grade opaca.",
		["Choose hexagons, squares or triangles."] = "Escolhe hexágonos, quadrados ou triângulos.",
		["Change grid spacing. Larger cells show fewer shapes."] = "Muda o tamanho das células. Células maiores mostram menos formas.",
		["Change dot diameter. Set 0 to hide the dots."] = "Muda o diâmetro dos pontos. O valor 0 oculta os pontos.",
		["Change the thickness of grid lines and cursor links."] = "Muda a espessura das linhas da grade e das ligações ao cursor.",
		["Change how far the background reacts to the cursor."] = "Muda o raio em que o fundo reage ao cursor.",
		["Change how strongly the cursor pushes the grid."] = "Muda a força com que o cursor afasta a grade.",
		["Change how fast click waves travel."] = "Muda a velocidade de propagação das ondas ao clicar.",
		["Let the grid slowly move across the background."] = "Ativa o movimento suave da grade no fundo.",
		["Draw connections from nearby points to the cursor."] = "Liga os pontos próximos ao cursor.",
		["Send an expanding wave from each click or tap."] = "Cria uma onda que se expande a cada clique ou toque.",
		["Cursor Keybind"] = "Tecla do cursor",
		["Hold to unlock the cursor without opening the menu."] = "Segure para liberar o cursor sem abrir o menu.",
		["Free Cursor"] = "Cursor livre",
		["Show and unlock the cursor while the menu is open."] = "Mostra e libera o cursor enquanto o menu está aberto.",
		["The keybind menu is open. Press Next to learn its buttons."] = "O menu de atalhos está aberto. Pressione Próximo para conhecer os botões.",
		["Add key assigns a keyboard key, mouse button or gamepad button. Toggle switches on/off, Hold works while pressed, and Click runs once. Assigning a key is optional for this tour."] = "Add key atribui uma tecla do teclado, botão do mouse ou do controle. Toggle alterna, Hold funciona enquanto pressionado e Click executa uma vez. Atribuir uma tecla é opcional neste tutorial.",
		["Pin adds this action to the keybind list even without an assigned key. Press the highlighted pin to try it with the tutorial action."] = "Pin fixa a ação na lista mesmo sem tecla atribuída. Pressione o alfinete destacado para testar com a ação do tutorial.",
		["Pinned. This action can appear in the keybind list without a keyboard key. Press Next to try Run action."] = "Fixado. A ação pode aparecer na lista sem tecla. Pressione Próximo para testar Run action.",
		["Run action activates the bind once without pressing its assigned key. Press the highlighted button to run the tutorial action."] = "Run action executa o atalho uma vez sem pressionar a tecla atribuída. Pressione o botão destacado para executar a ação do tutorial.",
		["The action ran once. You can use Run action on a phone without assigning a keyboard key."] = "A ação foi executada uma vez. Você pode usar Run action no celular sem atribuir uma tecla.",
		["Hold one spot on the highlighted row without moving your finger to open the keybind menu. To read a tooltip instead, hold and move your finger slightly."] = "Segure o dedo parado na linha destacada para abrir os atalhos. Para ler a dica, mantenha pressionado e mova um pouco o dedo.",
		["Add key assigns a key. Toggle switches on/off, Hold works while pressed, and Click runs once. Run action runs the control immediately. Pin keeps it in the keybind list even without an assigned key."] = "Add key atribui uma tecla. Toggle alterna, Hold funciona enquanto pressionado e Click executa uma vez. Run action executa a ação imediatamente. Pin fixa o item na lista mesmo sem tecla.",
		["Keybind list"] = "Lista de atalhos",
		["Enable the highlighted KEYBIND LIST switch to show actions outside the main menu."] = "Ative o interruptor destacado da lista de atalhos para exibir ações fora do menu principal.",
		["The keybind list is enabled. Press Next to continue."] = "A lista está ativada. Pressione Próximo.",
		["Enable Show Unpinned to include assigned binds that are not pinned. The temporary Tutorial action has an example bind."] = "Ative Show Unpinned para mostrar atalhos atribuídos e não fixados. A ação temporária do tutorial já tem um atalho de exemplo.",
		["Unpinned binds are visible. Next, try the temporary action in the list."] = "Os atalhos não fixados estão visíveis. Agora teste a ação temporária da lista.",
		["Try the keybind list"] = "Teste a lista de atalhos",
		["Press Tutorial action in the keybind list. It only shows a success notification. The main menu is hidden for this step so it does not cover the list."] = "Pressione Ação de teste na lista de atalhos. Apenas uma notificação de sucesso será exibida. O menu principal fica oculto nesta etapa para não cobrir a lista.",
		["Success. You ran the test action from the keybind list. The temporary action is removed when the tour ends."] = "Pronto! Você executou a ação de teste pela lista. A ação temporária será removida ao terminar o tutorial.",
		["Hold the highlighted element and move your finger slightly while keeping it on the row to read its tooltip. Holding one spot opens the keybind menu. Read the tooltip for two seconds."] = "Segure o elemento e mova um pouco o dedo sem sair da linha para ler a dica. Segurar parado abre os atalhos. Leia a dica por dois segundos.",
		["Tutorial action"] = "Ação de teste",
		["A temporary action used only during the tour."] = "Uma ação temporária para o tutorial.",
		["Test action pressed successfully."] = "A ação de teste foi pressionada com sucesso.",
		["Preview Settings"] = "Configurações da prévia",
		["Preview Visibility"] = "Visibilidade na prévia",
		Visible = "Visível",
		Hidden = "Oculto",
		["Preview the visible or hidden Highlight colors."] = "Mostra as cores do destaque para personagens visíveis ou ocultos.",
		["Adjust the preview rig and rotation."] = "Ajuste o personagem e a rotação da prévia.",
		["Visibility Origin"] = "Origem da visibilidade",
		Camera = "Câmera",
		Head = "Cabeça",
		["Check visibility from the camera or your head."] = "Verifica a visibilidade pela câmera ou pela cabeça do seu personagem.",
		["Change On Visibility"] = "Mudar pela visibilidade",
		["Switch fill and outline colors when hidden."] = "Muda as cores do preenchimento e do contorno quando estiver oculto.",
		["Outline Visible"] = "Contorno visível",
		["Outline Hidden"] = "Contorno oculto",
		["Skeleton Style"] = "Estilo do esqueleto",
		Detailed = "Detalhado",
		Simple = "Simples",
		["Choose the skeleton silhouette."] = "Escolha a silhueta do esqueleto.",
		["Head Circle"] = "Cabeça circular",
		["Hollow Lines"] = "Linhas vazadas",
		["Show the head as a circle."] = "Mostra a cabeça como um círculo.",
		["Draw hollow skeleton lines."] = "Desenha as linhas do esqueleto com o interior vazio.",
		Skeleton = "Esqueleto",
		["Preview Rig"] = "Tipo de personagem",
		["Choose the preview character."] = "Escolha o personagem da prévia.",
		["Freeze current preview values."] = "Congela os valores atuais da prévia.",
		Snow = "Neve",
		["Toggle preview snow."] = "Ativa a neve na prévia.",
		["Done. The feature's settings are open. Close this panel or press Next to continue."] = "Pronto. As configurações da função estão abertas. Feche este painel ou pressione Próximo para continuar.",
		["Close this panel or press Next to continue."] = "Feche este painel ou pressione Próximo para continuar.",
		["Hover over the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "Passe o cursor sobre o elemento destacado para ler a dica e as marcas, como Risky. Mantenha a dica visível por dois segundos para concluir esta etapa.",
		["Hold your finger on the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "Mantenha o dedo sobre o elemento destacado para ler a dica e as marcas, como Risky. Mantenha a dica visível por dois segundos para concluir esta etapa.",
		["Done. You have read the tooltip and its marks. Press Next to continue."] = "Pronto. Você leu a dica e suas marcas. Pressione Próximo para continuar.",
		["Hover over the highlighted element and pause briefly to see its tooltip. Descriptions and warning marks explain the feature and its risks."] = "Para ver a dica, passe o cursor sobre o elemento destacado e espere um instante. A descrição e os avisos explicam a função e seus riscos.",
		["Keep a finger on the highlighted element briefly to see its tooltip. A longer hold opens keybind settings. Descriptions and warning marks explain the feature and its risks."] = "Para ver a dica, mantenha o dedo por um instante sobre o elemento destacado. Segurar por mais tempo abre os atalhos. A descrição e os avisos explicam a função e seus riscos.",
		["Using any scripts may lead to a ban, as games actively fight their use. A moderator or anti-cheat system may ban you for conspicuous behavior and using cheats.\n\nIt is best to use the script on an alternate account.\n\nVisit our Discord server and read the game guides and menu tooltips before using features."] = "Usar qualquer script pode resultar em banimento, pois os jogos combatem seu uso. Um moderador ou o sistema anticheat pode banir você por comportamento muito evidente e pelo uso de cheats.\n\nÉ melhor usar o script em uma conta alternativa.\n\nVisite nosso servidor do Discord e leia os guias dos jogos e as dicas do menu antes de usar as funções.",
		["Tap the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "Toque no botão de configurações destacado para abrir o submenu da função. Não é preciso ativá-la.",
		["Click the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "Clique no botão de configurações destacado para abrir o submenu da função. Não é preciso ativá-la.",
		["Settings are open. This panel contains options for this feature. Tap or click outside to close it; Next continues the tour."] = "As configurações estão abertas. Este painel contém as opções da função. Toque ou clique fora para fechar; Próximo continua o tutorial.",
		["Almost any control can have a keybind. Hold the empty area of this highlighted row for half a second to open its keybind menu."] = "Quase qualquer controle pode ter um atalho. Segure a área vazia desta linha destacada por meio segundo para abrir o menu de atalhos.",
		["Almost any control can have a keybind. Right-click the empty area of this highlighted row to open its keybind menu."] = "Quase qualquer controle pode ter um atalho. Clique com o botão direito na área vazia desta linha destacada para abrir o menu de atalhos.",
		["You opened the keybind menu. Add key assigns a key. Toggle switches on/off; Hold works while pressed; Click runs once. Assigning a key is optional for this tour."] = "Você abriu o menu de atalhos. Adicionar tecla define um atalho. Toggle alterna; Hold funciona enquanto segura; Click executa uma vez. Não é obrigatório atribuir uma tecla neste tutorial.",
		["Tap this floating button to hide the menu, then tap it again to bring the menu back. You can drag it; Mobile Button Static locks its position."] = "Toque neste botão flutuante para ocultar o menu e toque novamente para reabri-lo. Você pode arrastá-lo; Botão móvel fixo trava a posição.",
		["Press the key shown below to hide the menu, then press it again to bring the menu back. Click the highlighted key field if you want to change it."] = "Pressione a tecla indicada abaixo para ocultar o menu e pressione novamente para reabri-lo. Clique no campo destacado para mudar a tecla.",
		["No menu key is assigned. Click the highlighted field and press a key, or continue with Next."] = "Nenhuma tecla foi atribuída ao menu. Clique no campo destacado e pressione uma tecla, ou continue com Próximo.",
		["Menu key"] = "Tecla do menu",
		["Well done. You can now hide and reopen the menu whenever you need."] = "Pronto. Agora você sabe ocultar e reabrir o menu quando precisar.",
		["The menu is hidden. Tap the floating button again to reopen it."] = "O menu está oculto. Toque novamente no botão flutuante para reabri-lo.",
		["The menu is hidden. Press the same menu key again to reopen it."] = "O menu está oculto. Pressione novamente a mesma tecla para reabri-lo.",
		["These are the feature's settings. Tap this gear to open or close its submenu. Tapping outside also closes it."] = "Estes são os ajustes da função. Toque nesta engrenagem para abrir ou fechar o submenu. Tocar fora também o fecha.",
		["These are the feature's settings. Click this gear to open or close its submenu. Clicking outside also closes it."] = "Estes são os ajustes da função. Clique nesta engrenagem para abrir ou fechar o submenu. Clicar fora também o fecha.",
		["Keybind settings are open. Tap Add key to assign a key, then choose Toggle, Hold, or Click. Hold a row to open this panel again."] = "Os ajustes de atalhos estão abertos. Toque em Adicionar tecla e escolha alternar, segurar ou clicar. Segure uma linha para reabrir este painel.",
		["Keybind settings are open. Click Add key to assign a key, then choose Toggle, Hold, or Click. Right-click a row to open this panel again."] = "Os ajustes de atalhos estão abertos. Clique em Adicionar tecla e escolha alternar, segurar ou clicar. Clique com o botão direito numa linha para reabrir este painel.",
		["Modal Window"] = "Janela modal",
		Confirm = "Confirmar",
		Yes = "Sim",
		No = "Não",
		Next = "Avançar",
		Back = "Voltar",
		Skip = "Pular",
		Finish = "Concluir",
		["Choose a language to continue."] = "Escolha um idioma para continuar.",
		["Before you start"] = "Antes de começar",
		["Using this script may result in a ban. This is expected: games do not allow unauthorized scripts.\n\nPlease visit our Discord server and read the game guides and menu tooltips before using features."] = "Usar este script pode resultar em banimento. Isso é esperado: os jogos não permitem scripts não autorizados.\n\nVisite nosso servidor do Discord e leia os guias dos jogos e as dicas do menu antes de ativar funções.",
		["Quick tour"] = "Tour rápido",
		["Would you like a quick tour of the menu?"] = "Quer fazer um tour rápido pelo menu?",
		["Replay tutorial"] = "Rever tutorial",
		["Take a guided tour of the menu."] = "Fazer um tour guiado pelo menu.",
		Navigation = "Navegação",
		["The sidebar switches between game tools. Each page groups related features into sections."] = "A barra lateral alterna entre ferramentas. Cada página agrupa funções relacionadas em seções.",
		Submenus = "Submenus",
		["Tap this gear to open the feature's settings. Tap outside its submenu to close it."] = "Toque nesta engrenagem para abrir os ajustes da função. Toque fora do submenu para fechá-lo.",
		["Click this gear to open the feature's settings. Click outside its submenu to close it."] = "Clique nesta engrenagem para abrir os ajustes da função. Clique fora do submenu para fechá-lo.",
		["Hold the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "Segure uma área livre desta linha para configurar atalhos. Escolha uma tecla e o modo: alternar, segurar ou clicar.",
		["Right-click the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "Clique com o botão direito numa área livre desta linha para configurar atalhos. Escolha uma tecla e o modo: alternar, segurar ou clicar.",
		["This gear opens library settings, including language, appearance and menu controls."] = "Esta engrenagem abre os ajustes da biblioteca: idioma, aparência e controles do menu.",
		["Open this list to change the interface language at any time."] = "Abra esta lista para mudar o idioma da interface a qualquer momento.",
		["Menu button"] = "Botão do menu",
		["Tap this button to show or hide the menu. Drag it to move it; Mobile Button Static locks its position."] = "Toque neste botão para mostrar ou ocultar o menu. Arraste para movê-lo; a opção de botão estático trava sua posição.",
		["Click the key label, then press the key you want to use to show or hide the menu."] = "Clique no campo da tecla e pressione a tecla desejada para mostrar ou ocultar o menu.",
		Search = "Pesquisar",
		["Use search to find a feature by its name without browsing every section."] = "Use a busca para encontrar uma função pelo nome sem percorrer todas as seções.",
		Tooltips = "Dicas",
		["Read feature descriptions and warning marks before enabling a feature. They explain its behavior and risks."] = "Leia as descrições e avisos antes de ativar uma função. Eles explicam seu funcionamento e riscos.",
		["You can start this tour again from GENERAL in library settings."] = "Você pode repetir este tour em GENERAL nos ajustes da biblioteca.",
		["Gradient Colors"] = "Cores",
		["Gradient Code"] = "Código",
		Palette = "Paleta",
		Recent = "Recentes",
		["Click: color · Drag: move"] = "Clique: cor · Arraste: mover",
		["Click the strip to add a point."] = "Clique na barra para adicionar um ponto.",
		["Copy this code into another gradient."] = "Copie este código em outro gradiente.",
		["Copy gradient code."] = "Copiar o código do gradiente.",
		Copied = "Copiado",
		["Gradient Preset"] = "Modelo",
		Linear = "Linear",
		Mirrored = "Espelhado",
		Band = "Faixa",
		Spectrum = "Arco-íris",
		Gradient = "Gradiente",
		["Point Color"] = "Cor do ponto",
		["Point Position"] = "Posição do ponto",
		["Point Opacity"] = "Opacidade",
		["Remove Point"] = "Remover ponto",
		["Click the strip to add a point. Drag a point to move it."] = "Clique na barra para adicionar um ponto. Arraste os pontos para movê-los.",
		["Edit the gradient colors and animation."] = "Ajustar as cores e a animação do gradiente.",
		Angle = "Ângulo",
		Animation = "Animação",
		Still = "Sem animação",
		Rotate = "Rotação",
		Wave = "Onda",
		Swing = "Oscilação",
		["Animation Speed"] = "Velocidade",
		Sync = "Sincronizar",
		Reverse = "Inverter",
		["Swing Range"] = "Amplitude",
		["Wave Travel"] = "Deslocamento",
		["One Direction"] = "Uma direção",
		["Keep the wave moving in one direction."] = "A onda se move em uma só direção.",
		["BBC TIP"] = "DICA",
		Loading = "Carregando",
		["Your saved settings are applied automatically."] = "Suas configurações salvas são aplicadas automaticamente.",
		["Building interface"] = "Preparando interface",
		["Initializing controls"] = "Aplicando configurações",
		Preparing = "Preparando",
		Ready = "Pronto",
		["You can hover unavailable features to see why they are locked."] = "Passe o cursor sobre um recurso indisponível para saber o motivo.",
		WATERMARK = "MARCA D'ÁGUA",
		Position = "Posição",
		["Top Right"] = "Superior direito",
		["Top Left"] = "Superior esquerdo",
		["Bottom Right"] = "Inferior direito",
		["Bottom Left"] = "Inferior esquerdo",
		["Edge Margin"] = "Margem",
		["Visible Fields"] = "Campos visíveis",
		["Script Name"] = "Nome do script",
		FPS = "FPS",
		Ping = "Ping",
		Clock = "Relógio",
		Scale = "Escala",
		["Custom Accent"] = "Destaque próprio",
		["Show the BBC HUB info bar."] = "Mostra a barra de informações BBC HUB.",
		["Locks the watermark in place."] = "Fixa a marca d'água.",
		["Choose the watermark's screen corner."] = "Escolha o canto da tela para a barra.",
		["Distance from the screen edges."] = "Distância das bordas da tela.",
		["Show the script name beside the logo."] = "Nome do script ao lado do logo.",
		["Show frames per second."] = "Mostra os quadros por segundo.",
		["Show network latency in milliseconds."] = "Mostra a latência em milissegundos.",
		["Show your local time."] = "Mostra a hora local.",
		["Resize the whole watermark."] = "Ajusta o tamanho da barra inteira.",
		["Add a soft shadow beneath the watermark."] = "Adiciona uma sombra suave sob a barra.",
		["Use your own accent instead of the theme color."] = "Usa sua cor de destaque em vez da cor do tema.",
		Configs = "Configurações",
		["Search..."] = "Buscar...",
		["+  Add key"] = "+  Adicionar tecla",
		["Run action"] = "Executar ação",
		["Also trigger when the game handles this key."] = "Ativa o atalho mesmo quando o jogo já processou a tecla.",
		["Pin to keybind list"] = "Fixar na lista de atalhos",
		["Unpin from keybind list"] = "Desafixar da lista de atalhos",
		["Bunny Hop"] = "Bunny Hop",
		["Noob Mode"] = "Modo iniciante",
		["Crouch Assist"] = "Ajuda em passagens",
		["Third Person"] = "Terceira pessoa",
		["Show Target"] = "Mostrar alvo",
		["Team Check"] = "Verificar equipe",
		["Fov Circle"] = "Círculo FOV",
		["World Preset"] = "Perfil do mundo",
		["Apply World Preset"] = "Aplicar predefinição",
		["Custom Lighting"] = "Luz personalizada",
		["WORLD SETTINGS"] = "AJUSTES DO MUNDO",
		Bloom = "Brilho",
		["Sun Rays"] = "Raios de sol",
		Blur = "Desfoque",
		["Depth Of Field"] = "Profundidade de campo",
		["Color Correction"] = "Correção de cores",
		["Player Light"] = "Luz do jogador",
		GENERAL = "GERAL",
		APPEARANCE = "APARÊNCIA",
		["KEYBIND LIST"] = "LISTA DE ATALHOS",
		DEBUG = "DEPURAÇÃO",
		Language = "Idioma",
		["UI Keybind"] = "Tecla do menu",
		["Hide Controls"] = "Ocultar indisponíveis",
		["Mobile Button Static"] = "Fixar botão móvel",
		["Log Out"] = "Sair",
		["Log Out Failed"] = "Falha ao sair",
		Theme = "Tema",
		Font = "Fonte",
		Shadow = "Sombra",
		Color = "Cor",
		["Blur Radius"] = "Desfoque da sombra",
		Transparency = "Transparência",
		["Offset X"] = "Deslocamento X",
		["Offset Y"] = "Deslocamento Y",
		["Spread X"] = "Expansão X",
		["Spread Y"] = "Expansão Y",
		["Theme Colors"] = "Cores do tema",
		["Show Mode"] = "Mostrar modo",
		["Show Settings"] = "Ícones de ajustes",
		["Show Unpinned"] = "Não fixados",
		Static = "Fixar",
		Width = "Largura",
		["Max Height"] = "Altura máxima",
		["Background Transparency"] = "Transp. do fundo",
		["Text Transparency"] = "Transp. do texto",
		["Stroke Transparency"] = "Transp. da borda",
		["Corner Radius"] = "Raio dos cantos",
		Colors = "Cores",
		["Background Color"] = "Cor do fundo",
		["Stroke Color"] = "Cor da borda",
		["Text Color"] = "Cor do texto",
		["Inactive Color"] = "Cor inativa",
		["Active Color"] = "Cor ativa",
		["Debug Mode"] = "Modo de depuração",
		["Profiler Labels"] = "Marcadores",
		["Log Stats"] = "Exibir estatísticas",
		Keybinds = "Atalhos",
		None = "Nenhum",
		Enabled = "Ativado",
		Disabled = "Desativado",
		Toggle = "Alternar",
		Hold = "Segurar",
		Click = "Clique",
		["Press a key..."] = "Pressione uma tecla...",
		Settings = "Ajustes",
		Home = "Início",
		Combat = "Combate",
		Visuals = "Visuais",
		Player = "Jogador",
		Skins = "Skins",
		World = "Mundo",
		Misc = "Diversos",
		COMBAT = "COMBATE",
		VISUALS = "VISUAIS",
		PLAYER = "JOGADOR",
		SKINS = "SKINS",
		WORLD = "MUNDO",
		MISC = "DIVERSOS",
		Main = "Fundo principal",
		Second = "Destaque",
		Accent = "Indicadores",
		Text = "Texto",
		SecondText = "Texto secundário",
		Stroke = "Borda",
		HoverStroke = "Borda ao apontar",
		BackgroundSection = "Fundo da seção",
		Default = "Padrão",
		Custom = "Próprio",
		Dark = "Escuro",
		Light = "Claro",
		Risky = "Risco",
		Costly = "Desempenho",
		Premium = "Premium",
		Unavailable = "Indisponível",
		["Change key"] = "Alterar tecla",
		["Change activation mode"] = "Alterar modo",
		["Change slider action"] = "Alterar ação do controle",
		["Change selection action"] = "Alterar ação da seleção",
		["Choose values for this key"] = "Escolher valores para esta tecla",
		["Toggle selection"] = "Alternar",
		Add = "Adicionar",
		Remove = "Remover",
		Set = "Definir",
		Values = "Valores",
		Decrease = "Diminuir",
		Increase = "Aumentar",
		Amount = "Quantidade",
		Value = "Valor",
		["Set the slider to this value."] = "Define este valor no controle.",
		["Change the slider by this amount."] = "Altera o valor do controle nesta quantidade.",
		["Remove key"] = "Remover tecla",
		["Add key"] = "Adicionar tecla",
		["Select saved config"] = "Selecionar configuração",
		["Change config name"] = "Renomear configuração",
		["Save current values"] = "Salvar ajustes",
		["Load selected config"] = "Carregar configuração",
		["Delete selected config"] = "Excluir configuração",
		["Reset all values"] = "Redefinir ajustes",
		["Clear all keybinds"] = "Limpar atalhos",
		["Hide controls that are not available in the current context."] = "Ocultar funções indisponíveis.",
		["For example premium features on free version"] = "Por exemplo, funções premium na versão gratuita.",
		["Locks the mobile menu button in place so it cannot be dragged"] = "Fixar o botão do menu.",
		["Forget the saved loader key and fully unload BBC Hub. The loader will open on the next execution."] = "Apaga a chave e fecha o menu. Exige novo login ao iniciar.",
		["Adds a native shadow below the main window"] = "Adicionar sombra à janela.",
		["Locks the Keybind List in place so it cannot be dragged"] = "Fixar a lista de atalhos.",
		["This function may get you banned."] = "Esta função pode causar banimento.",
		["This function uses a lot of resources and may cause lag. Use it wisely."] = "Esta função pode reduzir o FPS.",
		["This function requires BBC Premium."] = "Requer BBC Premium.",
		["Your executor does not support the functions required by this feature."] = "Função indisponível no seu executor.",
		["Master switch for every diagnostic below."] = "Ativar diagnósticos.",
		["leave it off during normal play, the profiler labels are not free"] = "Desative durante o jogo normal.",
		["Emit MicroProfiler labels for hover scans, theme passes, sounds, config saves and every element callback and render."] = "Mostrar marcadores de desempenho.",
		["needs Debug Mode on"] = "Requer o modo de depuração.",
		["Print pointer, theme and element counts."] = "Exibir estatísticas da interface.",
		["read Targets and Largest Bucket first when hover starts costing frame time"] = "Em caso de lentidão, confira Targets e Largest Bucket.",
		["Show how each bind activates."] = "Mostra como cada atalho é ativado.",
		["Show settings icons for controls with a submenu."] = "Mostra ícones de ajustes em funções com submenu.",
		["Include binds not pinned to this list."] = "Inclui atalhos não fixados nesta lista.",
	}
end

-- --------------------------------------------------------------------------
-- LocaleZHCN
-- Simplified Chinese strings
-- --------------------------------------------------------------------------
local function buildLocaleZHCN(VM)
	return {
		Logo = "标志",
		["Choose an animated cube or the BBC HUB logo."] = "选择旋转方块或 BBC HUB 标志。",
		["Add an outline around the text."] = "为文字添加描边。",
		["Text Position"] = "文字位置",
		["Top Outside"] = "框外顶部",
		["Bottom Outside"] = "框外底部",
		["Left Outside"] = "框外左侧",
		["Right Outside"] = "框外右侧",
		["Left Inside"] = "框内左侧",
		["Right Inside"] = "框内右侧",
		["Vertical Alignment"] = "垂直对齐",
		["Align this text to the top, middle or bottom of the box."] = "将此文字放在框的顶部、中间或底部。",
		["Place the text inside or outside the box."] = "将文字放置在方框内部或外部。",
		["Animation Mode"] = "动画类型",
		["Use a different color when hidden."] = "对象被遮挡时使用另一种颜色。",
		["Show an outline around the bar."] = "显示条形边框。",
		["Preview visible and hidden colors."] = "预览可见和被遮挡对象的颜色。",
		Cube = "立方体",
		["Logo Style"] = "标志样式",
		Classic = "经典",
		["Choose the classic logo or a cube beside BBC HUB."] = "选择经典标志或在 BBC HUB 旁显示立方体。",
		["Show the animated cube."] = "显示旋转立方体。",
		["Solid Color"] = "纯色",
		["Choose the selected point's color."] = "选择当前控制点的颜色。",
		["Static Borders"] = "静态边框",
		["Use the selected border color without gradients or animation."] = "使用所选边框颜色，关闭渐变和动画。",
		Curve = "曲线",
		Progress = "进度",
		Response = "响应",
		Preview = "预览",
		Soft = "柔和",
		Fast = "快速",
		["S-Curve"] = "S形曲线",
		["Drag the points to shape the curve."] = "拖动控制点来调整曲线形状。",
		["Config Name"] = "配置名称",
		["Select Config"] = "选择配置",
		["Save Config"] = "保存配置",
		["Load Config"] = "加载配置",
		["Delete Config"] = "删除配置",
		["Reset Values"] = "重置设置",
		["Reset Keybinds"] = "重置快捷键",
		["Overwrite Config"] = "覆盖配置",
		["Replace Saved Settings?"] = "替换已保存的设置？",
		["Replace Current Settings?"] = "替换当前设置？",
		["Delete This Config?"] = "删除此配置？",
		["Restore Default Settings?"] = "恢复默认设置？",
		["Clear All Keybinds?"] = "清除所有快捷键？",
		Apply = "应用",
		Cancel = "取消",
		Save = "保存",
		Load = "加载",
		Delete = "删除",
		Reset = "重置",
		["Default Settings Restored"] = "已恢复默认设置",
		["Keybinds Cleared"] = "已清除快捷键",
		["No Configs Found"] = "未找到配置",
		Background = "背景",
		["Background Fade"] = "背景透明度",
		Display = "显示",
		["Adjust background transparency."] = "调整背景透明度。",
		["Interactive Background"] = "交互背景",
		["Show an interactive pattern behind the main window controls."] = "在主菜单控件后显示交互图案。",
		Pattern = "图案",
		Hexagons = "六边形",
		Squares = "方格",
		Triangles = "三角形",
		["Cell Size"] = "网格大小",
		["Dot Size"] = "点大小",
		["Line Width"] = "线条粗细",
		Opacity = "不透明度",
		["Hover Radius"] = "响应半径",
		Strength = "响应强度",
		["Wave Speed"] = "波纹速度",
		Drift = "背景移动",
		["Cursor Links"] = "光标连线",
		["Click Waves"] = "点击波纹",
		["Custom Color"] = "自定义颜色",
		["Use your own background color instead of the theme color."] = "使用自定义背景颜色代替主题颜色。",
		["Choose the color used when Custom Color is enabled."] = "选择开启自定义颜色后使用的颜色。",
		["Set background opacity: 0% hides it, 100% makes the grid solid."] = "背景不透明度：0% 完全隐藏，100% 使网格完全不透明。",
		["Choose hexagons, squares or triangles."] = "选择六边形、方格或三角形图案。",
		["Change grid spacing. Larger cells show fewer shapes."] = "调整网格大小。网格越大，背景中的图形越少。",
		["Change dot diameter. Set 0 to hide the dots."] = "调整点的直径。设为 0 可隐藏点。",
		["Change the thickness of grid lines and cursor links."] = "调整网格线和光标连线的粗细。",
		["Change how far the background reacts to the cursor."] = "调整背景响应光标的范围。",
		["Change how strongly the cursor pushes the grid."] = "调整光标推动网格的力度。",
		["Change how fast click waves travel."] = "调整点击波纹的传播速度。",
		["Let the grid slowly move across the background."] = "让网格在背景中缓慢移动。",
		["Draw connections from nearby points to the cursor."] = "将附近的点与光标连接。",
		["Send an expanding wave from each click or tap."] = "每次点击或触摸时产生向外扩散的波纹。",
		["Cursor Keybind"] = "光标快捷键",
		["Hold to unlock the cursor without opening the menu."] = "按住以释放光标，无需打开菜单。",
		["Free Cursor"] = "自由光标",
		["Show and unlock the cursor while the menu is open."] = "菜单打开时显示并解锁光标。",
		["The keybind menu is open. Press Next to learn its buttons."] = "按键菜单已打开。点击下一步了解各个按钮。",
		["Add key assigns a keyboard key, mouse button or gamepad button. Toggle switches on/off, Hold works while pressed, and Click runs once. Assigning a key is optional for this tour."] = "Add key 可分配键盘、鼠标或手柄按键。Toggle 切换，Hold 按住生效，Click 执行一次。教学中无需实际分配按键。",
		["Pin adds this action to the keybind list even without an assigned key. Press the highlighted pin to try it with the tutorial action."] = "Pin 可将操作固定到按键列表，即使没有分配按键。点击高亮的固定按钮试试教学操作。",
		["Pinned. This action can appear in the keybind list without a keyboard key. Press Next to try Run action."] = "已固定。该操作无需键盘按键也能显示在列表中。点击下一步试用 Run action。",
		["Run action activates the bind once without pressing its assigned key. Press the highlighted button to run the tutorial action."] = "Run action 可直接执行一次按键操作，无需按分配的键。点击高亮按钮执行教学操作。",
		["The action ran once. You can use Run action on a phone without assigning a keyboard key."] = "操作已执行一次。在手机上无需分配键盘按键也可使用 Run action。",
		["Hold one spot on the highlighted row without moving your finger to open the keybind menu. To read a tooltip instead, hold and move your finger slightly."] = "在高亮行的同一位置按住手指不动可打开按键菜单。要阅读提示，请按住并轻轻移动手指。",
		["Add key assigns a key. Toggle switches on/off, Hold works while pressed, and Click runs once. Run action runs the control immediately. Pin keeps it in the keybind list even without an assigned key."] = "Add key 用于分配按键。Toggle 切换开关，Hold 按住生效，Click 执行一次。Run action 立即执行操作。Pin 可将项目固定到按键列表，即使尚未分配按键。",
		["Keybind list"] = "按键列表",
		["Enable the highlighted KEYBIND LIST switch to show actions outside the main menu."] = "开启高亮的按键列表开关，在主菜单外显示操作。",
		["The keybind list is enabled. Press Next to continue."] = "按键列表已开启。点击下一步。",
		["Enable Show Unpinned to include assigned binds that are not pinned. The temporary Tutorial action has an example bind."] = "开启 Show Unpinned，显示已分配但未固定的按键。临时教学操作已设置一个示例按键。",
		["Unpinned binds are visible. Next, try the temporary action in the list."] = "未固定的按键已显示。接下来试试列表中的临时操作。",
		["Try the keybind list"] = "试用按键列表",
		["Press Tutorial action in the keybind list. It only shows a success notification. The main menu is hidden for this step so it does not cover the list."] = "在按键列表中点击“教学操作”。它只会显示成功通知。本步骤会隐藏主菜单，以免遮挡列表。",
		["Success. You ran the test action from the keybind list. The temporary action is removed when the tour ends."] = "成功！你已从按键列表执行教学操作。教学结束后会移除这个临时操作。",
		["Hold the highlighted element and move your finger slightly while keeping it on the row to read its tooltip. Holding one spot opens the keybind menu. Read the tooltip for two seconds."] = "按住高亮项目并在行内轻轻移动手指可阅读提示。保持同一位置不动会打开按键菜单。请阅读提示两秒。",
		["Tutorial action"] = "教学操作",
		["A temporary action used only during the tour."] = "仅在教学期间使用的临时操作。",
		["Test action pressed successfully."] = "教学按钮已成功点击。",
		["Preview Settings"] = "预览设置",
		["Preview Visibility"] = "预览可见性",
		Visible = "可见",
		Hidden = "遮挡",
		["Preview the visible or hidden Highlight colors."] = "预览角色可见或被遮挡时的高亮颜色。",
		["Adjust the preview rig and rotation."] = "调整预览角色和旋转角度。",
		["Visibility Origin"] = "可见性检测起点",
		Camera = "相机",
		Head = "头部",
		["Check visibility from the camera or your head."] = "从相机或自己角色的头部检测可见性。",
		["Change On Visibility"] = "随可见性变色",
		["Switch fill and outline colors when hidden."] = "被遮挡时切换填充和轮廓颜色。",
		["Outline Visible"] = "可见轮廓",
		["Outline Hidden"] = "遮挡轮廓",
		["Skeleton Style"] = "骨架样式",
		Detailed = "详细",
		Simple = "简化",
		["Choose the skeleton silhouette."] = "选择骨架轮廓样式。",
		["Head Circle"] = "头部圆圈",
		["Hollow Lines"] = "空心线条",
		["Show the head as a circle."] = "用圆圈显示头部。",
		["Draw hollow skeleton lines."] = "绘制空心骨架线条。",
		Skeleton = "骨架",
		["Preview Rig"] = "预览角色类型",
		["Choose the preview character."] = "选择预览中的角色类型。",
		["Freeze current preview values."] = "冻结当前预览数值。",
		Snow = "雪",
		["Toggle preview snow."] = "切换预览中的降雪效果。",
		["Done. The feature's settings are open. Close this panel or press Next to continue."] = "完成。功能设置已打开。关闭此面板或点击“下一步”继续。",
		["Close this panel or press Next to continue."] = "关闭此面板或点击“下一步”继续。",
		["Hover over the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "将鼠标移到高亮元素上，阅读提示和 Risky 等标记。保持提示显示两秒即可完成此步骤。",
		["Hold your finger on the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "用手指按住高亮元素，阅读提示和 Risky 等标记。保持提示显示两秒即可完成此步骤。",
		["Done. You have read the tooltip and its marks. Press Next to continue."] = "完成。你已阅读提示及其标记。点击“下一步”继续。",
		["Hover over the highlighted element and pause briefly to see its tooltip. Descriptions and warning marks explain the feature and its risks."] = "将鼠标移到高亮元素上并稍作停留，即可查看提示。说明和警告会解释功能及其风险。",
		["Keep a finger on the highlighted element briefly to see its tooltip. A longer hold opens keybind settings. Descriptions and warning marks explain the feature and its risks."] = "手指在高亮元素上短暂停留即可查看提示，长按则会打开按键绑定设置。说明和警告会解释功能及其风险。",
		["Using any scripts may lead to a ban, as games actively fight their use. A moderator or anti-cheat system may ban you for conspicuous behavior and using cheats.\n\nIt is best to use the script on an alternate account.\n\nVisit our Discord server and read the game guides and menu tooltips before using features."] = "使用任何脚本都可能导致封号，因为游戏会打击此类行为。过于张扬的行为和使用作弊功能可能导致管理员或反作弊系统封禁你的账号。\n\n建议在小号上使用脚本。\n\n使用功能前，请访问我们的 Discord 服务器，阅读游戏指南和菜单提示。",
		["Tap the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "点击高亮的设置按钮，打开此功能的子菜单。无需启用功能。",
		["Click the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "单击高亮的设置按钮，打开此功能的子菜单。无需启用功能。",
		["Settings are open. This panel contains options for this feature. Tap or click outside to close it; Next continues the tour."] = "设置已打开，此面板包含该功能的选项。点击面板外可关闭；点击“下一步”继续教程。",
		["Almost any control can have a keybind. Hold the empty area of this highlighted row for half a second to open its keybind menu."] = "几乎所有控件都可以绑定按键。长按高亮行的空白区域半秒，打开按键绑定菜单。",
		["Almost any control can have a keybind. Right-click the empty area of this highlighted row to open its keybind menu."] = "几乎所有控件都可以绑定按键。右键单击高亮行的空白区域，打开按键绑定菜单。",
		["You opened the keybind menu. Add key assigns a key. Toggle switches on/off; Hold works while pressed; Click runs once. Assigning a key is optional for this tour."] = "你已打开按键绑定菜单。“添加按键”可指定按键。Toggle 切换开关；Hold 按住时生效；Click 执行一次。本教程不要求实际绑定按键。",
		["Tap this floating button to hide the menu, then tap it again to bring the menu back. You can drag it; Mobile Button Static locks its position."] = "点击此悬浮按钮隐藏菜单，再次点击即可重新打开。可拖动按钮；“固定移动按钮”可锁定其位置。",
		["Press the key shown below to hide the menu, then press it again to bring the menu back. Click the highlighted key field if you want to change it."] = "按下方显示的按键隐藏菜单，再按一次重新打开。如需修改按键，请点击高亮的按键框。",
		["No menu key is assigned. Click the highlighted field and press a key, or continue with Next."] = "尚未设置菜单按键。点击高亮的输入框后按一个键，或点击“下一步”继续。",
		["Menu key"] = "菜单按键",
		["Well done. You can now hide and reopen the menu whenever you need."] = "完成。现在你可以随时隐藏并重新打开菜单。",
		["The menu is hidden. Tap the floating button again to reopen it."] = "菜单已隐藏。再次点击悬浮按钮重新打开。",
		["The menu is hidden. Press the same menu key again to reopen it."] = "菜单已隐藏。再次按相同的菜单按键重新打开。",
		["These are the feature's settings. Tap this gear to open or close its submenu. Tapping outside also closes it."] = "这是此功能的设置。轻触齿轮可打开或关闭子菜单，轻触外部也可关闭。",
		["These are the feature's settings. Click this gear to open or close its submenu. Clicking outside also closes it."] = "这是此功能的设置。点击齿轮可打开或关闭子菜单，点击外部也可关闭。",
		["Keybind settings are open. Tap Add key to assign a key, then choose Toggle, Hold, or Click. Hold a row to open this panel again."] = "快捷键设置已打开。轻触“添加按键”并选择切换、按住或单击模式。长按功能行可再次打开此面板。",
		["Keybind settings are open. Click Add key to assign a key, then choose Toggle, Hold, or Click. Right-click a row to open this panel again."] = "快捷键设置已打开。点击“添加按键”并选择切换、按住或单击模式。右键点击功能行可再次打开此面板。",
		["Modal Window"] = "模态窗口",
		Confirm = "确认",
		Yes = "是",
		No = "否",
		Next = "下一步",
		Back = "上一步",
		Skip = "跳过",
		Finish = "完成",
		["Choose a language to continue."] = "请选择语言以继续。",
		["Before you start"] = "开始之前",
		["Using this script may result in a ban. This is expected: games do not allow unauthorized scripts.\n\nPlease visit our Discord server and read the game guides and menu tooltips before using features."] = "使用此脚本可能导致封禁。这属于预期风险：游戏不允许使用未经授权的脚本。\n\n请访问我们的 Discord 服务器，阅读游戏指南和菜单提示后再启用功能。",
		["Quick tour"] = "菜单导览",
		["Would you like a quick tour of the menu?"] = "要查看简短的菜单使用教程吗？",
		["Replay tutorial"] = "重新查看教程",
		["Take a guided tour of the menu."] = "查看菜单使用教程。",
		Navigation = "导航",
		["The sidebar switches between game tools. Each page groups related features into sections."] = "侧边栏用于切换功能页面。每页按类别组织相关功能。",
		Submenus = "子菜单",
		["Tap this gear to open the feature's settings. Tap outside its submenu to close it."] = "轻触齿轮打开此功能的设置。轻触子菜单外部即可关闭。",
		["Click this gear to open the feature's settings. Click outside its submenu to close it."] = "点击齿轮打开此功能的设置。点击子菜单外部即可关闭。",
		["Hold the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "长按此行的空白区域打开快捷键设置。选择按键及切换、按住或单击模式。",
		["Right-click the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "右键点击此行的空白区域打开快捷键设置。选择按键及切换、按住或单击模式。",
		["This gear opens library settings, including language, appearance and menu controls."] = "此齿轮打开界面设置，包括语言、外观和菜单控制。",
		["Open this list to change the interface language at any time."] = "随时打开此列表即可更改界面语言。",
		["Menu button"] = "菜单按钮",
		["Tap this button to show or hide the menu. Drag it to move it; Mobile Button Static locks its position."] = "轻触此按钮显示或隐藏菜单。拖动可移动按钮；启用固定按钮选项可锁定其位置。",
		["Click the key label, then press the key you want to use to show or hide the menu."] = "点击按键标签，然后按下用于显示或隐藏菜单的按键。",
		Search = "搜索",
		["Use search to find a feature by its name without browsing every section."] = "使用搜索按名称查找功能，无需逐一浏览各个分区。",
		Tooltips = "提示",
		["Read feature descriptions and warning marks before enabling a feature. They explain its behavior and risks."] = "启用功能前请阅读说明与警告标记，以了解功能行为和相关风险。",
		["You can start this tour again from GENERAL in library settings."] = "您可以在界面设置的 GENERAL 分区重新开始此教程。",
		["Gradient Colors"] = "颜色",
		["Gradient Code"] = "代码",
		Palette = "调色板",
		Recent = "最近使用",
		["Click: color · Drag: move"] = "点击选色 · 拖动调整位置",
		["Click the strip to add a point."] = "点击色条添加节点。",
		["Copy this code into another gradient."] = "将此代码复制到另一个渐变。",
		["Copy gradient code."] = "复制渐变代码。",
		Copied = "已复制",
		["Gradient Preset"] = "渐变预设",
		Linear = "线性",
		Mirrored = "镜像",
		Band = "色带",
		Spectrum = "彩虹",
		Gradient = "渐变",
		["Point Color"] = "节点颜色",
		["Point Position"] = "节点位置",
		["Point Opacity"] = "不透明度",
		["Remove Point"] = "删除节点",
		["Click the strip to add a point. Drag a point to move it."] = "点击色条添加节点，拖动节点调整位置。",
		["Edit the gradient colors and animation."] = "调整渐变颜色和动画。",
		Angle = "角度",
		Animation = "动画",
		Still = "静止",
		Rotate = "旋转",
		Wave = "波动",
		Swing = "摆动",
		["Animation Speed"] = "动画速度",
		Sync = "同步",
		Reverse = "反向",
		["Swing Range"] = "摆动幅度",
		["Wave Travel"] = "波动范围",
		["One Direction"] = "单向移动",
		["Keep the wave moving in one direction."] = "波动始终向同一方向移动，不会返回。",
		["BBC TIP"] = "提示",
		Loading = "加载中",
		["Your saved settings are applied automatically."] = "已保存的设置会自动应用。",
		["Building interface"] = "正在准备界面",
		["Initializing controls"] = "正在应用设置",
		Preparing = "准备中",
		Ready = "就绪",
		["You can hover unavailable features to see why they are locked."] = "将鼠标悬停在不可用的功能上，即可查看原因。",
		WATERMARK = "水印",
		Position = "位置",
		["Top Right"] = "右上角",
		["Top Left"] = "左上角",
		["Bottom Right"] = "右下角",
		["Bottom Left"] = "左下角",
		["Edge Margin"] = "边距",
		["Visible Fields"] = "显示内容",
		["Script Name"] = "脚本名称",
		FPS = "FPS",
		Ping = "延迟",
		Clock = "时间",
		Scale = "缩放",
		["Custom Accent"] = "自定义强调色",
		["Show the BBC HUB info bar."] = "显示 BBC HUB 信息栏。",
		["Locks the watermark in place."] = "固定水印，禁止拖动。",
		["Choose the watermark's screen corner."] = "选择信息栏所在的屏幕角落。",
		["Distance from the screen edges."] = "与屏幕边缘的距离。",
		["Show the script name beside the logo."] = "在标志旁显示脚本名称。",
		["Show frames per second."] = "显示每秒帧数。",
		["Show network latency in milliseconds."] = "显示网络延迟，单位为毫秒。",
		["Show your local time."] = "显示本地时间。",
		["Resize the whole watermark."] = "调整整个信息栏的大小。",
		["Add a soft shadow beneath the watermark."] = "为信息栏添加柔和阴影。",
		["Use your own accent instead of the theme color."] = "使用自选强调色，而非主题色。",
		Configs = "配置",
		["Search..."] = "搜索…",
		["+  Add key"] = "+  添加按键",
		["Run action"] = "执行操作",
		["Also trigger when the game handles this key."] = "即使游戏已处理该按键，也触发此快捷键。",
		["Pin to keybind list"] = "固定到快捷键列表",
		["Unpin from keybind list"] = "从快捷键列表取消固定",
		["Bunny Hop"] = "连跳",
		["Noob Mode"] = "新手模式",
		["Crouch Assist"] = "低矮通道辅助",
		["Third Person"] = "第三人称",
		["Show Target"] = "显示目标",
		["Team Check"] = "队伍检查",
		["Fov Circle"] = "FOV 圆圈",
		["World Preset"] = "世界预设",
		["Apply World Preset"] = "应用预设",
		["Custom Lighting"] = "自定义光照",
		["WORLD SETTINGS"] = "世界设置",
		Bloom = "泛光",
		["Sun Rays"] = "阳光射线",
		Blur = "模糊",
		["Depth Of Field"] = "景深",
		["Color Correction"] = "颜色校正",
		["Player Light"] = "玩家照明",
		GENERAL = "常规",
		APPEARANCE = "外观",
		["KEYBIND LIST"] = "快捷键列表",
		DEBUG = "调试",
		Language = "语言",
		["UI Keybind"] = "菜单快捷键",
		["Hide Controls"] = "隐藏不可用项",
		["Mobile Button Static"] = "固定移动菜单按钮",
		["Log Out"] = "退出",
		["Log Out Failed"] = "退出失败",
		Theme = "主题",
		Font = "字体",
		Shadow = "阴影",
		Color = "颜色",
		["Blur Radius"] = "阴影模糊",
		Transparency = "透明度",
		["Offset X"] = "X 偏移",
		["Offset Y"] = "Y 偏移",
		["Spread X"] = "X 扩展",
		["Spread Y"] = "Y 扩展",
		["Theme Colors"] = "主题颜色",
		["Show Mode"] = "显示模式",
		["Show Settings"] = "设置图标",
		["Show Unpinned"] = "显示未固定项",
		Static = "固定",
		Width = "宽度",
		["Max Height"] = "最大高度",
		["Background Transparency"] = "背景透明度",
		["Text Transparency"] = "文字透明度",
		["Stroke Transparency"] = "边框透明度",
		["Corner Radius"] = "圆角半径",
		Colors = "颜色",
		["Background Color"] = "背景颜色",
		["Stroke Color"] = "边框颜色",
		["Text Color"] = "文字颜色",
		["Inactive Color"] = "未激活颜色",
		["Active Color"] = "激活颜色",
		["Debug Mode"] = "调试模式",
		["Profiler Labels"] = "性能分析标记",
		["Log Stats"] = "输出统计",
		Keybinds = "快捷键列表\t",
		None = "无",
		Enabled = "已启用",
		Disabled = "已禁用",
		Toggle = "切换",
		Hold = "按住",
		Click = "点击",
		["Press a key..."] = "请按一个键…",
		Settings = "设置",
		Home = "主页",
		Combat = "战斗",
		Visuals = "视觉",
		Player = "玩家",
		Skins = "皮肤",
		World = "世界",
		Misc = "其他",
		COMBAT = "战斗",
		VISUALS = "视觉",
		PLAYER = "玩家",
		SKINS = "皮肤",
		WORLD = "世界",
		MISC = "其他",
		Main = "主背景",
		Second = "主题强调色",
		Accent = "指示器颜色",
		Text = "文字",
		SecondText = "次要文字",
		Stroke = "边框",
		HoverStroke = "悬停边框",
		BackgroundSection = "分区背景",
		Default = "默认",
		Custom = "自定义",
		Dark = "深色",
		Light = "浅色",
		Risky = "风险",
		Costly = "性能开销",
		Premium = "高级",
		Unavailable = "不可用",
		["Change key"] = "更改按键",
		["Change activation mode"] = "更改激活模式",
		["Change slider action"] = "更改滑块操作",
		["Change selection action"] = "更改选择操作",
		["Choose values for this key"] = "选择此按键对应的选项",
		["Toggle selection"] = "切换",
		Add = "添加",
		Remove = "移除",
		Set = "设为",
		Values = "选项",
		Decrease = "减小",
		Increase = "增大",
		Amount = "变化量",
		Value = "数值",
		["Set the slider to this value."] = "将滑块设为此数值。",
		["Change the slider by this amount."] = "按此变化量调整滑块数值。",
		["Remove key"] = "移除按键",
		["Add key"] = "添加按键",
		["Select saved config"] = "选择配置",
		["Change config name"] = "重命名配置",
		["Save current values"] = "保存设置",
		["Load selected config"] = "加载配置",
		["Delete selected config"] = "删除配置",
		["Reset all values"] = "重置设置",
		["Clear all keybinds"] = "清除快捷键",
		["Hide controls that are not available in the current context."] = "隐藏当前不可用的功能。",
		["For example premium features on free version"] = "例如免费版中的高级功能。",
		["Locks the mobile menu button in place so it cannot be dragged"] = "固定菜单按钮的位置。",
		["Forget the saved loader key and fully unload BBC Hub. The loader will open on the next execution."] = "清除密钥并关闭菜单，下次启动需重新登录。",
		["Adds a native shadow below the main window"] = "为窗口添加阴影。",
		["Locks the Keybind List in place so it cannot be dragged"] = "固定快捷键列表的位置。",
		["This function may get you banned."] = "此功能可能导致封禁。",
		["This function uses a lot of resources and may cause lag. Use it wisely."] = "此功能可能降低帧率。",
		["This function requires BBC Premium."] = "需要 BBC Premium。",
		["Your executor does not support the functions required by this feature."] = "当前执行器不支持此功能。",
		["Master switch for every diagnostic below."] = "启用诊断。",
		["leave it off during normal play, the profiler labels are not free"] = "正常游戏时建议关闭。",
		["Emit MicroProfiler labels for hover scans, theme passes, sounds, config saves and every element callback and render."] = "显示性能分析标记。",
		["needs Debug Mode on"] = "需要启用调试模式。",
		["Print pointer, theme and element counts."] = "输出界面统计。",
		["read Targets and Largest Bucket first when hover starts costing frame time"] = "出现卡顿时请查看 Targets 和 Largest Bucket。",
		["Show how each bind activates."] = "显示每个快捷键的触发方式。",
		["Show settings icons for controls with a submenu."] = "为有子菜单的功能显示设置图标。",
		["Include binds not pinned to this list."] = "同时显示未固定到列表的快捷键。",
	}
end

-- --------------------------------------------------------------------------
-- LocaleRU
-- Russian strings
-- --------------------------------------------------------------------------
local function buildLocaleRU(VM)
	return {
		Logo = "Логотип",
		["Choose an animated cube or the BBC HUB logo."] = "Выберите вращающийся куб или логотип BBC HUB.",
		["Add an outline around the text."] = "Добавляет обводку текста.",
		["Text Position"] = "Положение текста",
		["Top Outside"] = "Снаружи сверху",
		["Bottom Outside"] = "Снаружи снизу",
		["Left Outside"] = "Снаружи слева",
		["Right Outside"] = "Снаружи справа",
		["Left Inside"] = "Внутри слева",
		["Right Inside"] = "Внутри справа",
		["Vertical Alignment"] = "Положение по высоте",
		["Align this text to the top, middle or bottom of the box."] = "Размещает этот текст сверху, по центру или снизу бокса.",
		["Place the text inside or outside the box."] = "Размещает текст внутри или снаружи бокса.",
		["Animation Mode"] = "Вид анимации",
		["Use a different color when hidden."] = "Использует другой цвет, когда объект скрыт.",
		["Show an outline around the bar."] = "Показывает обводку полосы.",
		["Preview visible and hidden colors."] = "Показывает цвета для видимых и скрытых объектов.",
		Cube = "Куб",
		["Logo Style"] = "Стиль логотипа",
		Classic = "Классический",
		["Choose the classic logo or a cube beside BBC HUB."] = "Выберите привычный логотип или куб рядом с BBC HUB.",
		["Show the animated cube."] = "Показывает вращающийся куб.",
		["Static Borders"] = "Статичная обводка",
		["Use the selected border color without gradients or animation."] = "Использует выбранный цвет обводки без градиента и анимации.",
		Curve = "Кривая",
		Progress = "Прогресс",
		Response = "Отклик",
		Preview = "Предпросмотр",
		Soft = "Мягкая",
		Fast = "Быстрая",
		["S-Curve"] = "S-кривая",
		["Drag the points to shape the curve."] = "Перетаскивайте точки, чтобы изменить форму кривой.",
		["Config Name"] = "Название конфига",
		["Select Config"] = "Выбрать конфиг",
		["Save Config"] = "Сохранить конфиг",
		["Load Config"] = "Загрузить конфиг",
		["Delete Config"] = "Удалить конфиг",
		["Reset Values"] = "Сбросить настройки",
		["Reset Keybinds"] = "Сбросить бинды",
		["Overwrite Config"] = "Перезаписать конфиг",
		["Replace Saved Settings?"] = "Заменить сохранённые настройки?",
		["Replace Current Settings?"] = "Заменить текущие настройки?",
		["Delete This Config?"] = "Удалить этот конфиг?",
		["Restore Default Settings?"] = "Вернуть настройки по умолчанию?",
		["Clear All Keybinds?"] = "Удалить все бинды?",
		Apply = "Применить",
		Cancel = "Отмена",
		Save = "Сохранить",
		Load = "Загрузить",
		Delete = "Удалить",
		Reset = "Сброс",
		["Default Settings Restored"] = "Настройки по умолчанию восстановлены",
		["Keybinds Cleared"] = "Бинды удалены",
		["No Configs Found"] = "Конфиги не найдены",
		Background = "Фон",
		["Background Fade"] = "Прозр. фона",
		Display = "Показывать",
		["Adjust background transparency."] = "Изменяет прозрачность фона.",
		["Interactive Background"] = "Интерактивный фон",
		["Show an interactive pattern behind the main window controls."] = "Показывает интерактивный узор на фоне главного окна.",
		Pattern = "Узор",
		Hexagons = "Хексагоны",
		Squares = "Квадраты",
		Triangles = "Треугольники",
		["Cell Size"] = "Размер сетки",
		["Dot Size"] = "Размер точек",
		["Line Width"] = "Толщина линий",
		Opacity = "Непрозрачность",
		["Hover Radius"] = "Радиус реакции",
		Strength = "Сила реакции",
		["Wave Speed"] = "Скорость волны",
		Drift = "Движение фона",
		["Cursor Links"] = "Связи с курсором",
		["Click Waves"] = "Волны нажатия",
		["Custom Color"] = "Свой цвет",
		["Use your own background color instead of the theme color."] = "Использует свой цвет фона вместо цвета темы.",
		["Choose the color used when Custom Color is enabled."] = "Выбирает цвет, применяемый при включённом «Свой цвет».",
		["Set background opacity: 0% hides it, 100% makes the grid solid."] = "Непрозрачность фона: 0% скрывает его, 100% делает сетку непрозрачной.",
		["Choose hexagons, squares or triangles."] = "Выбирает узор: хексагоны, квадраты или треугольники.",
		["Change grid spacing. Larger cells show fewer shapes."] = "Меняет размер ячеек. Чем они крупнее, тем меньше фигур на фоне.",
		["Change dot diameter. Set 0 to hide the dots."] = "Меняет диаметр точек. Значение 0 скрывает точки.",
		["Change the thickness of grid lines and cursor links."] = "Меняет толщину линий сетки и связей с курсором.",
		["Change how far the background reacts to the cursor."] = "Меняет радиус реакции фона на курсор.",
		["Change how strongly the cursor pushes the grid."] = "Меняет силу отталкивания сетки от курсора.",
		["Change how fast click waves travel."] = "Меняет скорость распространения волн от нажатий.",
		["Let the grid slowly move across the background."] = "Включает плавное движение сетки на фоне.",
		["Draw connections from nearby points to the cursor."] = "Соединяет ближайшие точки линиями с курсором.",
		["Send an expanding wave from each click or tap."] = "Создаёт расходящуюся волну при каждом клике или касании.",
		["Cursor Keybind"] = "Клавиша курсора",
		["Hold to unlock the cursor without opening the menu."] = "Удерживайте, чтобы освободить курсор без открытия меню.",
		["Free Cursor"] = "Свободный курсор",
		["Show and unlock the cursor while the menu is open."] = "Показывает и освобождает курсор при открытом меню.",
		["The keybind menu is open. Press Next to learn its buttons."] = "Меню биндов открыто. Нажмите «Далее», чтобы узнать о его кнопках.",
		["Add key assigns a keyboard key, mouse button or gamepad button. Toggle switches on/off, Hold works while pressed, and Click runs once. Assigning a key is optional for this tour."] = "«Добавить клавишу» назначает клавишу клавиатуры, кнопку мыши или геймпада. «Вкл/выкл» переключает состояние, «Удерж.» работает при удержании, «Нажатие» запускает действие один раз. В обучении назначать клавишу необязательно.",
		["Pin adds this action to the keybind list even without an assigned key. Press the highlighted pin to try it with the tutorial action."] = "Закрепление добавляет действие в список биндов даже без назначенной клавиши. Нажмите выделенную кнопку закрепления, чтобы попробовать на тестовом действии.",
		["Pinned. This action can appear in the keybind list without a keyboard key. Press Next to try Run action."] = "Закреплено. Действие может отображаться в списке биндов без клавиши клавиатуры. Нажмите «Далее», чтобы попробовать «Выполнить действие».",
		["Run action activates the bind once without pressing its assigned key. Press the highlighted button to run the tutorial action."] = "«Выполнить действие» однократно запускает бинд без нажатия назначенной клавиши. Нажмите выделенную кнопку, чтобы запустить тестовое действие.",
		["The action ran once. You can use Run action on a phone without assigning a keyboard key."] = "Действие выполнено один раз. На телефоне кнопку «Выполнить действие» можно использовать без назначения клавиши клавиатуры.",
		["Hold one spot on the highlighted row without moving your finger to open the keybind menu. To read a tooltip instead, hold and move your finger slightly."] = "Чтобы открыть меню бинда, удерживайте палец на одном месте выделенной строки. Чтобы прочитать подсказку, удерживайте и немного сместите палец.",
		["Add key assigns a key. Toggle switches on/off, Hold works while pressed, and Click runs once. Run action runs the control immediately. Pin keeps it in the keybind list even without an assigned key."] = "«Добавить клавишу» задаёт бинд. «Вкл/выкл» переключает состояние, «Удерж.» работает при удержании, «Нажатие» запускает один раз. «Выполнить действие» сразу запускает бинд. Закрепление оставляет его в списке даже без назначенной клавиши.",
		["Keybind list"] = "Список биндов",
		["Enable the highlighted KEYBIND LIST switch to show actions outside the main menu."] = "Включите выделенный переключатель списка биндов, чтобы видеть действия вне главного меню.",
		["The keybind list is enabled. Press Next to continue."] = "Список биндов включён. Нажмите «Далее».",
		["Enable Show Unpinned to include assigned binds that are not pinned. The temporary Tutorial action has an example bind."] = "Включите «Незакреплённые», чтобы видеть назначенные, но незакреплённые бинды. У временного тестового действия уже есть пример бинда.",
		["Unpinned binds are visible. Next, try the temporary action in the list."] = "Незакреплённые бинды видны. Теперь попробуйте тестовое действие в списке.",
		["Try the keybind list"] = "Проверка списка биндов",
		["Press Tutorial action in the keybind list. It only shows a success notification. The main menu is hidden for this step so it does not cover the list."] = "Нажмите «Тестовое действие» в списке биндов. Появится только уведомление об успехе. Главное меню на этом шаге скрыто, чтобы не закрывать список.",
		["Success. You ran the test action from the keybind list. The temporary action is removed when the tour ends."] = "Готово! Вы запустили тестовое действие из списка биндов. После обучения оно будет удалено.",
		["Hold the highlighted element and move your finger slightly while keeping it on the row to read its tooltip. Holding one spot opens the keybind menu. Read the tooltip for two seconds."] = "Удерживайте выделенный элемент и немного сместите палец, не выходя за строку: появится подсказка. Удержание на одном месте открывает меню бинда. Читайте подсказку две секунды.",
		["Tutorial action"] = "Тестовое действие",
		["A temporary action used only during the tour."] = "Временное действие для обучения.",
		["Test action pressed successfully."] = "Тестовая кнопка успешно нажата.",
		["Preview Settings"] = "Настройки превью",
		["Preview Visibility"] = "Видимость в превью",
		Visible = "Видимый",
		Hidden = "Скрытый",
		["Preview the visible or hidden Highlight colors."] = "Показывает цвета Highlight для видимого или скрытого персонажа.",
		["Adjust the preview rig and rotation."] = "Настройте персонажа и поворот превью.",
		["Visibility Origin"] = "Начало проверки видимости",
		Camera = "Камера",
		Head = "Голова",
		["Check visibility from the camera or your head."] = "Проверяет видимость от камеры или головы вашего персонажа.",
		["Change On Visibility"] = "Менять по видимости",
		["Switch fill and outline colors when hidden."] = "Меняет цвета заливки и контура за препятствиями.",
		["Outline Visible"] = "Контур видимого",
		["Outline Hidden"] = "Контур скрытого",
		["Skeleton Style"] = "Стиль скелета",
		Detailed = "Подробный",
		Simple = "Упрощённый",
		["Choose the skeleton silhouette."] = "Выберите силуэт скелета.",
		["Head Circle"] = "Голова кружком",
		["Hollow Lines"] = "Полые линии",
		["Show the head as a circle."] = "Отображает голову кружком.",
		["Draw hollow skeleton lines."] = "Рисует линии скелета с пустой серединой.",
		Skeleton = "Скелет",
		["Preview Rig"] = "Тип персонажа",
		["Choose the preview character."] = "Выберите персонажа для превью.",
		["Freeze current preview values."] = "Замораживает текущие значения в превью.",
		Snow = "Снег",
		["Toggle preview snow."] = "Включает снег в превью.",
		["Done. The feature's settings are open. Close this panel or press Next to continue."] = "Готово. Настройки функции открыты. Закройте сабменю или нажмите «Далее», чтобы продолжить.",
		["Close this panel or press Next to continue."] = "Закройте это меню или нажмите «Далее», чтобы продолжить.",
		["Hover over the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "Наведите курсор на выделенный элемент, чтобы прочитать подсказку и пометки, например Risky. Держите подсказку открытой две секунды, чтобы завершить этот шаг.",
		["Hold your finger on the highlighted element to read its tooltip and marks, such as Risky. Keep the tooltip visible for two seconds to complete this step."] = "Удерживайте палец на выделенном элементе, чтобы прочитать подсказку и пометки, например Risky. Держите подсказку открытой две секунды, чтобы завершить этот шаг.",
		["Done. You have read the tooltip and its marks. Press Next to continue."] = "Готово. Подсказка и её пометки прочитаны. Нажмите «Далее», чтобы продолжить.",
		["Hover over the highlighted element and pause briefly to see its tooltip. Descriptions and warning marks explain the feature and its risks."] = "Чтобы увидеть подсказку, наведите курсор на выделенный элемент и немного подождите. Описание и предупреждения объясняют работу функции и её риски.",
		["Keep a finger on the highlighted element briefly to see its tooltip. A longer hold opens keybind settings. Descriptions and warning marks explain the feature and its risks."] = "Чтобы увидеть подсказку, коснитесь выделенного элемента и ненадолго задержите палец. Долгое удержание открывает бинды. Описание и предупреждения объясняют работу функции и её риски.",
		["Using any scripts may lead to a ban, as games actively fight their use. A moderator or anti-cheat system may ban you for conspicuous behavior and using cheats.\n\nIt is best to use the script on an alternate account.\n\nVisit our Discord server and read the game guides and menu tooltips before using features."] = "Использование любых скриптов может привести к бану, так как игры с этим борются. Вас может забанить модератор или античит-система за слишком наглое поведение и использование читов.\n\nЛучше всего использовать скрипт на вашем твинк-аккаунте.\n\nПосетите наш Discord-сервер и ознакомьтесь с руководствами по играм и подсказками к меню перед использованием функций.",
		["Tap the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "Коснитесь выделенной кнопки настроек, чтобы открыть сабменю функции. Включать саму функцию не нужно.",
		["Click the highlighted settings button to open this feature's submenu. You do not need to enable the feature."] = "Нажмите выделенную кнопку настроек, чтобы открыть сабменю функции. Включать саму функцию не нужно.",
		["Settings are open. This panel contains options for this feature. Tap or click outside to close it; Next continues the tour."] = "Настройки открыты. Здесь находятся параметры этой функции. Нажатие вне сабменю закрывает его; «Далее» продолжает обучение.",
		["Almost any control can have a keybind. Hold the empty area of this highlighted row for half a second to open its keybind menu."] = "Практически любой элемент можно забиндить. Удерживайте свободную область выделенной строки полсекунды, чтобы открыть меню биндов.",
		["Almost any control can have a keybind. Right-click the empty area of this highlighted row to open its keybind menu."] = "Практически любой элемент можно забиндить. Нажмите ПКМ на свободной области выделенной строки, чтобы открыть меню биндов.",
		["You opened the keybind menu. Add key assigns a key. Toggle switches on/off; Hold works while pressed; Click runs once. Assigning a key is optional for this tour."] = "Вы открыли меню биндов. «Добавить клавишу» задаёт бинд. «Вкл/выкл» переключает состояние, «Удерж.» работает при удержании, «Нажатие» запускает действие один раз. Для обучения назначать клавишу необязательно.",
		["Tap this floating button to hide the menu, then tap it again to bring the menu back. You can drag it; Mobile Button Static locks its position."] = "Коснитесь плавающей кнопки, чтобы скрыть меню, затем нажмите её снова, чтобы вернуть меню. Кнопку можно перетаскивать; «Статичная кнопка» фиксирует её положение.",
		["Press the key shown below to hide the menu, then press it again to bring the menu back. Click the highlighted key field if you want to change it."] = "Нажмите указанную ниже клавишу, чтобы скрыть меню, затем нажмите её снова, чтобы вернуть меню. Для смены клавиши нажмите выделенное поле бинда.",
		["No menu key is assigned. Click the highlighted field and press a key, or continue with Next."] = "Клавиша меню не назначена. Нажмите выделенное поле и задайте клавишу либо продолжите кнопкой «Далее».",
		["Menu key"] = "Клавиша меню",
		["Well done. You can now hide and reopen the menu whenever you need."] = "Готово. Теперь вы знаете, как скрывать и снова открывать меню.",
		["The menu is hidden. Tap the floating button again to reopen it."] = "Меню скрыто. Коснитесь плавающей кнопки ещё раз, чтобы открыть его.",
		["The menu is hidden. Press the same menu key again to reopen it."] = "Меню скрыто. Нажмите ту же клавишу меню ещё раз, чтобы открыть его.",
		["These are the feature's settings. Tap this gear to open or close its submenu. Tapping outside also closes it."] = "Это настройки функции. Шестерёнка открывает и закрывает сабменю. Касание вне сабменю тоже закрывает его.",
		["These are the feature's settings. Click this gear to open or close its submenu. Clicking outside also closes it."] = "Это настройки функции. Шестерёнка открывает и закрывает сабменю. Нажатие вне сабменю тоже закрывает его.",
		["Keybind settings are open. Tap Add key to assign a key, then choose Toggle, Hold, or Click. Hold a row to open this panel again."] = "Панель биндов открыта. Нажмите «Добавить клавишу» и выберите режим: переключение, удержание или нажатие. Для повторного открытия удерживайте строку.",
		["Keybind settings are open. Click Add key to assign a key, then choose Toggle, Hold, or Click. Right-click a row to open this panel again."] = "Панель биндов открыта. Нажмите «Добавить клавишу» и выберите режим: переключение, удержание или нажатие. Для повторного открытия нажмите ПКМ на строке.",
		["Modal Window"] = "Модальное окно",
		Confirm = "Подтвердить",
		Yes = "Да",
		No = "Нет",
		Next = "Далее",
		Back = "Назад",
		Skip = "Пропустить",
		Finish = "Завершить",
		["Choose a language to continue."] = "Выберите язык, чтобы продолжить.",
		["Before you start"] = "Перед началом",
		["Using this script may result in a ban. This is expected: games do not allow unauthorized scripts.\n\nPlease visit our Discord server and read the game guides and menu tooltips before using features."] = "За использование этого скрипта вы можете получить бан. Это ожидаемо: игры не разрешают использовать сторонние скрипты.\n\nПосетите наш Discord-сервер и ознакомьтесь с руководствами по играм и подсказками к меню перед включением функций.",
		["Quick tour"] = "Знакомство с меню",
		["Would you like a quick tour of the menu?"] = "Хотите пройти короткое обучение по меню?",
		["Replay tutorial"] = "Пройти обучение",
		["Take a guided tour of the menu."] = "Пройти обучение по интерфейсу меню.",
		Navigation = "Навигация",
		["The sidebar switches between game tools. Each page groups related features into sections."] = "На боковой панели выбираются вкладки. На каждой вкладке функции собраны в разделы.",
		Submenus = "Сабменю",
		["Tap this gear to open the feature's settings. Tap outside its submenu to close it."] = "Коснитесь шестерёнки, чтобы открыть настройки функции. Коснитесь вне сабменю, чтобы закрыть его.",
		["Click this gear to open the feature's settings. Click outside its submenu to close it."] = "Нажмите на шестерёнку, чтобы открыть настройки функции. Нажмите вне сабменю, чтобы закрыть его.",
		["Hold the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "Удерживайте свободную область строки, чтобы открыть настройки биндов. Выберите клавишу и режим: переключение, удержание или нажатие.",
		["Right-click the unused area of this row to open keybind settings. Choose a key and its mode: Toggle, Hold, or Click."] = "Нажмите ПКМ на свободной области строки, чтобы открыть настройки биндов. Выберите клавишу и режим: переключение, удержание или нажатие.",
		["This gear opens library settings, including language, appearance and menu controls."] = "Эта шестерёнка открывает настройки библиотеки: язык, оформление и управление меню.",
		["Open this list to change the interface language at any time."] = "В этом списке можно в любой момент сменить язык интерфейса.",
		["Menu button"] = "Кнопка меню",
		["Tap this button to show or hide the menu. Drag it to move it; Mobile Button Static locks its position."] = "Коснитесь кнопки, чтобы показать или скрыть меню. Перетаскивайте её для перемещения. «Статичная кнопка» фиксирует положение.",
		["Click the key label, then press the key you want to use to show or hide the menu."] = "Нажмите на поле с клавишей, затем нажмите нужную клавишу для показа или скрытия меню.",
		Search = "Поиск",
		["Use search to find a feature by its name without browsing every section."] = "Поиск позволяет найти функцию по названию, не перебирая все разделы.",
		Tooltips = "Подсказки",
		["Read feature descriptions and warning marks before enabling a feature. They explain its behavior and risks."] = "Перед включением функции прочитайте описание и предупреждения. Они объясняют её работу и риски.",
		["You can start this tour again from GENERAL in library settings."] = "Это обучение можно повторить из раздела GENERAL в настройках библиотеки.",
		["Gradient Colors"] = "Цвета",
		["Gradient Code"] = "Код",
		Palette = "Палитра",
		Recent = "Недавние",
		["Click: color · Drag: move"] = "Клик: цвет · Тяните: позиция",
		["Click the strip to add a point."] = "Нажмите на полосу, чтобы добавить точку.",
		["Copy this code into another gradient."] = "Скопируйте этот код в другой градиент.",
		["Copy gradient code."] = "Скопировать код градиента.",
		Copied = "Скопировано",
		["Gradient Preset"] = "Шаблон",
		Linear = "Линейная",
		Mirrored = "Зеркальный",
		Band = "Полоса",
		Spectrum = "Радуга",
		Gradient = "Градиент",
		["Point Color"] = "Цвет точки",
		["Point Position"] = "Позиция точки",
		["Point Opacity"] = "Непрозрачность",
		["Remove Point"] = "Удалить точку",
		["Click the strip to add a point. Drag a point to move it."] = "Нажмите на полосу, чтобы добавить точку. Точки можно перетаскивать.",
		["Edit the gradient colors and animation."] = "Настроить цвета и анимацию градиента.",
		Angle = "Угол",
		Animation = "Анимация",
		Still = "Без анимации",
		["Solid Color"] = "Обычный",
		["Choose the selected point's color."] = "Выберите цвет текущей точки.",
		Rotate = "Вращение",
		Wave = "Волна",
		Swing = "Колебание",
		["Animation Speed"] = "Скорость",
		Sync = "Синхронизация",
		Reverse = "Обратно",
		["Swing Range"] = "Размах",
		["Wave Travel"] = "Сдвиг волны",
		["One Direction"] = "В одну сторону",
		["Keep the wave moving in one direction."] = "Волна движется в одну сторону без возврата.",
		["BBC TIP"] = "СОВЕТ",
		Loading = "Загрузка",
		["Your saved settings are applied automatically."] = "Сохранённые настройки применяются автоматически.",
		["Building interface"] = "Создание интерфейса",
		["Initializing controls"] = "Применение настроек",
		Preparing = "Подготовка",
		Ready = "Готово",
		["You can hover unavailable features to see why they are locked."] = "Наведите курсор на недоступную функцию, чтобы узнать причину.",
		WATERMARK = "ВАТЕРМАРКА",
		Position = "Положение",
		["Top Right"] = "Справа сверху",
		["Top Left"] = "Слева сверху",
		["Bottom Right"] = "Справа снизу",
		["Bottom Left"] = "Слева снизу",
		["Edge Margin"] = "Отступ от края",
		["Visible Fields"] = "Что показывать",
		["Script Name"] = "Название скрипта",
		FPS = "FPS",
		Ping = "Пинг",
		Clock = "Время",
		Scale = "Масштаб",
		["Custom Accent"] = "Свой акцент",
		["Show the BBC HUB info bar."] = "Показывает панель BBC HUB.",
		["Locks the watermark in place."] = "Закрепляет ватермарку.",
		["Choose the watermark's screen corner."] = "Выберите угол экрана для панели.",
		["Distance from the screen edges."] = "Расстояние от краёв экрана.",
		["Show the script name beside the logo."] = "Название скрипта рядом с логотипом.",
		["Show frames per second."] = "Показывает частоту кадров.",
		["Show network latency in milliseconds."] = "Показывает задержку в миллисекундах.",
		["Show your local time."] = "Показывает местное время.",
		["Resize the whole watermark."] = "Меняет размер всей панели.",
		["Add a soft shadow beneath the watermark."] = "Добавляет мягкую тень под панелью.",
		["Use your own accent instead of the theme color."] = "Свой цвет акцента вместо цвета темы.",
		Configs = "Конфиги",
		["Search..."] = "Поиск...",
		["+  Add key"] = "+  Добавить клавишу",
		["Run action"] = "Выполнить действие",
		["Also trigger when the game handles this key."] = "Бинд срабатывает, даже если игра уже обработала нажатие.",
		["Pin to keybind list"] = "Закрепить в списке биндов",
		["Unpin from keybind list"] = "Открепить от списка биндов",
		["Bunny Hop"] = "Банихоп",
		["Noob Mode"] = "Режим новичка",
		["Crouch Assist"] = "Помощь в проёмах",
		["Third Person"] = "Третье лицо",
		["Show Target"] = "Показывать цель",
		["Team Check"] = "Проверка команды",
		["Fov Circle"] = "Круг FOV",
		["World Preset"] = "Пресет мира",
		["Apply World Preset"] = "Применить пресет",
		["Custom Lighting"] = "Свое освещение",
		["WORLD SETTINGS"] = "НАСТРОЙКИ МИРА",
		Bloom = "Свечение",
		["Sun Rays"] = "Солнечные лучи",
		Blur = "Размытие",
		["Depth Of Field"] = "Глубина резкости",
		["Color Correction"] = "Цветокоррекция",
		["Player Light"] = "Свет над игроком",
		GENERAL = "ОБЩЕЕ",
		APPEARANCE = "ОФОРМЛЕНИЕ",
		["Hexagon Background"] = "Фон с хексагонами",
		["Show interactive hexagons behind the main window controls."] = "Показывает интерактивные хексагоны на фоне главного окна.",
		["KEYBIND LIST"] = "СПИСОК БИНДОВ",
		DEBUG = "ОТЛАДКА",
		Language = "Язык",
		["UI Keybind"] = "Клавиша меню",
		["Hide Controls"] = "Скрывать недоступные",
		["Mobile Button Static"] = "Закрепить кнопку",
		["Log Out"] = "Выйти",
		["Log Out Failed"] = "Ошибка выхода",
		Theme = "Тема",
		Font = "Шрифт",
		Shadow = "Тень",
		Color = "Цвет",
		["Blur Radius"] = "Размытие тени",
		Transparency = "Прозрачность",
		["Offset X"] = "Смещение X",
		["Offset Y"] = "Смещение Y",
		["Spread X"] = "Размер по X",
		["Spread Y"] = "Размер по Y",
		["Theme Colors"] = "Цвета темы",
		["Show Mode"] = "Режим бинда",
		["Show Settings"] = "Иконки настроек",
		["Show Unpinned"] = "Незакреплённые",
		Static = "Закрепить",
		Width = "Ширина",
		["Max Height"] = "Макс. высота",
		["Background Transparency"] = "Прозр. фона",
		["Text Transparency"] = "Прозр. текста",
		["Stroke Transparency"] = "Прозр. рамки",
		["Corner Radius"] = "Скругление",
		Colors = "Цвета",
		["Background Color"] = "Цвет фона",
		["Stroke Color"] = "Цвет рамки",
		["Text Color"] = "Цвет текста",
		["Inactive Color"] = "Неактивные",
		["Active Color"] = "Активные",
		["Debug Mode"] = "Режим отладки",
		["Profiler Labels"] = "Метки профайлера",
		["Log Stats"] = "Вывести статистику",
		Keybinds = "Бинды",
		None = "Нет",
		Enabled = "Включено",
		Disabled = "Выключено",
		Toggle = "Вкл/выкл",
		Hold = "Удерж.",
		Click = "Нажатие",
		["Press a key..."] = "Нажмите клавишу...",
		Settings = "Настройки",
		Home = "Главная",
		Combat = "Бой",
		Visuals = "Визуалы",
		Player = "Игрок",
		Skins = "Скины",
		World = "Мир",
		Misc = "Прочее",
		COMBAT = "БОЙ",
		VISUALS = "ВИЗУАЛЫ",
		PLAYER = "ИГРОК",
		SKINS = "СКИНЫ",
		WORLD = "МИР",
		MISC = "ПРОЧЕЕ",
		Main = "Основной фон",
		Second = "Акцент темы",
		Accent = "Цвет индикаторов",
		Text = "Текст",
		SecondText = "Второй текст",
		Stroke = "Рамка",
		HoverStroke = "Рамка наведения",
		BackgroundSection = "Фон секции",
		Default = "Стандартная",
		Custom = "Своя",
		Dark = "Тёмная",
		Light = "Светлая",
		Risky = "Риск",
		Costly = "Нагрузка",
		Premium = "Премиум",
		Unavailable = "Недоступно",
		["Change key"] = "Изменить клавишу",
		["Change activation mode"] = "Изменить режим",
		["Change slider action"] = "Изменить действие слайдера",
		["Change selection action"] = "Изменить действие выбора",
		["Choose values for this key"] = "Выбрать значения для этой клавиши",
		["Toggle selection"] = "Переключать",
		Add = "Добавить",
		Remove = "Убрать",
		Values = "Значения",
		Decrease = "Уменьшать",
		Increase = "Увеличивать",
		Set = "Установить",
		Amount = "Кол-во",
		Value = "Значение",
		["Set the slider to this value."] = "Установить это значение слайдера.",
		["Change the slider by this amount."] = "Изменить значение слайдера на это число.",
		["Remove key"] = "Удалить клавишу",
		["Add key"] = "Добавить клавишу",
		["Select saved config"] = "Выбрать конфиг",
		["Change config name"] = "Название конфига",
		["Save current values"] = "Сохранить настройки",
		["Load selected config"] = "Загрузить конфиг",
		["Delete selected config"] = "Удалить конфиг",
		["Reset all values"] = "Сбросить настройки",
		["Clear all keybinds"] = "Удалить все бинды",
		["Hide controls that are not available in the current context."] = "Скрывать недоступные функции.",
		["For example premium features on free version"] = "Например, премиум-функции без премиума.",
		["Locks the mobile menu button in place so it cannot be dragged"] = "Закрепить кнопку меню.",
		["Forget the saved loader key and fully unload BBC Hub. The loader will open on the next execution."] = "Удалить ключ и закрыть меню. При запуске потребуется вход.",
		["Adds a native shadow below the main window"] = "Добавить тень под окном.",
		["Locks the Keybind List in place so it cannot be dragged"] = "Закрепить список биндов.",
		["This function may get you banned."] = "Эта функция может привести к бану.",
		["This function uses a lot of resources and may cause lag. Use it wisely."] = "Функция может снижать FPS.",
		["This function requires BBC Premium."] = "Нужен BBC Premium.",
		["Your executor does not support the functions required by this feature."] = "Исполнитель не поддерживает эту функцию.",
		["Master switch for every diagnostic below."] = "Включить диагностику.",
		["leave it off during normal play, the profiler labels are not free"] = "Оставьте выключенным при обычной игре.",
		["Emit MicroProfiler labels for hover scans, theme passes, sounds, config saves and every element callback and render."] = "Показывать метки профилирования.",
		["needs Debug Mode on"] = "Нужен режим отладки.",
		["Print pointer, theme and element counts."] = "Вывести статистику интерфейса.",
		["read Targets and Largest Bucket first when hover starts costing frame time"] = "При просадках смотрите Targets и Largest Bucket.",
		["Show how each bind activates."] = "Показывать режим срабатывания бинда.",
		["Show settings icons for controls with a submenu."] = "Показывать иконки настройки функций с подменю.",
		["Include binds not pinned to this list."] = "Добавить в список незакреплённые бинды.",
	}
end

-- --------------------------------------------------------------------------
-- ThemeManager
-- theme binding, inheritance, change notification
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
--   ctx.deepCopy         deep table copy
-- --------------------------------------------------------------------------
local function buildThemeManager(VM, ctx)
	local l = ctx.ThreadIdentity
	local z, T = ctx.deepCopy, {}
	T.__index = T
	local F = "Custom"
	T.CustomName = F
	local function a(R)
		local c = {}
		for H, M in pairs(R) do
			c[H] = M
		end
		return c
	end
	T.new = function(R, c)
		local H = setmetatable(
			{
				Themes = R,
				Selected = c or "Default",
				BuiltIn = {},
				_bindings = {},
				_bindingConnections = {},
				_listeners = {},
				_refreshing = false,
				_refreshRevision = 0,
				_refreshKeys = {},
				_refreshAll = false,
				_destroyed = false,
			},
			T
		)
		assert(
			H.Themes[H.Selected],
			string.format("Unknown theme \"%s\"", tostring(H.Selected))
		)
		for c, M in pairs(R) do
			if c ~= F then
				H.BuiltIn[c] = a(M)
			end
		end
		if not R[F] then
			R[F] = a(R[H.Selected])
		end
		return H
	end
	T.IsBuiltIn = function(R, c)
		return R.BuiltIn[c] ~= nil
	end
	T.GetTheme = function(R)
		return R.Themes[R.Selected]
	end
	T.Get = function(R, c)
		return R:GetTheme()[c]
	end
	T.GetBoundValue = function(R, c, H, M)
		local O = R._bindings[c]
		local q = O and O[H]
		if q ~= nil then
			M = M or (R:GetTheme())
			O = type(q) == "function" and q(M) or M[q]
			if O ~= nil then
				return O
			end
		end
		return c[H]
	end
	T.Bind = function(R, c, H, M)
		assert(typeof(c) == "Instance", "ThemeManager:Bind expected an Instance")
		if R._destroyed then
			return c
		end
		local O = R._bindings[c]
		if O then
		else
			O = {}
			R._bindings[c] = O
			R._bindingConnections[c] = c.Destroying:Connect(function()
				R:Unbind(c)
			end)
		end
		O[H] = M
		R:_apply(c, H, M)
		return c
	end
	T.Unbind = function(R, c)
		R._bindings[c] = nil
		local H = R._bindingConnections[c]
		if H then
			H:Disconnect()
			R._bindingConnections[c] = nil
		end
	end
	T._apply = function(R, c, H, M, O)
		O = O or (R:GetTheme())
		local q = type(M) == "function" and M(O) or O[M or H]
		if q ~= nil then
			R, M = pcall(function()
				if c[H] ~= q then
					c[H] = q
				end
			end)
			if not R then
				warn(
					string.format(
						"BBC Library could not theme %s.%s: %s",
						tostring(c:GetFullName()),
						tostring(H),
						tostring(M)
					)
				)
			end
		end
	end
	T.Refresh = function(R, c)
		if R._destroyed then
			return
		end
		if next(R._bindings) == nil then
			if #R._listeners == 0 then
				return
			end
		end
		R._refreshRevision = R._refreshRevision + 1
		if c then
			for H in pairs(c) do
				R._refreshKeys[H] = true
			end
		else
			R._refreshAll = true
		end
		if R._refreshing then
			return
		end
		R._refreshing = true
		R._refreshWorker = l.Defer(function()
			repeat
				local l = R._refreshRevision
				local c = R._refreshKeys
				local H = R._refreshAll
				R._refreshKeys = {}
				R._refreshAll = false
				local M = R:GetTheme()
				local O = z.Run(
					R._bindings,
					function(z, q)
						for o, A in pairs(q) do
							if H then
								R:_apply(z, o, A, M)
							elseif type(A) == "function" then
								R:_apply(z, o, A, M)
							elseif c[A or o] then
								R:_apply(z, o, A, M)
							end
						end
					end,
					function()
						local z = R._destroyed
						return if z then not z else l == R._refreshRevision
					end,
					"BBC:ThemeRefresh",
					function(z)
						R:Unbind(z)
					end
				)
				if R._destroyed then
					break
				end
				if O then
					for z, z in ipairs(R._listeners) do
						if l ~= R._refreshRevision then
							break
						elseif R._destroyed then
							break
						end
						local O, q = pcall(z, M, R.Selected)
						if not O then
							warn("BBC Library theme listener failed:", q)
						end
					end
				else
					if H then
						R._refreshAll = true
					end
					for z in pairs(c) do
						R._refreshKeys[z] = true
					end
				end
			until l == R._refreshRevision or R._destroyed
			R._refreshing = false
			R._refreshWorker = nil
		end)
	end
	T.Set = function(l, z)
		assert(l.Themes[z], string.format("Unknown theme \"%s\"", tostring(z)))
		local R, c, H = a(l:GetTheme()), false, l.BuiltIn[z]
		if H then
			local M = l.Themes[z]
			for O, q in pairs(H) do
				if M[O] ~= q then
					M[O] = q
					c = true
				else
				end
			end
		else
		end
		if l.Selected == z then
			if not c then
				return
			end
		end
		l.Selected = z
		z, H = {}, l:GetTheme()
		for c, M in pairs(H) do
			if R[c] ~= M then
				z[c] = true
			end
		end
		for c in pairs(R) do
			if H[c] == nil then
				z[c] = true
			end
		end
		l:Refresh(z)
	end
	T.SetProperty = function(l, z, R)
		local c = l:GetTheme()[z] ~= R
		if not l.BuiltIn[l.Selected] then
			if l.Themes[l.Selected][z] == R then
				return l.Selected
			end
		end
		if l.BuiltIn[l.Selected] then
			local H = a(l:GetTheme())
			H[z] = R
			l.Themes[F] = H
			l.Selected = F
		else
			l.Themes[l.Selected][z] = R
		end
		l:Refresh(c and { [z] = true } or {})
		return l.Selected
	end
	T.SetFont = function(l, F)
		local z = false
		for a, a in pairs(l.Themes) do
			if a.FontFace ~= F then
				a.FontFace = F
				z = true
			else
			end
		end
		for a, a in pairs(l.BuiltIn) do
			a.FontFace = F
		end
		if z then
			l:Refresh({ FontFace = true })
		end
	end
	T.OnChanged = function(l, F)
		table.insert(l._listeners, F)
		local z = true
		local a = {
			Disconnect = function()
				if not z then
					return
				end
				z = false
				local z = table.find(l._listeners, F)
				if z then
					table.remove(l._listeners, z)
				end
			end,
		}
		return a
	end
	T.Destroy = function(l)
		l._destroyed = true
		if l._refreshWorker then
			pcall(task.cancel, l._refreshWorker)
			l._refreshWorker = nil
		end
		for F, F in pairs(l._bindingConnections) do
			F:Disconnect()
		end
		table.clear(l._bindingConnections)
		table.clear(l._bindings)
		table.clear(l._listeners)
	end
	return T
end

-- --------------------------------------------------------------------------
-- LocaleRegistry
-- language list, lookup, live re-binding
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
--   ctx.deepCopy         deep table copy
--   ctx.LocaleEN         English strings
--   ctx.LocaleES         Spanish strings
--   ctx.LocalePTBR       Brazilian Portuguese strings
--   ctx.LocaleZHCN       Simplified Chinese strings
--   ctx.LocaleRU         Russian strings
-- --------------------------------------------------------------------------
local function buildLocaleRegistry(VM, ctx)
	local l = ctx.ThreadIdentity
	local z, T = ctx.deepCopy, {}
	T.EN = ctx.LocaleEN
	T.ES = ctx.LocaleES
	T.PT_BR = ctx.LocalePTBR
	T.ZH_CN = ctx.LocaleZHCN
	T.RU = ctx.LocaleRU
	local F, a =
		{
			{ Code = "EN", Name = "English", Flag = "🇬🇧" },
			{ Code = "ES", Name = "Español", Flag = "🇪🇸" },
			{
				Code = "PT_BR",
				Name = "Português (Brasil)",
				Flag = "🇧🇷",
			},
			{
				Code = "ZH_CN",
				Name = "简体中文",
				Flag = "🇨🇳",
			},
			{
				Code = "RU",
				Name = "Русский",
				Flag = "🇷🇺",
			},
		},
		{}
	a.__index = a
	local function R(c)
		c = if type(c) == "table" then c[1] else c
		local H = tostring(c or "EN"):upper():gsub("-", "_")
		for M, M in ipairs(F) do
			if H == M.Code then
				return M.Code
			elseif c == M.Name then
				return M.Code
			end
		end
		return nil
	end
	a.new = function()
		local c, H, M, O =
			setmetatable, { Language = "EN" }, setmetatable, { __mode = "k" }
		H.Bindings = M({}, O)
		H.Listeners = {}
		H._refreshRevision = 0
		return c(H, a)
	end
	a.GetOptions = function(c)
		c = {}
		for H, H in ipairs(F) do
			table.insert(c, H.Name)
		end
		return c
	end
	a.CreateFlag = function(c, H, M)
		c = R(H)
		H = nil
		for O, O in ipairs(F) do
			if O.Code == c then
				H = O.Flag
				break
			end
		end
		if not H then
			return nil
		end
		l.Elevate()
		c = Instance.new("TextLabel")
		c.AutoLocalize = false
		c.Name, c.Size = "LanguageFlag", UDim2.fromOffset(18, 12)
		c.BackgroundTransparency = 1
		c.BorderSizePixel = 0
		c.Active = false
		c.Text, c.Font = H, Enum.Font.SourceSans
		c.TextSize = 14
		c.TextColor3 = Color3.new(1, 1, 1)
		c.ZIndex = M.ZIndex + 1
		c.Parent = M
		return c
	end
	a.GetDisplayName = function(c)
		for H, H in ipairs(F) do
			if H.Code == c.Language then
				return H.Name
			end
		end
		return "English"
	end
	a.Translate = function(F, c)
		return T[F.Language][c] or T.EN[c] or c
	end
	a.SearchKey = function(F, c)
		F = {}
		for H, H in utf8.codes(c) do
			H = if H >= 65 and H <= 90
					or H >= 192 and H <= 222 and H ~= 215
					or H >= 1040 and H <= 1071
				then H + 32
				else if H == 1025 then 1105 else H
			table.insert(F, utf8.char(H))
		end
		return table.concat(F)
	end
	a.Upper = function(F, c)
		F = {}
		for H, H in utf8.codes(c) do
			H = if H >= 97 and H <= 122
					or H >= 224 and H <= 254 and H ~= 247
					or H >= 1072 and H <= 1103
				then H - 32
				else if H == 1105 then 1025 else H
			table.insert(F, utf8.char(H))
		end
		return table.concat(F)
	end
	a._apply = function(F, c, H)
		for M, O in pairs(H) do
			local H
			if O.Render then
				H = O.Render()
			else
				local q = type(O.Source) == "function" and O.Source() or O.Source
				H = F:Translate(tostring(q or ""))
			end
			if c[M] ~= H then
				c[M] = H
			end
		end
	end
	a.Refresh = function(F, c)
		l.Elevate()
		local H = F.Bindings[c]
		if H then
			F:_apply(c, H)
		end
	end
	a.Bind = function(F, c, H, M, O)
		l.Elevate()
		local q, o = F.Bindings[c]
		if q then
			o = q
		else
			if c:IsA("GuiBase2d") then
				if c.AutoLocalize then
					c.AutoLocalize = false
				end
			end
			q = {}
			F.Bindings[c] = q
			o = q
		end
		local q = { Source = M, Render = O }
		o[H] = q
		local O = F
		M = {
			SetSource = function(_pad1, A)
				if o[H] ~= q then
					return
				end
				q.Source = A
				q.Render = nil
				O:Refresh(c)
			end,
			Destroy = function(A)
				if o[H] == q then
					o[H] = nil
				end
				if next(o) == nil then
					O.Bindings[c] = nil
				end
			end,
		}
		F:_apply(c, o)
		return M
	end
	a._refreshAll = function(F)
		if F._destroyed then
			return
		elseif next(F.Bindings) == nil then
			return
		end
		F._refreshRevision = F._refreshRevision + 1
		if F._refreshWorker then
			return
		end
		F._refreshWorker = l.Defer(function()
			repeat
				local c = F._refreshRevision
				z.Run(F.Bindings, function(z, H)
					F:_apply(z, H)
				end, function()
					local z = F._destroyed
					return if z then not z else c == F._refreshRevision
				end, "BBC:LanguageRefresh")
			until c == F._refreshRevision or F._destroyed
			F._refreshWorker = nil
			if F._destroyed then
				return
			end
			if not F._notifyLanguage then
				return
			end
			F._notifyLanguage = false
			local z = F.Language
			for c in pairs(F.Listeners) do
				if z ~= F.Language then
					break
				elseif F._destroyed then
					break
				end
				local F, H = pcall(c, z)
				if not F then
					warn("BBC Library language listener failed:", H)
				end
			end
		end)
	end
	a.SetLanguage = function(F, z)
		local c = R(z)
		if not c then
			return false
		end
		if F.Language == c then
			return true
		end
		l.Elevate()
		F.Language = c
		if next(F.Bindings) == nil then
			for l in pairs(F.Listeners) do
				local z, H = pcall(l, c)
				if not z then
					warn("BBC Library language listener failed:", H)
				end
			end
			return true
		end
		F._notifyLanguage = true
		F:_refreshAll()
		return true
	end
	a.OnChanged = function(l, F)
		l.Listeners[F] = true
		local z = l.Listeners
		return {
			Destroy = function()
				z[F] = nil
			end,
		}
	end
	a.AddTranslations = function(l, F, z)
		local c = R(F)
		if not c then
			return false
		end
		for F, R in pairs(z) do
			if type(F) == "string" then
				if type(R) == "string" then
					T[c][F] = R
				end
			end
		end
		if c == l.Language then
			l:_refreshAll()
		elseif c == "EN" then
			l:_refreshAll()
		end
		return true
	end
	a.Destroy = function(l)
		l._destroyed = true
		if l._refreshWorker then
			pcall(task.cancel, l._refreshWorker)
			l._refreshWorker = nil
		end
		table.clear(l.Bindings)
		table.clear(l.Listeners)
	end
	return a
end

-- --------------------------------------------------------------------------
-- VisibilityWatcher
-- walks the GUI tree to decide what is visible
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
--   ctx.Profiler         profiling wrappers
-- --------------------------------------------------------------------------
local function buildVisibilityWatcher(VM, ctx)
	local l = ctx.ThreadIdentity
	local z, T, a = ctx.Profiler, { FrameBudget = 0.0015, ClockInterval = 32 }, {}
	local function F(R, c)
		local H = c[R]
		if H ~= nil then
			return H
		end
		if R:IsA("ScreenGui") then
			H = R.Enabled and R.Parent ~= nil
		else
			if R:IsA("GuiObject") then
				local M = R.Parent
				H = R.Visible and M ~= nil and F(M, c)
			else
				local M = R.Parent
				H = M == nil or F(M, c)
			end
		end
		c[R] = H
		return H
	end
	a.Run = function(R, c, H, M, O)
		local q = { Visibility = {}, Hidden = {}, Processed = 0 }
		q.Deadline = os.clock() + T.FrameBudget
		z.Begin(M)
		local function o()
			if not (H()) then
				return false
			end
			q.Processed = q.Processed + 1
			if q.Processed >= T.ClockInterval then
				q.Processed = 0
				if os.clock() >= q.Deadline then
					z.End()
					z.Yield(task.wait)
					l.Elevate()
					z.Begin(M)
					q.Deadline = os.clock() + T.FrameBudget
					if not (H()) then
						return false
					end
				end
			end
			return true
		end
		local function l(T)
			local A = R[T]
			if not A then
				return
			end
			if not T.Parent then
				if O then
					O(T)
				else
					R[T] = nil
				end
				return
			end
			local O, K = pcall(c, T, A)
			if not O then
				warn("BBC Library UI refresh failed:", M, K)
			end
		end
		for T in pairs(R) do
			if not (o()) then
				z.End()
				return false
			end
			if F(T, q.Visibility) then
				l(T)
			else
				table.insert(q.Hidden, T)
			end
		end
		for F, F in ipairs(q.Hidden) do
			if not (o()) then
				z.End()
				return false
			end
			l(F)
		end
		z.End()
		return H()
	end
	return a
end

-- --------------------------------------------------------------------------
-- Animations
-- screen transition / cover animation
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
--   ctx.CleanupRegistry  Maid class
-- --------------------------------------------------------------------------
local function buildAnimations(VM, ctx)
	local l = game:GetService("TweenService")
	local z = ctx.CleanupRegistry
	local T, a = ctx.ThreadIdentity, {}
	a.__index = a
	local F = {}
	F.Size = UDim2.fromOffset(700, 400)
	F.Position = UDim2.fromScale(0.5, 0.5)
	F.Corner = 3
	F.Enter = 0.18
	F.ReadyHold = 0.035
	F.Darken = 0.2
	F.CoveredHold = 0.015
	F.Recoil = 0.14
	F.Settle = 0.12
	F.CleanupDelay = 0.02
	F.Failsafe = 4
	F.GrowScale = 1.025
	F.RecoilScale = 0.995
	F.Coverage = 0.96
	F.PulseTransparency = 0.9
	F.MinBlur = 72
	F.MaxBlur = 160
	a.Style = F
	a.new = function(R)
		local c = setmetatable(
			{ Maid = z.new(), Tweens = {}, Workers = {}, Options = R, Destroyed = false },
			a
		)
		local z = R.Host
		local H = R.Card
		local function M(O, q)
			local o = Instance.new("Frame")
			o.Name = O
			o.BackgroundTransparency = 1
			o.BorderSizePixel = 0
			o.AnchorPoint, o.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			o.Size = UDim2.fromScale(1, 1)
			o.ZIndex = q
			o.Parent = z
			Instance.new("UICorner", o).CornerRadius = UDim.new(0, F.Corner)
			c.Maid:Give(o)
			return o
		end
		c.ShadowHost = M("CompletionShadowHost", H.ZIndex + 99)
		c.ShadowScale = Instance.new("UIScale", c.ShadowHost)
		c.Shadow = R.Shadow or Instance.new("UIShadow")
		c.Shadow.Name, c.Shadow.Color = "CompletionShadow", Color3.new(0, 0, 0)
		c.Shadow.BlurRadius, c.Shadow.Offset = UDim.new(0, 18), UDim2.fromOffset(0, 8)
		c.Shadow.Spread, c.Shadow.Transparency = UDim2.fromOffset(3, 3), 0.75
		c.Shadow.ZIndex, c.Shadow.Parent = -1, c.ShadowHost
		c.Shade = M("CompletionShade", H.ZIndex + 100)
		c.Shade.BackgroundColor3 = Color3.new(0, 0, 0)
		c.ShadeStroke = Instance.new("UIStroke", c.Shade)
		c.ShadeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		c.ShadeStroke.BorderStrokePosition = Enum.BorderStrokePosition.Outer
		c.ShadeStroke.Color, c.ShadeStroke.Transparency = Color3.new(0, 0, 0), 1
		c.ShadeStroke.Thickness = R.Border and R.Border.Thickness or 1.5
		c.PulseHost = M("ScreenPulseHost", H.ZIndex + 98)
		c.PulseHost.Size = UDim2.fromOffset(1, 1)
		c.PulseHost:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0.5, 0)
		c.Pulse = Instance.new("UIShadow", c.PulseHost)
		c.Pulse.Name, c.Pulse.Color = "ScreenPulseShadow", Color3.new(0, 0, 0)
		c.Pulse.Offset, c.Pulse.Spread = UDim2.new(), UDim2.new()
		c.Pulse.BlurRadius, c.Pulse.Transparency = UDim.new(0, F.MinBlur), 1
		c.Pulse.ZIndex, c.Pulse.Enabled = -2, false
		return c
	end
	a.Tween = function(z, R, c, H, M, O)
		if z.Destroyed then
			return
		end
		local q = z.Tweens[R]
		if q then
			q.Connection:Disconnect()
			q.Tween:Cancel()
			q.Tween:Destroy()
		end
		local q = l:Create(
			c,
			TweenInfo.new(H, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
			M
		)
		local l = { Tween = q }
		l.Connection = q.Completed:Connect(T.Wrap(function(c)
			if z.Tweens[R] ~= l then
				return
			end
			z.Tweens[R] = nil
			l.Connection:Disconnect()
			q:Destroy()
			if z.Destroyed then
				return
			elseif c ~= Enum.PlaybackState.Completed then
				return
			elseif not O then
				return
			end
			local c, H = pcall(O)
			if not c then
				warn("BBC window transition failed:", H)
				z:Complete()
			end
		end))
		z.Tweens[R] = l
		q:Play()
	end
	a.After = function(l, z, R)
		if l.Destroyed then
			return
		end
		local c
		c = T.Delay(z, function()
			l.Workers[c] = nil
			if l.Destroyed then
				return
			end
			local z, H = pcall(R)
			if not z then
				warn("BBC window transition failed:", H)
				l:Complete()
			end
		end)
		l.Workers[c] = true
	end
	a.Enter = function(l, z)
		local R = l.Options.Host
		R.Position = z + UDim2.fromOffset(0, 12)
		l:Tween("Entry", R, F.Enter, { Position = z })
	end
	a.Cover = function(l)
		local z = l.OnCovered
		l.OnCovered = nil
		if z then
			local l, R = pcall(z)
			if not l then
				warn("BBC window swap failed:", R)
			end
			T.Elevate()
		end
	end
	a.Complete = function(l)
		if l.Destroyed then
			return
		elseif l.Completed then
			return
		end
		l.Completed = true
		l:Cover()
		local z = l.OnComplete
		l.OnComplete = nil
		if z then
			local R, c = pcall(z)
			if not R then
				warn("BBC window completion failed:", c)
			end
		end
		l:Destroy()
	end
	a.WaitUntilReady = function(l, z)
		local function R()
			if l.Destroyed then
				return
			end
			local c = l.Options.Ready
			if if c then c() else not c then
				l.ReadyReceived = true
				l:After(F.CoveredHold, z)
			else
				l:After(0.04, R)
			end
		end
		R()
	end
	a.Play = function(l, z, R)
		if l.Destroyed then
			return
		elseif l.Playing then
			return
		end
		T.Elevate()
		l.Playing = true
		l.OnCovered = z
		l.OnComplete = R
		local z = l.Options
		local T, R, c =
			z.Root.AbsoluteSize,
			l.Shade.AbsoluteSize,
			1 / math.max(z.GetScale and z.GetScale() or 1, 0.001)
		local H = math.max(1, R.X, R.Y) * c
		local R = math.max(H, math.max(T.X, T.Y) * F.Coverage * c) * F.GrowScale
		local M = math.clamp(math.min(T.X, T.Y) * 0.14, F.MinBlur, F.MaxBlur) * c
		l.PulseHost.Size = UDim2.fromOffset(H, H)
		l.Pulse.BlurRadius, l.Pulse.Enabled = UDim.new(0, F.MinBlur * c), true
		local function T()
			if z.Ready then
				if l.ReadyReceived then
					l:Complete()
				end
			else
				l:Complete()
			end
		end
		l:After(F.Failsafe, T)
		local function z()
			local T, O, q = l.PulseHost, F.Darken, {}
			q.Size = UDim2.fromOffset(R, R)
			l:Tween("PulseSize", T, O, q)
			l:Tween(
				"Pulse",
				l.Pulse,
				F.Darken,
				{ BlurRadius = UDim.new(0, M), Transparency = F.PulseTransparency }
			)
			l:Tween(
				"Shadow",
				l.Shadow,
				F.Darken,
				{
					Transparency = 0.3,
					BlurRadius = UDim.new(0, 28),
					Spread = UDim2.fromOffset(6, 6),
				}
			)
			l:Tween("ShadowScale", l.ShadowScale, F.Darken, { Scale = F.GrowScale })
			l:Tween("ShadeStroke", l.ShadeStroke, F.Darken, { Transparency = 0 })
			l:Tween(
				"Shade",
				l.Shade,
				F.Darken,
				{ BackgroundTransparency = 0 },
				function()
					l:Cover()
					if l.Destroyed then
						return
					end
					l:WaitUntilReady(function()
						local T, R, M = F.Recoil + F.Settle, l.Pulse, {}
						M.BlurRadius, M.Transparency = UDim.new(0, F.MinBlur * c), 1
						l:Tween("Pulse", R, T, M)
						local R, c, M = l.PulseHost, F.Recoil, {}
						M.Size = UDim2.fromOffset(H * F.RecoilScale, H * F.RecoilScale)
						l:Tween("PulseSize", R, c, M, function()
							local R, c, M = l.PulseHost, F.Settle, {}
							M.Size = UDim2.fromOffset(H, H)
							l:Tween("PulseSize", R, c, M)
						end)
						l:Tween(
							"Shadow",
							l.Shadow,
							T,
							{
								Transparency = 1,
								BlurRadius = UDim.new(0, 18),
								Spread = UDim2.fromOffset(3, 3),
							}
						)
						l:Tween(
							"ShadowScale",
							l.ShadowScale,
							F.Recoil,
							{ Scale = F.RecoilScale },
							function()
								l:Tween(
									"ShadowScale",
									l.ShadowScale,
									F.Settle,
									{ Scale = 1 }
								)
							end
						)
						l:Tween("ShadeStroke", l.ShadeStroke, T, { Transparency = 1 })
						l:Tween(
							"Shade",
							l.Shade,
							T,
							{ BackgroundTransparency = 1 },
							function()
								local function T()
									l:Complete()
								end
								l:After(F.CleanupDelay, T)
							end
						)
					end)
				end
			)
		end
		l:After(F.ReadyHold, z)
	end
	a.Destroy = function(l)
		if l.Destroyed then
			return
		end
		l.Destroyed = true
		local F = coroutine.running()
		for z in l.Workers, nil, nil do
			if z ~= F then
				pcall(task.cancel, z)
			end
		end
		for F, F in l.Tweens, nil, nil do
			F.Connection:Disconnect()
			F.Tween:Cancel()
			F.Tween:Destroy()
		end
		table.clear(l.Workers)
		table.clear(l.Tweens)
		l.OnCovered = nil
		l.OnComplete = nil
		l.Maid:Destroy()
	end
	return a
end

-- --------------------------------------------------------------------------
-- PointerSystem
-- pointer, hover and overlay targeting engine
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
--   ctx.Profiler         profiling wrappers
--   ctx.CleanupRegistry  Maid class
-- --------------------------------------------------------------------------
local function buildPointerSystem(VM, ctx)
	local F = game:GetService("GuiService")
	local T = game:GetService("RunService")
	local a = game:GetService("UserInputService")
	local R = ctx.CleanupRegistry
	local c = ctx.ThreadIdentity
	local H, M = ctx.Profiler, {}
	M.__index = M
	local function z(O)
		local q = O
		while q and (q:IsA("GuiObject")) do
			if not q.Visible then
				return false
			end
			q = q.Parent
		end
		return O.Parent ~= nil
	end
	local function O(q, o)
		local A, K = q.AbsolutePosition, q.AbsoluteSize
		return o.X >= A.X and o.Y >= A.Y and o.X <= A.X + K.X and o.Y <= A.Y + K.Y
	end
	local function q(o, A)
		local K = o.Parent
		while K and (K:IsA("GuiObject")) do
			if K.ClipsDescendants then
				if not (O(K, A)) then
					return false
				end
			elseif K:IsA("ScrollingFrame") then
				if not (O(K, A)) then
					return false
				end
			end
			K = K.Parent
		end
		return true
	end
	local function o(A, K)
		return K == A or K:IsDescendantOf(A)
	end
	local A = {}
	local function K(d)
		local w = d.Parent
		local k = if w
			then if w:IsA("ScreenGui")
				then d
				else if w.Name == "FloatingLayer" then d else nil
			else nil
		d = nil
		while w and (w:IsA("GuiObject")) do
			d = d
				or (
					if w.ClipsDescendants
						then w
						else if w:IsA("ScrollingFrame") then w else d
				)
			local v = w.Parent
			w, k =
				v,
				k or (if v
					then if v:IsA("ScreenGui")
						then w
						else if v.Name == "FloatingLayer" then w else k
					else k)
		end
		return d or k, k
	end
	local function d(w, k)
		local v = table.remove(w._queryPool)
			or { Parents = {}, GuiObjects = {}, Visible = {}, Contains = {}, Unclipped = {} }
		v.Point = k
		return v
	end
	local function w(k, v)
		v.Point = nil
		table.clear(v.Parents)
		table.clear(v.GuiObjects)
		table.clear(v.Visible)
		table.clear(v.Contains)
		table.clear(v.Unclipped)
		if #k._queryPool < 2 then
			table.insert(k._queryPool, v)
		end
	end
	local function k(v, I)
		local W = v.Parents[I]
		if W == nil then
			W = I.Parent or false
			v.Parents[I] = W
		else
		end
		return W or nil
	end
	local function v(I, W)
		local f = I.GuiObjects[W]
		if f == nil then
			f = W:IsA("GuiObject")
			I.GuiObjects[W] = f
		else
		end
		return f
	end
	local function I(W, f)
		local s = W.Visible[f]
		if s ~= nil then
			return s
		end
		s = f.Visible
		if s then
			local B = k(W, f)
			local i = B ~= nil
			if i then
				local h = v(W, B)
				s = if h then I(W, B) else not h
			else
				s = i
			end
		else
		end
		W.Visible[f] = s
		return s
	end
	local function W(f, s)
		local B = f.Contains[s]
		if B ~= nil then
			return B
		end
		B = O(s, f.Point)
		f.Contains[s] = B
		return B
	end
	local function f(s, B)
		local i = s.Unclipped[B]
		if i ~= nil then
			return i
		end
		local h = k(s, B)
		i = true
		if h then
			if v(s, h) then
				local k = f(s, h)
				i = k
					and (
						if h.ClipsDescendants
							then (W(s, h))
							else if h:IsA("ScrollingFrame") then (W(s, h)) else k
					)
			else
			end
		else
		end
		s.Unclipped[B] = i
		return i
	end
	M.new = function(k)
		local v = setmetatable(
			{
				ScreenGui = k,
				Maid = R.new(),
				_targets = {},
				_pointerTargets = {},
				_buckets = {},
				_surfaces = {},
				_queryPool = {},
				_overlays = {},
				_activeHover = nil,
				_activeHandlers = {},
				_hoverScopes = {},
				_hoverHandlersDirty = false,
				_hoverDispatching = false,
				_pointerDirty = false,
				_pointerInset = Vector2.zero,
				_hoverBounds = {
					Target = nil,
					Interactive = false,
					Generation = -1,
					Min = Vector2.zero,
					Max = Vector2.zero,
				},
				_focused = true,
				_touchPointer = nil,
				_touchReleaseToken = nil,
				_refreshQueued = false,
				_serial = 0,
				_targetSerial = 0,
				_generation = 0,
				_frontCache = { Generation = -1, Point = nil, Target = nil, Entry = nil },
				_targetCount = 0,
				_hitContainer = nil,
				_hitQuery = nil,
				_hitOffset = nil,
				_watchdog = nil,
				_gateConnections = {},
			},
			M
		)
		v.Maid:Give(k.AncestryChanged:Connect(c.Wrap(function()
			v._hitContainer = nil
			v._hitQuery = nil
			v._hitOffset = nil
		end)))
		v.Maid:Give(
			k:GetPropertyChangedSignal("AbsolutePosition"):Connect(c.Wrap(function()
				v._hitOffset = nil
				v:QueueRefresh()
			end))
		)
		local R, k =
			v.Maid, function(s)
				if s.UserInputType ~= Enum.UserInputType.MouseMovement then
					return
				elseif v._watchdog then
					if v.Suspended then
						return
					elseif v._focused then
						if v._destroyed then
							return
						elseif v._touchPointer then
							return
						end
					else
						return
					end
				else
					return
				end
				local B = s.Position
				local s, i = Vector2.new(B.X, B.Y), v._hoverBounds
				if i.Interactive then
					if i.Generation == v._generation then
						if i.Target then
							if i.Target == v._activeHover then
								if s.X >= i.Min.X then
									if s.Y >= i.Min.Y then
										if s.X <= i.Max.X then
											if s.Y <= i.Max.Y then
												return
											end
										end
									end
								end
							end
						end
					end
				end
				v._pointerDirty = true
				c.Elevate()
				v:Refresh(s)
			end
		R:Give(a.InputChanged:Connect(k))
		v.Maid:Give(a.TouchStarted:Connect(c.Wrap(function(R)
			v._touchReleaseToken = nil
			v._touchPointer = Vector2.new(R.Position.X, R.Position.Y)
			v:QueueRefresh()
		end)))
		v.Maid:Give(a.TouchMoved:Connect(c.Wrap(function(R)
			v._touchReleaseToken = nil
			v._touchPointer = Vector2.new(R.Position.X, R.Position.Y)
			v:QueueRefresh()
		end)))
		v.Maid:Give(a.TouchEnded:Connect(c.Wrap(function(R)
			v._touchPointer = Vector2.new(R.Position.X, R.Position.Y)
			v:QueueRefresh()
			local R = {}
			v._touchReleaseToken = R
			c.Delay(0.25, function()
				if v._touchReleaseToken ~= R then
					return
				end
				v._touchReleaseToken = nil
				v._touchPointer = nil
				v._generation = v._generation + 1
				v:_setHovered(nil)
			end)
		end)))
		v.Maid:Give(a.WindowFocusReleased:Connect(c.Wrap(function()
			v._focused = false
			v._refreshQueued = false
			v._touchReleaseToken = nil
			v._touchPointer = nil
			table.clear(v._pointerTargets)
			v._generation = v._generation + 1
			v:_setHovered(nil)
		end)))
		v.Maid:Give(a.WindowFocused:Connect(c.Wrap(function()
			v._focused = true
			v:QueueRefresh()
		end)))
		return v
	end
	M._screenPoint = function(R, k)
		local v = F:GetGuiInset()
		R._pointerInset = v
		return Vector2.new(k.X, k.Y) - v
	end
	M._pointer = function(R)
		if R._touchPointer then
			return R._touchPointer
		end
		local k = table_pack(a:GetMouseLocation())
		return R:_screenPoint(VM.unpackResults(k))
	end
	M._topOverlay = function(l, a)
		local R
		for k, k in pairs(l._overlays) do
			R = if k.Enabled
					and (
						(if R then k.Priority > R.Priority else not R)
						or k.Priority == R.Priority and k.Serial > R.Serial
					)
				then if I(a, k.Root)
					then if k.BlockOutside
						then k
						else if W(a, k.Root)
							then if f(a, k.Root) then k else R
							else R
					else R
				else R
		end
		return R
	end
	local function l(a, R, k)
		for v in pairs(a.Handlers) do
			if v.Enabled and (if k then not v.Background else not k) then
				if R then
					if v.OnEnter then
						return true
					elseif v.OnLeave then
						return true
					end
				else
					return true
				end
			end
		end
		return false
	end
	local function a(R, k, v, s)
		return k ~= nil
			and l(k)
			and (if s then o(s.Root, R) else not s)
			and I(v, R)
			and W(v, R)
			and f(v, R)
	end
	local function R(k, v)
		return I(v, k) and W(v, k) and f(v, k)
	end
	M._hitSource = function(k)
		local v = k._hitContainer
		if v ~= nil then
			return v or nil, k._hitQuery
		end
		v = k.ScreenGui
		while v do
			local s = v
			local B, i = pcall(function()
				return s.GetGuiObjectsAtPosition
			end)
			if B then
				if type(i) == "function" then
					k._hitContainer = s
					k._hitQuery = i
					return s, i
				end
			end
			v = v.Parent
		end
		k._hitContainer = false
		k._hitQuery = nil
		return nil, nil
	end
	M._calibrateHitOffset = function(k, v, s)
		if not k.ScreenGui.Enabled then
			return false
		end
		local B = k._probeTarget or k._activeHover
		if B then
			if k._targets[B] then
				if B.Parent then
					if not (z(B)) then
						return false
					end
				else
					return false
				end
			else
				return false
			end
		else
			return false
		end
		local i = B:FindFirstChild("TitleLabel")
		i = i or (
				if B.Name == "Hitbox" then B.Parent:FindFirstChild("TitleLabel") else i
			)
		B = if i then if i:IsA("GuiObject") then if z(i) then i else B else B else B
		local i = B.AbsoluteSize
		if i.X <= 2 then
			return false
		elseif i.Y <= 2 then
			return false
		end
		local h, n, e =
			B.AbsolutePosition + i / 2,
			k.ScreenGui.AbsolutePosition,
			k.ScreenGui.AbsoluteSize
		if h.X < n.X then
			return false
		elseif h.Y < n.Y then
			return false
		elseif h.X > n.X + e.X then
			return false
		elseif h.Y > n.Y + e.Y then
			return false
		elseif not (q(B, h)) then
			return false
		end
		i = F:GetGuiInset()
		e = nil
		n = 0
		for F, F in
			ipairs(i == Vector2.zero and { Vector2.zero } or { Vector2.zero, i, -i })
		do
			local i, x = pcall(s, v, h.X + F.X, h.Y + F.Y)
			if not i then
				k._hitContainer = false
				k._hitQuery = nil
				return false
			end
			for v, v in ipairs(x) do
				if v == B then
					e, n = F, n + 1
					break
				end
			end
		end
		if n == 1 then
			k._hitOffset = e
			return true
		end
		if n > 1 then
			return false
		end
		k._hitContainer = false
		k._hitQuery = nil
		return false
	end
	M._engineHits = function(F, k)
		local v, s = F:_hitSource()
		if not v then
			return nil
		end
		local B = F._hitOffset
		if B then
		else
			if not (F:_calibrateHitOffset(v, s)) then
				return nil
			end
			B = F._hitOffset
		end
		local i, h = pcall(s, v, k.X + B.X, k.Y + B.Y)
		if not i then
			F._hitContainer = false
			F._hitQuery = nil
			return nil
		end
		return h
	end
	M._targetFromRegistered = function(F, k, v, s)
		local B, i, h, n, e, x, P = F._targets, k.Point
		local D = false
		if s then
		else
			if F._touchPointer then
			else
				local r, b, C, J = P, D, e, x
				for Z in pairs(F._pointerTargets) do
					local U = B[Z]
					if if U then not I(k, Z) else not U then
						F._pointerTargets[Z] = nil
					else
						if W(k, Z) then
							if
								l(U, false, true)
								and f(k, Z)
								and (if v then o(v.Root, Z) else not v)
							then
								if r then
									if Z:IsDescendantOf(r) then
										r = Z
									else
										b = if r:IsDescendantOf(Z) then b else true
									end
								else
									r = Z
								end
								if
									Z:IsA("GuiButton")
									or Z:IsA("TextBox")
									or l(U, true)
								then
									if C then
										if Z:IsDescendantOf(C) then
											C, J = Z, U
										else
											if C:IsDescendantOf(Z) then
											else
												if Z.ZIndex > C.ZIndex then
													C, J = Z, U
												else
													if Z.ZIndex == C.ZIndex then
														if U.Serial > J.Serial then
															C, J = Z, U
														else
														end
													else
													end
												end
											end
										end
									else
										C, J = Z, U
									end
								else
								end
							else
							end
						else
							F._pointerTargets[Z] = nil
						end
					end
				end
				e, x, P, D = C, J, r, b
			end
		end
		if e then
			if P == e then
				if not D then
					F._pointerPath = "Native"
					return e, x
				end
			end
		end
		local I = (if s then not s else F:_engineHits(i)) or nil
		if I then
			F._pointerPath = "Engine"
			for W = 1, #I, 1 do
				i = I[W]
				s = B[i]
				if s then
					if a(i, s, k, v) then
						h, n = i, s
						break
					end
				end
			end
			if e then
				if h then
					if e:IsDescendantOf(h) then
						return e, x
					end
				else
					return e, x
				end
			end
			if
				h
				and l(n, false, true)
				and (h:IsA("GuiButton") or h:IsA("TextBox") or l(n, true))
			then
				local W, f = ipairs, h.Parent
				for P, D in W(f:GetChildren()) do
					P = B[D]
					if P then
						if D:IsA("GuiObject") then
							if D.ZIndex > h.ZIndex then
								if a(D, P, k, v) then
									h, n = D, P
								else
								end
							else
							end
						else
						end
					else
					end
				end
				return h, n
			end
		elseif e then
			F._pointerPath = "Native"
			return e, x
		end
		F._pointerPath = "Lua"
		H.Begin("BBC:UI:Overlay.Fallback")
		h = nil
		i, I = -1 / 0, -1 / 0
		n = nil
		for W, f in pairs(F._buckets) do
			s = f.Surface
			if s then
				if s.Visible then
					if v then
						if not (o(v.Root, s.Root)) then
							if not (o(s.Root, v.Root)) then
								continue
							end
						end
					end
				else
					continue
				end
			end
			if W ~= A then
				if not (R(W, k)) then
					continue
				end
			end
			for F in pairs(f.Targets) do
				W = B[F]
				if a(F, W, k, v) then
					local R, k, v = F.ZIndex, if h then F:IsDescendantOf(h) else not h
					if k then
						v = k
					else
						local k = h:IsDescendantOf(F)
						v = if k then not k else R > i or R == i and W.Serial > I
					end
					if v then
						h, i, I, n = F, R, W.Serial, W
					else
					end
				else
				end
			end
		end
		H.End()
		return h, n
	end
	M.GetPointer = function(F, R)
		if
			R
			and (
				R.UserInputType == Enum.UserInputType.Touch
				or R.UserInputType == Enum.UserInputType.MouseButton1
				or R.UserInputType == Enum.UserInputType.MouseButton2
				or R.UserInputType == Enum.UserInputType.MouseButton3
				or R.UserInputType == Enum.UserInputType.MouseMovement
			)
		then
			return Vector2.new(R.Position.X, R.Position.Y)
		end
		return F:_pointer()
	end
	M.GetFrontTarget = function(F, R)
		if F.Suspended then
			return nil
		end
		local k, v = R or (F:_pointer()), F._frontCache
		if not R then
			if v.Generation == F._generation then
				if v.Point == k then
					return v.Target, v.Entry
				end
			end
		end
		local I = F._generation
		H.Begin("BBC:OverlayScan")
		local W = d(F, k)
		local f = F:_topOverlay(W)
		local s, B = F:_targetFromRegistered(W, f)
		w(F, W)
		if s then
			F._probeTarget = s
		end
		H.End()
		if not R then
			v.Generation = I
			v.Point = k
			v.Target = s
			v.Entry = B
		end
		if not s then
			return nil
		end
		return s, B
	end
	M.CanInteract = function(F, R, k)
		if F.Suspended then
			return false
		elseif F._focused then
			if F.ScreenGui.Enabled then
				if not F.ScreenGui.Parent then
					return false
				end
			else
				return false
			end
		else
			return false
		end
		local v = F._targets[R]
		if v then
			if l(v) then
				if not R.Parent then
					return false
				end
			else
				return false
			end
		else
			return false
		end
		local I = k and F:GetPointer(k) or nil
		k = F:GetFrontTarget(I)
		if k == R then
			return true
		end
		if k then
			if R:IsDescendantOf(k) then
				local k, W = I or (F:_pointer()), F._generation
				local I = d(F, k)
				if not (a(R, v, I)) then
					w(F, I)
					return false
				end
				local a, d = F:_targetFromRegistered(I, F:_topOverlay(I), true)
				w(F, I)
				I = F._frontCache
				I.Generation = W
				I.Point = k
				I.Target = a
				I.Entry = d
				return a == R
			end
		end
		return false
	end
	M._retainSurface = function(F, a)
		if not a then
			return nil
		end
		local R, d = F._surfaces[a]
		if R then
			d = R
		else
			d = { Root = a }
			d.Visible = a.Visible
			d.Count = 0
			F._surfaces[a] = d
			d.Connection = a:GetPropertyChangedSignal("Visible")
				:Connect(c.Wrap(function()
					if F._destroyed then
						return
					end
					d.Visible = a.Visible
					F:QueueRefresh()
				end, "BBC:UI:Overlay.Visibility"))
		end
		d.Count = d.Count + 1
		return d
	end
	M._releaseSurface = function(F, a)
		if not a then
			return
		end
		a.Count = a.Count - 1
		if a.Count > 0 then
			return
		end
		a.Connection:Disconnect()
		F._surfaces[a.Root] = nil
	end
	M._releaseGate = function(F, a)
		local R = F._buckets[a]
		if R then
			if next(R.Targets) ~= nil then
				return
			end
		end
		if R then
			F:_releaseSurface(R.Surface)
		end
		F._buckets[a] = nil
		R = F._gateConnections[a]
		if R then
			R:Disconnect()
			F._gateConnections[a] = nil
		end
	end
	M._rebucket = function(F, a, R)
		local d, w, k = R.Gate, K(a)
		w = w or A
		if d == w then
			local K = F._buckets[w]
			if K then
				if (K.Surface and K.Surface.Root or nil) ~= k then
					F:_releaseSurface(K.Surface)
					K.Surface = F:_retainSurface(k)
					F._generation = F._generation + 1
				end
			end
			return
		end
		if d ~= nil then
			local K = F._buckets[d]
			if K then
				K.Targets[a] = nil
				F:_releaseGate(d)
			end
		end
		R.Gate = w
		R = F._buckets[w]
		if R then
		else
			R = { Targets = {}, Surface = F:_retainSurface(k) }
			F._buckets[w] = R
			if w ~= A then
				if w:IsA("ScrollingFrame") then
					F._gateConnections[w] = w:GetPropertyChangedSignal("CanvasPosition")
						:Connect(c.Wrap(function()
							F:QueueRefresh()
						end))
				end
			end
		end
		R.Targets[a] = true
		F._generation = F._generation + 1
	end
	M.RegisterTarget = function(F, a, R)
		assert(a:IsA("GuiObject"), "OverlayManager:RegisterTarget expected a GuiObject")
		R = R or {}
		F._targetSerial = F._targetSerial + 1
		local A = { Enabled = true, Target = a }
		A.HoverRoot = R.HoverRoot
		A.OnEnter = R.OnEnter
		A.OnLeave = R.OnLeave
		A.Background = R.Background == true
		local R, K = F._targets[a]
		if R then
			K = R
		else
			K = { Handlers = {} }
			K.Serial = F._targetSerial
			F._targets[a] = K
			F:_rebucket(a, K)
			K.AncestryConnection = a.AncestryChanged:Connect(c.Wrap(function()
				if F._targets[a] == K then
					F:_rebucket(a, K)
					F:QueueRefresh()
				end
			end))
			K.EnterConnection = a.MouseEnter:Connect(c.Wrap(function(R, d)
				if F.Suspended then
					return
				elseif F._focused then
					if F._destroyed then
						return
					end
				else
					return
				end
				F._pointerTargets[a] = true
				local w = F._probeTarget
				if w then
					if w.Parent then
						if not (w:IsDescendantOf(a)) then
							F._probeTarget = a
						end
					else
						F._probeTarget = a
					end
				else
					F._probeTarget = a
				end
				if l(K, true) then
					F:Refresh(F:_screenPoint(Vector2.new(R, d)))
				else
					F:QueueRefresh()
				end
				F:_startWatchdog()
			end))
			K.LeaveConnection = a.MouseLeave:Connect(c.Wrap(function(R, d)
				F._pointerTargets[a] = nil
				local w = F._activeHover == a
				if w then
				else
					for k in pairs(K.Handlers) do
						if F._activeHandlers[k] then
							w = true
							break
						end
					end
				end
				if w then
					F:Refresh(F:_screenPoint(Vector2.new(R, d)))
				else
					F:QueueRefresh()
				end
			end))
		end
		K.Handlers[A] = true
		if A.HoverRoot then
			local R = F._hoverScopes[A.HoverRoot]
			if R then
			else
				R = {}
				F._hoverScopes[A.HoverRoot] = R
			end
			R[A] = true
		end
		F._hoverHandlersDirty = true
		local R = {
			SetEnabled = function(d, w)
				if not d._manager then
					return
				end
				if A.Enabled == w then
					return
				end
				A.Enabled = w
				d._manager._hoverHandlersDirty = true
				d._manager:_setHovered(d._manager._activeHover)
				d._manager:QueueRefresh()
			end,
			Destroy = function(d)
				if not d._manager then
					return
				end
				local w = d._manager
				d._manager = nil
				K.Handlers[A] = nil
				d = A.HoverRoot and w._hoverScopes[A.HoverRoot]
				if d then
					d[A] = nil
					if next(d) == nil then
						w._hoverScopes[A.HoverRoot] = nil
					end
				end
				if next(K.Handlers) == nil then
					w._targets[a] = nil
					w._pointerTargets[a] = nil
					d = { "AncestryConnection", "EnterConnection", "LeaveConnection" }
					for A, k in ipairs(d) do
						A = K[k]
						if A then
							A:Disconnect()
							K[k] = nil
						end
					end
					local A = K.Gate and w._buckets[K.Gate]
					if A then
						A.Targets[a] = nil
						w:_releaseGate(K.Gate)
					end
					K.Gate = nil
				end
				w._hoverHandlersDirty = true
				w:_setHovered(w._targets[w._activeHover] and w._activeHover or nil)
				w._generation = w._generation + 1
				w:QueueRefresh()
			end,
			_manager = F,
		}
		F:QueueRefresh()
		return R
	end
	M.RegisterOverlay = function(F, a, R)
		R = R or {}
		F._serial = F._serial + 1
		local A = { Root = a }
		A.Priority = R.Priority or 100
		A.BlockOutside = R.BlockOutside == true
		A.Enabled = R.Enabled ~= false
		A.Serial = F._serial
		F._overlays[a] = A
		local R = {
			SetEnabled = function(K, d)
				if not K._manager then
					return
				end
				if A.Enabled == d then
					if not d then
						return
					end
				end
				A.Enabled = d
				if d then
					local w = K._manager
					w._serial = w._serial + 1
					A.Serial = K._manager._serial
				end
				d = K._manager._surfaces[a]
				if d then
					d.Visible = a.Visible
				end
				K._manager:QueueRefresh()
			end,
			Destroy = function(K)
				if K._manager then
					local d = K._manager
					K._manager = nil
					d._overlays[a] = nil
					if d._activeHover then
						if o(a, d._activeHover) then
							d:_setHovered(nil)
						end
					end
					d:QueueRefresh()
				end
			end,
			_manager = F,
		}
		if A.Enabled then
			F:QueueRefresh()
		end
		return R
	end
	M._setHovered = function(F, a)
		if F._hoverDispatching then
			F._activeHover = a
			F._hoverHandlersDirty = true
			return
		end
		if F._activeHover == a then
			if not F._hoverHandlersDirty then
				if not a then
					if next(F._pointerTargets) == nil then
						F:_stopWatchdog()
					end
				end
				return
			end
		end
		H.Begin("BBC:HoverDispatch")
		F._activeHover = a
		F._hoverDispatching = true
		repeat
			F._hoverHandlersDirty = false
			local R, o = {}, F._activeHover
			a = o and F._targets[o]
			if a then
				for A in pairs(a.Handlers) do
					if A.Enabled then
						R[A] = true
					end
				end
				local a = o
				while a and a ~= F.ScreenGui do
					local o = F._hoverScopes[a]
					if o then
						for A in pairs(o) do
							if A.Enabled then
								if A.Target.Parent then
									R[A] = true
								end
							end
						end
					end
					a = a.Parent
				end
			end
			for a in pairs(F._activeHandlers) do
				if not R[a] then
					F._activeHandlers[a] = nil
					if a.OnLeave then
						local o, A = pcall(a.OnLeave)
						if not o then
							warn("BBC Library hover leave failed:", A)
						end
					end
				end
				if F._hoverHandlersDirty then
					break
				end
			end
			if not F._hoverHandlersDirty then
				for a in pairs(R) do
					if not F._activeHandlers[a] then
						F._activeHandlers[a] = true
						if a.OnEnter then
							local R, o = pcall(a.OnEnter)
							if not R then
								warn("BBC Library hover enter failed:", o)
							end
						end
					end
					if F._hoverHandlersDirty then
						break
					end
				end
			end
		until not F._hoverHandlersDirty
		F._hoverDispatching = false
		H.End()
		if F._activeHover then
			F:_startWatchdog()
		elseif next(F._pointerTargets) ~= nil then
			F:_startWatchdog()
		else
			F:_stopWatchdog()
		end
	end
	M._startWatchdog = function(F)
		if F._watchdog then
			return
		elseif F.Suspended then
			return
		elseif F._focused then
			if F._destroyed then
				return
			end
		else
			return
		end
		if not F._activeHover then
			if next(F._pointerTargets) == nil then
				return
			end
		end
		local a = 0
		local R = c.Wrap(function(o)
			local A = F._activeHover
			if
				F.Suspended
				or not F._focused
				or F._destroyed
				or not F.ScreenGui.Enabled
				or not F.ScreenGui.Parent
			then
				table.clear(F._pointerTargets)
				F:_setHovered(nil)
				F:_stopWatchdog()
				return
			end
			if o then
				local K, d = A and F._targets[A], F:_pointer()
				if K then
					if A.Parent then
						if l(K, true) then
							if O(A, d) then
								if z(A) then
									if q(A, d) then
										return
									end
								end
							end
						end
					end
				end
				F:Refresh()
				return
			end
			if A then
				if A.Parent then
					if z(A) then
						o = F:_pointer()
						if O(A, o) then
							if q(A, o) then
								return
							end
						end
						F:Refresh()
					else
						F:Refresh()
					end
				else
					F:Refresh()
				end
			else
				F:Refresh()
			end
		end, "BBC:UI:Overlay.Watchdog")
		F._watchdog = T.Heartbeat:Connect(function(z)
			a += z
			z = F._pointerDirty
			if not z then
				if a < 0.1 then
					return
				end
			end
			F._pointerDirty = false
			a = 0
			R(z)
		end)
	end
	M._stopWatchdog = function(F)
		F._pointerDirty = false
		if F._watchdog then
			F._watchdog:Disconnect()
			F._watchdog = nil
		end
	end
	M.Refresh = function(F, z)
		if F.Suspended then
			return
		elseif F._focused then
			if F._destroyed then
				return
			end
		else
			return
		end
		local T = F.ScreenGui.Enabled
		if if T then not F.ScreenGui.Parent else not T then
			table.clear(F._pointerTargets)
			F:_setHovered(nil)
			F:_stopWatchdog()
			return
		end
		if not z then
			F._pointerDirty = false
		end
		F._generation = F._generation + 1
		H.Begin("BBC:OverlayRefresh")
		F:_setHovered((F:GetFrontTarget(z)))
		z, T = F._hoverBounds, F._activeHover
		z.Target, z.Generation = T, F._generation
		local a = T and F._targets[T]
		z.Interactive = a ~= nil and l(a, true)
		if T and T.Parent then
			z.Min = T.AbsolutePosition
			z.Max = z.Min + T.AbsoluteSize
			a = T.Parent
			while a and (a:IsA("GuiObject")) do
				if a.ClipsDescendants or a:IsA("ScrollingFrame") then
					local l, F = a.AbsolutePosition, a.AbsoluteSize
					z.Min = Vector2.new(math.max(z.Min.X, l.X), math.max(z.Min.Y, l.Y))
					z.Max = Vector2.new(
						math.min(z.Max.X, l.X + F.X),
						math.min(z.Max.Y, l.Y + F.Y)
					)
				end
				a = a.Parent
			end
		end
		H.End()
	end
	M.QueueRefresh = function(l)
		l._generation = l._generation + 1
		if l.Suspended then
			return
		elseif l._focused then
			if l._destroyed then
				return
			end
		else
			return
		end
		if l._refreshQueued then
			return
		end
		l._refreshQueued = true
		c.Defer(function()
			l._refreshQueued = false
			if l.ScreenGui.Parent then
				l:Refresh()
			end
		end)
	end
	M.SetSuspended = function(l, F)
		l.Suspended = F == true
		l._generation = l._generation + 1
		if l.Suspended then
			table.clear(l._pointerTargets)
			l:_setHovered(nil)
		else
			l:QueueRefresh()
		end
	end
	M.GetStats = function(l)
		local F = 0
		for z in pairs(l._overlays) do
			F += 1
		end
		local z = 0
		for T in pairs(l._targets) do
			z += 1
		end
		local T, a = 0, 0
		for R, H in pairs(l._buckets) do
			T += 1
			R = 0
			for O in pairs(H.Targets) do
				R += 1
			end
			a = if R > a then R else a
		end
		return {
			Targets = z,
			Overlays = F,
			Buckets = T,
			LargestBucket = a,
			Generation = l._generation,
			PointerPath = l._pointerPath or "Pending",
			PointerInset = l._hitOffset and l._hitOffset.Y or -1,
			Watchdog = l._watchdog ~= nil and 1 or 0,
		}
	end
	M.Destroy = function(l)
		l._destroyed = true
		l._touchReleaseToken = nil
		l._touchPointer = nil
		l:ClearHover()
		l:_stopWatchdog()
		for F, z in pairs(l._targets) do
			F = { "AncestryConnection", "EnterConnection", "LeaveConnection" }
			for T, a in ipairs(F) do
				T = z[a]
				if T then
					T:Disconnect()
				end
			end
		end
		for F, F in pairs(l._gateConnections) do
			F:Disconnect()
		end
		for F, F in pairs(l._surfaces) do
			F.Connection:Disconnect()
		end
		table.clear(l._surfaces)
		table.clear(l._queryPool)
		table.clear(l._gateConnections)
		table.clear(l._targets)
		table.clear(l._pointerTargets)
		table.clear(l._activeHandlers)
		table.clear(l._hoverScopes)
		table.clear(l._buckets)
		table.clear(l._overlays)
		l.Maid:Destroy()
	end
	M.ClearHover = function(l)
		l:_setHovered(nil)
	end
	M.Refresh = c.Profile("BBC:UI:Overlay.Refresh", M.Refresh)
	M._engineHits = c.Profile("BBC:UI:Overlay.EngineQuery", M._engineHits)
	M._calibrateHitOffset =
		c.Profile("BBC:UI:Overlay.Calibration", M._calibrateHitOffset)
	M._topOverlay = c.Profile("BBC:UI:Overlay.Layers", M._topOverlay)
	M._targetFromRegistered =
		c.Profile("BBC:UI:Overlay.Targets", M._targetFromRegistered)
	M._setHovered = c.Profile("BBC:UI:Overlay.Dispatch", M._setHovered)
	return M
end

-- --------------------------------------------------------------------------
-- BrandHeader
-- brand logo, corner, stroke, tooltip helpers
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
-- --------------------------------------------------------------------------
local function buildBrandHeader(VM, ctx)
	local F = game:GetService("RunService")
	local T, a = ctx.ThreadIdentity, {}
	a.BrandLogo = function(z, R, c)
		local H = Instance.new("Frame", R)
		H.Name = "NameHolder"
		H.BackgroundTransparency = 1
		H.AnchorPoint, H.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.07)
		H.Size = UDim2.new(1, -12, 0, 40)
		H.ZIndex = R.ZIndex + 1
		R = Instance.new("UIListLayout", H)
		R.FillDirection, R.HorizontalAlignment, R.VerticalAlignment =
			Enum.FillDirection.Horizontal,
			Enum.HorizontalAlignment.Center,
			Enum.VerticalAlignment.Center
		R.SortOrder, R.Padding = Enum.SortOrder.LayoutOrder, UDim.new(0, 4)
		if c == "Cube" or c == "Wordmark" then
			R.Padding = UDim.new(0, 0)
			local M = Instance.new("Frame", H)
			M.Name = "CubeSlot"
			M.BackgroundTransparency = 1
			M.BorderSizePixel = 0
			M.Size = UDim2.fromOffset(0, 56)
			M.LayoutOrder = 0
			M.Visible = false
			M.ZIndex = H.ZIndex + 1
			local O = Instance.new("Frame", H)
			O.Name = "Wordmark"
			O.BackgroundTransparency = 1
			O.BorderSizePixel = 0
			O.Size, O.AutomaticSize = UDim2.fromOffset(0, 48), Enum.AutomaticSize.X
			O.LayoutOrder = 1
			O.ZIndex = H.ZIndex + 1
			local q = Instance.new("UIListLayout", O)
			q.FillDirection, q.HorizontalAlignment, q.VerticalAlignment =
				Enum.FillDirection.Vertical,
				Enum.HorizontalAlignment.Center,
				Enum.VerticalAlignment.Center
			q.SortOrder = Enum.SortOrder.LayoutOrder
			q = { "BBC", "HUB" }
			for o, A in ipairs(q) do
				local q = Instance.new("Frame", O)
				q.Name = A
				q.LayoutOrder = o
				q.BackgroundTransparency = 1
				q.BorderSizePixel = 0
				q.Size, q.AutomaticSize = UDim2.fromOffset(0, 24), Enum.AutomaticSize.X
				q.ZIndex = O.ZIndex + 1
				local O = Instance.new("TextLabel", q)
				O.Name = "Letters"
				O.Text = A
				O.BackgroundTransparency = 1
				O.BorderSizePixel = 0
				O.Size, O.AutomaticSize = UDim2.fromOffset(0, 24), Enum.AutomaticSize.X
				O.TextSize = 22
				O.TextColor3 = o == 1 and Color3.new(0, 0, 0) or Color3.new(1, 1, 1)
				O.FontFace, O.ZIndex =
					Font.fromName("Arimo", Enum.FontWeight.Bold), q.ZIndex + 2
				if o == 1 then
					A = O:Clone()
					A.Name, A.AutomaticSize, A.Size =
						"LetterGlow", Enum.AutomaticSize.None, UDim2.fromScale(1, 1)
					A.TextTransparency = 0.8
					z.Theme:Bind(A, "TextColor3", "Second")
					A.ZIndex = O.ZIndex - 1
					A.Parent = q
					local q = Instance.new("UIStroke", A)
					q.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
					z.Theme:Bind(q, "Color", "Second")
					q.Thickness = 2
					q.Transparency = 0.7
					q = Instance.new("UIStroke", O)
					q.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
					z.Theme:Bind(q, "Color", "Second")
					q.Thickness = 0.8
					q.Transparency = 0
				else
					O.TextStrokeColor3 = Color3.new(0, 0, 0)
					O.TextStrokeTransparency = 0.45
				end
			end
			return H, M
		end
		c = Instance.new("TextLabel", H)
		c.Name = "BBC"
		c.Text = "BBC"
		c.BackgroundTransparency = 1
		c.LayoutOrder = 1
		c.Size, c.AutomaticSize = UDim2.fromOffset(0, 32), Enum.AutomaticSize.X
		c.TextSize = 26
		c.ZIndex = H.ZIndex + 1
		z.Theme:Bind(c, "TextColor3", "Text")
		z.Theme:Bind(c, "FontFace", "FontFace")
		R = Instance.new("Frame", H)
		R.Name = "Hub"
		R.BorderSizePixel = 0
		R.LayoutOrder = 2
		R.Size, R.AutomaticSize, R.ZIndex =
			UDim2.fromOffset(0, 32), Enum.AutomaticSize.X, H.ZIndex + 1
		z.Theme:Bind(R, "BackgroundColor3", "Second")
		a.Corner(R, 3)
		c = Instance.new("UIPadding", R)
		c.PaddingLeft, c.PaddingRight = UDim.new(0, 4), UDim.new(0, 4)
		c = Instance.new("TextLabel", R)
		c.Name = "HubText"
		c.Text = "Hub"
		c.BackgroundTransparency = 1
		c.Size, c.AutomaticSize = UDim2.fromOffset(0, 32), Enum.AutomaticSize.X
		c.TextSize = 26
		c.TextColor3, c.ZIndex = Color3.new(0, 0, 0), R.ZIndex + 1
		z.Theme:Bind(c, "FontFace", "FontFace")
		return H
	end
	a.SetBrandCubeVisible = function(z, R, c)
		R.Visible = c
		R.Size = UDim2.fromOffset(c and 56 or 0, 56)
		R = z:FindFirstChildOfClass("UIListLayout")
		if R then
			R.Padding = UDim.new(0, c and 4 or 0)
		end
		z.Position = UDim2.new(0.5, c and -8 or 0, 0.5, 0)
	end
	a.Corner = function(z, R)
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, R or 1)
		c.Parent = z
		return c
	end
	a.Stroke = function(z, R, c)
		local H = Instance.new("UIStroke")
		H.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		H.Thickness = c or 1
		H.Parent = R
		z.Theme:Bind(H, "Color", "Stroke")
		return H
	end
	a.FitText = function(z, R)
		z.TextTruncate = Enum.TextTruncate.AtEnd
		if R ~= nil then
			z:SetAttribute("TextFitWrap", R)
		end
		local R = z:FindFirstChild("TextFit")
		local c, H = R ~= nil
		if R then
			H = R
		else
			R = Instance.new("UITextSizeConstraint")
			R.Name = "TextFit"
			R.MinTextSize = 1
			R.Parent = z
			H = R
		end
		local function R()
			local M = math.max(1, z.TextSize)
			local O = math.min(M, math.max(9, math.ceil(M * 0.8)))
			if M >= H.MaxTextSize then
				H.MaxTextSize = M
				H.MinTextSize = O
			else
				H.MinTextSize = O
				H.MaxTextSize = M
			end
			M = z.AutomaticSize
			z.TextScaled = M == Enum.AutomaticSize.None
			O = z:GetAttribute("TextFitWrap")
			z.TextWrapped = if O == nil
				then M ~= Enum.AutomaticSize.X and M ~= Enum.AutomaticSize.XY
				else O
		end
		if not c then
			z:GetPropertyChangedSignal("TextSize"):Connect(T.Wrap(R))
			z:GetPropertyChangedSignal("AutomaticSize"):Connect(T.Wrap(R))
		end
		R()
		return H
	end
	a.Highlight = function(z, R, c)
		local H = a.Stroke(z, R, c)
		H.Name = "HighlightStroke"
		c = Instance.new("UIGradient")
		c.Rotation = 0
		c.Parent = H
		z.Theme:Bind(H, "Color", "HoverStroke")
		local function R(M)
			return ColorSequence.new({
				ColorSequenceKeypoint.new(0, M.Second),
				ColorSequenceKeypoint.new(1, M.Main),
			})
		end
		z.Theme:Bind(c, "Color", R)
		return H, c
	end
	local z = {
		EnterDuration = 0.14,
		LeaveDuration = 0.08,
		RefreshInterval = 0.016666666666666666,
		GradientRotation = 0,
		FeatherWidth = 0.15,
		MaskEpsilon = 1.0E-5,
	}
	z.HiddenTransparency = NumberSequence.new(1)
	z.ShownTransparency = NumberSequence.new(0)
	z.HiddenMask = Vector2.zero
	z.ShownMask = Vector2.new(1, 0)
	z.ExitMask = Vector2.new(1, 1)
	local R = { Active = {}, Connection = nil }
	local function c(H, M)
		H.Mask = M
		local O = z.FeatherWidth
		local q, o = M.X * (1 + O), M.Y * (1 + O) - O
		if q <= o then
			H.Gradient.Transparency = z.HiddenTransparency
			return
		elseif q <= 0 then
			H.Gradient.Transparency = z.HiddenTransparency
			return
		elseif o >= 1 then
			H.Gradient.Transparency = z.HiddenTransparency
			return
		elseif q - O >= 1 then
			if o + O <= 0 then
				H.Gradient.Transparency = z.ShownTransparency
				return
			end
		end
		local A, K = { 0, 1 }, { o, o + O, q - O, q, (o + q) * 0.5 }
		for d, d in K, nil, nil do
			if d > z.MaskEpsilon then
				if d < 1 - z.MaskEpsilon then
					table.insert(A, d)
				end
			end
		end
		table.sort(A)
		K, M = {}
		for d, w in A, nil, nil do
			if if M then w - M >= z.MaskEpsilon else not M then
				d = math.max(
					math.clamp((o + O - w) / O, 0, 1),
					math.clamp((w - q + O) / O, 0, 1)
				)
				table.insert(K, NumberSequenceKeypoint.new(w, d))
				M = w
			else
			end
		end
		H.Gradient.Transparency = NumberSequence.new(K)
	end
	local function H(M)
		R.Active[M] = nil
		if R.Connection then
			if next(R.Active) == nil then
				R.Connection:Disconnect()
				R.Connection = nil
			end
		end
	end
	local function M(O, q, o, A)
		O.From = O.Solid and O.Stroke.Transparency or O.Mask
		O.To = q
		O.Started = os.clock()
		O.Duration = o
		O.Entering = A
		R.Active[O] = true
		if R.Connection then
			return
		end
		local O = 0
		local q = T.Wrap(function()
			local o = os.clock()
			for A in pairs(R.Active) do
				if A.Destroyed then
					R.Active[A] = nil
					continue
				elseif A.Gradient.Parent then
					if not A.Stroke.Parent then
						R.Active[A] = nil
						continue
					end
				else
					R.Active[A] = nil
					continue
				end
				local K = math.clamp((o - A.Started) / A.Duration, 0, 1)
				local o = math.sin(K * 3.141592653589793 * 0.5)
				if A.Solid then
					A.Stroke.Transparency = A.From + (A.To - A.From) * o
				else
					local d = A.From:Lerp(A.To, o)
					if A.Mask ~= d then
						c(A, d)
					end
				end
				if K == 1 then
					R.Active[A] = nil
					if A.Entering then
						o = A.Active
						if if o then A.ExitRequested else not o then
							A.ExitRequested = false
							A.Continue(false)
						end
					else
						if A.Solid then
							A.Stroke.Transparency = 1
						else
							c(A, z.HiddenMask)
						end
						A.Stroke.Enabled = false
						if A.Active or A.ReplayRequested then
							A.ReplayRequested = false
							A.Continue(true)
						end
					end
				end
			end
			if next(R.Active) == nil then
				R.Connection:Disconnect()
				R.Connection = nil
			end
		end, "BBC:UI:Hover.Animation")
		R.Connection = F.RenderStepped:Connect(function(F)
			O += F
			F = O
			if F < z.RefreshInterval then
				return
			end
			F = O
			O = F % z.RefreshInterval
			q()
		end)
	end
	a.BindHover = function(F, O, q)
		local o = q or {}
		local q = F.Context
		local A, K = o.Visual or F.Root or O, {}
		K.Color = o.Color or "HoverStroke"
		local d = { "EnterDuration", "LeaveDuration" }
		for w, k in ipairs(d) do
			w = tonumber(o[k])
			if w then
				if w == w then
					if w >= 0 then
						if w < 1 / 0 then
							K[k] = w
						else
							K[k] = z[k]
						end
					else
						K[k] = z[k]
					end
				else
					K[k] = z[k]
				end
			else
				K[k] = z[k]
			end
		end
		local w = o.Stroke or a.Stroke(q, A)
		w.Name = "HoverStroke"
		if not o.Stroke then
			w.BorderStrokePosition = Enum.BorderStrokePosition.Inner
		end
		w.ZIndex = math.max(w.ZIndex, 1)
		for k, k in ipairs(A:GetChildren()) do
			if k ~= w then
				if k:IsA("UIStroke") then
					w.ZIndex = math.max(w.ZIndex, k.ZIndex + 1)
				end
			end
		end
		local A = w:FindFirstChildWhichIsA("UIGradient") or Instance.new("UIGradient")
		A.Parent = w
		A.Color = ColorSequence.new(Color3.new(1, 1, 1))
		A.Transparency = z.HiddenTransparency
		A.Rotation = z.GradientRotation
		A.Offset = Vector2.zero
		w.Enabled = false
		w.Transparency = 0
		w.Thickness = o.Thickness or 1
		local k = {
			Active = false,
			Hovered = false,
			Forced = false,
			Destroyed = false,
			Stroke = w,
			Gradient = A,
		}
		k.Mask = z.HiddenMask
		k.Solid = o.Solid == true
		if k.Solid then
			A.Transparency, A.Offset = NumberSequence.new(0), Vector2.zero
			w.Transparency = 1
		end
		q.Theme:Bind(w, "Color", K.Color)
		local function v(I, W, f)
			if k.Destroyed then
				return
			elseif k.Active == I then
				if W then
				elseif f then
				else
					return
				end
			end
			if not f then
				k.Active = I
				if not W then
					if R.Active[k] then
						if if I then not I else k.Entering then
							k.ExitRequested = true
						elseif I then
							if k.Entering then
								if k.ExitRequested then
									k.ReplayRequested = true
								end
							else
								k.ReplayRequested = true
							end
						end
						return
					end
				end
				k.ReplayRequested = false
				k.ExitRequested = false
				H(k)
			end
			if k.Solid then
				w.Color = q.Theme:GetBoundValue(w, "Color")
				local s, B = I and K.EnterDuration or K.LeaveDuration, I and 0.22 or 1
				w.Enabled = true
				if W then
					w.Transparency = B
					w.Enabled = I
				elseif s == 0 then
					w.Transparency = B
					w.Enabled = I
				else
					M(k, B, s, I)
				end
				return
			end
			if I then
				f = q.Theme:GetTheme()
				if not w.Enabled then
					c(k, z.HiddenMask)
				end
				w.Enabled = true
				w.Color = q.Theme:GetBoundValue(w, "Color", f)
				if W or K.EnterDuration == 0 then
					c(k, z.ShownMask)
				else
					M(k, z.ShownMask, K.EnterDuration, true)
				end
			elseif W or K.LeaveDuration == 0 then
				c(k, z.HiddenMask)
				w.Enabled = false
			else
				M(k, z.ExitMask, K.LeaveDuration, false)
			end
		end
		k.Continue = function(z)
			if k.Destroyed then
				return
			end
			v(z, false, true)
			if not R.Active[k] then
				local R
				if z then
					local c = k.Active
					R = if c then k.ExitRequested else not c
				else
					R = z
				end
				if R then
					k.ExitRequested = false
					k.Continue(false)
				elseif if z then not z else k.Active or k.ReplayRequested then
					k.ReplayRequested = false
					k.Continue(true)
				end
			end
		end
		d = o.HoverRoot or F.Root or O
		if d ~= O then
			F:RegisterTarget(O)
		end
		local z = F:RegisterTarget(d, {
			HoverRoot = d,
			OnEnter = function()
				k.Hovered = true
				if not k.Forced then
					v(true)
					q.Sound:Play(o.Sound or "ElementHover", o.SoundOverride)
				end
				if o.OnEnter then
					o.OnEnter()
				end
			end,
			OnLeave = function()
				k.Hovered = false
				if not k.Forced then
					v(false)
				end
				if o.OnLeave then
					o.OnLeave()
				end
			end,
		})
		O = {
			SetForced = function(_pad1, R, c)
				k.Forced = R
				v(R or k.Hovered, c)
			end,
			SetEnabled = function(_pad1, R)
				z:SetEnabled(R)
				if not R then
					k.Forced = false
					k.Hovered = false
					v(false, true)
				end
			end,
			Destroy = function(R)
				if k.Destroyed then
					return
				end
				k.Destroyed = true
				H(k)
				z:Destroy()
				w.Enabled = false
				q.Theme:Unbind(w)
				q.Theme:Unbind(A)
			end,
		}
		F.Maid:Give(O)
		return O
	end
	a.BindTooltip = function(F, z, R, c)
		if not (type(F.HasTooltip) == "function" and F:HasTooltip(R)) then
			if not (F.TitleSource ~= nil) then
				if R ~= nil then
					if not (R ~= "") then
						return nil
					end
				else
					return nil
				end
			end
		end
		local H = {
			OnEnter = function()
				local M = type(F.GetTooltipPayload) == "function"
						and F:GetTooltipPayload(R, c)
					or { Title = F.TitleSource, Text = R, Color = c }
				F.Context.Tooltip:Show(z, M)
			end,
			OnLeave = function()
				F.Context.Tooltip:Hide(z)
			end,
		}
		return F:RegisterTarget(z, H)
	end
	a.HideFirstDivider = function(F, z)
		local R, c, H = {}, false, false
		local function M()
			if c then
				return
			elseif H then
				return
			end
			c = true
			T.Defer(function()
				c = false
				if H then
					return
				end
				local c
				for O, O in ipairs(z:GetChildren()) do
					c = if O:IsA("GuiObject")
						then if O.Visible
							then if c
								then if O.LayoutOrder < c.LayoutOrder then O else c
								else O
							else c
						else c
				end
				for O in pairs(R) do
					local q = O:FindFirstChild("Divider")
					if q then
						if q:IsA("GuiObject") then
							q.Visible = O ~= c
						end
					end
				end
			end)
		end
		local function c(O)
			if O:IsA("GuiObject") then
				if R[O] then
					return
				end
			else
				return
			end
			local q, o, A = {}, O:GetPropertyChangedSignal("Visible"), table_pack(T.Wrap(M))
			local K, d, w =
				o:Connect(VM.unpackResults(A)),
				O:GetPropertyChangedSignal("LayoutOrder"),
				table_pack(T.Wrap(M))
			local o, A, k = d:Connect(VM.unpackResults(w)), O.ChildAdded, table_pack(T.Wrap(M))
			VM.moveArgs(q, 0, K, o, A:Connect(VM.unpackResults(k)))
			R[O] = q
			M()
		end
		F.Maid:Give(z.ChildAdded:Connect(T.Wrap(c)))
		F.Maid:Give(z.ChildRemoved:Connect(T.Wrap(function(l)
			local T = R[l]
			if T then
				for O, O in ipairs(T) do
					O:Disconnect()
				end
				R[l] = nil
			end
			M()
		end)))
		F.Maid:Give(function()
			H = true
			for l, l in pairs(R) do
				for F, F in ipairs(l) do
					F:Disconnect()
				end
			end
			table.clear(R)
		end)
		for l, l in ipairs(z:GetChildren()) do
			c(l)
		end
	end
	return a
end

-- --------------------------------------------------------------------------
-- AnimatedLogo
-- ViewportFrame cube logo
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
--   ctx.CleanupRegistry  Maid class
--   ctx.BrandHeader      drawing helpers
-- --------------------------------------------------------------------------
local function buildAnimatedLogo(VM, ctx)
	local l = game:GetService("RunService")
	local z = game:GetService("ContentProvider")
	local T = ctx.CleanupRegistry
	local a = ctx.ThreadIdentity
	local R, c =
		ctx.BrandHeader,
		{
			Asset = "rbxassetid://75409957740372",
			FieldOfView = 1,
			SourceSeconds = 8,
			PlaybackFps = 50,
			SourceFps = 60,
			Response = 9,
			ReturnSeconds = 0.25,
			VerticalInSeconds = 1.1,
			VerticalHoldSeconds = 0.45,
			VerticalOutSeconds = 1.8,
			VerticalAnticipationSeconds = 0.16,
			VerticalPitch = -1.239183768915974,
			VerticalYaw = 1.5707963267948966,
			VerticalFieldOfView = 55,
			HoverPitch = 0.4886921905584123,
			HoverYaw = 0.6981317007977318,
		}
	c.Rest = CFrame.new(
		0,
		0,
		0,
		-0.7071067095,
		1.73E-8,
		0.7071068287,
		0.3603087664,
		0.8604390025,
		0.360308677,
		-0.6084222794,
		0.5095534921,
		-0.6084222198
	)
	c.ViewSpan = 1.8897116292439002
	c.Turns = {
		{ 0.4, 1.2, 0, 3.141592653589793, 1 },
		{ 1.65, 2.45, 3.141592653589793, 6.283185307179586, -1 },
		{ 2.85, 3.58, 6.283185307179586, 7.853981633974483, 1 },
		{ 3.98, 4.72, 7.853981633974483, 9.42477796076938, -1 },
		{ 5.15, 6, 9.42477796076938, 12.566370614359172, 1 },
		{ 6.5, 7.48, 12.566370614359172, 18.84955592153876, -1 },
	}
	c.LoadAttempts = 3
	c.RetryDelay = 2
	c.LoadTimeout = 30
	c.PartsTimeout = 15
	c.TextureTimeout = 30
	c.ShadowTransparency = 0.74
	c.ShadowBlur = 4
	c.ShadowFade = 0.45
	c.Parts = {
		"CORE",
		"BACK_PANEL",
		"BOTTOM_PANEL",
		"FRONT_PANEL",
		"LEFT_PANEL",
		"RIGHT_PANEL",
		"TOP_PANEL",
	}
	c.CycleSeconds = c.SourceSeconds
		+ c.VerticalAnticipationSeconds
		+ c.VerticalInSeconds
		+ c.VerticalHoldSeconds
		+ c.VerticalOutSeconds
	local function F(H)
		local M = math.floor(H * c.PlaybackFps)
		H = math.floor(M * c.SourceFps / c.PlaybackFps + 0.5) / c.SourceFps
		if H >= c.SourceSeconds then
			M = H - c.SourceSeconds
			if M < c.VerticalAnticipationSeconds then
				local O = M / c.VerticalAnticipationSeconds
				local q = math.sin(3.141592653589793 * O) ^ 2
				return CFrame.Angles(0.055 * q, 0, 0) * c.Rest * CFrame.Angles(
					0,
					-0.045 * q,
					0
				),
					c.FieldOfView
			end
			M -= c.VerticalAnticipationSeconds
			local O, q, o, A, K, d, w
			if M < c.VerticalInSeconds then
				O, q, o, A =
					M / c.VerticalInSeconds,
					c.VerticalPitch,
					c.VerticalYaw,
					c.FieldOfView
				K, d, w = 0, 0, c.VerticalFieldOfView
			else
				if M < c.VerticalInSeconds + c.VerticalHoldSeconds then
					K, q, d, o, A =
						c.VerticalPitch,
						c.VerticalPitch,
						c.VerticalYaw,
						c.VerticalYaw,
						c.VerticalFieldOfView
					O, w = 1, c.VerticalFieldOfView
				else
					O, K, d, A =
						math.clamp(
							(M - c.VerticalInSeconds - c.VerticalHoldSeconds)
								/ c.VerticalOutSeconds,
							0,
							1
						),
						c.VerticalPitch,
						c.VerticalYaw,
						c.VerticalFieldOfView
					q, o, w = -6.283185307179586, 6.283185307179586, c.FieldOfView
				end
			end
			local k = O * O * O * (O * (O * 6 - 15) + 10)
			local O = 1 + (k - 1) ^ 2 * (1.75 * (k - 1) + 0.75)
			local v, I, W =
				K + (q - K) * O,
				d + (o - d) * O,
				math.clamp(
					M
						/ (
							c.VerticalInSeconds
							+ c.VerticalHoldSeconds
							+ c.VerticalOutSeconds
						),
					0,
					1
				)
			O = math.sin(3.141592653589793 * W) ^ 2
			v += 0.025 * math.sin(12.566370614359172 * W) * O
			I += 0.02 * math.sin(18.84955592153876 * W) * O
			local M = 0.025 * math.sin(25.132741228718345 * W) * O
			return CFrame.Angles(v, 0, M) * c.Rest * CFrame.Angles(0, I, 0),
				A + (w - A) * k
		end
		local M = 6.283185307179586 * H / c.SourceSeconds
		local O, q, o, A =
			0.045 * math.sin(2 * M) + 0.013 * math.sin(5 * M),
			0.035 * math.sin(3 * M) - 0.01 * math.sin(7 * M),
			0.025 * math.sin(M) + 0.018 * math.sin(4 * M),
			0
		for K, d in ipairs(c.Turns) do
			local w, k, v, I, W = table.unpack(d)
			if H > k then
				A = I
				continue
			end
			if H < w then
				if H > w - 0.16 then
					K = (H - w + 0.16) / 0.16
					A = v - 0.045 * math.sin(3.141592653589793 * K) ^ 2
				else
				end
				break
			end
			M = (H - w) / (k - w)
			d = M * M * M * (M * (M * 6 - 15) + 10)
			k = 1 + (d - 1) ^ 2 * (1.75 * (d - 1) + 0.75)
			A = v + (I - v) * k
			I = math.sin(3.141592653589793 * M) ^ 2
			O += W * 0.27 * I + 0.055 * math.sin(6.283185307179586 * M) * I
			q = q
				+ 0.2
					* math.sin(6.283185307179586 * M)
					* math.sin(3.141592653589793 * M)
			break
		end
		return c.Rest
			* CFrame.Angles(0, o + A, 0)
			* CFrame.Angles(0, 0, q)
			* CFrame.Angles(-O, 0, 0),
			c.FieldOfView
	end
	local function H(M, O, q)
		local o = { Complete = false }
		local A = a.Spawn(function()
			o.Success, o.Result = pcall(O)
			o.Complete = true
		end)
		M.PendingTask = A
		local O = os.clock() + q
		while true do
			local K = o.Complete
			if not ((if K then not K else not M.Destroyed) and os.clock() < O) then
				break
			end
			a.Yield(task.wait, 0.1)
			a.Elevate()
		end
		M.PendingTask = nil
		if not o.Complete then
			task.cancel(A)
			return false,
				M.Destroyed and "Window was unloaded." or string.format(
					"Request timed out after %ss.",
					tostring(q)
				)
		end
		return o.Success, o.Result
	end
	return function(M, O, q, o)
		local A = { Enabled = true, Phase = 0 }
		A.Rotation = c.Rest
		A.FieldOfView = c.FieldOfView
		A.Hovered = false
		A.Destroyed = false
		A.Views = {}
		local K = Instance.new("Frame")
		K.Name = "HeaderCubeHolder"
		K.AnchorPoint, K.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		K.Size, K.SizeConstraint = UDim2.fromScale(1, 1), Enum.SizeConstraint.RelativeYY
		K.BackgroundTransparency = 1
		K.BorderSizePixel = 0
		K.ZIndex = 1
		K.Visible, K.Parent = false, o.Slot
		local d = Instance.new("Frame")
		d.Name = "BrandCubeShadow"
		d.AnchorPoint, d.Position = Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, 2)
		d.Size = UDim2.new(1, -12, 1, -12)
		d.BackgroundColor3 = Color3.new(0, 0, 0)
		d.BackgroundTransparency = c.ShadowTransparency
		d.BorderSizePixel = 0
		d.Active = false
		d.Visible = false
		d.ZIndex = K.ZIndex
		d.Parent = K
		R.Corner(d, 0).CornerRadius = UDim.new(0.5, 0)
		local w = Instance.new("UIAspectRatioConstraint", d)
		w.AspectRatio, w.DominantAxis = 1, Enum.DominantAxis.Width
		w = Instance.new("UIShadow", d)
		w.Color, w.BlurRadius = Color3.new(0, 0, 0), UDim.new(0, c.ShadowBlur)
		w.Transparency = c.ShadowFade
		w.ZIndex = -1
		w.Enabled = true
		local k = Instance.new("ViewportFrame")
		k.Name = "BrandCube"
		k.AnchorPoint, k.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		k.Size = UDim2.fromScale(1, 1)
		k.BackgroundTransparency = 1
		k.BorderSizePixel = 0
		k.Ambient = Color3.fromRGB(190, 190, 190)
		k.LightColor = Color3.fromRGB(255, 255, 255)
		k.LightDirection = Vector3.new(-1, -1, -1)
		k.Active = false
		k.Visible = false
		k.ZIndex = d.ZIndex + 1
		k.Parent = K
		w = Instance.new("UIAspectRatioConstraint", k)
		w.AspectRatio, w.DominantAxis = 1, Enum.DominantAxis.Width
		local w = Instance.new("Camera", k)
		w.FieldOfView = c.FieldOfView
		k.CurrentCamera = w
		local v = Instance.new("WorldModel", k)
		A.Viewport = k
		local function I()
			if A.Destroyed then
				return
			end
			local W = A.Enabled and A.Model ~= nil
			R.SetBrandCubeVisible(o.Holder, o.Slot, W)
			K.Visible = W
			k.Visible = W
			d.Visible = W
			A.WindowActive = W and O.Visible and M.ScreenGui.Enabled
			W = A.WindowActive
			if not A.WindowActive then
				A.Hovered = false
			end
			for R in A.Views, nil, nil do
				if A.Model then
					if not R.Model then
						R.Model = A.Model:Clone()
						R.Model.Parent = R.World
						R.Core = R.Model:FindFirstChild("CORE", true)
						if R.Core then
							M.Theme:Bind(R.Core, "Color", function(o)
								return R.Color or o.Second
							end)
						end
						R.Camera.CFrame, R.Camera.FieldOfView = w.CFrame, w.FieldOfView
					end
				end
				local o = R.Model ~= nil
				if R.Ready ~= o then
					R.Ready = o
					if R.OnReady then
						R.OnReady(o)
					end
				end
				R.Active = R.Enabled
					and R.Model ~= nil
					and R.Root.Visible
					and R.Layer.Enabled
				R.Viewport.Visible = R.Enabled and R.Model ~= nil
				W = W or R.Active
			end
			if W then
				if not A.Driver then
					A.Driver = l.RenderStepped:Connect(a.Wrap(function(l)
						if A.Hovered then
							local R, o =
								k.AbsoluteSize,
								M.Interactions:GetPointer() - k.AbsolutePosition
							local d, W =
								math.clamp(o.X / math.max(1, R.X) * 2 - 1, -1, 1),
								math.clamp(o.Y / math.max(1, R.Y) * 2 - 1, -1, 1)
							R = A.HoverBase
								* CFrame.Angles(W * c.HoverPitch, d * c.HoverYaw, 0)
							A.Rotation =
								A.Rotation:Lerp(R, 1 - math.exp(-c.Response * l))
						else
							A.Phase = (A.Phase + l) % c.CycleSeconds
							local R, o = F(A.Phase)
							A.FieldOfView = o
							if A.ReturnFrom then
								A.ReturnElapsed =
									math.min(c.ReturnSeconds, A.ReturnElapsed + l)
								o = A.ReturnElapsed / c.ReturnSeconds
								A.Rotation = A.ReturnFrom:Lerp(R, o * o * (3 - 2 * o))
								if o == 1 then
									A.ReturnFrom = nil
								end
							else
								A.Rotation = R
							end
						end
						l = A.Rotation * A.Origin
						if A.WindowActive then
							A.Model:PivotTo(l)
						end
						if w.FieldOfView ~= A.FieldOfView then
							w.FieldOfView = A.FieldOfView
							local F = math.rad(A.FieldOfView * 0.5)
							local R = math.max(
								A.ViewSpan * 0.5 / math.tan(F),
								A.ViewRadius / math.sin(F) * 1.02
							)
							w.CFrame = CFrame.new(0, 0, R)
						end
						for F in A.Views, nil, nil do
							if not F.Active then
								continue
							end
							F.Model:PivotTo(l)
							if F.Camera.FieldOfView ~= A.FieldOfView then
								F.Camera.FieldOfView, F.Camera.CFrame =
									A.FieldOfView, w.CFrame
							end
						end
					end, "BBC:UI:BrandCube"))
				end
			else
				A.Hovered = false
				if A.Driver then
					A.Driver:Disconnect()
					A.Driver = nil
				end
			end
		end
		A.CreateView = function(l, F, R, o, d)
			local W, f =
				{ Maid = T.new(), Root = R, Layer = o, Enabled = false, OnReady = d },
				Instance.new("ViewportFrame")
			f.Name = "BrandCube"
			f.BackgroundTransparency = 1
			f.BorderSizePixel = 0
			f.AnchorPoint, f.Position, f.Size =
				Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(1, 1)
			f.Ambient, f.LightColor, f.LightDirection =
				k.Ambient, k.LightColor, k.LightDirection
			f.Active, f.Visible, f.ZIndex = false, false, F.ZIndex + 1
			f.Parent = F
			F = Instance.new("UIAspectRatioConstraint", f)
			F.AspectRatio, F.DominantAxis = 1, Enum.DominantAxis.Height
			W.Viewport, W.World, W.Camera =
				f, Instance.new("WorldModel", f), Instance.new("Camera", f)
			f.CurrentCamera = W.Camera
			W.Maid:Give(f)
			l.Views[W] = true
			W.SetEnabled = function(l, F)
				if l.Destroyed then
					return
				end
				l.Enabled = F == true
				I()
			end
			W.SetColor = function(l, F)
				if l.Destroyed then
					return
				end
				l.Color = F
				if l.Core then
					l.Core.Color = F or M.Theme:Get("Second")
				end
			end
			W.Destroy = function(l)
				if l.Destroyed then
					return
				end
				l.Destroyed = true
				l.Active = false
				A.Views[l] = nil
				l.Maid:Destroy()
				I()
			end
			W.Maid:Give(R:GetPropertyChangedSignal("Visible"):Connect(a.Wrap(I)))
			W.Maid:Give(o:GetPropertyChangedSignal("Enabled"):Connect(a.Wrap(I)))
			I()
			return W
		end
		A.SetEnabled = function(l, F)
			l.Enabled = F == true
			I()
			M.Interactions:QueueRefresh()
		end
		q:Give(M.Interactions:RegisterTarget(K, {
			HoverRoot = K,
			OnEnter = function()
				if A.Enabled then
					if not A.Model then
						return
					end
				else
					return
				end
				A.ReturnFrom = nil
				A.HoverBase = A.Rotation
				A.Hovered = true
			end,
			OnLeave = function()
				if not A.Hovered then
					return
				end
				A.Hovered = false
				A.ReturnFrom = A.Rotation
				A.ReturnElapsed = 0
			end,
		}))
		q:Give(O:GetPropertyChangedSignal("Visible"):Connect(a.Wrap(I)))
		q:Give(M.ScreenGui:GetPropertyChangedSignal("Enabled"):Connect(a.Wrap(I)))
		q:Give(function()
			A.Destroyed = true
			for l in A.Views, nil, nil do
				l:Destroy()
			end
			if A.Driver then
				A.Driver:Disconnect()
				A.Driver = nil
			end
			if A.PendingTask then
				if coroutine.status(A.PendingTask) ~= "dead" then
					task.cancel(A.PendingTask)
				end
			end
			if A.Loader then
				if coroutine.status(A.Loader) ~= "dead" then
					task.cancel(A.Loader)
				end
			end
			if A.PendingModel then
				A.PendingModel:Destroy()
				A.PendingModel = nil
			end
		end)
		A.Loader = a.Spawn(function()
			local l, F
			for T = 1, c.LoadAttempts, 1 do
				local R, O = H(A, function()
					local o, K = game, c.Asset
					return o:GetObjects(K)
				end, c.LoadTimeout)
				if A.Destroyed then
					return
				end
				if R then
					if type(O) == "table" then
						if next(O) ~= nil then
							l = O
							break
						end
					end
				end
				F = R
						and "Roblox returned an empty object list; the model may be unavailable to this client."
					or tostring(O)
				if T < c.LoadAttempts then
					a.Yield(task.wait, c.RetryDelay)
					a.Elevate()
					if A.Destroyed then
						return
					end
				end
			end
			if not l then
				warn(
					string.format(
						"BBC Library cube asset %s failed after %s attempts: %s",
						tostring(c.Asset),
						tostring(c.LoadAttempts),
						tostring(F)
					)
				)
				return
			end
			local F = Instance.new("Model")
			F.Name = "BrandCubeModel"
			A.PendingModel = F
			local function T(R)
				if R:IsA("LuaSourceContainer") then
					R:Destroy()
				elseif
					R:IsA("SurfaceAppearance")
					and R.Parent
					and R.Parent.Name:match("_PANEL$")
				then
					R:Destroy()
				elseif R:IsA("BasePart") then
					R.Anchored = true
					R.CanCollide = false
					R.CanTouch = false
					R.CanQuery = false
					R.LocalTransparencyModifier = 0
					if R.Name == "CORE" then
						M.Theme:Bind(R, "Color", "Second")
					elseif R.Name:match("_PANEL$") then
						R.Color, R.Material = Color3.new(0, 0, 0), Enum.Material.Metal
						R.MaterialVariant = ""
						R.Reflectance = 0
						if R:IsA("MeshPart") then
							R.TextureID = ""
						end
					end
				end
			end
			local R = F.DescendantAdded:Connect(a.Wrap(T))
			q:Give(R)
			for O, O in ipairs(l) do
				if O:IsA("LuaSourceContainer") then
					O:Destroy()
					continue
				end
				T(O)
				for l, l in ipairs(O:GetDescendants()) do
					T(l)
				end
				O.Parent = F
			end
			local l, O = {}, os.clock() + c.PartsTimeout
			repeat
				table.clear(l)
				T = {}
				for q, q in ipairs(F:GetDescendants()) do
					if q:IsA("BasePart") then
						T[q.Name] = true
					end
				end
				for q, q in ipairs(c.Parts) do
					if not T[q] then
						table.insert(l, q)
					end
				end
				if #l == 0 then
					break
				elseif os.clock() >= O then
					break
				end
				a.Yield(task.wait, 0.1)
				a.Elevate()
			until A.Destroyed
			R:Disconnect()
			if A.Destroyed then
				return
			end
			if #l > 0 then
				F:Destroy()
				A.PendingModel = nil
				warn(
					"BBC Library cube is missing parts after loading: "
						.. table.concat(l, ", ")
				)
				return
			end
			l = nil
			for q = 1, c.LoadAttempts, 1 do
				O, T = H(A, function()
					local H = {}
					z:PreloadAsync({ F }, function(z, o)
						if o ~= Enum.AssetFetchStatus.Success then
							table.insert(
								H,
								string.format("%s: %s", tostring(z), tostring(o.Name))
							)
						end
					end)
					return H
				end, c.TextureTimeout)
				if A.Destroyed then
					return
				end
				if O and #T == 0 then
					l = nil
					break
				end
				l = O and table.concat(T, "; ") or tostring(T)
				if q < c.LoadAttempts then
					a.Yield(task.wait, c.RetryDelay)
					a.Elevate()
					if A.Destroyed then
						return
					end
				end
			end
			if l then
				F:Destroy()
				A.PendingModel = nil
				warn("BBC Library cube mesh or textures failed to load: " .. l)
				return
			end
			R, l = F:GetBoundingBox()
			F:PivotTo(CFrame.new(-R.Position) * F:GetPivot())
			A.Origin = F:GetPivot()
			R = math.max(l.X, l.Y, l.Z) * c.ViewSpan
			A.ViewSpan = R
			A.ViewRadius = l.Magnitude * 0.5
			O = R * 0.5 / math.tan(math.rad(c.FieldOfView * 0.5))
			w.CFrame = CFrame.lookAt(Vector3.new(0, 0, O), (Vector3.new(0.0, 0.0, 0.0)))
			F:PivotTo(A.Rotation * A.Origin)
			F.Parent = v
			A.Model = F
			A.PendingModel = nil
			I()
			M.Interactions:QueueRefresh()
		end)
		return A
	end
end

-- --------------------------------------------------------------------------
-- WindowChrome
-- animated hexagon circuit background
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
--   ctx.CleanupRegistry  Maid class
-- --------------------------------------------------------------------------
local function buildWindowChrome(VM, ctx)
	local F = game:GetService("TweenService")
	local T = game:GetService("RunService")
	local a = game:GetService("UserInputService")
	local R = game:GetService("GuiService")
	local c = ctx.CleanupRegistry
	local H, M = ctx.ThreadIdentity, {}
	M.__index = M
	local z, O =
		{
			Margin = 72,
			Inset = 2,
			MaximumColumns = 22,
			MaximumRows = 14,
			Interval = 0.03333333333333333,
			LinkRadius = 155,
			LinkCount = 4,
			GeometryDelay = 0.08,
			PulseSeconds = 1.2,
			PulseWidth = 52,
			Response = 15,
			RestAlpha = 0.93,
			BaseOpacity = 0.07,
			DriftSeconds = 36,
			DriftHorizontal = 10,
			DriftVertical = 6,
			EdgeFadeWidth = 6,
			EdgeFadeInset = 0,
			EdgeMinimumOpacity = 0.82,
			FadeThreshold = 0.006,
			FadeSamples = { 0, 0.25, 0.5, 0.65, 0.75, 1 },
		},
		{ Mode = "Hexagons", CellSize = 48, DotSize = 2.6, LineWidth = 1 }
	O.Opacity = z.BaseOpacity
	O.HoverRadius = 165
	O.Strength = 10
	O.WaveSpeed = 650
	O.Drift = true
	O.CursorLinks = true
	O.ClickWaves = true
	O.CustomColor = false
	O.Color = Color3.fromRGB(255, 170, 0)
	local q = {
		CellSize = { 24, 120 },
		DotSize = { 0, 8 },
		LineWidth = { 0.5, 4 },
		Opacity = { 0, 1 },
		HoverRadius = { 40, 320 },
		Strength = { 0, 24 },
		WaveSpeed = { 150, 1200 },
	}
	M.Defaults = O
	M.NormalizeOption = function(o, A)
		local K = O[o]
		if K == nil then
			return nil
		end
		if o == "Mode" then
			return (A == "Hexagons" or A == "Squares" or A == "Triangles") and A or nil
		elseif o == "Color" then
			return typeof(A) == "Color3" and A or nil
		elseif type(K) == "boolean" then
			if type(A) == "boolean" then
				return A
			end
			return nil
		end
		A = tonumber(A)
		if A then
			if A ~= A then
				return nil
			elseif math.abs(A) == 1 / 0 then
				return nil
			end
		else
			return nil
		end
		K = q[o]
		return math.clamp(A, K[1], K[2])
	end
	local function q(o, A)
		table.insert(o.ColorTargets, A)
		o.Context.Theme:Bind(A, "BackgroundColor3", o.ColorResolver)
	end
	local function o(A, K, d, w)
		local k, v, I = A.Line, A.Glow, A.Length
		if A.From ~= K or A.To ~= d then
			local W, f = d - K, (K + d) * 0.5
			local s, B = UDim2.fromOffset(f.X, f.Y), math.deg(math.atan2(W.Y, W.X))
			I = math.max(W.Magnitude, 0.01)
			if A.Position ~= s then
				k.Position = s
				if v then
					v.Position = s
				end
				A.Position = s
			end
			if A.Rotation ~= B then
				k.Rotation = B
				if v then
					v.Rotation = B
				end
				A.Rotation = B
			end
			A.From = K
			A.To = d
		else
		end
		if A.Length ~= I or A.Thickness ~= w then
			k.Size = UDim2.fromOffset(I, w)
			if v then
				v.Size = UDim2.fromOffset(I, w * 3)
			end
			A.Length = I
			A.Thickness = w
		end
	end
	local function A(K, d, w, k)
		local v = Instance.new("Frame", w)
		v.Name = d
		v.BackgroundTransparency = 1
		v.BorderSizePixel = 0
		v.AnchorPoint, v.Active, v.ZIndex = Vector2.new(0.5, 0.5), false, w.ZIndex + 1
		q(K, v)
		if k then
			Instance.new("UIGradient", v).Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.1),
				NumberSequenceKeypoint.new(0.65, 0.3),
				NumberSequenceKeypoint.new(1, 0.8),
			})
		end
		return v
	end
	local function K(d, w)
		local k = w + d.FadeOffset
		w = math.min(k.X, d.FadeBounds.X - k.X, k.Y, d.FadeBounds.Y - k.Y)
			- z.EdgeFadeInset
		k = math.clamp(w / d.FadeWidth, 0, 1)
		return z.EdgeMinimumOpacity + (1 - z.EdgeMinimumOpacity) * k * k * (3 - 2 * k)
	end
	local function d(w, k, v, I, W, f)
		local s
		if W == 1 and f == 1 then
			if not k.Soft then
				if not k.FadeValues then
					return
				end
			end
			s = 1
		else
			if W == z.EdgeMinimumOpacity then
				if f == z.EdgeMinimumOpacity then
					local B, i, h = w.FadeOffset, w.FadeBounds, z.EdgeFadeInset
					local n, e, x, P = v.X + B.X, v.Y + B.Y, I.X + B.X, I.Y + B.Y
					s = if n <= h and x <= h
							or e <= h and P <= h
							or n >= i.X - h and x >= i.X - h
						then z.EdgeMinimumOpacity
						else if e >= i.Y - h
							then if P >= i.Y - h then z.EdgeMinimumOpacity else s
							else s
				else
				end
			else
			end
		end
		if s then
			if k.FadeUniform == s then
				return
			end
		end
		local B, i = k.FadeValues, k.FadeStaging
		if i then
		else
			i = {}
			k.FadeStaging = i
		end
		local h, n = B == nil
		if s then
		else
			n = k.FadePoints
			if n then
			else
				n = {}
				k.FadePoints = n
			end
			if k.FadeFrom ~= v or k.FadeTo ~= I then
				for e, x in ipairs(z.FadeSamples) do
					n[e] = v:Lerp(I, x)
				end
				k.FadeFrom = v
				k.FadeTo = I
			end
		end
		for v, e in ipairs(z.FadeSamples) do
			I = s or v == 1 and W or v == #z.FadeSamples and f or K(w, n[v])
			i[v] = 1
				- (
					if k.Soft
						then I
							* (
								1 - (
									e <= 0.65 and 0.1 + e / 0.65 * 0.2
									or 0.3 + (e - 0.65) / 0.35 * 0.5
								)
							)
						else I
				)
			h = h or (if math.abs(i[v] - B[v]) > z.FadeThreshold then true else h)
		end
		k.FadeUniform = s
		if not h then
			return
		end
		w = k.FadeKeypoints
		if w then
		else
			w = {}
			k.FadeKeypoints = w
		end
		for v, I in ipairs(z.FadeSamples) do
			w[v] = NumberSequenceKeypoint.new(I, i[v])
		end
		W = NumberSequence.new(w)
		if not k.Gradient then
			k.Gradient = k.Line:FindFirstChildOfClass("UIGradient")
				or Instance.new("UIGradient", k.Line)
		end
		k.Gradient.Transparency = W
		if k.Glow then
			k.GlowGradient = k.GlowGradient
				or k.Glow:FindFirstChildOfClass("UIGradient")
			k.GlowGradient.Transparency = W
		end
		k.FadeValues = i
		k.FadeStaging = B
	end
	M.RefreshEdgeFade = function(w)
		if not w.Size then
			return
		end
		w.DriftFadePending = nil
		w.FadeOffset = Vector2.new(w.Mesh.Position.X.Offset, w.Mesh.Position.Y.Offset)
		for k, v in ipairs(w.Nodes) do
			k = K(w, v.Position)
			v.FadeOpacity = k
			if v.Dot then
				if v.Dot.Visible then
					local I = 1 - (1 - v.DrawAlpha) * k
					if v.Dot.BackgroundTransparency ~= I then
						v.Dot.BackgroundTransparency = I
					end
				end
			end
		end
		for k, k in ipairs(w.Edges) do
			d(w, k, k.A.Position, k.B.Position, k.A.FadeOpacity, k.B.FadeOpacity)
		end
		local k = w.Pointer and K(w, w.Pointer)
		for K, K in ipairs(w.Links) do
			if K.Visible then
				if w.Pointer then
					d(w, K, w.Pointer, K.Node.Position, k, K.Node.FadeOpacity)
				end
			end
		end
		if w.CursorVisible then
			if w.Pointer then
				if w.CursorDrawAlpha then
					w.CursorPoint.BackgroundTransparency = 1
						- (1 - w.CursorDrawAlpha) * k
				end
			end
		end
	end
	local function K(d)
		return UDim2.fromOffset(
			-z.Margin + math.sin(d) * z.DriftHorizontal,
			-z.Margin + (math.cos(d) - 1) * z.DriftVertical
		)
	end
	M.new = function(d, w, k)
		local v = table.clone(O)
		for O, I in pairs(k or {}) do
			local W = M.NormalizeOption(O, I)
			if W ~= nil then
				v[O] = W
			end
		end
		local O = setmetatable(
			{
				Context = d,
				Parent = w,
				Maid = c.new(),
				Nodes = {},
				Edges = {},
				Links = {},
				Nearest = {},
				Distances = {},
				ClickPulses = {},
				ColorTargets = {},
				Settings = v,
				Elapsed = 0,
				MotionTime = 0,
				Destroyed = false,
				Inside = false,
				Active = true,
			},
			M
		)
		O.ColorResolver = function(c)
			return O.Settings.CustomColor and O.Settings.Color or c.Second
		end
		d = Instance.new("Frame", w)
		d.Name = "HexagonAtmosphere"
		d.BackgroundTransparency = 1
		d.BorderSizePixel = 0
		d.Position = UDim2.fromOffset(z.Inset, z.Inset)
		d.Size = UDim2.new(1, -z.Inset * 2, 1, -z.Inset * 2)
		d.Active, d.ClipsDescendants, d.ZIndex = false, true, w.ZIndex + 1
		O.Root = d
		k = Instance.new("Frame", d)
		k.Name = "HexagonCircuit"
		k.BackgroundTransparency = 1
		k.BorderSizePixel = 0
		k.ZIndex = d.ZIndex
		O.Mesh = k
		O.StepWrapped = H.Wrap(function(c)
			O:Step(c)
		end)
		O.Maid:Give(d.Destroying:Connect(H.Wrap(function()
			O:Destroy()
		end)))
		v = Instance.new("NumberValue")
		O.Maid:Give(v)
		v.Name = "DriftPhase"
		O.DriftPhase = v
		O.Maid:Give(v.Changed:Connect(H.Wrap(function(c)
			if O.Destroyed then
				return
			elseif not (O:IsVisible()) then
				return
			end
			local d = K(c)
			if O.Mesh.Position ~= d then
				O.Mesh.Position = d
				O.DriftFadePending = true
			end
			if not O.DriftFadePending then
				return
			end
			d = os.clock()
			if d - (O.LastFadeAt or 0) >= z.Interval then
				O.LastFadeAt = d
				O:RefreshEdgeFade()
			end
		end)))
		local function c(d)
			if d.UserInputType == Enum.UserInputType.Touch then
				return Vector2.new(d.Position.X, d.Position.Y)
			end
			d = R:GetGuiInset()
			return a:GetMouseLocation() - d
		end
		local d = H.Wrap(function(I)
			O:UpdatePointer(c(I))
		end)
		k, v =
			O.Maid, function(I)
				if O.Destroyed then
					return
				elseif O.Active then
					if I.UserInputType ~= Enum.UserInputType.MouseMovement then
						if I.UserInputType ~= Enum.UserInputType.Touch then
							return
						end
					end
				else
					return
				end
				if O.Driver then
					O.PendingInput = I
				else
					local W = os.clock()
					if W - (O.LastInput or 0) < z.Interval then
						return
					end
					O.LastInput = W
					d(I)
				end
			end
		k:Give(a.InputChanged:Connect(v))
		O.InputPoint = c
		O.Maid:Give(a.InputBegan:Connect(H.Wrap(function(d)
			if O.Destroyed then
				return
			elseif not O.Active then
				return
			end
			if d.UserInputType ~= Enum.UserInputType.MouseButton1 then
				if d.UserInputType ~= Enum.UserInputType.Touch then
					return
				end
			end
			local k = table_pack(c(d))
			if O:UpdatePointer(VM.unpackResults(k)) then
				if d.UserInputType == Enum.UserInputType.Touch then
					O.Touch = d
				end
				if O.Settings.ClickWaves then
					table.insert(
						O.ClickPulses,
						{
							Center = O.Pointer,
							Started = os.clock(),
							Speed = O.Settings.WaveSpeed,
							Distances = {},
						}
					)
				end
				O:Start()
			end
		end)))
		O.Maid:Give(a.InputEnded:Connect(H.Wrap(function(l)
			if l == O.Touch then
				O.Touch = nil
				O:ClearPointer()
			end
		end)))
		O.Maid:Give(a.WindowFocusReleased:Connect(H.Wrap(function()
			O:Suspend()
		end)))
		O.Maid:Give(w:GetPropertyChangedSignal("Visible"):Connect(H.Wrap(function()
			if not w.Visible then
				O:Suspend()
			end
		end)))
		return O
	end
	M.IsVisible = function(l)
		if l.Destroyed then
			return false
		elseif l.Active then
			if not l.Root.Parent then
				return false
			end
		else
			return false
		end
		local c = l.Root
		while c do
			if c:IsA("GuiObject") and not c.Visible then
				return false
			elseif c:IsA("ScreenGui") then
				if not c.Enabled then
					return false
				end
			end
			c = c.Parent
		end
		return true
	end
	M.SetActive = function(l, c)
		if l.Destroyed then
			return
		end
		c = c == true
		local O = l.Active ~= c
		l.Active = c
		if not c then
			l:Suspend()
			l.Touch = nil
			if O then
				if l.Drift then
					l.Drift:Pause()
				end
			end
			return
		end
		if O then
			if l.Drift then
				if l.Settings.Drift then
					l.Drift:Play()
				end
			end
		end
		if a.MouseEnabled then
			O = R:GetGuiInset()
			l:UpdatePointer(a:GetMouseLocation() - O)
		end
		if l:IsVisible() then
			l:Start()
		end
	end
	M.LocalPoint = function(l, c)
		if l.Size then
			if not c then
				return nil
			end
		else
			return nil
		end
		local O, d = c - l.Root.AbsolutePosition, l.Root.AbsoluteSize
		if d.X <= 0 then
			return nil
		elseif d.Y <= 0 then
			return nil
		elseif O.X < 0 then
			return nil
		elseif O.Y < 0 then
			return nil
		elseif O.X > d.X then
			return nil
		elseif O.Y > d.Y then
			return nil
		end
		return O / math.max(0.001, d.X / (l.Size.X - z.Inset * 2))
			- Vector2.new(l.Mesh.Position.X.Offset, l.Mesh.Position.Y.Offset)
	end
	M.UpdatePointer = function(l, c)
		if not (l:IsVisible()) then
			l:Suspend()
			return false
		end
		local O = l:LocalPoint(c)
		if not O then
			l:ClearPointer()
			return false
		end
		l.PointerScreen = c
		l.Pointer = O
		l.Inside = true
		l:Start()
		return true
	end
	M.Start = function(l)
		if l.Destroyed then
			return
		elseif l.Driver then
			return
		elseif not l.Size then
			return
		end
		l.Elapsed = z.Interval
		l.Driver = T.RenderStepped:Connect(function(T)
			if l.Destroyed then
				return
			end
			l.Elapsed = l.Elapsed + T
			if l.Elapsed < z.Interval then
				return
			end
			T = l.Elapsed
			l.Elapsed = l.Elapsed % z.Interval
			l.StepWrapped(T)
		end)
	end
	M.ClearPointer = function(l)
		l.Inside = false
		l.PointerScreen = nil
		l.PendingInput = nil
	end
	M.Suspend = function(l)
		l:ClearPointer()
		table.clear(l.ClickPulses)
		if l.Driver then
			l.Driver:Disconnect()
			l.Driver = nil
		end
	end
	M.RefreshStyle = function(l)
		local T = l.Settings
		if T.Opacity <= z.BaseOpacity then
			l.OpacityScale = T.Opacity / z.BaseOpacity
			l.OpacityBias = 0
		else
			l.OpacityScale = (1 - T.Opacity) / (1 - z.BaseOpacity)
			l.OpacityBias = 1 - l.OpacityScale
		end
		local c, O = l.OpacityScale, l.OpacityBias
		l.LinkOpacity = math.clamp(0.8 * c + O, 0, 1)
		l.GlowOpacity = math.clamp(0.19 * c + O, 0, 1)
		for d, d in ipairs(l.Nodes) do
			d.RestSize = T.DotSize * (d.Primary and 1 or 0.6538461538461539)
			if d.Dot then
				d.DrawSize = d.RestSize + d.Energy * T.DotSize * 1.1538461538461537
				d.DrawAlpha =
					math.clamp(1 - (1 - d.RestAlpha + d.Energy * 0.55) * c - O, 0, 1)
				d.Dot.Visible = T.DotSize > 0
				d.Dot.Position = UDim2.fromOffset(d.Position.X, d.Position.Y)
				d.Dot.Size = UDim2.fromOffset(d.DrawSize, d.DrawSize)
				d.Dot.BackgroundTransparency = d.DrawAlpha
			end
		end
		for d, w in ipairs(l.Edges) do
			d = math.max(w.A.Energy, w.B.Energy)
			o(w, w.A.Position, w.B.Position, T.LineWidth * (1 + d * 0.8))
			w.DrawAlpha = math.clamp(1 - (1 - z.RestAlpha + d * 0.52) * c - O, 0, 1)
			w.Line.BackgroundTransparency = w.DrawAlpha
			w.DrawEnergy = d
		end
		if l.CursorPoint then
			O = T.DotSize * 1.923076923076923
			l.CursorPoint.Size = UDim2.fromOffset(O, O)
		end
		l:RefreshEdgeFade()
	end
	M.SetOption = function(l, T, c)
		if l.Destroyed then
			return
		end
		c = M.NormalizeOption(T, c)
		if c == nil then
			return
		elseif l.Settings[T] == c then
			return
		end
		l.Settings[T] = c
		if T == "Mode" then
			l.GeometryDirty = true
			if l.Size then
				if l:IsVisible() then
					l:Resize(l.Size, true)
				end
			end
		elseif T == "CellSize" then
			l.GeometryDirty, l.GeometryDueAt = true, os.clock() + z.GeometryDelay
			if not l.GeometryWorker then
				if l:IsVisible() then
					l.GeometryWorker = H.Delay(z.GeometryDelay, function()
						while not l.Destroyed do
							local O = l.GeometryDueAt - os.clock()
							if O <= 0 then
								break
							end
							H.Yield(task.wait, O)
							H.Elevate()
						end
						l.GeometryWorker = nil
						if not l.Destroyed then
							if l.GeometryDirty then
								if l.Size then
									if l:IsVisible() then
										l:Resize(l.Size, true)
										l:SetActive(l.Active)
									end
								end
							end
						end
					end)
				end
			end
		elseif T == "Color" or T == "CustomColor" then
			if T == "CustomColor" or l.Settings.CustomColor then
				local H = l.ColorResolver(l.Context.Theme:GetTheme())
				for O, O in ipairs(l.ColorTargets) do
					O.BackgroundColor3 = H
				end
			end
		elseif T == "Drift" then
			if l.Drift then
				if c then
					if l.Active then
						if l:IsVisible() then
							l.Drift:Play()
						else
							l.Drift:Pause()
						end
					else
						l.Drift:Pause()
					end
				else
					l.Drift:Pause()
				end
			end
		elseif T == "ClickWaves" and not c then
			table.clear(l.ClickPulses)
		elseif T == "DotSize" then
			l:RefreshStyle()
		elseif T == "LineWidth" then
			l:RefreshStyle()
		elseif T == "Opacity" then
			l:RefreshStyle()
		end
		if l:IsVisible() then
			if a.MouseEnabled then
				l:UpdatePointer(a:GetMouseLocation() - R:GetGuiInset())
			end
			l:Start()
		end
	end
	M.Step = function(l, T)
		if not (l:IsVisible()) then
			l:Suspend()
			return
		end
		if l.PendingInput then
			local a = l.PendingInput
			l.PendingInput = nil
			l:UpdatePointer(l.InputPoint(a))
		elseif l.PointerScreen then
			local a = l:LocalPoint(l.PointerScreen)
			if a then
				l.Pointer = a
			else
				l:ClearPointer()
			end
		end
		local a, R, c, H = os.clock(), l.Settings, l.OpacityScale, l.OpacityBias
		if R.Drift then
			l.MotionTime = l.MotionTime + T
		end
		local O, d, w, k, v, I, W, f, s, B =
			1 - math.exp(-math.min(T, 0.1) * z.Response),
			R.HoverRadius * R.HoverRadius,
			z.LinkRadius * z.LinkRadius,
			R.DotSize > 0,
			l.Inside and R.CursorLinks,
			math.sin(l.MotionTime * 0.65),
			math.cos(l.MotionTime * 0.65),
			math.sin(l.MotionTime * 0.8),
			math.cos(l.MotionTime * 0.8),
			l.ClickPulses
		for i = #B, 1, -1 do
			T = B[i]
			local h = a - T.Started
			if h >= z.PulseSeconds then
				table.remove(B, i)
			else
				T.Radius = h * T.Speed
				T.Strength = 1 - h / z.PulseSeconds
			end
		end
		table.clear(l.Nearest)
		table.clear(l.Distances)
		a = false
		for i, h in l.Nodes, nil, nil do
			T = l.Pointer and h.Base - l.Pointer or Vector2.zero
			local n = T:Dot(T)
			local e
			local x = 0
			if l.Inside then
				if n < d then
					local P = math.sqrt(n)
					local D = (1 - P / R.HoverRadius) ^ 2
					e, x = P, D
				else
				end
			else
			end
			local P = 0
			for D, r in ipairs(B) do
				D = r.Distances[i]
				if D == nil then
					D = (h.Base - r.Center).Magnitude
					r.Distances[i] = D
				else
				end
				local b = math.max(0, 1 - math.abs(D - r.Radius) / z.PulseWidth)
					* r.Strength
				if b > P then
					if b * 0.85 > x then
						T, e = h.Base - r.Center, D
					else
					end
					P = b
				else
				end
			end
			i = math.max(x, P * 0.85)
			h.Dirty = false
			if i ~= 0 or h.Energy ~= 0 or h.Position ~= h.Base then
				h.Energy = h.Energy + (i - h.Energy) * O
				e = e or math.sqrt(n)
				local x, P =
					e > 0.001 and T / e * (h.Energy * R.Strength) or Vector2.zero,
					Vector2.new(
						I * h.CosPhase + W * h.SinPhase,
						s * h.CosPhase - f * h.SinPhase
					) * (h.Energy * R.Strength * 0.2)
				local f = h.Position:Lerp(h.Base + x + P, O)
				P, x = f - h.Position, f - h.Base
				h.Dirty = P:Dot(P) > 1.0E-4
				a = if h.Energy > 0.003
					then true
					else if x:Dot(x) > 9.0E-4 then true else a
				if h.Dirty then
					h.Position = f
				end
				if h.Dot then
					if k then
						if h.Dirty then
							h.Dot.Position = UDim2.fromOffset(f.X, f.Y)
						end
						x, P =
							math.clamp(
								1 - (1 - h.RestAlpha + h.Energy * 0.55) * c - H,
								0,
								1
							),
							h.RestSize + h.Energy * R.DotSize * 1.1538461538461537
						if math.abs(x - h.DrawAlpha) > 0.006 then
							h.DrawAlpha = x
							h.Dot.BackgroundTransparency = x
						end
						if math.abs(P - h.DrawSize) > 0.04 then
							h.DrawSize = P
							h.Dot.Size = UDim2.fromOffset(P, P)
						end
					end
				end
			else
			end
			if v and h.Primary then
				i = h.Position - l.Pointer
				n = i:Dot(i)
				if n < w then
					for k = 1, z.LinkCount, 1 do
						local f = l.Distances[k]
						if if f then n < l.Distances[k] else not f then
							for f = z.LinkCount, k + 1, -1 do
								l.Nearest[f], l.Distances[f] =
									l.Nearest[f - 1], l.Distances[f - 1]
							end
							l.Nearest[k], l.Distances[k] = h, n
							break
						end
					end
				end
			end
		end
		for k, k in l.Edges, nil, nil do
			s = math.max(k.A.Energy, k.B.Energy)
			if k.A.Dirty or k.B.Dirty or math.abs(s - k.DrawEnergy) > 0.008 then
				o(k, k.A.Position, k.B.Position, R.LineWidth * (1 + s * 0.8))
				v = math.clamp(1 - (1 - z.RestAlpha + s * 0.52) * c - H, 0, 1)
				if v ~= k.DrawAlpha then
					k.DrawAlpha = v
					k.Line.BackgroundTransparency = v
				end
				k.DrawEnergy = s
			end
		end
		for c, k in l.Links, nil, nil do
			d = l.Nearest[c]
			w = d and 1 - math.sqrt(l.Distances[c]) / z.LinkRadius or 0
			if d then
				if d ~= k.Node then
					k.Node = d
					k.Alpha = k.Alpha * 0.3
				end
			end
			k.Alpha = k.Alpha + (w - k.Alpha) * O
			W = k.Alpha > 0.003 and k.Node ~= nil
			if k.Visible ~= W then
				k.Line.Visible, k.Glow.Visible = W, W
				k.Visible = W
			end
			if W then
				o(k, l.Pointer, k.Node.Position, R.LineWidth)
				I, H = 1 - k.Alpha * l.LinkOpacity, 1 - k.Alpha * l.GlowOpacity
				if k.DrawAlpha ~= I then
					k.DrawAlpha = I
					k.Line.BackgroundTransparency = I
				end
				if k.GlowAlpha ~= H then
					k.GlowAlpha = H
					k.Glow.BackgroundTransparency = H
				end
				a = true
			else
			end
		end
		l.CursorAlpha = l.CursorAlpha
			+ ((l.Inside and R.DotSize > 0 and 1 or 0) - l.CursorAlpha) * O
		R = l.CursorAlpha > 0.003 and l.Pointer ~= nil
		if l.CursorVisible ~= R then
			l.CursorPoint.Visible = R
			l.CursorVisible = R
		end
		if R then
			if l.CursorPosition ~= l.Pointer then
				l.CursorPoint.Position = UDim2.fromOffset(l.Pointer.X, l.Pointer.Y)
				l.CursorPosition = l.Pointer
			end
			T = 1 - l.CursorAlpha * l.LinkOpacity
			if l.CursorDrawAlpha ~= T then
				l.CursorDrawAlpha = T
				l.CursorPoint.BackgroundTransparency = T
			end
			a = true
		else
		end
		l:RefreshEdgeFade()
		if not l.Inside then
			if #B == 0 then
				if not a then
					l:Suspend()
				end
			end
		end
	end
	M.Resize = function(l, T, a)
		if l.Destroyed then
			return
		elseif T.X <= z.Inset * 2 then
			return
		elseif T.Y <= z.Inset * 2 then
			return
		end
		T = Vector2.new(math.floor(T.X + 0.5), math.floor(T.Y + 0.5))
		if l.Size == T then
			if not a then
				if l.GeometryDirty then
					if l.GeometryWorker then
						return
					end
				else
					return
				end
			end
		end
		l:Suspend()
		l.GeometryDirty = false
		if l.Drift then
			l.Drift:Cancel()
			l.Drift:Destroy()
			l.Drift = nil
		end
		l.Mesh:ClearAllChildren()
		table.clear(l.ColorTargets)
		table.clear(l.Nodes)
		table.clear(l.Edges)
		table.clear(l.Links)
		table.clear(l.Nearest)
		table.clear(l.Distances)
		l.Size = T
		l.CursorAlpha = 0
		l.FadeBounds = T - Vector2.new(z.Inset * 2, z.Inset * 2)
		l.FadeWidth = math.max(
			1,
			math.min(z.EdgeFadeWidth, math.min(l.FadeBounds.X, l.FadeBounds.Y) * 0.22)
		)
		l.Pointer = nil
		l.Touch = nil
		l.CursorVisible = false
		l.CursorPosition = nil
		l.CursorDrawAlpha = nil
		a = l.DriftPhase
		a.Value = a.Value % 6.283185307179586
		l.Mesh.Position = K(l.DriftPhase.Value)
		l.Mesh.Size = UDim2.new(1, z.Margin * 2, 1, z.Margin * 2)
		local R, c = T.X - z.Inset * 2 + z.Margin * 2, T.Y - z.Inset * 2 + z.Margin * 2
		a = math.max(
			l.Settings.CellSize,
			R / (z.MaximumColumns * 1.5),
			c / (z.MaximumRows * 1.7320508075688772)
		)
		local T = a * 1.5
		local H, O = a * 1.7320508075688772, {}
		local function K(d)
			local w, k = math.floor(d.X * 1000 + 0.5), math.floor(d.Y * 1000 + 0.5)
			local v = w .. ":" .. k
			if O[v] then
				return O[v]
			end
			local I, W, f =
				Vector2.new(w / 1000, k / 1000),
				#l.Nodes % 2 == 0,
				d.X * 0.011 + d.Y * 0.017
			w = {
				Base = I,
				Position = I,
				Energy = 0,
				SinPhase = math.sin(f),
				CosPhase = math.cos(f),
				Primary = W,
				RestSize = l.Settings.DotSize * (W and 1 or 0.6538461538461539),
				RestAlpha = W and 0.73 or 0.88,
			}
			if W or #l.Nodes % 3 == 0 then
				f = Instance.new("Frame", l.Mesh)
				f.Name, f.BackgroundTransparency = "CircuitVertex", w.RestAlpha
				f.BorderSizePixel = 0
				f.AnchorPoint, f.Position =
					Vector2.new(0.5, 0.5), UDim2.fromOffset(I.X, I.Y)
				f.Size, f.ZIndex =
					UDim2.fromOffset(w.RestSize, w.RestSize), l.Mesh.ZIndex + 2
				Instance.new("UICorner", f).CornerRadius = UDim.new(0.5, 0)
				q(l, f)
				w.Dot, w.DrawAlpha, w.DrawSize = f, w.RestAlpha, w.RestSize
			end
			O[v] = w
			table.insert(l.Nodes, w)
			return w
		end
		local function O(d, w)
			local k = A(l, "GridEdge", l.Mesh)
			k.BackgroundTransparency = z.RestAlpha
			local v = { A = d, B = w, Line = k, DrawEnergy = 0 }
			o(v, d.Base, w.Base, l.Settings.LineWidth)
			table.insert(l.Edges, v)
		end
		local o, d
		if l.Settings.Mode == "Hexagons" then
			for w = -1, math.ceil(R / T), 1 do
				for k = -1, math.ceil(c / H), 1 do
					local v = Vector2.new(w * T, (k + w % 2 * 0.5) * H)
					for w = 0, 2, 1 do
						local k, I = math.rad(w * 60), math.rad((w + 1) * 60)
						O(
							K(v + Vector2.new(math.cos(k), math.sin(k)) * a),
							(K(v + Vector2.new(math.cos(I), math.sin(I)) * a))
						)
					end
				end
			end
			o, d = T, H
		else
			local T = l.Settings.Mode == "Triangles"
			o = math.max(
				l.Settings.CellSize * 1.5,
				R / z.MaximumColumns,
				c / (z.MaximumRows * (T and 0.8660254037844386 or 1))
			)
			d = o * (T and 0.8660254037844386 or 1)
			local function a(H, w)
				return K(Vector2.new((H + (T and w % 2 * 0.5 or 0)) * o, w * d))
			end
			for H = -1, math.ceil(R / o), 1 do
				for o = -1, math.ceil(c / d), 1 do
					local K = a(H, o)
					O(K, a(H + 1, o))
					O(K, a(H, o + 1))
					if T then
						O(K, a(H + (o % 2 == 0 and -1 or 1), o + 1))
					end
				end
			end
		end
		for T = 1, z.LinkCount, 1 do
			c, O =
				A(l, "CursorConnectionGlow", l.Mesh, true),
				A(l, "CursorConnection", l.Mesh, true)
			c.Visible = false
			O.Visible = false
			table.insert(
				l.Links,
				{ Line = O, Glow = c, Alpha = 0, Visible = false, Soft = true }
			)
		end
		R = Instance.new("Frame", l.Mesh)
		R.Name = "CursorPoint"
		R.BackgroundTransparency = 0.2
		R.BorderSizePixel = 0
		R.AnchorPoint, R.Size, R.ZIndex =
			Vector2.new(0.5, 0.5), UDim2.fromOffset(5, 5), l.Mesh.ZIndex + 3
		R.Visible = false
		l.CursorPoint = R
		Instance.new("UICorner", R).CornerRadius = UDim.new(0.5, 0)
		q(l, R)
		l:RefreshStyle()
		l.Drift = F:Create(
			l.DriftPhase,
			TweenInfo.new(
				z.DriftSeconds,
				Enum.EasingStyle.Linear,
				Enum.EasingDirection.InOut,
				-1
			),
			{ Value = l.DriftPhase.Value + 6.283185307179586 }
		)
		if l.Active then
			if l.Settings.Drift then
				l.Drift:Play()
			end
		end
	end
	M.Destroy = function(l)
		if l.Destroyed then
			return
		end
		l:Suspend()
		l.Destroyed = true
		if l.GeometryWorker then
			pcall(task.cancel, l.GeometryWorker)
			l.GeometryWorker = nil
		end
		if l.Drift then
			l.Drift:Cancel()
			l.Drift:Destroy()
			l.Drift = nil
		end
		l.Maid:Destroy()
		l.Root:Destroy()
		table.clear(l.Nodes)
		table.clear(l.Edges)
		table.clear(l.Links)
		table.clear(l.Nearest)
		table.clear(l.Distances)
		table.clear(l.ColorTargets)
		l.Touch = nil
		l.Pointer = nil
		l.StepWrapped = nil
		l.InputPoint = nil
		l.CursorPoint = nil
		l.Context = nil
		l.Parent = nil
		l.ColorResolver = nil
		l.DriftPhase = nil
	end
	return M
end

-- --------------------------------------------------------------------------
-- LoaderWindow
-- the loader window: key entry, providers, status
--
-- Context fields this module reads:
--   ctx.ThreadIdentity   thread identity / task helpers
--   ctx.CleanupRegistry  Maid class
--   ctx.BrandHeader      drawing helpers
--   ctx.WindowChrome     animated hexagon background
--   ctx.Animations       screen transition
--   ctx.AnimatedLogo     3D cube logo
--   ctx.PointerSystem    pointer / hover engine
-- --------------------------------------------------------------------------
local function buildLoaderWindow(VM, ctx)
	local F = ctx.CleanupRegistry
	local T = ctx.ThreadIdentity
	local a = ctx.BrandHeader
	local R = ctx.WindowChrome
	local c = ctx.Animations
	local H = ctx.AnimatedLogo
	local M = ctx.PointerSystem
	local z = game:GetService("TweenService")
	local O, q = game:GetService("UserInputService"), {}
	q.__index = q
	local o = {
		Width = 480,
		Height = 44,
		Gap = 10,
		StackGap = 6,
		Slide = 6,
		MaxEntries = 3,
		Lifetime = 1.5,
		ErrorLifetime = 2,
		Exit = 0.24,
	}
	q.new = function(A, K)
		T.Elevate()
		local d = setmetatable(
			{ Maid = F.new(), Tweens = {}, Notifications = {}, Context = A, Options = K },
			q
		)
		if K.OnCreated then
			K.OnCreated(d)
		end
		local w = A.Theme
		local k = A.Localization
		local function v(I, W)
			local f, s =
				d.Maid, table_pack(T.Wrap(function(...)
					if not d.Destroyed then
						W(...)
					end
				end))
			local W = table_pack(I:Connect(VM.unpackResults(s)))
			return f:Give(VM.unpackResults(W))
		end
		local function I(W, f, s, B, i)
			local h = Instance.new("Frame")
			h.Name, h.Size, h.Position = f, s, B or UDim2.new()
			h.BorderSizePixel, h.BackgroundTransparency = 0, i or 0.5
			h.ZIndex = W:IsA("GuiObject") and W.ZIndex + 1 or 1
			h.Parent = W
			w:Bind(h, "BackgroundColor3", "BackgroundSection")
			a.Corner(h, 3)
			return h
		end
		local function W(f, s, B, i, h, n, e)
			local x = Instance.new("TextLabel")
			x.BackgroundTransparency = 1
			x.BorderSizePixel = 0
			x.Size, x.Position, x.TextSize = B, i, h or 12
			x.TextXAlignment, x.TextTruncate =
				Enum.TextXAlignment.Left, Enum.TextTruncate.AtEnd
			x.ZIndex = f.ZIndex + 1
			x.Parent = f
			w:Bind(x, "TextColor3", n and "SecondText" or "Text")
			w:Bind(x, "FontFace", "FontFace");
			(e or d.Maid):Give(k:Bind(x, "Text", s))
			return x
		end
		local function f(s)
			local B = a.Stroke(A, s, 1)
			B.BorderStrokePosition = Enum.BorderStrokePosition.Inner
			B.Transparency = 0.2
			return B
		end
		local function s(B, i, h, n)
			local e = I(B, i, UDim2.new(1, 0, h and 0 or 1, h or 0), UDim2.new(), n)
			w:Bind(e, "BackgroundColor3", "Second")
			Instance.new("UIGradient", e).Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.15),
				NumberSequenceKeypoint.new(1, 1),
			})
			return e
		end
		local function B(i, h)
			if d.Destroyed then
				return
			elseif d.Closing then
				return
			elseif not i.Parent then
				return
			end
			local n = d.Tweens[i]
			if n then
				n.Connection:Disconnect()
				n.Tween:Cancel()
				n.Tween:Destroy()
			end
			local n = z:Create(
				i,
				TweenInfo.new(0.22, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
				h
			)
			local h = { Tween = n }
			h.Connection = n.Completed:Connect(T.Wrap(function()
				if d.Tweens[i] == h then
					d.Tweens[i] = nil
				end
				h.Connection:Disconnect()
				n:Destroy()
			end))
			d.Tweens[i] = h
			n:Play()
		end
		d.Animate = B
		local function i(h, n, e, x, P, D)
			local r = Instance.new("TextButton")
			r.Name = "Action"
			r.Size = e
			r.Position = x
			r.TextSize = 12
			r.AutoButtonColor = false
			r.BorderSizePixel = 0
			r.BackgroundTransparency, r.ZIndex = D and 0.06 or 0.5, h.ZIndex + 2
			r.Parent = h
			a.Corner(r, 3)
			w:Bind(r, "FontFace", "FontFace")
			w:Bind(r, "BackgroundColor3", D and "Second" or "BackgroundSection")
			w:Bind(r, "TextColor3", D and function(h)
				local e = h.Second
				return e.R * 0.2126 + e.G * 0.7152 + e.B * 0.0722 > 0.5
						and Color3.new(0, 0, 0)
					or Color3.new(1, 1, 1)
			end or "Text")
			d.Maid:Give(k:Bind(r, "Text", n))
			local h = f(r)
			local n = not D and s(r, "HoverGlow", nil, 1)
			v(r.MouseEnter, function()
				if not d.Closing then
					B(r, { BackgroundTransparency = D and 0 or 0.16 })
					B(h, { Color = w:Get("Second") })
					if n then
						B(n, { BackgroundTransparency = 0.88 })
					end
				end
			end)
			v(r.MouseLeave, function()
				if not d.Closing then
					B(r, { BackgroundTransparency = D and 0.06 or 0.5 })
					B(h, { Color = w:Get("Stroke") })
					if n then
						B(n, { BackgroundTransparency = 1 })
					end
				end
			end)
			v(r.Activated, function()
				local h = d.Closing
				if if h then d.LoadingFailed else not h then
					if not d.Destroyed then
						P()
					end
				end
			end)
			return r
		end
		local h = Instance.new("ScreenGui")
		h.Name = "BBC_LoaderGui"
		h.ResetOnSpawn = false
		h.IgnoreGuiInset = true
		h.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		h.DisplayOrder = 2147483647
		h.AutoLocalize = false
		d.Gui = h
		d.Maid:Give(h)
		if not (pcall(function()
			h.Parent = K.Parent
		end)) then
			h.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
		end
		A.ScreenGui = h
		A.Interactions = d.Maid:Give(M.new(h))
		local M = I(h, "Loader", UDim2.fromScale(1, 1), UDim2.new(), 1)
		M.ZIndex = 20000
		local n = I(M, "LoaderWindowHost", c.Style.Size, c.Style.Position, 1)
		n.AnchorPoint = Vector2.new(0.5, 0.5)
		local e = Instance.new("UIScale", n)
		d.Host = n
		d.Scale = e
		local x = I(n, "LoaderWindow", UDim2.fromScale(1, 1), UDim2.new(), 0.1)
		w:Bind(x, "BackgroundColor3", "Main")
		local P = f(x)
		P.Thickness, P.BorderStrokePosition = 1.5, Enum.BorderStrokePosition.Outer
		d.Card = x
		d.Maid:Give(R.new(A, x)):Resize(Vector2.new(700, 400))
		d.Transition = d.Maid:Give(c.new({
			Root = M,
			Host = n,
			Card = x,
			Border = P,
			GetScale = function()
				return e.Scale
			end,
		}))
		P = Instance.new("TextButton", M)
		P.Name = "Cursor"
		P.Text = ""
		P.BackgroundTransparency = 1
		P.Size, P.Modal, P.ZIndex = UDim2.fromOffset(1, 1), true, M.ZIndex
		P = I(x, "LeftPanelHolder", UDim2.fromScale(0.215, 1), UDim2.new(), 1)
		local R = Instance.new("Frame", P)
		R.Name = "LogoArea"
		R.BackgroundTransparency = 1
		R.BorderSizePixel = 0
		R.Size, R.ZIndex = UDim2.new(1.0232558139534884, 0, 0, 65), P.ZIndex + 1
		local c, D = a.BrandLogo(A, R, "Cube")
		c.Position, c.Size = UDim2.fromScale(0.5, 0.5), UDim2.new(1, -12, 1, 0)
		a.SetBrandCubeVisible(c, D, false)
		d.Brand = H(A, x, d.Maid, { Holder = c, Slot = D })
		W(P, "PROVIDERS", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 65), 10, true)
		c = Instance.new("ScrollingFrame", P)
		c.Name, c.Size, c.Position =
			"Providers", UDim2.new(1, -16, 1, -158), UDim2.fromOffset(8, 91)
		c.BackgroundTransparency = 1
		c.BorderSizePixel = 0
		c.AutomaticCanvasSize, c.CanvasSize = Enum.AutomaticSize.Y, UDim2.new()
		c.ScrollingDirection = Enum.ScrollingDirection.Y
		c.ScrollBarThickness = 2
		c.ZIndex = P.ZIndex + 1
		w:Bind(c, "ScrollBarImageColor3", "Second")
		D = Instance.new("UIListLayout", c)
		D.SortOrder, D.Padding = Enum.SortOrder.LayoutOrder, UDim.new(0, 7)
		for a, H in K.Providers, nil, nil do
			R = i(c, "", UDim2.new(1, -4, 0, 46), UDim2.new(), function()
				K.Copy(H.Link)
			end)
			R.LayoutOrder = a
			a = Instance.new("ImageLabel", R)
			a.BackgroundTransparency, a.Size, a.Position =
				1, UDim2.fromOffset(26, 26), UDim2.fromOffset(8, 10)
			a.Image, a.ScaleType, a.ZIndex = H.Image, Enum.ScaleType.Fit, R.ZIndex + 1
			W(R, H.Name, UDim2.new(1, -45, 0, 18), UDim2.fromOffset(41, 6), 11)
			W(
				R,
				H.Description,
				UDim2.new(1, -45, 0, 15),
				UDim2.fromOffset(41, 24),
				9,
				true
			)
		end
		c = i(P, "", UDim2.fromOffset(44, 38), UDim2.new(0.5, -22, 1, -49), function()
			K.Copy(K.Discord)
		end)
		c.Name = "Discord"
		local a = Instance.new("ImageLabel", c)
		a.Name = "DiscordIcon"
		a.BackgroundTransparency = 1
		a.Active = false
		a.AnchorPoint, a.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		a.Size, a.ScaleType = UDim2.fromOffset(24, 24), Enum.ScaleType.Fit
		a.Image, a.ZIndex = "rbxassetid://124300356009579", c.ZIndex + 1
		w:Bind(a, "ImageColor3", "Text")
		v(c.MouseEnter, function()
			B(a, { Size = UDim2.fromOffset(26, 26), ImageColor3 = w:Get("Second") })
		end)
		v(c.MouseLeave, function()
			B(a, { Size = UDim2.fromOffset(24, 24), ImageColor3 = w:Get("Text") })
		end)
		R = I(
			x,
			"HeaderHolder",
			UDim2.new(0.78, -2, 0, 48),
			UDim2.new(1, -2, 0, 2),
			0.5
		)
		R.AnchorPoint = Vector2.new(1, 0)
		w:Bind(R, "BackgroundColor3", "Main")
		s(R, "TitleAccent", 44, 0.95)
		W(R, "KEY SYSTEM", UDim2.new(1, -58, 0, 17), UDim2.fromOffset(12, 6), 10, true)
		W(R, K.Game.name, UDim2.new(1, -58, 0, 19), UDim2.fromOffset(12, 23), 13)
		local a = i(R, "", UDim2.fromOffset(28, 28), UDim2.new(1, -38, 0, 9), function()
			d:Finish()
		end)
		a.Name = "Close"
		local H =
			I(a, "CloseIcon", UDim2.fromOffset(14, 14), UDim2.fromScale(0.5, 0.5), 1)
		H.AnchorPoint = Vector2.new(0.5, 0.5)
		local A, r = {}, { 45, -45 }
		for b, C in r, nil, nil do
			b = I(H, "Diagonal", UDim2.new(1, 0, 0, 1.5), UDim2.fromScale(0.5, 0.5), 0)
			b.AnchorPoint = Vector2.new(0.5, 0.5)
			b.Rotation = C
			b:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0.5, 0)
			w:Bind(b, "BackgroundColor3", "SecondText")
			table.insert(A, b)
		end
		v(a.MouseEnter, function()
			B(H, { Size = UDim2.fromOffset(16, 16) })
			for b, b in A, nil, nil do
				B(b, { BackgroundColor3 = w:Get("Second") })
			end
		end)
		v(a.MouseLeave, function()
			B(H, { Size = UDim2.fromOffset(14, 14) })
			for H, H in A, nil, nil do
				B(H, { BackgroundColor3 = w:Get("SecondText") })
			end
		end)
		c = I(R, "HeaderRule", UDim2.new(1, -24, 0, 2), UDim2.new(0, 12, 1, -2), 0.65)
		w:Bind(c, "BackgroundColor3", "Second")
		c.ClipsDescendants = true
		Instance.new("UIGradient", c).Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.3, 0.15),
			NumberSequenceKeypoint.new(0.7, 0.15),
			NumberSequenceKeypoint.new(1, 1),
		})
		D = I(c, "Shimmer", UDim2.fromScale(0.3, 1), UDim2.fromScale(-0.4, 0), 0.15)
		w:Bind(D, "BackgroundColor3", "Second")
		Instance.new("UIGradient", D).Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.25),
			NumberSequenceKeypoint.new(1, 1),
		})
		local H = z:Create(
			D,
			TweenInfo.new(1.5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
			{ Position = UDim2.fromScale(1.1, 0) }
		)
		local function A()
			H:Cancel()
			H:Destroy()
		end
		d.Maid:Give(A)
		H:Play()
		A = I(
			x,
			"TabsHolder",
			UDim2.new(0.78, -2, 1, -52),
			UDim2.new(1, -2, 1, -2),
			0.5
		)
		A.AnchorPoint = Vector2.new(1, 1)
		w:Bind(A, "BackgroundColor3", "Main")
		D = I(A, "KeySection", UDim2.new(1, -12, 0, 201), UDim2.fromOffset(6, 6), 0.5)
		f(D)
		s(D, "TitleAccent", 76, 0.95)
		W(D, "Your key", UDim2.new(1, -32, 0, 28), UDim2.fromOffset(16, 12), 18)
		W(
			D,
			"Paste your Luarmor key to continue.",
			UDim2.new(1, -32, 0, 30),
			UDim2.fromOffset(16, 44),
			12,
			true
		).TextWrapped =
			true
		r = I(D, "KeyInput", UDim2.new(1, -32, 0, 42), UDim2.fromOffset(16, 85), 0.12)
		w:Bind(r, "BackgroundColor3", "Main")
		local H = f(r)
		local b = s(r, "FocusGlow", nil, 0.99)
		local C = I(r, "FocusRule", UDim2.fromOffset(0, 1), UDim2.new(0, 0, 1, -1), 0.2)
		w:Bind(C, "BackgroundColor3", "Second")
		Instance.new("UIGradient", C).Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.8, 0),
			NumberSequenceKeypoint.new(1, 0.8),
		})
		local J = Instance.new("TextBox", r)
		J.Name, J.Size, J.Position =
			"Key", UDim2.new(1, -64, 1, 0), UDim2.fromOffset(12, 0)
		J.BackgroundTransparency = 1
		J.ClearTextOnFocus = false
		J.MultiLine = false
		J.Text, J.TextSize, J.TextXAlignment =
			K.NormalizeKey(K.SavedKey), 13, Enum.TextXAlignment.Left
		J.ZIndex = r.ZIndex + 1
		w:Bind(J, "TextColor3", "Text")
		w:Bind(J, "PlaceholderColor3", "SecondText")
		w:Bind(J, "FontFace", "FontFace")
		d.Maid:Give(k:Bind(J, "PlaceholderText", "Paste key here"))
		d.KeyBox = J
		local Z = I(r, "KeyMask", J.Size, J.Position, 1)
		Z.ClipsDescendants = true
		local U = I(Z, "KeyText", UDim2.fromScale(0, 1), UDim2.new(), 1)
		U.AutomaticSize = Enum.AutomaticSize.X
		c = Instance.new("UIListLayout", U)
		c.FillDirection, c.VerticalAlignment =
			Enum.FillDirection.Horizontal, Enum.VerticalAlignment.Center
		c.SortOrder = Enum.SortOrder.LayoutOrder
		c, P = {}, { "BeforeCaret", "Caret", "AfterCaret" }
		for L, X in P, nil, nil do
			local P = Instance.new("TextLabel", U)
			P.Name = X
			P.LayoutOrder = L
			P.BackgroundTransparency = 1
			P.BorderSizePixel = 0
			P.Size, P.TextSize = UDim2.new(0, L == 2 and 9 or 0, 1, 0), J.TextSize
			P.Text, P.TextXAlignment = L == 2 and "_" or "", Enum.TextXAlignment.Left
			P.AutomaticSize = L == 2 and Enum.AutomaticSize.None or Enum.AutomaticSize.X
			P.ZIndex = U.ZIndex + 1
			w:Bind(P, "TextColor3", "Text")
			w:Bind(P, "FontFace", "FontFace")
			c[L] = P
		end
		local P, L, X = unpack(c)
		local N = z:Create(
			L,
			TweenInfo.new(
				0.45,
				Enum.EasingStyle.Sine,
				Enum.EasingDirection.InOut,
				-1,
				true
			),
			{ TextTransparency = 1 }
		)
		local function z()
			N:Cancel()
			N:Destroy()
		end
		d.Maid:Give(z)
		local z, p = false, 0
		local function m()
			local t = math.max(e.Scale, 0.001)
			local S, g = Z.AbsoluteSize.X / t, P.AbsoluteSize.X / t
			if L.Visible then
				if g < p then
					p = g
				end
				if g + 9 > p + S then
					p = g + 9 - S
				end
			end
			p = math.clamp(p, 0, math.max(0, U.AbsoluteSize.X / t - S))
			U.Position = UDim2.fromOffset(-p, 0)
		end
		v(P:GetPropertyChangedSignal("AbsoluteSize"), m)
		v(U:GetPropertyChangedSignal("AbsoluteSize"), m)
		v(Z:GetPropertyChangedSignal("AbsoluteSize"), m)
		local Z
		d.UpdateKeyVisibility = function()
			local t, S =
				z and not d.Closing and not d.Busy,
				d.KeyVisible and J.Text or string.rep("•", #J.Text)
			local g = t and math.clamp(J.CursorPosition - 1, 0, #J.Text) or #J.Text
			local V = d.KeyVisible and g or g * 3
			P.Text, X.Text = S:sub(1, V), S:sub(V + 1)
			J.TextTransparency = (t or J.Text ~= "") and 1 or 0
			J.TextStrokeTransparency = 1
			U.Visible = t or J.Text ~= ""
			L.Visible = t
			N:Cancel()
			L.TextTransparency = 0
			if t then
				N:Play()
			end
			if not t then
				p = 0
			end
			m()
			if Z then
				Z.ImageTransparency = d.KeyVisible and 0 or 0.55
			end
		end
		c = i(r, "", UDim2.fromOffset(34, 32), UDim2.new(1, -40, 0.5, -16), function()
			if d.Busy then
				return
			end
			d.KeyVisible = not d.KeyVisible
			d.UpdateKeyVisibility()
		end)
		c.Name = "ToggleKeyVisibility"
		Z = Instance.new("ImageLabel", c)
		Z.Name = "Eye"
		Z.BackgroundTransparency = 1
		Z.Image, Z.ScaleType = "rbxassetid://70499812665352", Enum.ScaleType.Fit
		Z.Size, Z.Position, Z.ZIndex =
			UDim2.fromOffset(22, 22), UDim2.fromScale(0.5, 0.5), c.ZIndex + 1
		Z.AnchorPoint = Vector2.new(0.5, 0.5)
		w:Bind(Z, "ImageColor3", "Text")
		d.UpdateKeyVisibility()
		v(J:GetPropertyChangedSignal("CursorPosition"), d.UpdateKeyVisibility)
		v(J:GetPropertyChangedSignal("Text"), function()
			local c = J.Text
			local P = K.NormalizeKey(c)
			d.UpdateKeyVisibility()
			if P == c then
				return
			end
			local r, Z = J.CursorPosition, J.SelectionStart
			local U, L =
				r > 0 and #K.NormalizeKey(c:sub(1, r - 1)) + 1 or r,
				Z > 0 and #K.NormalizeKey(c:sub(1, Z - 1)) + 1 or Z
			J.Text = P
			if r > 0 then
				J.CursorPosition = math.clamp(U, 1, #P + 1)
			end
			if Z > 0 then
				J.SelectionStart = math.clamp(L, 1, #P + 1)
			end
		end)
		v(J.Focused, function()
			z = true
			d.UpdateKeyVisibility()
			B(H, { Color = w:Get("Second") })
			B(b, { BackgroundTransparency = 0.91 })
			B(C, { Size = UDim2.new(1, 0, 0, 1) })
		end)
		v(J.FocusLost, function(c)
			z = false
			d.UpdateKeyVisibility()
			B(H, { Color = w:Get("Stroke") })
			B(b, { BackgroundTransparency = 0.99 })
			B(C, { Size = UDim2.fromOffset(0, 1) })
			if c then
				if not d.Busy then
					if not d.Closing then
						K.Submit(J.Text)
					end
				end
			end
		end)
		d.SubmitButton = i(
			D,
			"Validate & Execute",
			UDim2.new(1, -32, 0, 39),
			UDim2.fromOffset(16, 142),
			function()
				if not d.Busy then
					K.Submit(J.Text)
				end
			end,
			true
		)
		d.ShowLoadingFailure = function()
			if d.Destroyed then
				return
			elseif d.LoadingFailed then
				return
			end
			d.LoadingFailed = true
			local z = I(n, "LoadingFailure", UDim2.fromScale(1, 1), UDim2.new(), 0)
			z.ZIndex = x.ZIndex + 110
			z.BackgroundColor3 = Color3.new(0, 0, 0)
			f(z)
			W(
				z,
				"Something went wrong",
				UDim2.new(1, -64, 0, 32),
				UDim2.fromOffset(32, 72),
				22
			)
			local c = W(
				z,
				"Check the console for errors and contact us on Discord.",
				UDim2.new(1, -64, 0, 60),
				UDim2.fromOffset(32, 116),
				14,
				true
			)
			c.TextWrapped, c.TextTruncate = true, Enum.TextTruncate.None
			i(
				z,
				K.Discord,
				UDim2.new(1, -64, 0, 38),
				UDim2.fromOffset(32, 196),
				function()
					local c, c = K.Copy(K.Discord)
					if c then
						k:Bind(d.FailureCopyStatus, "Text", c)
					end
				end
			).Name =
				"DiscordLink"
			d.FailureCopyStatus = W(
				z,
				"Click the link to copy it.",
				UDim2.new(1, -64, 0, 24),
				UDim2.fromOffset(32, 242),
				12,
				true
			)
			i(
				z,
				"Close",
				UDim2.new(1, -64, 0, 38),
				UDim2.fromOffset(32, 294),
				function()
					d:Destroy()
				end
			)
		end
		local z =
			I(n, "Notifications", UDim2.new(1, 0, 0, 0), UDim2.new(0, 0, 1, o.Gap), 1)
		z.ZIndex = x.ZIndex + 2
		d.NotificationHolder = z
		d.CreateNotification = function(c, H)
			local k, B = F.new(), Instance.new("CanvasGroup", z)
			B.Name = "Notification"
			B.BackgroundTransparency = 1
			B.BorderSizePixel = 0
			B.AnchorPoint = Vector2.new(0.5, 0)
			B.Size = UDim2.fromOffset(o.Width, o.Height)
			B.GroupTransparency, B.ZIndex = 1, z.ZIndex + 1
			k:Give(B)
			local F = { Frame = B, Maid = k }
			k:Give(function()
				if F.Worker then
					task.cancel(F.Worker)
					F.Worker = nil
				end
				local z = d.Tweens[B]
				if z then
					z.Connection:Disconnect()
					z.Tween:Cancel()
					z.Tween:Destroy()
					d.Tweens[B] = nil
				end
			end)
			local z =
				I(B, "NotificationSurface", UDim2.fromScale(1, 1), UDim2.new(), 0.08)
			w:Bind(z, "BackgroundColor3", "Main")
			f(z)
			s(z, "TitleAccent", nil, 0.96)
			local B = W(
				z,
				c,
				UDim2.new(1, -28, 1, -12),
				UDim2.fromOffset(14, 6),
				12,
				false,
				k
			)
			B.TextWrapped, B.TextTruncate = true, Enum.TextTruncate.None
			w:Bind(B, "TextColor3", function(z)
				return H and Color3.fromRGB(235, 94, 94) or z.Text
			end)
			return F
		end
		D = I(
			A,
			"SessionSection",
			UDim2.new(1, -12, 1, -219),
			UDim2.fromOffset(6, 213),
			0.5
		)
		f(D)
		s(D, "TitleAccent", 26, 0.95)
		W(D, "Session details", UDim2.new(0.5, -12, 0, 16), UDim2.fromOffset(12, 8), 11)
		A = W(
			D,
			K.Game.supported and "Supported" or "Not supported",
			UDim2.new(0.5, -12, 0, 16),
			UDim2.new(0.5, 0, 0, 8),
			10,
			true
		)
		A.TextXAlignment = Enum.TextXAlignment.Right
		if K.Game.supported then
			w:Bind(A, "TextColor3", "Second")
		end
		local F, z, c, H, A, k =
			type(K.SavedKey) == "string" and K.SavedKey ~= "",
			{},
			{ Title = "Game", Value = K.Game.name, Column = 0, Y = 31 },
			{
				Title = "Key type",
				Value = K.Game.premium_only and "Premium" or "Standard / Premium",
				Column = 0.5,
				Y = 31,
			},
			{ Title = "Executor", Value = K.Executor, Column = 0, Y = 51 },
			{ Title = "Saved key" }
		k.Value, k.Column, k.Y = F and "Found" or "Not found", 0.5, 51
		VM.moveArgs(z, 0, c, H, A, k)
		for l, l in z, nil, nil do
			W(
				D,
				l.Title,
				UDim2.fromOffset(76, 16),
				UDim2.new(l.Column, 12, 0, l.Y),
				10,
				true
			)
			W(
				D,
				l.Value,
				UDim2.new(0.5, -100, 0, 16),
				UDim2.new(l.Column, 88, 0, l.Y),
				11
			)
		end
		F = I(D, "DetailsRule", UDim2.new(1, -24, 0, 1), UDim2.fromOffset(12, 76), 0.65)
		w:Bind(F, "BackgroundColor3", "Stroke")
		Instance.new("UIGradient", F).Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.1),
			NumberSequenceKeypoint.new(0.7, 0.35),
			NumberSequenceKeypoint.new(1, 1),
		})
		W(
			D,
			K.Game.supported and "Choose a provider on the left to get a key."
				or "No script configured for this game.",
			UDim2.new(1, -24, 0, 16),
			UDim2.fromOffset(12, 83),
			10,
			true
		)
		W(
			D,
			K.WeakExecutor and "Some features depend on your executor."
				or "Validated keys are saved for your next launch.",
			UDim2.new(1, -24, 0, 16),
			UDim2.fromOffset(12, 101),
			10,
			true
		)
		local function l()
			local F = M.AbsoluteSize
			if F.X <= 0 then
				return
			elseif F.Y <= 0 then
				return
			end
			local z = o.Gap
				+ o.Height * o.MaxEntries
				+ o.StackGap * (o.MaxEntries - 1)
				+ o.Slide
			e.Scale = F.X >= 700 and F.Y >= 400 + z and 1
				or math.min(F.X * 0.9 / 700, F.Y * 0.9 / (400 + z))
			local c, H =
				Vector2.new(700, 400) * e.Scale * 0.5,
				Vector2.new(
					F.X * n.Position.X.Scale + n.Position.X.Offset,
					F.Y * n.Position.Y.Scale + n.Position.Y.Offset
				)
			H = Vector2.new(
				math.clamp(H.X, c.X, F.X - c.X),
				math.clamp(H.Y, c.Y, F.Y - c.Y - z * e.Scale)
			)
			n.Position = UDim2.fromOffset(H.X, H.Y)
		end
		v(M:GetPropertyChangedSignal("AbsoluteSize"), l)
		local F
		v(R.InputBegan, function(z)
			if d.Closing then
				return
			end
			local R, c, H =
				Vector2.new(z.Position.X, z.Position.Y),
				a.AbsolutePosition,
				a.AbsoluteSize
			if R.X >= c.X then
				if R.Y >= c.Y then
					if R.X <= c.X + H.X then
						if R.Y <= c.Y + H.Y then
							return
						end
					end
				end
			end
			if
				z.UserInputType == Enum.UserInputType.MouseButton1
				or z.UserInputType == Enum.UserInputType.Touch
			then
				F = { Input = z, Start = z.Position, Position = n.Position }
			end
		end)
		v(O.InputChanged, function(z)
			if F then
				if d.Closing then
					return
				end
			else
				return
			end
			local a = z == F.Input
				or F.Input.UserInputType == Enum.UserInputType.MouseButton1
					and z.UserInputType == Enum.UserInputType.MouseMovement
			if a then
				local a = z.Position - F.Start
				n.Position = F.Position + UDim2.fromOffset(a.X, a.Y)
				l()
			end
		end)
		v(O.InputEnded, function(z)
			if F then
				if z == F.Input then
					F = nil
				end
			end
		end)
		v(h.Destroying, function()
			d:Destroy()
		end)
		d.Maid:Give(function()
			for z, z in d.Tweens, nil, nil do
				z.Connection:Disconnect()
				z.Tween:Cancel()
				z.Tween:Destroy()
			end
			table.clear(d.Tweens)
			F = nil
		end)
		l()
		d.Transition:Enter(n.Position)
		return d
	end
	q.ReflowNotifications = function(l)
		if l.Destroyed then
			return
		elseif l.Closing then
			return
		end
		for F, z in l.Notifications, nil, nil do
			if not z.Closing then
				local a = UDim2.new(0.5, 0, 0, (F - 1) * (o.Height + o.StackGap))
				if not z.Target then
					z.Frame.Position = a + UDim2.fromOffset(0, o.Slide)
				end
				if z.Target ~= a then
					z.Target = a
					l.Animate(z.Frame, { GroupTransparency = 0, Position = a })
				end
			end
		end
	end
	q.RemoveNotification = function(l, F, z)
		if F.Destroyed then
			return
		elseif F.Closing then
			if not z then
				return
			end
		end
		if F.Worker then
			task.cancel(F.Worker)
			F.Worker = nil
		end
		if z then
			F.Destroyed = true
			local z = table.find(l.Notifications, F)
			if z then
				table.remove(l.Notifications, z)
			end
			F.Maid:Destroy()
			l:ReflowNotifications()
			return
		end
		F.Closing = true
		local z, a, R = l.Animate, F.Frame, { GroupTransparency = 1 }
		R.Position = F.Frame.Position + UDim2.fromOffset(0, o.Slide)
		z(a, R)
		F.Worker = T.Delay(o.Exit, function()
			F.Worker = nil
			l:RemoveNotification(F, true)
		end)
	end
	q.SetStatus = function(l, F, z)
		if l.Destroyed then
			return
		elseif l.Closing then
			return
		end
		T.Elevate()
		if F then
			if F == "" then
				return
			end
		else
			return
		end
		while true do
			local a, R = #l.Notifications, o.MaxEntries
			if not (a >= R) then
				break
			end
			l:RemoveNotification(l.Notifications[1], true)
		end
		local a = l.CreateNotification(F, z == true)
		table.insert(l.Notifications, a)
		l:ReflowNotifications()
		a.Worker = T.Delay(z and o.ErrorLifetime or o.Lifetime, function()
			a.Worker = nil
			if not l.Destroyed then
				if not l.Closing then
					l:RemoveNotification(a)
				end
			end
		end)
	end
	q.SetBusy = function(l, F, z)
		if l.Destroyed then
			return
		elseif l.Closing then
			return
		end
		T.Elevate()
		l.Busy = F
		local a, R, c =
			l.Context.Localization,
			l.SubmitButton,
			z and "Access granted" or F and "Checking key..."
		a:Bind(R, "Text", c or "Validate & Execute")
		l.SubmitButton.TextTransparency = F and not z and 0.25 or 0
		l.KeyBox.TextEditable = not F
		l.UpdateKeyVisibility()
	end
	q.Finish = function(l, F)
		if l.Destroyed then
			return
		elseif l.Closing then
			return
		end
		T.Elevate()
		l.Closing = true
		l.KeyVisible = false
		l.UpdateKeyVisibility()
		l.KeyBox:ReleaseFocus()
		l.KeyBox.TextEditable = false
		l.NotificationHolder.Visible = false
		while #l.Notifications > 0 do
			l:RemoveNotification(l.Notifications[#l.Notifications], true)
		end
		if F then
			l.Transition.Options.Ready = l.Options.WaitForNext
		end
		local z, a =
			function()
				l.Card.Visible = false
				if F then
					l.HandoffTimer = T.Delay(15, function()
						l.HandoffTimer = nil
						if not l.Destroyed then
							if not (l.Options.WaitForNext()) then
								l.ShowLoadingFailure()
							end
						end
					end)
					T.Defer(function()
						local R, c = pcall(F)
						T.Elevate()
						if not R then
							warn("BBC script launch failed:", c)
							if not l.Destroyed then
								l.ShowLoadingFailure()
							end
						end
					end)
				end
			end, function()
				l:Destroy()
			end
		l.Transition:Play(z, a)
	end
	q.Destroy = function(l)
		if l.Destroyed then
			return
		end
		T.Elevate()
		l.Destroyed = true
		if l.HandoffTimer then
			task.cancel(l.HandoffTimer)
			l.HandoffTimer = nil
		end
		if l.KeyBox then
			l.KeyBox.Text = ""
		end
		while #l.Notifications > 0 do
			l:RemoveNotification(l.Notifications[#l.Notifications], true)
		end
		l.Maid:Destroy()
		local F = l.Options.OnClosed
		l.KeyBox = nil
		l.SubmitButton = nil
		l.Gui = nil
		l.Host = nil
		l.Card = nil
		l.Scale = nil
		l.Transition = nil
		l.NotificationHolder = nil
		l.CreateNotification = nil
		l.Animate = nil
		l.UpdateKeyVisibility = nil
		l.ShowLoadingFailure = nil
		l.FailureCopyStatus = nil
		l.Brand = nil
		l.Options = {}
		l.Context = nil
		if F then
			F()
		end
	end
	return q
end


-- ==========================================================================
-- Runtime
--
-- Everything above is recovered module source. Everything below is the layer
-- the bytecode used to provide: the service table the modules ask for, a key
-- provider, and the entry point that puts the window on screen.
-- ==========================================================================

local VM = {}

-- The two VM methods these modules call. Both are plain table helpers.
function VM.unpackResults(packed)
	return table.unpack(packed, 1, packed.n)
end

function VM.moveArgs(target, at, ...)
	local packed = table.pack(...)
	table.move(packed, 1, packed.n, at + 1, target)
	return target
end

-- Deep copy. ThemeDefaults is mutated by ThemeManager (it appends a "Custom"
-- entry), so every UI instance gets its own copy.
local function deepCopy(value, seen)
	if type(value) ~= "table" then
		return value
	end
	seen = seen or {}
	local hit = seen[value]
	if hit then
		return hit
	end
	local out = {}
	seen[value] = out
	for k, v in pairs(value) do
		out[deepCopy(k, seen)] = deepCopy(v, seen)
	end
	return setmetatable(out, getmetatable(value))
end

local function detectExecutor()
	local fn = identifyexecutor or getexecutorname
	if type(fn) ~= "function" then
		return "Unknown Executor"
	end
	local ok, name = pcall(fn)
	return ok and tostring(name) or "Unknown Executor"
end

local function defaultParent()
	if type(gethui) == "function" then
		local ok, gui = pcall(gethui)
		if ok and typeof(gui) == "Instance" then
			return gui
		end
	end
	return game:GetService("CoreGui")
end

-- Build the service table once. Order matters: every module reads the fields
-- it needs at construction time, not at call time.
local function buildContext()
	local ctx = {}
	ctx.deepCopy = deepCopy
	ctx.ThreadIdentity = buildThreadIdentity(VM)
	ctx.Profiler = buildProfiler(VM)
	ctx.TypeCoercion = buildTypeCoercion(VM)
	ctx.CleanupRegistry = buildCleanupRegistry(VM, ctx)
	ctx.ThemeDefaults = buildThemeDefaults(VM)
	ctx.LocaleEN = buildLocaleEN(VM)
	ctx.LocaleES = buildLocaleES(VM)
	ctx.LocalePTBR = buildLocalePTBR(VM)
	ctx.LocaleZHCN = buildLocaleZHCN(VM)
	ctx.LocaleRU = buildLocaleRU(VM)
	ctx.ThemeManager = buildThemeManager(VM, ctx)
	ctx.LocaleRegistry = buildLocaleRegistry(VM, ctx)
	ctx.VisibilityWatcher = buildVisibilityWatcher(VM, ctx)
	ctx.Animations = buildAnimations(VM, ctx)
	ctx.PointerSystem = buildPointerSystem(VM, ctx)
	ctx.BrandHeader = buildBrandHeader(VM, ctx)
	ctx.AnimatedLogo = buildAnimatedLogo(VM, ctx)
	ctx.WindowChrome = buildWindowChrome(VM, ctx)
	ctx.LoaderWindow = buildLoaderWindow(VM, ctx)
	return ctx
end

-- ==========================================================================
-- Key provider
--
-- The loader asks five questions: what game is this, what does a key look like,
-- is this one plausible, is there a saved key, and is this key valid. That is
-- the whole contract. Swap the functions for a real backend and the UI is
-- unchanged.
-- ==========================================================================

local function makeProvider(config)
	config = config or {}
	local info = {
		name = config.Name or game.Name,
		supported = config.Supported ~= false,
		premium_only = config.PremiumOnly == true,
	}
	local saved = config.SavedKey

	local provider = {}

	function provider.GetTargetGameInfo()
		return info
	end

	function provider.NormalizeKey(key)
		if type(key) ~= "string" then
			return ""
		end
		return (key:gsub("%s+", ""))
	end

	function provider.IsPlausibleKey(key)
		return type(key) == "string" and #key >= (config.MinimumLength or 8)
	end

	function provider.ReadSavedKey()
		return saved
	end

	-- Returns: valid, message, onSuccess
	function provider.ValidateKey(key)
		if type(config.ValidateKey) == "function" then
			return config.ValidateKey(key)
		end
		return true, "Key accepted.", function() end
	end

	return provider
end

-- ==========================================================================
-- Tooltip
--
-- BrandHeader calls `Context.Tooltip:Show(target, payload)` and `:Hide(target)`
-- and nothing else. The original instance of this lived in bytecode, so it is
-- written out here: a floating card above the target, clamped to the screen,
-- themed through the same binding system as everything else.
-- ==========================================================================

local function makeTooltip(theme, options)
	options = options or {}
	local TweenService = game:GetService("TweenService")
	local parent = options.Parent or defaultParent()

	local gui = Instance.new("ScreenGui")
	gui.Name = "BBC_TooltipGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 2147483646
	gui.Enabled = true
	if not (pcall(function()
		gui.Parent = parent
	end)) then
		gui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	end

	local card = Instance.new("Frame")
	card.Name = "Tooltip"
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.AutomaticSize = Enum.AutomaticSize.XY
	card.BackgroundColor3 = theme:Get("BackgroundSection")
	card.BackgroundTransparency = 0.05
	card.BorderSizePixel = 0
	card.Visible = false
	card.ZIndex = 4000
	card.Parent = gui
	theme:Bind(card, "BackgroundColor3", "BackgroundSection")

	local corner = Instance.new("UICorner", card)
	corner.CornerRadius = UDim.new(0, 6)

	local stroke = Instance.new("UIStroke", card)
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = theme:Get("Stroke")
	theme:Bind(stroke, "Color", "Stroke")

	local padding = Instance.new("UIPadding", card)
	padding.PaddingTop = UDim.new(0, 8)
	padding.PaddingBottom = UDim.new(0, 8)
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)

	local list = Instance.new("UIListLayout", card)
	list.FillDirection = Enum.FillDirection.Vertical
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 2)

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromOffset(0, 15)
	title.AutomaticSize = Enum.AutomaticSize.X
	title.FontFace = Font.fromName("Arimo", Enum.FontWeight.Bold)
	title.TextSize = 12
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = theme:Get("Second")
	title.LayoutOrder = 1
	title.ZIndex = card.ZIndex + 1
	title.Parent = card
	theme:Bind(title, "TextColor3", "Second")

	local body = Instance.new("TextLabel")
	body.Name = "Text"
	body.BackgroundTransparency = 1
	body.Size = UDim2.fromOffset(0, 14)
	body.AutomaticSize = Enum.AutomaticSize.X
	body.FontFace = Font.fromName("Arimo", Enum.FontWeight.Regular)
	body.TextSize = 12
	body.TextXAlignment = Enum.TextXAlignment.Left
	body.TextColor3 = theme:Get("Text")
	body.LayoutOrder = 2
	body.ZIndex = card.ZIndex + 1
	body.Parent = card
	theme:Bind(body, "TextColor3", "Text")

	local self = { Gui = gui, Card = card, Destroyed = false }
	local current = nil

	local function fade(goal, time)
		card.Visible = true
		local tween = TweenService:Create(card, TweenInfo.new(time or 0.12), { BackgroundTransparency = goal })
		tween:Play()
		return tween
	end

	function self:Show(target, payload)
		if self.Destroyed or not target or not payload then
			return
		end
		if typeof(target) ~= "Instance" then
			return
		end
		current = target
		title.Text = tostring(payload.Title or "")
		title.Visible = payload.Title ~= nil and payload.Title ~= ""
		body.Text = tostring(payload.Text or "")
		body.Visible = body.Text ~= ""
		if payload.Color then
			title.TextColor3 = payload.Color
		end

		local pos = target.AbsolutePosition
		local size = target.AbsoluteSize
		local centerX = pos.X + size.X * 0.5
		local top = pos.Y - 8

		card.Position = UDim2.fromOffset(centerX, top)
		card.Visible = true

		-- Clamp after the card has measured itself.
		task.defer(function()
			if self.Destroyed or current ~= target then
				return
			end
			local width = card.AbsoluteSize.X
			local screen = gui.AbsoluteSize
			if screen.X > 0 then
				local half = width * 0.5
				local clamped = math.clamp(centerX, half + 6, math.max(half + 6, screen.X - half - 6))
				card.Position = UDim2.fromOffset(clamped, top)
			end
		end)

		fade(0.05)
	end

	function self:Hide(target)
		if self.Destroyed then
			return
		end
		if target and current and current ~= target then
			return
		end
		current = nil
		local tween = fade(1, 0.08)
		tween.Completed:Connect(function()
			if not self.Destroyed and current == nil then
				card.Visible = false
			end
		end)
	end

	function self:Destroy()
		if self.Destroyed then
			return
		end
		self.Destroyed = true
		theme:Unbind(card)
		theme:Unbind(stroke)
		theme:Unbind(title)
		theme:Unbind(body)
		gui:Destroy()
	end

	return self
end

-- ==========================================================================
-- Entry point
-- ==========================================================================

local function createUI(options)
	options = options or {}
	local ctx = buildContext()
	local provider = options.Provider or makeProvider(options.ProviderConfig)

	local theme = ctx.ThemeManager.new(deepCopy(ctx.ThemeDefaults), options.Theme or "Default")
	local locale = ctx.LocaleRegistry.new()
	theme:SetFont(Font.fromEnum(Enum.Font.Arimo))

	local runtime = {
		Theme = theme,
		Localization = locale,
		Tooltip = options.Tooltip,
	}

	local tooltip = runtime.Tooltip or makeTooltip(theme, { Parent = options.Parent or defaultParent() })
	runtime.Tooltip = tooltip

	local ui = {
		Context = ctx,
		Provider = provider,
		Theme = theme,
		Localization = locale,
		Runtime = runtime,
	}

	local function copy(text)
		if type(options.Copy) == "function" then
			return options.Copy(text)
		end
		local fn = setclipboard or toclipboard
		if type(fn) ~= "function" then
			return false, "Clipboard function is not available"
		end
		local ok = pcall(fn, text)
		return ok, ok and "Link copied to clipboard" or "Could not copy the link"
	end

	local function submit(raw)
		local window = ui.Window
		if not window or window.Destroyed or window.Closing or window.Busy then
			return
		end
		local key = provider.NormalizeKey(raw)
		if not provider.IsPlausibleKey(key) then
			window:SetStatus("Key is invalid or too short", true)
			return
		end
		if not provider.GetTargetGameInfo().supported then
			window:SetStatus("No script configured for this game.", true)
			return
		end
		window:SetBusy(true)
		window:SetStatus("Checking key...")
		task.spawn(function()
			local ok, valid, message, finish = pcall(provider.ValidateKey, key)
			if not ok then
				valid, message, finish = false, "Could not validate the key. Try again.", nil
			end
			if window.Destroyed or window.Closing then
				return
			end
			if not valid then
				window:SetBusy(false)
				window:SetStatus(message or "Could not validate the key. Try again.", true)
				return
			end
			window:SetBusy(true, true)
			window:SetStatus("Preparing your script...")
			window:Finish(function()
				if type(finish) == "function" then
					finish()
				end
				if type(options.OnSuccess) == "function" then
					options.OnSuccess(key)
				end
			end)
		end)
	end

	local info = provider.GetTargetGameInfo()

	ui.Window = ctx.LoaderWindow.new(runtime, {
		Parent = options.Parent or defaultParent(),
		Game = info,
		Executor = options.Executor or detectExecutor(),
		WeakExecutor = options.WeakExecutor == true,
		Providers = options.Providers or {},
		Discord = options.Discord or "https://discord.gg/bbchub",
		SavedKey = provider.ReadSavedKey(),
		NormalizeKey = provider.NormalizeKey,
		OnCreated = function(window)
			ui.Window = window
		end,
		WaitForNext = options.WaitForNext or function()
			return true
		end,
		Submit = options.Submit or submit,
		OnClosed = function()
			if type(options.OnClosed) == "function" then
				options.OnClosed()
			end
		end,
		Copy = copy,
	})

	ui.Gui = runtime.ScreenGui

	function ui.Destroy()
		if ui.Window and not ui.Window.Destroyed then
			ui.Window:Destroy()
		end
		ui.Window = nil
		if tooltip and not tooltip.Destroyed then
			tooltip:Destroy()
		end
	end

	return ui
end

local UI = {
	VM = VM,
	deepCopy = deepCopy,
	buildContext = buildContext,
	createUI = createUI,
	makeProvider = makeProvider,
}

-- ==========================================================================
-- Entry
--
-- Paste this file into your executor and run it. One window, one key box,
-- one provider list. Nothing else is required.
--
-- The only thing you have to fill in is CONFIG.Endpoint. Everything else has
-- a working default.
-- ==========================================================================

local CONFIG = {
	-- Where the window sends the key. Empty string = offline mode: every key
	-- of at least CONFIG.MinimumLength characters is accepted and nothing is
	-- fetched. Set it to your own URL to turn validation on.
	--
	-- FILL: your endpoint. It receives POST JSON
	--   { "key": "...", "game": "...", "place": 123, "user": 123 }
	-- and must answer with JSON
	--   { "valid": true, "message": "Key accepted.", "script": "<lua>" }
	-- `script` is optional. When present it is executed after the window closes.
	Endpoint = "",

	MinimumLength = 8,
	Discord = "https://discord.gg/bbchub",
	Theme = "Default", -- "Default" | "Monochrome" | "Dark"
	Language = "EN", -- "EN" | "ES" | "PT-BR" | "ZH-CN" | "RU"

	Providers = {
		{
			Name = "Provider One",
			Description = "Complete one task to unlock your key",
			Image = "rbxassetid://124300356009579",
			Link = "https://example.com/provider-one",
		},
		{
			Name = "Provider Two",
			Description = "Short link, no tasks",
			Image = "rbxassetid://124300356009579",
			Link = "https://example.com/provider-two",
		},
		{
			Name = "Provider Three",
			Description = "Premium keys only",
			Image = "rbxassetid://124300356009579",
			Link = "https://example.com/provider-three",
		},
	},
}

-- ==========================================================================
-- Executor plumbing
-- ==========================================================================

local function httpRequest(spec)
	local fn = rawget(getfenv(), "request")
		or (rawget(getfenv(), "syn") and rawget(getfenv(), "syn").request)
		or rawget(getfenv(), "http_request")
		or (rawget(getfenv(), "http") and rawget(getfenv(), "http").request)
	if type(fn) ~= "function" then
		return nil, "This executor has no HTTP function (request / syn.request / http_request)."
	end
	local ok, result = pcall(fn, spec)
	if not ok then
		return nil, tostring(result)
	end
	return result
end

local function jsonEncode(value)
	local http = game:GetService("HttpService")
	local ok, encoded = pcall(function()
		return http:JSONEncode(value)
	end)
	if ok then
		return encoded
	end
	-- HttpService:JSONEncode is blocked in some executors; hand-roll the shape.
	local parts = {}
	for k, v in pairs(value) do
		local encodedValue
		if type(v) == "string" then
			encodedValue = '"' .. v:gsub('[%z\1-\31\\"]', function(c)
				return string.format("\\u%04x", c:byte())
			end) .. '"'
		elseif type(v) == "number" or type(v) == "boolean" then
			encodedValue = tostring(v)
		else
			encodedValue = "null"
		end
		table.insert(parts, '"' .. k .. '":' .. encodedValue)
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function jsonDecode(text)
	local http = game:GetService("HttpService")
	local ok, decoded = pcall(function()
		return http:JSONDecode(text)
	end)
	if ok then
		return decoded
	end
	return nil
end

local function copyToClipboard(text)
	local fn = setclipboard or toclipboard
	if type(fn) ~= "function" then
		return false, "This executor has no clipboard function."
	end
	local ok = pcall(fn, text)
	return ok, ok and "Link copied to clipboard" or "Could not copy the link"
end

local function notify(text, isError)
	local syn = rawget(getfenv(), "syn")
	local toast = syn and syn.toast
	if type(toast) == "function" then
		pcall(toast, {
			Title = "BBC HUB",
			Text = text,
			Duration = isError and 6 or 4,
		})
		return
	end
	local starterGui = game:GetService("StarterGui")
	pcall(function()
		starterGui:SetCore("SendNotification", {
			Title = "BBC HUB",
			Text = text,
			Duration = isError and 6 or 4,
		})
	end)
end

-- ==========================================================================
-- Key validation
-- ==========================================================================

local pendingScript = nil

local function validateKey(key)
	if CONFIG.Endpoint == "" then
		return true, "Key accepted. (offline mode)", function() end
	end

	local payload = jsonEncode({
		key = key,
		game = game.Name,
		place = game.PlaceId,
		user = game:GetService("Players").LocalPlayer.UserId,
	})

	local response, err = httpRequest({
		Url = CONFIG.Endpoint,
		Method = "POST",
		Headers = { ["Content-Type"] = "application/json" },
		Body = payload,
	})

	if not response then
		return false, err or "Could not reach the key server.", nil
	end

	local body = response.Body or response.body
	if type(body) ~= "string" then
		return false, "The key server returned an empty response.", nil
	end

	local data = jsonDecode(body)
	if type(data) ~= "table" then
		return false, "The key server returned something that is not JSON.", nil
	end

	if not data.valid then
		return false, tostring(data.message or "That key is not valid."), nil
	end

	pendingScript = type(data.script) == "string" and data.script or nil
	return true, tostring(data.message or "Key accepted."), nil
end

-- ==========================================================================
-- Launch
-- ==========================================================================

local previous = rawget(getfenv(), "__BBCHUB_UI")
if type(previous) == "table" and type(previous.Destroy) == "function" then
	pcall(previous.Destroy)
end

local ui = createUI({
	Theme = CONFIG.Theme,
	Language = CONFIG.Language,
	Discord = CONFIG.Discord,
	Providers = CONFIG.Providers,
	ProviderConfig = {
		Name = game.Name,
		Supported = true,
		PremiumOnly = false,
		MinimumLength = CONFIG.MinimumLength,
		ValidateKey = validateKey,
	},
	Copy = copyToClipboard,
	OnSuccess = function(key)
		if pendingScript then
			local fn, err = loadstring(pendingScript)
			pendingScript = nil
			if fn then
				local ok, runErr = pcall(fn)
				if not ok then
					notify("Script error: " .. tostring(runErr), true)
				end
			else
				notify("Script would not compile: " .. tostring(err), true)
			end
		else
			notify("Key accepted.")
		end
	end,
})

if CONFIG.Language then
	pcall(function()
		ui.Localization:SetLanguage(CONFIG.Language)
	end)
end

rawset(getfenv(), "__BBCHUB_UI", ui)

return ui
