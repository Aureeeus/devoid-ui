--!strict

local testCount = 0
local passCount = 0
local failCount = 0

local function describe(suiteName: string, suiteFn: () -> ())
	print(string.format("\n=== %s ===", suiteName))
	suiteFn()
end

local function test(testName: string, testFn: () -> ())
	testCount += 1
	local success, err = pcall(testFn)
	if success then
		passCount += 1
		print(string.format("  [PASS] %s", testName))
	else
		failCount += 1
		print(string.format("  [FAIL] %s: %s", testName, tostring(err)))
	end
end

local function assertEqual<T>(actual: T, expected: T, message: string?)
	if actual ~= expected then
		error(string.format("%s (expected '%s', got '%s')", message or "Assertion failed", tostring(expected), tostring(actual)), 2)
	end
end

local function assertAlmostEqual(actual: number, expected: number, epsilon: number?, message: string?)
	local eps = epsilon or 0.001
	if math.abs(actual - expected) > eps then
		error(string.format("%s (expected '%s' [+/-%s], got '%s')", message or "Float assertion failed", tostring(expected), tostring(eps), tostring(actual)), 2)
	end
end

local function assertTrue(condition: boolean, message: string?)
	if not condition then
		error(message or "Expected true, got false", 2)
	end
end

local function assertFalse(condition: boolean, message: string?)
	if condition then
		error(message or "Expected false, got true", 2)
	end
end

local function assertNil(value: any, message: string?)
	if value ~= nil then
		error(string.format("%s (expected nil, got '%s')", message or "Expected nil", tostring(value)), 2)
	end
end

-- Build isolated Roblox + SUNC virtual environment for the bundled DevoidUI contract test.
local env = setmetatable({}, { __index = getfenv() })
local virtualFiles: { [string]: string } = {}
local virtualFolders: { [string]: boolean } = {}
local activeSignals: { { Connected: boolean } } = {}
local clonerefCallCount = 0
local httpRequestCount = 0
local customAssetCalls = 0
local validPngBytes = "\137PNG\r\n\26\nMOCK_PNG_DATA"

local function makeSignal()
	local listeners = {}
	return {
		Connect = function(_, fn)
			local conn = { Connected = true, fn = fn }
			table.insert(activeSignals, conn)
			table.insert(listeners, conn)
			return {
				Connected = true,
				Disconnect = function(self)
					self.Connected = false
					conn.Connected = false
				end,
			}
		end,
		Fire = function(_, ...)
			for _, conn in listeners do
				if conn.Connected then
					conn.fn(...)
				end
			end
		end,
	}
end

local function makeMockInstance(className: string)
	local instanceSignals = {}
	local propertySignals: { [string]: any } = {}
	local instance: any
	instance = setmetatable({
		ClassName = className,
		Name = className,
		_parent = nil :: any,
		_text = "",
		Visible = true,
		Enabled = true,
		TextBounds = { X = 0, Y = 0 },
		AbsolutePosition = { X = 0, Y = 0 },
		_absoluteSize = if className == "ScreenGui" then { X = 1920, Y = 1080 } else { X = 200, Y = 32 },
		CanvasPosition = { X = 0, Y = 0 },
		AbsoluteContentSize = { X = 0, Y = 0 },
		Destroyed = false,
		_children = {},
	}, {
		__index = function(tbl, key)
			if key == "Parent" then
				return tbl._parent
			elseif key == "Text" then
				return tbl._text
			elseif key == "AbsoluteSize" then
				return tbl._absoluteSize
			end
			return rawget(tbl, key)
		end,
		__newindex = function(tbl, key, val)
			if key == "Parent" then
				if tbl._parent and tbl._parent._children then
					tbl._parent._children[tbl] = nil
				end
				tbl._parent = val
				if val and val._children then
					val._children[tbl] = true
				end
				return
			elseif key == "Text" then
				local prevText = tbl._text
				tbl._text = val
				local textSignal = propertySignals.Text
				if prevText ~= val and textSignal ~= nil then
					textSignal:Fire()
				end
				return
			elseif key == "AbsoluteSize" then
				tbl._absoluteSize = val
				local sizeSignal = propertySignals.AbsoluteSize
				if sizeSignal ~= nil then
					sizeSignal:Fire()
				end
				return
			end
			rawset(tbl, key, val)
			local propSignal = propertySignals[key]
			if propSignal ~= nil then
				propSignal:Fire()
			end
		end,
	})

	local function makeOwnedSignal()
		local sig = makeSignal()
		local rawConnect = sig.Connect
		sig.Connect = function(self, fn)
			local conn = rawConnect(self, fn)
			table.insert(instanceSignals, conn)
			return conn
		end
		return sig
	end

	instance.InputBegan = makeOwnedSignal()
	instance.InputChanged = makeOwnedSignal()
	instance.InputEnded = makeOwnedSignal()
	instance.MouseEnter = makeOwnedSignal()
	instance.MouseLeave = makeOwnedSignal()
	instance.MouseButton1Click = makeOwnedSignal()
	instance.MouseButton1Down = makeOwnedSignal()
	instance.MouseButton1Up = makeOwnedSignal()
	instance.MouseButton2Click = makeOwnedSignal()
	instance.Focused = makeOwnedSignal()
	instance.FocusLost = makeOwnedSignal()
	function instance:GetPropertyChangedSignal(propertyName: string?)
		local key = propertyName or ""
		local sig = propertySignals[key]
		if sig == nil then
			sig = makeOwnedSignal()
			propertySignals[key] = sig
		end
		return sig
	end
	function instance:IsDescendantOf(_)
		return self._parent ~= nil and not self.Destroyed
	end
	function instance:GetDescendants()
		local descendants = {}
		local function collect(node)
			for child in node._children do
				table.insert(descendants, child)
				collect(child)
			end
		end
		collect(self)
		return descendants
	end
	function instance:CaptureFocus() end
	function instance:Destroy()
		if self.Destroyed then
			return
		end
		self.Destroyed = true
		for child in table.clone(self._children) do
			child:Destroy()
		end
		for _, conn in instanceSignals do
			conn:Disconnect()
		end
		self.Parent = nil
	end
	return instance
end

local hiddenGuiRoot = makeMockInstance("Folder")
hiddenGuiRoot.Name = "HiddenGui"

local Color3Mock = {}
Color3Mock.__index = Color3Mock
function Color3Mock.new(r: number?, g: number?, b: number?)
	return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, Color3Mock)
end
function Color3Mock.fromRGB(r: number, g: number, b: number)
	return Color3Mock.new(r / 255, g / 255, b / 255)
end
function Color3Mock.fromHSV(h: number, s: number, v: number)
	local i = math.floor(h * 6)
	local f = h * 6 - i
	local p = v * (1 - s)
	local q = v * (1 - f * s)
	local t = v * (1 - (1 - f) * s)
	local sector = i % 6
	if sector == 0 then
		return Color3Mock.new(v, t, p)
	elseif sector == 1 then
		return Color3Mock.new(q, v, p)
	elseif sector == 2 then
		return Color3Mock.new(p, v, t)
	elseif sector == 3 then
		return Color3Mock.new(p, q, v)
	elseif sector == 4 then
		return Color3Mock.new(t, p, v)
	end
	return Color3Mock.new(v, p, q)
end
function Color3Mock.toHSV(c: any)
	local maxVal = math.max(c.R, c.G, c.B)
	local minVal = math.min(c.R, c.G, c.B)
	local delta = maxVal - minVal
	local h = 0
	if delta > 0 then
		if maxVal == c.R then
			h = ((c.G - c.B) / delta) % 6
		elseif maxVal == c.G then
			h = (c.B - c.R) / delta + 2
		else
			h = (c.R - c.G) / delta + 4
		end
		h /= 6
	end
	local s = if maxVal == 0 then 0 else delta / maxVal
	return h, s, maxVal
end
function Color3Mock:Lerp(other: any, alpha: number)
	return Color3Mock.new(
		self.R + (other.R - self.R) * alpha,
		self.G + (other.G - self.G) * alpha,
		self.B + (other.B - self.B) * alpha
	)
end

env.Color3 = Color3Mock
env.Vector2 = {
	zero = { X = 0, Y = 0 },
	new = function(x, y) return { X = x or 0, Y = y or 0 } end,
}
env.UDim = { new = function(s, o) return { Scale = s or 0, Offset = o or 0 } end }
env.UDim2 = {
	new = function(xs, xo, ys, yo) return { X = { Scale = xs or 0, Offset = xo or 0 }, Y = { Scale = ys or 0, Offset = yo or 0 } } end,
	fromOffset = function(x, y) return { X = { Scale = 0, Offset = x or 0 }, Y = { Scale = 0, Offset = y or 0 } } end,
	fromScale = function(x, y) return { X = { Scale = x or 0, Offset = 0 }, Y = { Scale = y or 0, Offset = 0 } } end,
}
env.TweenInfo = { new = function(...) return {} end }
env.NumberSequence = { new = function(v) return v end }
env.NumberSequenceKeypoint = { new = function(t, v) return { Time = t, Value = v } end }
env.ColorSequence = { new = function(v) return v end }
env.ColorSequenceKeypoint = { new = function(t, v) return { Time = t, Value = v } end }
local FontMock = {}
FontMock.__index = FontMock
local fontCache: { [any]: any } = {}
env.Font = {
	fromEnum = function(e)
		if not fontCache[e] then
			fontCache[e] = setmetatable({ Enum = e }, FontMock)
		end
		return fontCache[e]
	end,
	new = function(family, weight, style)
		return setmetatable({ Family = family, Weight = weight, Style = style }, FontMock)
	end,
}
local enumCache: { [string]: { [string]: any } } = {}
env.Enum = setmetatable({}, {
	__index = function(_, groupName)
		if not enumCache[groupName] then
			local items: { [string]: any } = {}
			enumCache[groupName] = setmetatable({}, {
				__index = function(_, itemName)
					if not items[itemName] then
						items[itemName] = { Name = itemName, EnumType = groupName }
					end
					return items[itemName]
				end,
			})
		end
		return enumCache[groupName]
	end,
})
env.typeof = function(v)
	if type(v) == "table" and getmetatable(v) == Color3Mock then
		return "Color3"
	end
	if type(v) == "table" and getmetatable(v) == FontMock then
		return "Font"
	end
	if type(v) == "table" and v.EnumType ~= nil then
		return "EnumItem"
	end
	return type(v)
end
env.Instance = { new = function(className) return makeMockInstance(className) end }
local taskDelayCalls = 0
local taskCancelCalls = 0
env.task = {
	spawn = function(fnOrThread, ...)
		if type(fnOrThread) == "thread" then
			local ok, err = coroutine.resume(fnOrThread, ...)
			if not ok then
				error(err, 0)
			end
			return fnOrThread
		end
		return fnOrThread(...)
	end,
	delay = function(_, fn)
		taskDelayCalls += 1
		return { id = taskDelayCalls, fn = fn }
	end,
	cancel = function(_)
		taskCancelCalls += 1
	end,
}

local function encodeJsonValue(val: any): string
	local t = type(val)
	if t == "nil" then
		return "null"
	elseif t == "boolean" then
		return if val then "true" else "false"
	elseif t == "number" then
		return tostring(val)
	elseif t == "string" then
		return string.format("%q", val)
	elseif t == "table" then
		local isArray = #val > 0
		if isArray then
			local items = {}
			for _, item in val do
				table.insert(items, encodeJsonValue(item))
			end
			return "[" .. table.concat(items, ",") .. "]"
		else
			local pairsList = {}
			for k, v in val do
				table.insert(pairsList, string.format("%q:%s", tostring(k), encodeJsonValue(v)))
			end
			return "{" .. table.concat(pairsList, ",") .. "}"
		end
	end
	return "null"
end

-- Minimal deterministic JSON parser for round-trip config verification in standalone luau.exe.
local function parseJson(str: string): any
	local pos = 1
	local function skipWs()
		while pos <= #str do
			local ch = string.sub(str, pos, pos)
			if ch == " " or ch == "\n" or ch == "\r" or ch == "\t" then
				pos += 1
			else
				break
			end
		end
	end
	local parseVal: () -> any
	local function parseStr(): string
		pos += 1
		local start = pos
		while pos <= #str do
			local ch = string.sub(str, pos, pos)
			if ch == "\\" then
				pos += 2
			elseif ch == '"' then
				local s = string.sub(str, start, pos - 1)
				pos += 1
				return s
			else
				pos += 1
			end
		end
		error("Unterminated string")
	end
	parseVal = function(): any
		skipWs()
		local ch = string.sub(str, pos, pos)
		if ch == '"' then
			return parseStr()
		elseif ch == "{" then
			pos += 1
			local obj = {}
			skipWs()
			if string.sub(str, pos, pos) == "}" then
				pos += 1
				return obj
			end
			while true do
				skipWs()
				local key = parseStr()
				skipWs()
				pos += 1 -- ':'
				obj[key] = parseVal()
				skipWs()
				local sep = string.sub(str, pos, pos)
				pos += 1
				if sep == "}" then
					break
				end
			end
			return obj
		elseif ch == "[" then
			pos += 1
			local arr = {}
			skipWs()
			if string.sub(str, pos, pos) == "]" then
				pos += 1
				return arr
			end
			while true do
				table.insert(arr, parseVal())
				skipWs()
				local sep = string.sub(str, pos, pos)
				pos += 1
				if sep == "]" then
					break
				end
			end
			return arr
		elseif string.sub(str, pos, pos + 3) == "true" then
			pos += 4
			return true
		elseif string.sub(str, pos, pos + 4) == "false" then
			pos += 5
			return false
		elseif string.sub(str, pos, pos + 3) == "null" then
			pos += 4
			return nil
		else
			local numStr = string.match(str, "^%-?%d+%.?%d*", pos)
			if not numStr then
				error("Unexpected token at " .. tostring(pos))
			end
			pos += #numStr
			return tonumber(numStr)
		end
	end
	return parseVal()
end

local guidCounter = 0
local mockPlayers: { { Name: string } } = {
	{ Name = "TestUser" },
	{ Name = "ZetaPlayer" },
	{ Name = "AlphaPlayer" },
}
local mockTeams: { { Name: string } } = {
	{ Name = "Blue" },
	{ Name = "Red" },
}
local tweenCreateCount = 0
local tweenCancelCount = 0
local serviceInstances: { [string]: any } = {
	Players = {
		LocalPlayer = mockPlayers[1],
		GetPlayers = function()
			return mockPlayers
		end,
		PlayerAdded = makeSignal(),
		PlayerRemoving = makeSignal(),
	},
	Teams = {
		GetTeams = function()
			return mockTeams
		end,
		ChildAdded = makeSignal(),
		ChildRemoved = makeSignal(),
	},
	UserInputService = {
		MouseIconEnabled = true,
		InputBegan = makeSignal(),
		InputChanged = makeSignal(),
		InputEnded = makeSignal(),
		IsKeyDown = function() return false end,
		GetMouseLocation = function() return { X = 0, Y = 0 } end,
	},
	GuiService = {
		GetGuiInset = function()
			return { X = 0, Y = 58 }, { X = 0, Y = 0 }
		end,
	},
	TweenService = {
		Create = function(_, target, _, props)
			tweenCreateCount += 1
			local completed = makeSignal()
			return {
				Completed = completed,
				Cancel = function()
					tweenCancelCount += 1
				end,
				Play = function()
					for k, v in props do
						target[k] = v
					end
					completed:Fire(env.Enum.PlaybackState.Completed)
				end,
			}
		end,
	},
	HttpService = {
		GenerateGUID = function()
			guidCounter += 1
			return "GUID-" .. tostring(guidCounter)
		end,
		JSONEncode = function(_, tbl) return encodeJsonValue(tbl) end,
		JSONDecode = function(_, raw) return parseJson(raw) end,
	},
	RunService = {
		RenderStepped = makeSignal(),
		Heartbeat = makeSignal(),
	},
	TextService = {},
	CoreGui = makeMockInstance("CoreGui"),
	Lighting = makeMockInstance("Lighting"),
}

env.game = {
	GetService = function(_, name)
		return serviceInstances[name]
	end,
}
env.cloneref = function(inst)
	clonerefCallCount += 1
	return inst
end
env.gethui = function()
	return hiddenGuiRoot
end
local customAssetOverride: ((path: string) -> string)? = nil
env.getcustomasset = function(path)
	customAssetCalls += 1
	if customAssetOverride then
		return customAssetOverride(path)
	end
	return "rbxasset://custom/" .. path
end
env.request = function(opts)
	httpRequestCount += 1
	if string.find(opts.Url, "broken", 1, true) then
		return { Success = false, StatusCode = 404, Body = "<html>Not Found</html>" }
	end
	if string.find(opts.Url, "notpng", 1, true) then
		return { Success = true, StatusCode = 200, Body = "<html>Not PNG</html>" }
	end
	return { Success = true, StatusCode = 200, Body = validPngBytes }
end
env.isfolder = function(path) return virtualFolders[path] == true end
env.makefolder = function(path) virtualFolders[path] = true end
env.isfile = function(path) return virtualFiles[path] ~= nil end
env.readfile = function(path) return virtualFiles[path] end
env.writefile = function(path, contents) virtualFiles[path] = contents end
env.delfile = function(path) virtualFiles[path] = nil end
env.listfiles = function(folderPath)
	local prefix = folderPath .. "/"
	local out = {}
	for path in virtualFiles do
		if string.sub(path, 1, #prefix) == prefix then
			table.insert(out, path)
		end
	end
	return out
end

local mockGlobalEnv: { [string]: any } = {}
env.getgenv = function()
	return mockGlobalEnv
end
local lastClipboardText = ""
env.setclipboard = function(text)
	lastClipboardText = tostring(text)
end

local TEST_B64_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local TEST_B64_LOOKUP = table.create(256, -1)
for idx = 1, #TEST_B64_ALPHABET do
	TEST_B64_LOOKUP[string.byte(TEST_B64_ALPHABET, idx)] = idx - 1
end

local function mockBase64Decode(encoded: string): string
	local len = #encoded
	if len == 0 or len % 4 ~= 0 then
		return ""
	end
	local padding = 0
	if string.byte(encoded, len) == 61 then
		padding = 1
		if string.byte(encoded, len - 1) == 61 then
			padding = 2
		end
	end
	local outLen = (len // 4) * 3 - padding
	if outLen <= 0 then
		return ""
	end
	local out = buffer.create(outLen)
	local w = 0
	for r = 1, len, 4 do
		local v1 = TEST_B64_LOOKUP[string.byte(encoded, r) or 0] or -1
		local v2 = TEST_B64_LOOKUP[string.byte(encoded, r + 1) or 0] or -1
		local c3 = string.byte(encoded, r + 2)
		local c4 = string.byte(encoded, r + 3)
		local v3 = if c3 == 61 then -1 else (TEST_B64_LOOKUP[c3 or 0] or -1)
		local v4 = if c4 == 61 then -1 else (TEST_B64_LOOKUP[c4 or 0] or -1)
		buffer.writeu8(out, w, bit32.bor(bit32.lshift(v1, 2), bit32.rshift(v2, 4)))
		w += 1
		if v3 >= 0 and w < outLen then
			buffer.writeu8(out, w, bit32.band(bit32.bor(bit32.lshift(v2, 4), bit32.rshift(v3, 2)), 255))
			w += 1
		end
		if v4 >= 0 and w < outLen then
			buffer.writeu8(out, w, bit32.band(bit32.bor(bit32.lshift(v3, 6), v4), 255))
			w += 1
		end
	end
	return buffer.tostring(out)
end

env.crypt = {
	base64decode = mockBase64Decode,
}

local loadDevoidBundle = require("./harness/DevoidUITestBundle")
local loadSaveManagerBundle = require("./harness/SaveManagerTestBundle")
local loadThemeManagerBundle = require("./harness/ThemeManagerTestBundle")
local Library = loadDevoidBundle(env)

describe("Bundled DevoidUI & SUNC Adapter Invariants", function()
	test("wraps core services via cloneref and isolates ScreenGui in gethui", function()
		assertTrue(clonerefCallCount >= 4, "Expected core Roblox services to be wrapped via cloneref")

		local window = Library:CreateWindow({
			Title = "Devoid",
			Subtitle = "1.0.0",
			Center = true,
		})
		assertTrue(window ~= nil, "Window creation returned nil")
		assertEqual(window.MainFrame.Parent.Parent, hiddenGuiRoot, "ScreenGui was not parented to gethui()")
	end)

	test("registers Linoria-compatible controls in Toggles and Options and persists configs", function()
		local window = Library.ActiveWindow
		local workspaceSection = window:AddSection("Workspace")
		local generalTab = workspaceSection:AddTab("General", "G")
		local leftGroup = generalTab:AddLeftGroupbox("Behavior")
		assertEqual(leftGroup.Title, "behavior", "Expected lowercase groupbox title")
		assertAlmostEqual(generalTab.LeftColumn.Size.X.Scale, 1, 0.001, "Single-column LeftGroupbox should expand to full width")
		assertEqual(generalTab.LeftColumn.Size.X.Offset, -2, "Single-column LeftGroupbox should keep 1px border clearance")
		assertFalse(generalTab.RightColumn.Visible, "Unused RightColumn should be hidden")

		local rightGroup = generalTab:AddRightGroupbox("Extra")
		assertTrue(rightGroup ~= nil, "RightGroupbox creation failed")
		assertEqual(rightGroup.Title, "extra", "Expected lowercase right groupbox title")
		assertAlmostEqual(generalTab.LeftColumn.Size.X.Scale, 0.5, 0.001, "Two-column LeftGroupbox should split to 0.5")
		assertEqual(generalTab.LeftColumn.Size.X.Offset, -7, "LeftColumn width offset mismatch")
		assertEqual(generalTab.RightColumn.Size.X.Offset, -7, "RightColumn width offset mismatch")
		assertEqual(generalTab.RightColumn.AnchorPoint.X, 1, "RightColumn should anchor to right edge")
		assertTrue(generalTab.RightColumn.Visible, "RightColumn should be visible once populated")

		local callbackFired = 0
		local toggle = leftGroup:AddToggle("AutoSync", {
			Text = "Auto Sync",
			Default = false,
			Callback = function()
				callbackFired += 1
			end,
		})
		local keyFireCount = 0
		toggle:AddKeyPicker("AutoSyncKey", {
			Default = "F",
			Mode = "Toggle",
			SyncToggleState = true,
			Callback = function()
				keyFireCount += 1
			end,
		})
		toggle:AddColorPicker("AccentTint", { Default = Color3Mock.fromRGB(43, 149, 255) })

		local slider = leftGroup:AddSlider("SmoothFactor", {
			Text = "Smoothing",
			Default = 0.25,
			Min = 0,
			Max = 1,
			Rounding = 2,
		})
		assertEqual(slider.DisplayLabel.Text, "0.25/1", "Expected Linoria val/max slider display text")

		local hideMaxSlider = rightGroup:AddSlider("CompactRate", {
			Text = "Rate",
			Default = 50,
			Min = 0,
			Max = 100,
			Compact = true,
			HideMax = true,
			Suffix = "%",
		})
		assertEqual(hideMaxSlider.DisplayLabel.Text, "rate: 50%", "Expected Compact + HideMax slider display text")

		local compactWithMaxSlider = rightGroup:AddSlider("DistanceLimit", {
			Text = "Range",
			Default = 60,
			Min = 0,
			Max = 100,
			Compact = true,
			Prefix = "~",
			Suffix = "m",
		})
		assertEqual(compactWithMaxSlider.DisplayLabel.Text, "range: ~60m/~100m", "Expected Compact slider with Prefix/Suffix/Max")
		compactWithMaxSlider:SetMax(50)
		assertEqual(compactWithMaxSlider.Value, 50, "Expected SetMax to clamp current slider value")
		assertEqual(compactWithMaxSlider.DisplayLabel.Text, "range: ~50m/~50m", "Expected SetMax to refresh display text")

		local dropdown = leftGroup:AddDropdown("ProfileMode", {
			Text = "Mode",
			Values = { "Balanced", "Crisp", "Silent" },
			Default = "Balanced",
		})

		local multiDropdown = rightGroup:AddDropdown("ActiveFilters", {
			Text = "Filters",
			Values = { "Alpha", "Beta", "Gamma", "VeryLongFilterOptionOne", "VeryLongFilterOptionTwo" },
			Default = { "Alpha", "Gamma" },
			Multi = true,
		})
		assertTrue(multiDropdown:IsSelected("Alpha"), "Expected Alpha selected from array default")
		assertFalse(multiDropdown:IsSelected("Beta"), "Expected Beta unselected")
		assertEqual(#multiDropdown:GetActiveValues(), 2, "Expected 2 active values in multi dropdown")

		local multiRow: any = nil
		for child in rightGroup.Body._children do
			if child.Name == "Dropdown_ActiveFilters" then
				multiRow = child
				break
			end
		end
		local _, multiInner = (function()
			for outer in multiRow._children do
				if outer.ClassName == "Frame" then
					for inner in outer._children do
						if inner.ClassName == "Frame" then
							return outer, inner
						end
					end
				end
			end
			return nil, nil
		end)()
		local multiValueLabel: any = nil
		for child in multiInner._children do
			if child.ClassName == "TextLabel" and child.Name ~= "DropdownChevron" then
				multiValueLabel = child
				break
			end
		end

		multiDropdown:ToggleValue("Beta")
		assertTrue(multiDropdown:IsSelected("Beta"), "Expected ToggleValue to select Beta")
		assertEqual(multiValueLabel.Text, "alpha, beta, gamma", "3 short items fitting container should show selected names")
		multiDropdown:SetValue({ "Alpha", "Beta", "Gamma", "VeryLongFilterOptionOne", "VeryLongFilterOptionTwo" })
		assertEqual(multiValueLabel.Text, "5 selected", "Overflowing multi selection should collapse to '5 selected'")
		multiDropdown:SetValues({ "Alpha", "Beta" })
		assertFalse(multiDropdown:IsSelected("Gamma"), "Expected SetValues to prune removed key Gamma")
		multiDropdown:Clear()
		assertEqual(#multiDropdown:GetActiveValues(), 0, "Expected Clear() to empty multi selections")
		assertEqual(multiValueLabel.Text, "--", "Empty multi dropdown should display '--'")
		multiDropdown:SetValue({ "Alpha", "Beta" })

		local input = leftGroup:AddInput("SessionTag", {
			Text = "Tag",
			Default = "main",
		})

		-- Verify O(1) centralized keybind dispatch toggles the synced state
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.F,
		}, false)
		assertEqual(keyFireCount, 1, "Keybind dispatch did not fire on bound key")
		assertTrue(toggle.Value, "SyncToggleState did not toggle on key press")
		toggle:SetValue(false)
		callbackFired = 0

		local settingsTab = workspaceSection:AddTab("Settings", "S")
		assertTrue(generalTab.NavButton.Size.Y.Offset >= 80, "Expected enlarged tile height when only 2 tabs exist")
		assertEqual(generalTab.IconImage.Size.X.Offset, 30, "Expected 30px icon size when only 2 tabs exist")
		Library.SaveManager:SetFolder("DevoidTest")
		Library.SaveManager:IgnoreThemeSettings()
		Library.SaveManager:BuildConfigSection(settingsTab)
		Library.ThemeManager:SetFolder("DevoidTest")
		Library.ThemeManager:BuildThemeSection(settingsTab)

		-- Mutate user values
		toggle:SetValue(true)
		slider:SetValue(0.85)
		dropdown:SetValue("Crisp")
		input:SetValue("ranked")
		assertEqual(callbackFired, 1, "Toggle callback should fire once on state change")

		local savedOk, savedName = Library.SaveManager:Save("pro_preset")
		assertTrue(savedOk, tostring(savedName))

		local autoOk = Library.SaveManager:SetAutoload("pro_preset")
		assertTrue(autoOk, "Autoload save failed")

		-- Reset controls to different values before loading
		toggle:SetValue(false)
		slider:SetValue(0.1)
		dropdown:SetValue("Silent")
		multiDropdown:Clear()
		input:SetValue("temp")

		local loadedOk, loadedName = Library.SaveManager:LoadAutoloadConfig()
		assertTrue(loadedOk, tostring(loadedName))
		assertEqual(loadedName, "pro_preset", "Loaded wrong autoload preset")
		assertTrue(Library.Toggles.AutoSync.Value, "Toggle value failed to restore")
		assertAlmostEqual(Library.Options.SmoothFactor.Value, 0.85, 0.001, "Slider value failed to restore")
		assertEqual(Library.Options.ProfileMode.Value, "Crisp", "Dropdown value failed to restore")
		assertTrue(Library.Options.ActiveFilters:IsSelected("Alpha"), "Multi dropdown Alpha failed to restore")
		assertTrue(Library.Options.ActiveFilters:IsSelected("Beta"), "Multi dropdown Beta failed to restore")
		assertEqual(Library.Options.SessionTag.Value, "ranked", "Input value failed to restore")
	end)

	test("uses 'default' theme with pure black BorderOuter and switches custom registered presets with WCAG contrast", function()
		assertEqual(Library.Theme.CurrentPresetName, "default", "Default preset should be 'default'")
		assertAlmostEqual(Library.Theme.Current.BgCanvas.R, 14 / 255, 0.01, "Default BgCanvas R mismatch")
		assertAlmostEqual(Library.Theme.Current.BgSurface.R, 20 / 255, 0.01, "Default BgSurface R mismatch")
		assertAlmostEqual(Library.Theme.Current.BgElevated.R, 28 / 255, 0.01, "Default BgElevated R mismatch")
		assertAlmostEqual(Library.Theme.Current.AccentPrimary.R, 214 / 255, 0.01, "Default Accent R mismatch")
		assertAlmostEqual(Library.Theme.Current.AccentPrimary.G, 86 / 255, 0.01, "Default Accent G mismatch")
		assertAlmostEqual(Library.Theme.Current.AccentPrimary.B, 109 / 255, 0.01, "Default Accent B mismatch")
		local presetNames = Library.ThemeManager:GetPresetNames()
		assertEqual(#presetNames, 1, "Only 'default' built-in preset should exist")
		assertEqual(presetNames[1], "default", "Built-in preset should be named 'default'")
		local borderOuter = Library.Theme.getColor("BorderOuter")
		assertTrue(borderOuter.R == 0 and borderOuter.G == 0 and borderOuter.B == 0, "Dark theme BorderOuter should be pure black")

		for _, removedName in {
			"linoria ars",
			"linoria classic",
			"devoid horizon",
			"midnight azure",
			"crimson slate",
			"oled monolith",
			"tokyo night",
			"catppuccin mocha",
			"dracula",
			"gruvbox dark",
			"nord",
			"one dark pro",
			"Obsidian Glass",
			"Obsidian Indigo",
			"Singularity Violet",
			"Tactical Carbon",
		} do
			assertFalse(Library.ThemeManager:ApplyPreset(removedName), "Removed preset should return false: " .. removedName)
		end

		local function linearize(channel: number): number
			if channel <= 0.04045 then
				return channel / 12.92
			end
			return ((channel + 0.055) / 1.055) ^ 2.4
		end
		local function relativeLuminance(color: any): number
			return 0.2126 * linearize(color.R) + 0.7152 * linearize(color.G) + 0.0722 * linearize(color.B)
		end
		local function contrastRatio(foreground: any, background: any): number
			local lumA = relativeLuminance(foreground)
			local lumB = relativeLuminance(background)
			return (math.max(lumA, lumB) + 0.05) / (math.min(lumA, lumB) + 0.05)
		end

		assertTrue(Library:RegisterThemePreset("Tokyo Night", {
			BgCanvas = Color3Mock.fromRGB(22, 22, 30),
			BgSidebar = Color3Mock.fromRGB(26, 27, 38),
			BgSurface = Color3Mock.fromRGB(31, 35, 53),
			BgElevated = Color3Mock.fromRGB(41, 46, 66),
			BgHover = Color3Mock.fromRGB(52, 59, 88),
			BorderSubtle = Color3Mock.fromRGB(54, 61, 89),
			BorderStrong = Color3Mock.fromRGB(84, 92, 126),
			TextPrimary = Color3Mock.fromRGB(192, 202, 245),
			TextSecondary = Color3Mock.fromRGB(154, 165, 206),
			TextMuted = Color3Mock.fromRGB(130, 139, 184),
			TextOnAccent = Color3Mock.fromRGB(22, 22, 30),
			AccentPrimary = Color3Mock.fromRGB(122, 162, 247),
			AccentHover = Color3Mock.fromRGB(148, 184, 255),
			StatusSuccess = Color3Mock.fromRGB(158, 206, 106),
			StatusWarning = Color3Mock.fromRGB(224, 175, 104),
			StatusDanger = Color3Mock.fromRGB(247, 118, 142),
		}), "Expected RegisterThemePreset('Tokyo Night') to succeed")
		assertTrue(Library:RegisterThemePreset("Nord", {
			BgCanvas = Color3Mock.fromRGB(34, 39, 49),
			BgSidebar = Color3Mock.fromRGB(40, 46, 58),
			BgSurface = Color3Mock.fromRGB(46, 52, 64),
			BgElevated = Color3Mock.fromRGB(59, 66, 82),
			BgHover = Color3Mock.fromRGB(67, 76, 94),
			BorderSubtle = Color3Mock.fromRGB(76, 86, 106),
			BorderStrong = Color3Mock.fromRGB(103, 117, 144),
			TextPrimary = Color3Mock.fromRGB(236, 239, 244),
			TextSecondary = Color3Mock.fromRGB(194, 204, 220),
			TextMuted = Color3Mock.fromRGB(150, 165, 190),
			TextOnAccent = Color3Mock.fromRGB(34, 39, 49),
			AccentPrimary = Color3Mock.fromRGB(136, 192, 208),
			AccentHover = Color3Mock.fromRGB(163, 211, 224),
			StatusSuccess = Color3Mock.fromRGB(163, 190, 140),
			StatusWarning = Color3Mock.fromRGB(235, 203, 139),
			StatusDanger = Color3Mock.fromRGB(191, 97, 106),
		}), "Expected RegisterThemePreset('Nord') to succeed")
		assertTrue(Library:RegisterThemePreset("Gruvbox Dark", {
			BgCanvas = Color3Mock.fromRGB(29, 32, 33),
			BgSidebar = Color3Mock.fromRGB(36, 35, 34),
			BgSurface = Color3Mock.fromRGB(40, 40, 40),
			BgElevated = Color3Mock.fromRGB(60, 56, 54),
			BgHover = Color3Mock.fromRGB(80, 73, 69),
			BorderSubtle = Color3Mock.fromRGB(80, 73, 69),
			BorderStrong = Color3Mock.fromRGB(124, 111, 100),
			TextPrimary = Color3Mock.fromRGB(235, 219, 178),
			TextSecondary = Color3Mock.fromRGB(189, 174, 147),
			TextMuted = Color3Mock.fromRGB(168, 153, 132),
			TextOnAccent = Color3Mock.fromRGB(29, 32, 33),
			AccentPrimary = Color3Mock.fromRGB(254, 128, 25),
			AccentHover = Color3Mock.fromRGB(255, 158, 66),
			StatusSuccess = Color3Mock.fromRGB(184, 187, 38),
			StatusWarning = Color3Mock.fromRGB(250, 189, 47),
			StatusDanger = Color3Mock.fromRGB(251, 73, 52),
		}), "Expected RegisterThemePreset('Gruvbox Dark') to succeed")
		Library.Options.DevoidThemePreset:SetValues(Library.ThemeManager:GetPresetNames())

		local presetDropdownChanges = 0
		Library.Options.DevoidThemePreset:OnChanged(function()
			presetDropdownChanges += 1
		end)

		local ok = Library.ThemeManager:ApplyPreset("  Tokyo Night  ")
		assertTrue(ok, "Tokyo Night preset failed to apply with surrounding whitespace")
		assertEqual(Library.Theme.CurrentPresetName, "tokyo night", "CurrentPresetName mismatch")
		assertEqual(Library.Options.DevoidThemePreset.Value, "tokyo night", "ApplyPreset should sync DevoidThemePreset dropdown")
		assertEqual(presetDropdownChanges, 0, "ApplyPreset should sync DevoidThemePreset silently")
		assertAlmostEqual(Library.Theme.Current.BgCanvas.R, 22 / 255, 0.01, "Tokyo Night BgCanvas R mismatch")
		assertAlmostEqual(Library.Theme.Current.AccentPrimary.R, 122 / 255, 0.01, "Tokyo Night Accent R mismatch")
		assertAlmostEqual(Library.Theme.Current.AccentPrimary.G, 162 / 255, 0.01, "Tokyo Night Accent G mismatch")
		assertAlmostEqual(Library.Theme.Current.AccentPrimary.B, 247 / 255, 0.01, "Tokyo Night Accent B mismatch")
		assertAlmostEqual(Library.Options.DevoidAccentColor.Value.B, 247 / 255, 0.01, "DevoidAccentColor picker failed to sync")

		-- Verify Theme.register merges per-property bindings without clobbering existing properties
		local probeFrame = makeMockInstance("Frame")
		Library.Theme.register(probeFrame, { BackgroundColor3 = "BgSurface" })
		Library.Theme.register(probeFrame, { BorderColor3 = "BorderOuter" })
		assertEqual(probeFrame.BackgroundColor3.R, Library.Theme.Current.BgSurface.R, "First property binding dropped on merge")
		assertEqual(probeFrame.BorderColor3.B, Library.Theme.getColor("BorderOuter").B, "Merged property binding mismatch")

		-- Verify custom registered presets satisfy WCAG contrast, monotonic elevation, and distinct BorderSubtle
		for _, presetName in { "Tokyo Night", "Gruvbox Dark", "Nord" } do
			assertTrue(Library.ThemeManager:ApplyPreset(presetName), "VS Code preset failed to apply: " .. presetName)
			local t = Library.Theme.Current
			assertTrue(contrastRatio(t.TextPrimary, t.BgSurface) >= 7.0, presetName .. " TextPrimary/BgSurface < 7:1")
			assertTrue(contrastRatio(t.TextSecondary, t.BgSurface) >= 6.0, presetName .. " TextSecondary/BgSurface < 6:1")
			assertTrue(contrastRatio(t.TextMuted, t.BgSurface) >= 4.5, presetName .. " TextMuted/BgSurface < 4.5:1")
			assertTrue(contrastRatio(t.TextOnAccent, t.AccentPrimary) >= 4.5, presetName .. " TextOnAccent/AccentPrimary < 4.5:1")
			assertTrue(relativeLuminance(t.BgCanvas) < relativeLuminance(t.BgSidebar), presetName .. " BgCanvas >= BgSidebar")
			assertTrue(relativeLuminance(t.BgSidebar) < relativeLuminance(t.BgSurface), presetName .. " BgSidebar >= BgSurface")
			assertTrue(relativeLuminance(t.BgSurface) < relativeLuminance(t.BgElevated), presetName .. " BgSurface >= BgElevated")
			assertTrue(relativeLuminance(t.BgElevated) < relativeLuminance(t.BgHover), presetName .. " BgElevated >= BgHover")
			assertFalse(
				t.BorderSubtle.R == t.BgElevated.R and t.BorderSubtle.G == t.BgElevated.G and t.BorderSubtle.B == t.BgElevated.B,
				presetName .. " BorderSubtle must not equal BgElevated"
			)
		end

		-- Verify existing Groupbox 3-sided outer border adopts BorderOuter instead of remaining hardcoded #000000 on Nord
		assertTrue(Library.ThemeManager:ApplyPreset("Nord"), "Expected Nord preset to apply")
		local settingsTabObj = Library.ActiveWindow.Tabs[2]
		local sampleGroupboxOuter: any = nil
		for child in settingsTabObj.LeftColumn._children do
			if string.sub(child.Name, 1, 9) == "Groupbox_" then
				sampleGroupboxOuter = child
				break
			end
		end

		-- Verify Groupbox Header typography, 3-sided borders & dynamic AccentPrimary HeaderRule across presets and custom accent edits
		local boxInner: any = nil
		for child in sampleGroupboxOuter._children do
			if child.Name == "BoxInner" then
				boxInner = child
				break
			end
		end
		local outerBorderLeft: any = nil
		for child in boxInner._children do
			if child.Name == "OuterBorderLeft" then
				outerBorderLeft = child
				break
			end
		end
		assertTrue(outerBorderLeft ~= nil and outerBorderLeft.BackgroundColor3.B > 0.05, "Groupbox OuterBorderLeft should adopt Nord BorderOuter, not pure black")
		local gbHeader: any = nil
		for child in boxInner._children do
			if child.Name == "Header" then
				gbHeader = child
				break
			end
		end
		local gbHeaderTitle: any = nil
		local gbHeaderRule: any = nil
		local gbHeaderRuleRight: any = nil
		for child in gbHeader._children do
			if child.Name == "HeaderTitle" then
				gbHeaderTitle = child
			elseif child.Name == "HeaderRule" then
				gbHeaderRule = child
			elseif child.Name == "HeaderRuleRight" then
				gbHeaderRuleRight = child
			end
		end
		assertTrue(gbHeaderTitle ~= nil and gbHeaderRule ~= nil and gbHeaderRuleRight ~= nil, "Expected HeaderTitle, HeaderRule, and HeaderRuleRight inside Groupbox Header")
		assertEqual(gbHeaderRule.Size.X.Offset, 22, "Groupbox HeaderRule should use 22px notched left stub")
		assertEqual(gbHeaderRule.Size.Y.Offset, 2, "Groupbox HeaderRule should be 2px thick")
		assertEqual(gbHeaderRuleRight.Size.Y.Offset, 2, "Groupbox HeaderRuleRight should be 2px thick")
		assertEqual(gbHeader.Position.Y.Offset + gbHeaderRule.Position.Y.Offset, 0, "Groupbox HeaderRule top should align flush with BoxInner Y = 0")
		assertEqual(gbHeader.Position.Y.Offset + gbHeaderRuleRight.Position.Y.Offset, 0, "Groupbox HeaderRuleRight top should align flush with BoxInner Y = 0")
		assertEqual(gbHeaderTitle.Position.X.Offset, 27, "Groupbox HeaderTitle should align at 27px (22px stub + 5px gap)")
		assertEqual(gbHeaderTitle.TextXAlignment, env.Enum.TextXAlignment.Left, "Groupbox HeaderTitle should be left-aligned")
		assertEqual(gbHeaderTitle.TextSize, 14, "Groupbox HeaderTitle should use 14px typographic scale")
		assertEqual(gbHeaderTitle.FontFace, Library.Theme.Fonts.PrimaryBold, "Groupbox HeaderTitle should use PrimaryBold")
		assertEqual(gbHeaderTitle.BackgroundTransparency, 1, "Groupbox HeaderTitle should be transparent to avoid double-alpha on glass")

		-- Verify Groupbox header TextSize strictly outranks child widget label TextSize (12px)
		local generalTabObj = Library.ActiveWindow.Tabs[1]
		local generalBoxOuter: any = nil
		for child in generalTabObj.LeftColumn._children do
			if string.sub(child.Name, 1, 9) == "Groupbox_" then
				generalBoxOuter = child
				break
			end
		end
		local childToggleTextSize: number? = nil
		for child in generalBoxOuter._children do
			if child.Name == "BoxInner" then
				for bChild in child._children do
					if bChild.Name == "Body" then
						for row in bChild._children do
							if string.sub(row.Name, 1, 7) == "Toggle_" then
								for tChild in row._children do
									if tChild.ClassName == "TextLabel" then
										childToggleTextSize = tChild.TextSize
										break
									end
								end
							end
						end
					end
				end
			end
		end
		local windowSpecular: any = nil
		for child in Library.ActiveWindow.MainFrame._children do
			if child.Name == "SpecularTopLine" then
				windowSpecular = child
				break
			end
		end
		assertTrue(windowSpecular ~= nil, "Expected SpecularTopLine on MainWindow")

		assertTrue(childToggleTextSize ~= nil and gbHeaderTitle.TextSize > (childToggleTextSize :: number), "Groupbox header must be larger than child text components")
		assertEqual(gbHeaderRule.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Groupbox HeaderRule should match Nord AccentPrimary")
		assertEqual(gbHeaderRuleRight.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Groupbox HeaderRuleRight should match Nord AccentPrimary")
		assertEqual(windowSpecular.BackgroundColor3, Library.Theme.Current.AccentPrimary, "MainWindow SpecularTopLine should match Nord AccentPrimary")

		for _, rulePreset in { "Tokyo Night", "Gruvbox Dark" } do
			assertTrue(Library.ThemeManager:ApplyPreset(rulePreset), "Failed to apply preset: " .. rulePreset)
			assertEqual(gbHeaderRule.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Groupbox HeaderRule did not update dynamically for " .. rulePreset)
			assertEqual(gbHeaderRuleRight.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Groupbox HeaderRuleRight did not update dynamically for " .. rulePreset)
			assertEqual(windowSpecular.BackgroundColor3, Library.Theme.Current.AccentPrimary, "MainWindow SpecularTopLine did not update dynamically for " .. rulePreset)
		end

		local customAccent = Color3Mock.fromRGB(92, 214, 184)
		Library.Options.DevoidAccentColor:SetValueRGB(customAccent, 0)
		assertAlmostEqual(gbHeaderRule.BackgroundColor3.R, customAccent.R, 0.005, "Groupbox HeaderRule R should follow DevoidAccentColor")
		assertAlmostEqual(gbHeaderRule.BackgroundColor3.G, customAccent.G, 0.005, "Groupbox HeaderRule G should follow DevoidAccentColor")
		assertAlmostEqual(gbHeaderRule.BackgroundColor3.B, customAccent.B, 0.005, "Groupbox HeaderRule B should follow DevoidAccentColor")
		assertAlmostEqual(gbHeaderRuleRight.BackgroundColor3.R, customAccent.R, 0.005, "Groupbox HeaderRuleRight R should follow DevoidAccentColor")
		assertAlmostEqual(windowSpecular.BackgroundColor3.R, customAccent.R, 0.005, "MainWindow SpecularTopLine R should follow DevoidAccentColor")

		-- Restore 'default' preset before subsequent tests
		assertTrue(Library.ThemeManager:ApplyPreset("default"), "Failed to restore 'default' preset")
		assertEqual(gbHeaderRule.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Groupbox HeaderRule should restore default AccentPrimary")
		assertEqual(gbHeaderRuleRight.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Groupbox HeaderRuleRight should restore default AccentPrimary")
		assertEqual(windowSpecular.BackgroundColor3, Library.Theme.Current.AccentPrimary, "MainWindow SpecularTopLine should restore default AccentPrimary")
	end)

	test("resolves getcustomasset icons with PNG validation, local caching, and URL deduplication", function()
		local window = Library.ActiveWindow
		local iconsSection = window:AddSection("Icons")
		Library:SetIconFolder("DevoidTest/icons")
		Library:SetIconBaseUrl("https://cdn.example.com/lucide/")

		local beforeIconHttp = httpRequestCount
		local tab1 = iconsSection:AddTab("Visuals", "eye")
		assertTrue(tab1.IconImage.Visible, "Expected short icon name to resolve via BaseUrl + getcustomasset")
		assertFalse(tab1.GlyphLabel.Visible, "Expected fallback glyph to hide once icon loaded")
		assertEqual(tab1.IconImage.Size.X.Offset, 30, "Expected 30px icon size with 3 total tabs")
		assertEqual(tab1.NavTitle.Text, "visuals", "Expected lowercase tab label")
		assertEqual(httpRequestCount, beforeIconHttp + 1, "Expected 1 HTTP request for 'eye'")

		-- Re-using the same icon hits O(1) in-memory cache with 0 additional HTTP requests
		local tab2 = iconsSection:AddTab("VisualsMirror", "eye")
		assertEqual(tab2.IconImage.Image, tab1.IconImage.Image, "Cached icon asset mismatch")
		assertEqual(httpRequestCount, beforeIconHttp + 1, "Expected zero extra HTTP requests on cached icon")

		-- Reject non-PNG responses without poisoning local cache
		local badTab = iconsSection:AddTab("Broken", "https://cdn.example.com/notpng.png")
		assertFalse(badTab.IconImage.Visible, "Non-PNG response should not populate ImageLabel")
		assertTrue(badTab.GlyphLabel.Visible, "Fallback glyph should remain visible on invalid PNG")

		-- Local workspace PNG resolves directly without HTTP; reaching 6 total tabs scales tiles down cleanly
		virtualFiles["DevoidTest/icons/local_badge.png"] = validPngBytes
		local beforeHttp = httpRequestCount
		local localTab = iconsSection:AddTab("Local", "DevoidTest/icons/local_badge.png")
		assertTrue(localTab.IconImage.Visible, "Local PNG should resolve via getcustomasset")
		assertEqual(httpRequestCount, beforeHttp, "Local PNG should not trigger HTTP request")
		assertTrue(localTab.NavButton.Size.Y.Offset >= 58, "Tile height should stay >= 58px at 6 tabs")
		assertEqual(localTab.IconImage.Size.X.Offset, 26, "Expected 26px icon size at 6 tabs without SidebarFooter")
		assertTrue(customAssetCalls >= 2, "Expected getcustomasset calls")

		-- Local short names and bare .png filenames resolve from Icons.Folder even when BaseUrl is nil
		Library:SetIconBaseUrl(nil)
		virtualFiles["DevoidTest/icons/local_short.png"] = validPngBytes
		virtualFiles["DevoidTest/icons/local_bare.png"] = validPngBytes
		local beforeOfflineHttp = httpRequestCount
		local shortLocalTab = iconsSection:AddTab("ShortLocal", "local_short")
		local bareLocalTab = iconsSection:AddTab("BareLocal", "local_bare.png")
		assertEqual(bareLocalTab.IconImage.Size.X.Offset, 24, "Expected 24px icon size once 8 tabs populate the rail")
		assertTrue(shortLocalTab.IconImage.Visible, "Short icon name should resolve from Icons.Folder without BaseUrl")
		assertFalse(shortLocalTab.GlyphLabel.Visible, "Fallback glyph should hide when short local icon resolves")
		assertEqual(bareLocalTab.IconImage.Visible, true, "Bare .png filename should resolve from Icons.Folder")
		assertFalse(bareLocalTab.GlyphLabel.Visible, "Fallback glyph should hide when bare .png resolves")
		assertEqual(httpRequestCount, beforeOfflineHttp, "Offline local icon lookups should trigger 0 HTTP requests")

		-- Embedded built-in icons resolve offline with 0 HTTP requests even when virtualFiles has no icon files
		local builtinMainTab = iconsSection:AddTab("BuiltinMain", "main")
		local builtinHomeAliasTab = iconsSection:AddTab("HomeAlias", "home")
		local builtinAutoTab = iconsSection:AddTab("Main")
		local builtinCombatTab = iconsSection:AddTab("BuiltinCombat", "combat")
		local builtinSettingsTab = iconsSection:AddTab("BuiltinSettings", "settings")
		assertTrue(builtinMainTab.IconImage.Visible and not builtinMainTab.GlyphLabel.Visible, "Embedded 'main' icon should resolve offline")
		assertTrue(builtinHomeAliasTab.IconImage.Visible and not builtinHomeAliasTab.GlyphLabel.Visible, "Embedded 'home' alias icon should resolve offline")
		assertTrue(builtinAutoTab.IconImage.Visible and not builtinAutoTab.GlyphLabel.Visible, "Omitted icon on 'Main' tab should auto-resolve embedded 'main' icon")
		assertTrue(builtinCombatTab.IconImage.Visible and not builtinCombatTab.GlyphLabel.Visible, "Embedded 'combat' icon should resolve offline")
		assertTrue(builtinSettingsTab.IconImage.Visible and not builtinSettingsTab.GlyphLabel.Visible, "Embedded 'settings' icon should resolve offline")
		assertEqual(httpRequestCount, beforeOfflineHttp, "Embedded built-in icons must trigger 0 HTTP requests")

		-- Backslash paths, fallback folders (assets/icons), and deferred SetIconFolder re-resolution
		virtualFiles["assets/icons/local_slash.png"] = validPngBytes
		virtualFiles["assets/icons/fallback_local.png"] = validPngBytes
		local slashTab = iconsSection:AddTab("SlashLocal", "assets\\icons\\local_slash.png")
		local fallbackTab = iconsSection:AddTab("FallbackLocal", "fallback_local")
		assertTrue(slashTab.IconImage.Visible and not slashTab.GlyphLabel.Visible, "Backslash local path should normalize and resolve")
		assertTrue(fallbackTab.IconImage.Visible and not fallbackTab.GlyphLabel.Visible, "Fallback assets/icons folder should resolve short icon names")

		local deferredTab = iconsSection:AddTab("Deferred", "deferred_icon")
		assertFalse(deferredTab.IconImage.Visible, "Unresolved icon should stay hidden before folder contains file")
		assertTrue(deferredTab.GlyphLabel.Visible, "Fallback glyph should show while icon is unresolved")
		virtualFiles["DevoidCustomFolder/deferred_icon.png"] = validPngBytes
		Library:SetIconFolder("DevoidCustomFolder")
		assertTrue(deferredTab.IconImage.Visible and not deferredTab.GlyphLabel.Visible, "SetIconFolder after AddTab should re-resolve pending tab icons")
		Library:SetIconFolder("DevoidTest/icons")

		-- Corrupt (non-PNG) local file or empty getcustomasset return must preserve fallback glyph
		virtualFiles["DevoidTest/icons/corrupt_local.png"] = "NOT_A_PNG_PAYLOAD"
		local corruptTab = iconsSection:AddTab("CorruptLocal", "corrupt_local")
		assertFalse(corruptTab.IconImage.Visible, "Corrupt local PNG must not populate ImageLabel")
		assertTrue(corruptTab.GlyphLabel.Visible, "Fallback glyph should remain visible for corrupt local PNG")

		virtualFiles["DevoidTest/icons/empty_asset.png"] = validPngBytes
		customAssetOverride = function() return "" end
		local emptyAssetTab = iconsSection:AddTab("EmptyAsset", "empty_asset")
		customAssetOverride = nil
		assertFalse(emptyAssetTab.IconImage.Visible, "Empty getcustomasset return must not hide fallback glyph")
		assertTrue(emptyAssetTab.GlyphLabel.Visible, "Fallback glyph should remain visible when getcustomasset returns empty")
		assertEqual(httpRequestCount, beforeOfflineHttp, "All local/embedded/fallback icon checks should trigger 0 HTTP requests")
	end)

	test("supports dependency boxes, tooltips, split buttons, HUD overlays, live lists, and OnUnload", function()
		local window = Library.ActiveWindow
		local advTab = window:AddTab("Advanced", "A")
		local depGroup = advTab:AddLeftGroupbox("Reactive Controls")

		local masterToggle = depGroup:AddToggle("DepMaster", {
			Text = "Master Switch",
			Default = false,
			Tooltip = "Enables Advanced Options",
		})
		local modeDrop = depGroup:AddDropdown("DepMode", {
			Text = "Target Mode",
			Values = { "Alpha", "Beta" },
			Default = "Alpha",
		})
		local multiFilter = depGroup:AddDropdown("DepMulti", {
			Text = "Multi Filter",
			Values = { "One", "Two" },
			Default = { "One" },
			Multi = true,
		})

		local depBox = depGroup:AddDependencyBox()
		local subSlider = depBox:AddSlider("DepSlider", {
			Text = "Factor",
			Default = 10,
			Min = 1,
			Max = 20,
			Rounding = 0,
		})
		depBox:SetupDependencies({
			{ masterToggle, true },
			{ modeDrop, "Beta" },
			{ multiFilter, "Two" },
		})
		assertFalse(depBox.Container.Visible, "DependencyBox should hide when rules fail")

		local nestedDep = depBox:AddDependencyBox()
		nestedDep:AddBlank(10)
		assertEqual(subSlider.Min, 1, "Expected slider inside DependencyBox")
		nestedDep:SetupDependencies({
			{ modeDrop, "Beta" },
		})

		masterToggle:SetValue(true)
		assertFalse(depBox.Container.Visible, "DependencyBox should remain hidden while dropdown criteria fail")
		modeDrop:SetValue("Beta")
		multiFilter:ToggleValue("Two")
		assertTrue(depBox.Container.Visible, "DependencyBox should show once all rules pass")
		assertTrue(nestedDep.Container.Visible, "Nested DependencyBox should show")

		-- Manual UpdateDependencyBoxes re-evaluates cleanly
		Library:UpdateDependencyBoxes()
		assertTrue(depBox.Container.Visible, "UpdateDependencyBoxes broke active state")

		-- Hover tooltip verification
		local screenGui = window.MainFrame.Parent
		local overlayLayer: any = nil
		for child in screenGui._children do
			if child.Name == "OverlayLayer" then
				overlayLayer = child
				break
			end
		end
		local tooltipFrame: any = nil
		for child in overlayLayer._children do
			if child.Name == "Tooltip" then
				tooltipFrame = child
				break
			end
		end
		assertTrue(tooltipFrame ~= nil, "Expected singleton Tooltip frame in OverlayLayer")
		assertFalse(tooltipFrame.Visible, "Tooltip should be hidden initially")

		local tipTarget = makeMockInstance("TextButton")
		Library:AddToolTip("Hello Lowercase Tip", tipTarget)
		tipTarget.MouseEnter:Fire()
		assertTrue(tooltipFrame.Visible, "Tooltip should show on MouseEnter")
		tipTarget.MouseLeave:Fire()
		assertFalse(tooltipFrame.Visible, "Tooltip should hide on MouseLeave")

		-- Split sub-buttons verification
		local leftClicks = 0
		local rightClicks = 0
		local mainBtn = depGroup:AddButton("Primary Action", function()
			leftClicks += 1
		end)
		local subBtn = mainBtn:AddButton({
			Text = "Confirm Action",
			DoubleClick = true,
			Func = function()
				rightClicks += 1
			end,
		})
		assertAlmostEqual(mainBtn.Instance.Parent.Parent.Size.X.Scale, 0.5, 0.001, "Expected 50/50 split on primary button")
		assertEqual(mainBtn.Instance.Parent.Parent.Size.X.Offset, -2, "Expected -2px gap offset on split primary button")
		assertAlmostEqual(subBtn.Instance.Parent.Parent.Size.X.Scale, 0.5, 0.001, "Expected 50/50 split on sub button")
		mainBtn.Instance.MouseButton1Click:Fire()
		assertEqual(leftClicks, 1, "Left split button callback did not fire")
		subBtn.Instance.MouseButton1Click:Fire()
		assertEqual(rightClicks, 0, "DoubleClick sub-button should require second click")
		subBtn.Instance.MouseButton1Click:Fire()
		assertEqual(rightClicks, 1, "DoubleClick sub-button did not fire on second click")

		-- Top-left Notifications, Styles, Watermark Offset Sync, & Bounded Queue
		local toastLayer: any = nil
		for child in screenGui._children do
			if child.Name == "ToastLayer" then
				toastLayer = child
				break
			end
		end
		assertTrue(toastLayer ~= nil, "Expected ToastLayer in ScreenGui")
		assertEqual(toastLayer.AnchorPoint.X, 0, "Expected top-left ToastLayer AnchorPoint X = 0")
		assertEqual(toastLayer.AnchorPoint.Y, 0, "Expected top-left ToastLayer AnchorPoint Y = 0")
		assertEqual(toastLayer.Position.Y.Offset, 68, "Expected ToastLayer Y = 68 below topbar when Watermark is hidden")

		Library:SetWatermark("Devoid v1.0 | 120 FPS")
		Library:SetWatermarkVisibility(true)
		assertTrue(Library.WatermarkFrame ~= nil and Library.WatermarkFrame.Visible, "WatermarkFrame should be visible")
		assertEqual(Library.WatermarkFrame.Position.Y.Offset, 62, "Expected Watermark Y = 62 below Roblox topbar")
		assertEqual(toastLayer.Position.Y.Offset, 96, "Expected ToastLayer to shift to Y = 96 below visible Watermark")
		Library:SetWatermarkVisibility(false)
		assertEqual(toastLayer.Position.Y.Offset, 68, "Expected ToastLayer to return to Y = 68 when Watermark hides")
		Library:SetWatermarkVisibility(true)

		local wmLabel: any = nil
		local wmInner: any = nil
		local wmDot: any = nil
		local wmIcon: any = nil
		for inner in Library.WatermarkFrame._children do
			if inner.Name == "WatermarkInner" then
				wmInner = inner
			end
			for child in inner._children do
				if child.Name == "WatermarkLabel" then
					wmLabel = child
				elseif child.Name == "WatermarkDot" then
					wmDot = child
				elseif child.Name == "WatermarkIcon" then
					wmIcon = child
				end
			end
		end
		assertEqual(wmLabel.Text, "devoid v1.0 | 120 fps", "Watermark text must be strictly lowercase")
		assertEqual(wmLabel.TextSize, 11, "Watermark label should use passive 11px Mono size")
		assertEqual(wmLabel.TextColor3, Library.Theme.Current.TextSecondary, "Watermark label should use TextSecondary")
		assertEqual(wmInner.BackgroundColor3, Library.Theme.Current.BgSidebar, "Watermark should use BgSidebar surface")
		assertTrue(wmInner ~= nil, "Watermark should carry WatermarkInner frame")
		assertEqual(wmInner.BorderColor3, Library.Theme.Current.AccentPrimary, "Linoria Watermark inner border should use AccentPrimary")
		assertTrue(wmDot ~= nil and not wmDot.Visible, "Watermark should omit orange dot by default")
		local wmPad: any = nil
		for child in wmLabel._children do
			if child.ClassName == "UIPadding" then
				wmPad = child
				break
			end
		end
		assertEqual(wmPad.PaddingLeft.Offset, 10, "Default Watermark left padding should be 10px without pill/icon")

		Library:SetWatermarkConfig({
			Text = "Custom HUD",
			Lowercase = false,
			ShowDot = true,
			ShowTopLine = false,
			Icon = "DevoidTest/icons/local_badge.png",
		})
		assertEqual(wmLabel.Text, "Custom HUD", "Lowercase = false should preserve exact text casing")
		assertEqual(wmInner.BorderColor3, Library.Theme.Current.BorderStrong, "ShowTopLine = false should switch Watermark inner border to BorderStrong")
		assertTrue(wmIcon.Visible, "Watermark Icon should resolve and display via getcustomasset")
		assertFalse(wmDot.Visible, "Watermark Dot should hide when custom Icon is active")
		assertEqual(wmPad.PaddingLeft.Offset, 26, "Watermark left padding should expand to 26px for custom Icon")
		Library:SetWatermarkConfig({
			Text = "devoid v1.0 | 120 fps",
			Lowercase = true,
			ShowDot = false,
			ShowTopLine = true,
			Icon = "",
		})
		assertFalse(wmIcon.Visible, "Clearing Icon should hide WatermarkIcon")
		assertEqual(wmPad.PaddingLeft.Offset, 10, "Clearing Icon should restore 10px padding")

		-- Compact one-liner toast anatomy (22px height, InOut slide settle at (0,0), zero overhang) + FIFO cap of 15
		assertEqual(toastLayer.Size.Y.Scale, 1, "ToastLayer should scale vertically to accommodate 15 notifications")
		for i = 1, 18 do
			Library:Notify("Burst " .. tostring(i), "Compact Queue Test", 3, if i == 1 then "Success" else "Info")
		end
		local activeToastSlots = 0
		local sampleToast: any = nil
		for child in toastLayer._children do
			if child.Name == "ToastSlot" then
				activeToastSlots += 1
				if not sampleToast then
					for toastFrame in child._children do
						if toastFrame.Name == "Toast" then
							sampleToast = toastFrame
						end
					end
				end
			end
		end
		assertEqual(activeToastSlots, 15, "Bounded FIFO queue should cap active ToastSlots at 15")
		assertTrue(sampleToast ~= nil, "Expected Toast inside ToastSlot")
		assertEqual(sampleToast.Size.Y.Offset, 22, "Compact toast should have 22px height")
		assertEqual(sampleToast.Position.X.Offset, 0, "Toast should slide in to X = 0")
		assertEqual(sampleToast.Position.Y.Offset, 0, "Toast should settle cleanly at Y = 0")
		local outerConstraint: any = nil
		for child in sampleToast._children do
			if child.ClassName == "UISizeConstraint" then
				outerConstraint = child
			end
		end
		assertNil(outerConstraint, "Toast outer frame should not hold UISizeConstraint causing black overhang")

		local sampleToastInner: any = nil
		for child in sampleToast._children do
			if child.ClassName == "Frame" then
				sampleToastInner = child
				break
			end
		end
		assertTrue(sampleToastInner ~= nil, "Expected inner frame inside Toast")
		local toastAccentRail: any = nil
		local toastTextLabel: any = nil
		local toastProgressBar: any = nil
		local toastSpecular: any = nil
		for child in sampleToastInner._children do
			if child.Name == "AccentRail" then
				toastAccentRail = child
			elseif child.Name == "ToastLabel" then
				toastTextLabel = child
			elseif child.Name == "ProgressBar" then
				toastProgressBar = child
			elseif child.Name == "SpecularTopLine" then
				toastSpecular = child
			end
		end
		assertTrue(toastAccentRail ~= nil and toastAccentRail.Size.X.Offset == 3, "Linoria notification should have 3px left AccentRail")
		assertEqual(toastAccentRail.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Linoria notification AccentRail should match active theme AccentPrimary")
		assertTrue(toastTextLabel ~= nil and toastTextLabel.TextSize == 12, "Linoria notification should use 12px single ToastLabel")
		assertTrue(string.find(toastTextLabel.Text, ": compact queue test", 1, true) ~= nil, "Linoria notification should format 'title: description'")
		assertNil(toastProgressBar, "Linoria notification should omit ProgressBar")
		assertNil(toastSpecular, "Linoria notification should omit SpecularTopLine")

		-- Success and Info notifications update live when theme preset or custom accent changes
		Library:Notify("Theme Sync", "Success toast", 3, "Success")
		local latestAccentRail: any = nil
		local maxLayoutOrder = -1
		for child in toastLayer._children do
			if child.Name == "ToastSlot" and child.LayoutOrder > maxLayoutOrder then
				maxLayoutOrder = child.LayoutOrder
				for toastFrame in child._children do
					if toastFrame.Name == "Toast" then
						for inner in toastFrame._children do
							if inner.ClassName == "Frame" then
								for leaf in inner._children do
									if leaf.Name == "AccentRail" then
										latestAccentRail = leaf
									end
								end
							end
						end
					end
				end
			end
		end
		assertTrue(latestAccentRail ~= nil, "Expected AccentRail on Success notification")
		assertEqual(latestAccentRail.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Success notification should use active theme AccentPrimary")
		local prevThemePreset = Library.Theme.CurrentPresetName
		assertTrue(Library.ThemeManager:ApplyPreset("Nord"), "Expected registered Nord preset switch")
		assertEqual(latestAccentRail.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Notification AccentRail should update live on theme switch")
		assertTrue(Library.ThemeManager:ApplyPreset(prevThemePreset), "Expected restore to previous theme preset")

		-- Keybinds HUD: Tactical chrome + smart auto-hide
		Library:SetKeybindListVisibility(true)
		assertTrue(Library.KeybindFrame ~= nil and Library.KeybindFrame.Visible, "KeybindFrame should stay visible while menu is open")
		local silentToggle = depGroup:AddToggle("SilentFeature", { Text = "Silent Feature", Default = true })
		silentToggle:AddKeyPicker("HiddenKey", { Text = "Hidden Key", Default = "K", NoUI = true })
		local hudToggle = depGroup:AddToggle("HudFeature", { Text = "HUD Feature", Default = false })
		hudToggle:AddKeyPicker("VisibleHudKey", {
			Text = "Visual Mode",
			Default = "V",
			Mode = "Toggle",
			SyncToggleState = true,
		})

		-- Smart auto-hide: deactivate prior AutoSync bind -> 0 active binds, close menu -> hides; activate bind -> re-appears
		if Library.Toggles.AutoSync then
			Library.Toggles.AutoSync:SetValue(false)
		end
		window:SetVisible(false)
		assertFalse(Library.KeybindFrame.Visible, "KeybindFrame should auto-hide when menu is closed and 0 binds are active")
		hudToggle:SetValue(true)
		assertTrue(Library.KeybindFrame.Visible, "KeybindFrame should re-appear when an active bind triggers while menu is closed")
		hudToggle:SetValue(false)
		window:SetVisible(true)

		local keybindBody: any = nil
		local keybindHeader: any = nil
		local keybindHeaderRule: any = nil
		local keybindHeaderTitle: any = nil
		local keybindHeaderDivider: any = nil
		local keybindInner: any = nil
		local innerBorderLeft: any = nil
		local innerBorderRight: any = nil
		local innerBorderBottom: any = nil
		for inner in Library.KeybindFrame._children do
			if inner.ClassName ~= "Frame" then
				continue
			end
			keybindInner = inner
			for child in inner._children do
				if child.Name == "Body" then
					keybindBody = child
				elseif child.Name == "InnerBorderLeft" then
					innerBorderLeft = child
				elseif child.Name == "InnerBorderRight" then
					innerBorderRight = child
				elseif child.Name == "InnerBorderBottom" then
					innerBorderBottom = child
				elseif child.Name == "Header" then
					keybindHeader = child
					for hChild in child._children do
						if hChild.Name == "HeaderRule" then
							keybindHeaderRule = hChild
						elseif hChild.Name == "HeaderTitle" then
							keybindHeaderTitle = hChild
						elseif hChild.Name == "HeaderDivider" then
							keybindHeaderDivider = hChild
						end
					end
				end
			end
		end
		assertTrue(keybindHeaderRule ~= nil and keybindHeaderDivider ~= nil, "KeybindList should use Linoria 2px HeaderRule and HeaderDivider")
		assertEqual(keybindInner.BorderSizePixel, 0, "KeybindInner must omit BorderMode.Inset so HeaderRule aligns flush at Y = 0")
		assertEqual(keybindHeader.Position.Y.Offset, 0, "KeybindList Header should sit flush at Y = 0")
		assertEqual(keybindHeaderRule.Position.Y.Offset, 0, "KeybindList HeaderRule should sit flush at Y = 0")
		assertEqual(keybindHeaderRule.Size.X.Scale, 1, "KeybindList HeaderRule should span full inner width")
		assertEqual(keybindHeaderRule.Size.X.Offset, 0, "KeybindList HeaderRule should have zero horizontal inset")
		assertEqual(keybindHeaderRule.Size.Y.Offset, 2, "KeybindList top accent bar should be 2px tall")
		assertTrue(innerBorderLeft ~= nil and innerBorderRight ~= nil and innerBorderBottom ~= nil, "KeybindInner should use explicit 3-sided BorderStrong edges")
		assertEqual(innerBorderLeft.Position.Y.Offset, 2, "InnerBorderLeft should start below 2px HeaderRule")
		assertEqual(innerBorderLeft.Size.Y.Offset, -2, "InnerBorderLeft height should account for 2px HeaderRule")
		assertEqual(innerBorderRight.Position.Y.Offset, 2, "InnerBorderRight should start below 2px HeaderRule")
		assertEqual(innerBorderRight.Size.Y.Offset, -2, "InnerBorderRight height should account for 2px HeaderRule")
		assertTrue(innerBorderLeft.ZIndex > keybindHeaderRule.ZIndex, "Inner borders should layer cleanly over HeaderDivider")
		local visibleKeyRow: any = nil
		local hiddenKeyRow: any = nil
		for child in keybindBody._children do
			if child.Name == "KeyRow_VisibleHudKey" then
				visibleKeyRow = child
			elseif child.Name == "KeyRow_HiddenKey" then
				hiddenKeyRow = child
			end
		end
		assertNil(hiddenKeyRow, "NoUI keypicker must not create a HUD row")
		assertTrue(visibleKeyRow ~= nil, "Visible keypicker should register HUD row")
		assertTrue(visibleKeyRow.Visible, "Linoria KeybindList should keep bound inactive keypicker rows visible")

		local keyRowName: any = nil
		local keyRowRightMeta: any = nil
		local keyRowKeycapLabel: any = nil
		local keyRowModeLabel: any = nil
		for child in visibleKeyRow._children do
			if child.Name == "NameLabel" then
				keyRowName = child
			elseif child.Name == "RightMeta" then
				keyRowRightMeta = child
				for mChild in child._children do
					if mChild.Name == "ModeLabel" then
						keyRowModeLabel = mChild
					elseif mChild.Name == "KeycapLabel" then
						keyRowKeycapLabel = mChild
					end
				end
			end
		end
		assertEqual(keyRowName.TextColor3, Library.Theme.Current.TextMuted, "Inactive keybind row should render in TextMuted")
		assertEqual(keyRowKeycapLabel.TextColor3, Library.Theme.Current.TextMuted, "Inactive keybind keycap should render in TextMuted")
		hudToggle:SetValue(true)
		assertTrue(visibleKeyRow.Visible, "Activating synced toggle should keep keybind HUD row visible")
		assertEqual(keyRowName.Text, "visual mode", "Keybind HUD row NameLabel mismatch")
		assertEqual(keyRowName.Position.X.Offset, 0, "Keybind NameLabel should be flush left without ModeDot")
		assertEqual(keyRowKeycapLabel.Text, "[v]", "Keybind HUD row KeycapLabel mismatch")
		assertEqual(keyRowModeLabel.Text, "toggle", "Keybind HUD row ModeLabel mismatch")
		assertEqual(visibleKeyRow.BackgroundTransparency, 1, "Keybind row should have no box fill")
		assertEqual(keybindHeaderTitle.TextSize, 10, "Keybind header should use 10px Meta chrome scale")
		assertEqual(keybindHeaderTitle.TextColor3, Library.Theme.Current.TextSecondary, "Keybind header should use TextSecondary (matches watermark)")
		assertEqual(keyRowName.TextSize, 12, "Active keybind row should outrank header at 12px")
		assertEqual(keyRowName.TextColor3, Library.Theme.Current.AccentPrimary, "Active keybind row should highlight in AccentPrimary (Linoria style)")
		assertEqual(keyRowKeycapLabel.TextColor3, Library.Theme.Current.AccentPrimary, "Active keybind keycap should highlight in AccentPrimary")
		assertEqual(keyRowKeycapLabel.BackgroundTransparency, 1, "KeycapLabel should be borderless/transparent without nested box")
		assertEqual(keyRowKeycapLabel.TextXAlignment, env.Enum.TextXAlignment.Right, "KeycapLabel should right-align against mode gutter")
		assertEqual(keyRowModeLabel.TextXAlignment, env.Enum.TextXAlignment.Left, "ModeLabel should left-align on shared column spine")
		assertEqual(keybindInner.BackgroundColor3, Library.Theme.Current.BgSurface, "Keybind body should use BgSurface")

		local kbOuterStroke: any = nil
		for child in Library.KeybindFrame._children do
			if child.ClassName == "UIStroke" then
				kbOuterStroke = child
				break
			end
		end
		assertTrue(kbOuterStroke ~= nil, "Expected glass-safe UIStroke on KeybindFrame")
		assertTrue(kbOuterStroke.Enabled, "Outer UIStroke should remain enabled on KeybindFrame")
		assertTrue(keyRowRightMeta.Visible, "Keybind rows should show RightMeta")
		assertEqual(keybindHeaderRule.BackgroundColor3, Library.Theme.Current.AccentPrimary, "HeaderRule should match theme AccentPrimary")

		-- Keypress (momentary), Hold, and Always modes react with Linoria state colors
		local keypressToggle = depGroup:AddToggle("KeypressFeature", { Text = "Keypress Feature", Default = false })
		local kpFired = 0
		local kpReleased = 0
		local keypressPicker = keypressToggle:AddKeyPicker("KeypressBind", {
			Text = "Instant Action",
			Default = "X",
			Mode = "Keypress",
			Callback = function(active)
				if active then
					kpFired += 1
				else
					kpReleased += 1
				end
			end,
		})
		assertFalse(keypressPicker:GetState(), "Keypress mode should start inactive (GetState == false)")
		local kpRow: any = nil
		for child in keybindBody._children do
			if child.Name == "KeyRow_KeypressBind" then
				kpRow = child
				break
			end
		end
		assertTrue(kpRow ~= nil and kpRow.Visible, "Keypress mode should list on KeybindList immediately")
		local kpNameLabel: any = nil
		local kpModeLabel: any = nil
		for child in kpRow._children do
			if child.Name == "NameLabel" then
				kpNameLabel = child
			elseif child.Name == "RightMeta" then
				for mChild in child._children do
					if mChild.Name == "ModeLabel" then
						kpModeLabel = mChild
					end
				end
			end
		end
		assertEqual(kpModeLabel.Text, "keypress", "Keypress mode should label as 'keypress' on HUD")
		assertEqual(kpNameLabel.TextColor3, Library.Theme.Current.TextMuted, "Keypress row should start dimmed in TextMuted")
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.X,
		}, false)
		assertEqual(kpFired, 1, "Pressing X in Keypress mode should trigger callback(true)")
		assertTrue(keypressPicker:GetState(), "Keypress mode should be active while key is down")
		assertEqual(kpNameLabel.TextColor3, Library.Theme.Current.AccentPrimary, "Keypress row should highlight in AccentPrimary while pressed")
		serviceInstances.UserInputService.InputEnded:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.X,
		}, false)
		assertEqual(kpReleased, 1, "Releasing X in Keypress mode should trigger callback(false)")
		assertFalse(keypressPicker:GetState(), "Keypress mode should return to inactive after key release")
		assertEqual(kpNameLabel.TextColor3, Library.Theme.Current.TextMuted, "Keypress row should dim back to TextMuted after release")

		-- Always mode stays active & accented even when key is None
		local alwaysLabel = depGroup:AddLabel("Always Bind")
		local alwaysPicker = alwaysLabel:AddKeyPicker("AlwaysBind", {
			Text = "Always Active",
			Default = "None",
			Mode = "Always",
		})
		assertTrue(alwaysPicker:GetState(), "Always mode should report GetState == true")
		local alwaysRow: any = nil
		local alwaysNameLabel: any = nil
		for child in keybindBody._children do
			if child.Name == "KeyRow_AlwaysBind" then
				alwaysRow = child
				for rChild in child._children do
					if rChild.Name == "NameLabel" then
						alwaysNameLabel = rChild
					end
				end
				break
			end
		end
		assertTrue(alwaysRow ~= nil and alwaysRow.Visible, "Always mode with None key should remain listed")
		assertEqual(alwaysNameLabel.TextColor3, Library.Theme.Current.AccentPrimary, "Always mode should always highlight in AccentPrimary")

		-- Verify dynamic column alignment across all listed rows (widest mode = "keypress", widest keycap = "[none]")
		local kpKeycap: any = nil
		local kpMode: any = nil
		local alwaysKeycap: any = nil
		local alwaysMode: any = nil
		for _, child in kpRow:GetDescendants() do
			if child.Name == "KeycapLabel" then kpKeycap = child
			elseif child.Name == "ModeLabel" then kpMode = child end
		end
		for _, child in alwaysRow:GetDescendants() do
			if child.Name == "KeycapLabel" then alwaysKeycap = child
			elseif child.Name == "ModeLabel" then alwaysMode = child end
		end
		assertEqual(kpMode.Size.X.Offset, alwaysMode.Size.X.Offset, "All listed ModeLabels should share widest active mode width")
		assertEqual(keyRowModeLabel.Size.X.Offset, kpMode.Size.X.Offset, "Shorter 'toggle' row should match widest 'keypress' column width")
		assertEqual(kpKeycap.Position.X.Offset, alwaysKeycap.Position.X.Offset, "All listed KeycapLabels should share the exact same right gutter offset")
		assertEqual(kpKeycap.Size.X.Offset, keyRowKeycapLabel.Size.X.Offset, "All listed KeycapLabels should share widest keycap column width")
		local widthWithKeypress = alwaysMode.Size.X.Offset
		keypressPicker:SetValue({ "None", "Keypress" })
		assertTrue(alwaysMode.Size.X.Offset < widthWithKeypress, "Mode column width should shrink dynamically when widest 'keypress' row is unlisted")
		keypressPicker:SetValue({ "X", "Keypress" })
		assertEqual(alwaysMode.Size.X.Offset, widthWithKeypress, "Mode column width should re-expand dynamically when 'keypress' is re-listed")

		-- Hold mode highlights while held and dims on release; unbound Toggle hides from list
		local holdLabel = depGroup:AddLabel("Hold Bind")
		local holdPicker = holdLabel:AddKeyPicker("HoldBind", {
			Text = "Hold Aim",
			Default = "B",
			Mode = "Hold",
		})
		local holdRow: any = nil
		local holdNameLabel: any = nil
		for child in keybindBody._children do
			if child.Name == "KeyRow_HoldBind" then
				holdRow = child
				for rChild in child._children do
					if rChild.Name == "NameLabel" then
						holdNameLabel = rChild
					end
				end
				break
			end
		end
		assertTrue(holdRow ~= nil and holdRow.Visible, "Hold bind should stay listed when unheld")
		assertEqual(holdNameLabel.TextColor3, Library.Theme.Current.TextMuted, "Hold row should start dimmed in TextMuted")
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.B,
		}, false)
		assertTrue(holdPicker:GetState(), "Hold mode should be active while B is held")
		assertEqual(holdNameLabel.TextColor3, Library.Theme.Current.AccentPrimary, "Hold row should highlight in AccentPrimary while held")
		serviceInstances.UserInputService.InputEnded:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.B,
		}, false)
		assertFalse(holdPicker:GetState(), "Hold mode should deactivate on release")
		assertEqual(holdNameLabel.TextColor3, Library.Theme.Current.TextMuted, "Hold row should dim back to TextMuted on release")
		holdPicker:SetValue({ "None", "Toggle" })
		assertFalse(holdRow.Visible, "Unbinding key to None in Toggle mode should hide row from KeybindList")

		-- Live Player & Team dropdowns
		local playerDrop = depGroup:AddDropdown("LivePlayers", {
			Text = "Target Player",
			Values = {},
			SpecialType = "Player",
			ExcludeLocalPlayer = true,
		})
		assertEqual(#playerDrop.Values, 2, "ExcludeLocalPlayer should omit TestUser")
		assertEqual(playerDrop.Values[1], "AlphaPlayer", "Expected case-insensitive sorted players")
		assertEqual(playerDrop.Values[2], "ZetaPlayer", "Expected ZetaPlayer second")

		local addedPlayer = { Name = "BravoPlayer" }
		table.insert(mockPlayers, addedPlayer)
		serviceInstances.Players.PlayerAdded:Fire(addedPlayer)
		assertEqual(#playerDrop.Values, 3, "PlayerAdded should update SpecialType='Player' dropdown")
		assertEqual(playerDrop.Values[2], "BravoPlayer", "PlayerAdded list should remain sorted")

		serviceInstances.Players.PlayerRemoving:Fire(addedPlayer)
		assertEqual(#playerDrop.Values, 2, "PlayerRemoving should prune departing player immediately")

		local teamDrop = depGroup:AddDropdown("LiveTeams", {
			Text = "Target Team",
			Values = {},
			SpecialType = "Team",
		})
		assertEqual(#teamDrop.Values, 2, "Expected initial teams")
		local greenTeam = { Name = "Green" }
		table.insert(mockTeams, greenTeam)
		serviceInstances.Teams.ChildAdded:Fire(greenTeam)
		assertEqual(#teamDrop.Values, 3, "Team ChildAdded should update SpecialType='Team' dropdown")
		serviceInstances.Teams.ChildRemoved:Fire(greenTeam)
		assertEqual(#teamDrop.Values, 2, "Team ChildRemoved should prune removed team")

		-- Utility/Lifecycle APIs
		window:SetWindowTitle("Devoid Reloaded")
		local oldTabHeight = advTab.NavButton.Size.Y.Offset
		advTab:Hide()
		assertTrue(advTab.IsHidden, "Tab:Hide should set IsHidden = true")
		assertFalse(advTab.NavButton.Visible, "Tab:Hide should hide sidebar button")
		advTab:Show()
		assertFalse(advTab.IsHidden, "Tab:Show should restore tab")
		assertEqual(advTab.NavButton.Size.Y.Offset, oldTabHeight, "Tab:Show should reflow metrics cleanly")

		-- Sliding sidebar rail verification
		local slidingRail: any = nil
		local hasSidebarFooter = false
		for child in window.MainFrame._children do
			if child.Name == "Sidebar" then
				for sChild in child._children do
					if sChild.Name == "SidebarFooter" then
						hasSidebarFooter = true
					elseif sChild.Name == "SlidingRailTrack" then
						for rChild in sChild._children do
							if rChild.Name == "SlidingActiveRail" then
								slidingRail = rChild
								break
							end
						end
					end
				end
			end
		end
		assertFalse(hasSidebarFooter, "Sidebar should not render SidebarFooter or its divider")
		assertTrue(slidingRail ~= nil, "Expected SlidingActiveRail inside Sidebar")
		assertTrue(slidingRail.Visible, "SlidingActiveRail should be visible for active tab")

		-- BackdropDim (default ON), ShowcaseFlipCard, UIScale, & PulseSpecular verification
		local backdrop: any = nil
		local showcaseCard: any = nil
		local windowScale: any = nil
		for child in screenGui._children do
			if child.Name == "WindowBackdrop" then
				backdrop = child
			elseif child.Name == "ShowcaseFlipCard" then
				showcaseCard = child
			end
		end
		for child in window.MainFrame._children do
			if child.Name == "WindowScale" then
				windowScale = child
				break
			end
		end
		assertTrue(backdrop ~= nil and backdrop.Visible, "WindowBackdrop should be enabled by default when open")
		assertTrue(showcaseCard ~= nil, "Expected ShowcaseFlipCard sibling on ScreenGui")
		assertFalse(showcaseCard.Visible, "ShowcaseFlipCard should hide cleanly after opening flip")
		local backFace: any = nil
		local frontShell: any = nil
		local accentTop: any = nil
		local glareFrame: any = nil
		local animDrive: any = nil
		for child in showcaseCard._children do
			if child.Name == "BackFace" then
				backFace = child
			elseif child.Name == "FrontShell" then
				frontShell = child
			elseif child.Name == "ShowcaseAccentTop" then
				accentTop = child
			elseif child.Name == "ShowcaseGlare" then
				glareFrame = child
			elseif child.Name == "FlipProgressDrive" then
				animDrive = child
			end
		end
		assertTrue(
			backFace ~= nil and frontShell ~= nil and accentTop ~= nil and glareFrame ~= nil and animDrive ~= nil,
			"Expected BackFace, FrontShell, ShowcaseAccentTop, ShowcaseGlare, and FlipProgressDrive inside ShowcaseFlipCard"
		)
		assertTrue(next(backFace._children) == nil, "Showcase BackFace should stay empty without logo or brand text")
		assertTrue(windowScale ~= nil, "Expected WindowScale UIScale inside MainWindow")
		window:SetBackdropDim(false)
		assertFalse(backdrop.Visible, "SetBackdropDim(false) should hide WindowBackdrop")
		window:SetBackdropDim(true)
		assertTrue(backdrop.Visible, "SetBackdropDim(true) should reveal WindowBackdrop when open")
		Library:SetBackdropDim(false)
		assertFalse(backdrop.Visible, "Library:SetBackdropDim(false) should hide WindowBackdrop")
		Library:SetBackdropDim(true)
		assertTrue(backdrop.Visible, "Library:SetBackdropDim(true) should reveal WindowBackdrop when open")
		window:SetVisible(false)
		assertFalse(window.IsOpen, "Window.IsOpen should be false when hidden")
		assertFalse(window.MainFrame.Visible, "MainFrame should hide cleanly after reverse flip")
		assertFalse(showcaseCard.Visible, "ShowcaseFlipCard should hide cleanly after close sequence")
		assertFalse(backdrop.Visible, "WindowBackdrop should hide when window closes")
		window:SetVisible(true)
		assertTrue(window.IsOpen and window.MainFrame.Visible and backdrop.Visible, "Window should reopen with backdrop")
		assertFalse(showcaseCard.Visible, "ShowcaseFlipCard should hide after reopen flip completes")
		assertEqual(windowScale.Scale, 1, "WindowScale should settle cleanly at 1 on open")
		Library:SetFlipAnimation(false)
		window:SetVisible(false)
		assertFalse(window.MainFrame.Visible, "MainFrame should hide cleanly when FlipAnimation disabled")
		window:SetVisible(true)
		assertTrue(window.IsOpen and window.MainFrame.Visible and not showcaseCard.Visible, "Window should reopen cleanly with FlipAnimation disabled")
		assertEqual(windowScale.Scale, 1, "WindowScale should settle at 1 with FlipAnimation disabled")
		Library:SetFlipAnimation(true)
		window:PulseSpecular()

		-- SearchBar icon & custom SetSearchIcon verification
		local searchWrap: any = nil
		for child in window.MainFrame._children do
			if child.Name == "ContentArea" then
				for cChild in child._children do
					if cChild.Name == "TopHeader" then
						for tChild in cChild._children do
							if tChild.Name == "SearchWrap" then
								searchWrap = tChild
								break
							end
						end
					end
				end
			end
		end
		assertTrue(searchWrap ~= nil, "Expected SearchWrap inside TopHeader")
		local searchIconWrap: any = nil
		local searchBoxInst: any = nil
		for child in searchWrap._children do
			if child.Name == "SearchIcon" then
				searchIconWrap = child
			elseif child.ClassName == "TextBox" then
				searchBoxInst = child
			end
		end
		assertTrue(searchIconWrap ~= nil, "Expected SearchIcon to the left of search box")
		assertEqual(searchBoxInst.Position.X.Offset, 25, "SearchBox should offset past left SearchIcon")
		local searchImg: any = nil
		local searchLensInst: any = nil
		for child in searchIconWrap._children do
			if child.Name == "SearchIconImage" then
				searchImg = child
			elseif child.Name == "Lens" then
				searchLensInst = child
			end
		end
		assertTrue(searchLensInst.Visible and not searchImg.Visible, "Vector magnifying glass should show by default")
		window:SetSearchIcon("DevoidTest/icons/local_badge.png")
		assertTrue(searchImg.Visible and not searchLensInst.Visible, "SetSearchIcon should swap to custom PNG asset")
		window:SetSearchIcon(nil)
		assertTrue(searchLensInst.Visible and not searchImg.Visible, "Clearing SearchIcon should restore vector icon")

		-- GuiInset coordinate regression check (dropdown opens below & inside-click keeps popover alive)
		depGroup:AddDropdown("InsetCheck", {
			Text = "Inset Check",
			Values = { "one", "two", "three" },
			Default = "one",
		})
		local insetRow: any = nil
		for child in depGroup.Body._children do
			if child.Name == "Dropdown_InsetCheck" then
				insetRow = child
				break
			end
		end
		local dropOuter: any = nil
		for child in insetRow._children do
			if child.ClassName == "Frame" then
				dropOuter = child
				break
			end
		end
		local dropTrigger: any = nil
		for inner in dropOuter._children do
			for child in inner._children do
				if child.ClassName == "TextButton" then
					dropTrigger = child
					break
				end
			end
		end
		overlayLayer.AbsolutePosition = { X = 0, Y = -58 }
		overlayLayer.AbsoluteSize = { X = 1920, Y = 1080 }
		dropOuter.AbsolutePosition = { X = 100, Y = 200 }
		dropOuter.AbsoluteSize = { X = 180, Y = 20 }
		dropTrigger.MouseButton1Click:Fire()

		local openedList: any = nil
		for child in overlayLayer._children do
			if child.Name ~= "Tooltip" and not child.Destroyed then
				openedList = child
				break
			end
		end
		assertTrue(openedList ~= nil, "Dropdown popover should open in OverlayLayer")
		assertEqual(openedList.Position.Y.Offset, 280, "Dropdown should open downward relative to overlayLayer")
		openedList.AbsolutePosition = { X = 100, Y = 222 }
		openedList.AbsoluteSize = { X = 180, Y = 64 }
		local prevMouseLoc = serviceInstances.UserInputService.GetMouseLocation
		serviceInstances.UserInputService.GetMouseLocation = function()
			return { X = 120, Y = 298 }
		end
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.MouseButton1,
			Position = { X = 120, Y = 240 },
		}, false)
		assertFalse(openedList.Destroyed, "Clicking inside popover should not be rejected by GuiInset mismatch")
		serviceInstances.UserInputService.GetMouseLocation = prevMouseLoc
		overlayLayer.AbsolutePosition = { X = 0, Y = 0 }
		dropTrigger.MouseButton1Click:Fire()

		-- Live runtime Font & MonoFont switching verification
		assertTrue(Library:SetFont("RobotoMono"), "Expected SetFont('RobotoMono') to succeed")
		assertEqual(keyRowName.FontFace, Library.Theme.Fonts.Primary, "Existing Primary labels should update live")
		assertTrue(Library:SetFont(env.Enum.Font.Ubuntu), "Expected SetFont(Enum.Font.Ubuntu) to succeed")
		assertEqual(keyRowName.FontFace.Enum, env.Enum.Font.Ubuntu, "Existing Primary labels should update to Ubuntu")
		local depHeaderTitle: any = nil
		for child in depGroup.Body.Parent._children do
			if child.Name == "Header" then
				for hChild in child._children do
					if hChild.Name == "HeaderTitle" then
						depHeaderTitle = hChild
						break
					end
				end
			end
		end
		assertTrue(depHeaderTitle ~= nil, "Expected HeaderTitle in depGroup")
		assertEqual(depHeaderTitle.FontFace.Enum, env.Enum.Font.Ubuntu, "Groupbox HeaderTitle should update FontFace live on SetFont")
		assertTrue(Library:SetMonoFont("Code"), "Expected SetMonoFont('Code') to succeed")
		assertEqual(keyRowKeycapLabel.FontFace, Library.Theme.Fonts.Mono, "Existing Mono labels should update independently")

		-- Custom Surface Tokens, BlurEffect & OLED Monolith reset verification
		local primaryGlassBtn = depGroup:AddButton({ Text = "Primary Glass Check", Style = "Primary" })
		local glassInput = depGroup:AddInput("GlassInputCheck", { Text = "Glass Input", Default = "ok" })
		local glassSlider = depGroup:AddSlider("GlassSliderCheck", { Text = "Glass Slider", Default = 1, Min = 0, Max = 10 })
		assertTrue(glassSlider ~= nil, "Expected GlassSliderCheck")

		local function getFirstInnerFrame(rowFrame: any): (any, any)
			for outer in rowFrame._children do
				if outer.ClassName == "Frame" then
					for inner in outer._children do
						if inner.ClassName == "Frame" then
							return outer, inner
						end
					end
				end
			end
			return nil, nil
		end

		local primaryBtnOuter, primaryBtnInner = getFirstInnerFrame(primaryGlassBtn.Container)
		local secondaryBtnOuter, secondaryBtnInner = getFirstInnerFrame(mainBtn.Container)
		local glassInputOuter, glassInputInner = getFirstInnerFrame(glassInput.Container or (function()
			for child in depGroup.Body._children do
				if child.Name == "Input_GlassInputCheck" then
					return child
				end
			end
			return nil
		end)())
		local glassSliderRow: any = nil
		for child in depGroup.Body._children do
			if child.Name == "Slider_GlassSliderCheck" then
				glassSliderRow = child
				break
			end
		end
		local glassSliderOuter, glassSliderInner = getFirstInnerFrame(glassSliderRow)
		local dropInner: any = nil
		for child in dropOuter._children do
			if child.ClassName == "Frame" then
				dropInner = child
				break
			end
		end

		Library:SetSurfaceStyle({ WindowTransparency = 0.16, SurfaceTransparency = 0.22, BlurSize = 8 })
		assertAlmostEqual(Library.Theme.CurrentSurface.WindowTransparency, 0.16, 0.01, "Custom WindowTransparency mismatch")
		assertAlmostEqual(Library.Theme.CurrentSurface.SurfaceTransparency, 0.22, 0.01, "Custom SurfaceTransparency mismatch")
		assertEqual(Library.Theme.CurrentSurface.BlurSize, 8, "Custom BlurSize mismatch")
		assertAlmostEqual(window.MainFrame.BackgroundTransparency, 0.16, 0.01, "MainWindow should adopt WindowTransparency")
		assertAlmostEqual(depGroup.Body.Parent.BackgroundTransparency, 0.22, 0.01, "Groupbox BoxInner should adopt SurfaceTransparency")
		assertEqual(dropOuter.BackgroundTransparency, 1, "Dropdown outer frame must stay transparent so SurfaceTransparency shows")
		assertAlmostEqual(dropInner.BackgroundTransparency, 0.22, 0.01, "Dropdown inner frame should adopt SurfaceTransparency")
		assertEqual(glassSliderOuter.BackgroundTransparency, 1, "Slider outer frame must stay transparent")
		assertAlmostEqual(glassSliderInner.BackgroundTransparency, 0.22, 0.01, "Slider track should adopt SurfaceTransparency")
		assertEqual(glassInputOuter.BackgroundTransparency, 1, "Input outer frame must stay transparent")
		assertAlmostEqual(glassInputInner.BackgroundTransparency, 0.22, 0.01, "Input inner frame should adopt SurfaceTransparency")
		assertEqual(secondaryBtnOuter.BackgroundTransparency, 1, "Secondary button outer frame must stay transparent")
		assertAlmostEqual(secondaryBtnInner.BackgroundTransparency, 0.22, 0.01, "Secondary button inner frame should adopt SurfaceTransparency")
		assertEqual(primaryBtnOuter.BackgroundTransparency, 1, "Primary button outer frame must stay transparent")
		assertEqual(primaryBtnInner.BackgroundTransparency, 0, "Primary CTA button should remain solid opaque")
		local activeBlur: any = nil
		for child in serviceInstances.Lighting._children do
			if child.ClassName == "BlurEffect" then
				activeBlur = child
				break
			end
		end
		assertTrue(activeBlur ~= nil and activeBlur.Enabled, "SetSurfaceStyle(BlurSize = 8) should enable BlurEffect in Lighting")
		assertEqual(activeBlur.Size, 8, "SetSurfaceStyle should set BlurEffect.Size = 8")
		window:SetVisible(false)
		assertFalse(activeBlur.Enabled, "Hiding window should disable BlurEffect")
		window:SetVisible(true)
		assertTrue(activeBlur.Enabled and activeBlur.Size == 8, "Reopening window should restore BlurEffect")

		Library:SetSurfaceStyle({ WindowTransparency = 0.25, SurfaceTransparency = 0.30, BlurSize = 12 })
		assertAlmostEqual(window.MainFrame.BackgroundTransparency, 0.25, 0.01, "SetSurfaceStyle should update WindowTransparency live")
		assertEqual(activeBlur.Size, 12, "SetSurfaceStyle should update BlurEffect.Size live")
		assertTrue(Library:SetFontSizes({ Header = 17, Label = 15 }), "SetFontSizes before SaveCustomTheme should apply")

		local savedThemeOk = Library.ThemeManager:SaveCustomTheme("glass_custom")
		assertTrue(savedThemeOk, "SaveCustomTheme with Surface tokens failed")

		assertTrue(Library:SetFontSizes({ Header = 14, Label = 12 }), "Resetting font sizes should apply")
		assertTrue(Library:RegisterThemePreset("OLED Monolith", {
			BgCanvas = Color3Mock.fromRGB(0, 0, 0),
			BgSidebar = Color3Mock.fromRGB(6, 6, 7),
			BgSurface = Color3Mock.fromRGB(10, 10, 11),
			BgElevated = Color3Mock.fromRGB(19, 19, 22),
			BgHover = Color3Mock.fromRGB(28, 28, 33),
			BorderSubtle = Color3Mock.fromRGB(36, 36, 40),
			BorderStrong = Color3Mock.fromRGB(62, 62, 70),
			TextPrimary = Color3Mock.fromRGB(242, 242, 242),
			TextSecondary = Color3Mock.fromRGB(160, 160, 168),
			TextMuted = Color3Mock.fromRGB(104, 104, 114),
			TextOnAccent = Color3Mock.fromRGB(255, 255, 255),
			AccentPrimary = Color3Mock.fromRGB(239, 68, 68),
			AccentHover = Color3Mock.fromRGB(248, 113, 113),
			StatusSuccess = Color3Mock.fromRGB(52, 211, 153),
			StatusWarning = Color3Mock.fromRGB(245, 158, 11),
			StatusDanger = Color3Mock.fromRGB(239, 68, 68),
		}), "RegisterThemePreset('OLED Monolith') should succeed")
		assertTrue(Library.ThemeManager:ApplyPreset("OLED Monolith"), "Expected OLED Monolith preset to apply")
		assertAlmostEqual(Library.Theme.Current.BgCanvas.R, 0, 0.001, "OLED Monolith BgCanvas should be pure black")
		assertAlmostEqual(Library.Theme.Current.AccentPrimary.R, 239 / 255, 0.01, "OLED Monolith crimson Accent R mismatch")
		assertEqual(Library.Theme.CurrentSurface.BlurSize, 0, "OLED Monolith should reset BlurSize to 0")
		assertFalse(activeBlur.Enabled, "Switching to OLED Monolith should disable BlurEffect")

		local loadedThemeOk = Library.ThemeManager:LoadCustomTheme("glass_custom")
		assertTrue(loadedThemeOk, "LoadCustomTheme failed")
		assertAlmostEqual(window.MainFrame.BackgroundTransparency, 0.25, 0.01, "LoadCustomTheme should restore custom WindowTransparency")
		assertEqual(activeBlur.Size, 12, "LoadCustomTheme should restore custom BlurSize")
		assertEqual(Library.Theme.RoleSizes.Header, 17, "LoadCustomTheme should restore custom Header RoleSize")
		assertEqual(Library.Theme.RoleSizes.Label, 15, "LoadCustomTheme should restore custom Label RoleSize")
		assertAlmostEqual(Library.Options.DevoidWindowTransparency.Value, 0.25, 0.01, "LoadCustomTheme should sync WindowTransparency slider")
		assertEqual(Library.Options.DevoidBackdropBlur.Value, 12, "LoadCustomTheme should sync BackdropBlur slider")
		assertAlmostEqual(Library.Options.DevoidAccentColor.Value.R, Library.Theme.Current.AccentPrimary.R, 0.01, "LoadCustomTheme should sync DevoidAccentColor")

		-- Legacy theme JSON omitting RoleSizes resets RoleSizes back to DefaultRoleSizes
		virtualFiles["DevoidTest/themes/legacy_no_roles.json"] = '{"AccentPrimary":"112233"}'
		local legacyOk = Library.ThemeManager:LoadCustomTheme("legacy_no_roles")
		assertTrue(legacyOk, "Legacy custom theme without RoleSizes should load")
		assertEqual(Library.Theme.RoleSizes.Header, 14, "Legacy theme without RoleSizes should reset Header to default 14")
		assertEqual(Library.Theme.RoleSizes.Label, 12, "Legacy theme without RoleSizes should reset Label to default 12")
		Library.ThemeManager:DeleteCustomTheme("legacy_no_roles")

		-- Custom theme browser, RefreshThemeList, and DeleteCustomTheme verification
		local themeList = Library.ThemeManager:RefreshThemeList()
		assertTrue(table.find(themeList, "glass_custom") ~= nil, "RefreshThemeList should list saved custom theme")
		assertTrue(Library.Options.DevoidThemeList ~= nil, "Expected DevoidThemeList dropdown in ThemeManager UI")
		local deletedOk, deletedName = Library.ThemeManager:DeleteCustomTheme("glass_custom")
		assertTrue(deletedOk, "DeleteCustomTheme failed")
		assertEqual(deletedName, "glass_custom", "Deleted theme name mismatch")
		assertNil(table.find(Library.ThemeManager:RefreshThemeList(), "glass_custom"), "Deleted custom theme should be removed from list")

		-- Individual control SetVisible(visible) verification
		local visLabel = depGroup:AddLabel("VisLabel")
		local visKey = visLabel:AddKeyPicker("VisKey", { Default = "Q" })
		local visColor = visLabel:AddColorPicker("VisColor", { Default = Color3Mock.fromRGB(255, 0, 0) })
		visLabel:SetVisible(false)
		assertFalse(visLabel.Container.Visible, "Label:SetVisible(false) should hide row")
		visLabel:SetVisible(true)
		assertTrue(visLabel.Container.Visible, "Label:SetVisible(true) should show row")
		visKey:SetVisible(false)
		visColor:SetVisible(false)
		masterToggle:SetVisible(false)
		assertFalse(masterToggle.Container.Visible, "Toggle:SetVisible(false) should hide row")
		masterToggle:SetVisible(true)
		glassSlider:SetVisible(false)
		assertFalse(glassSlider.Container.Visible, "Slider:SetVisible(false) should hide row")
		glassSlider:SetVisible(true)
		modeDrop:SetVisible(false)
		assertFalse(modeDrop.Container.Visible, "Dropdown:SetVisible(false) should hide row")
		modeDrop:SetVisible(true)
		glassInput:SetVisible(false)
		assertFalse(glassInput.Container.Visible, "Input:SetVisible(false) should hide row")
		glassInput:SetVisible(true)
		primaryGlassBtn:SetVisible(false)
		assertFalse(primaryGlassBtn.Container.Visible, "Button:SetVisible(false) should hide row")
		primaryGlassBtn:SetVisible(true)

		-- Window ResizeGrip & SetSize clamping to MinSize
		local resizeGrip: any = nil
		for child in window.MainFrame._children do
			if child.Name == "ResizeGrip" then
				resizeGrip = child
				break
			end
		end
		assertTrue(resizeGrip ~= nil, "Expected ResizeGrip on resizable MainWindow")
		window:SetSize(env.Vector2.new(300, 200))
		assertTrue(window.MainFrame.Size.X.Offset >= 540, "SetSize should clamp width to default MinSize 540")
		assertTrue(window.MainFrame.Size.Y.Offset >= 380, "SetSize should clamp height to default MinSize 380")
		window:SetSize(env.Vector2.new(820, 560))
		assertEqual(window.MainFrame.Size.X.Offset, 820, "SetSize should expand MainFrame width")
		assertEqual(window.MainFrame.Size.Y.Offset, 560, "SetSize should expand MainFrame height")

		-- Verify UI polish invariants: minimalist Toggle, clean Slider fill (no FillTip cap), Dropdown chevron rotation
		local depToggleRow: any = nil
		for child in depGroup.Body._children do
			if child.Name == "Toggle_DepMaster" then
				depToggleRow = child
				break
			end
		end
		local _, depToggleInner = getFirstInnerFrame(depToggleRow)
		local toggleDecorChildren = 0
		for child in depToggleInner._children do
			if child.ClassName == "Frame" or child.ClassName == "TextLabel" or child.ClassName == "ImageLabel" then
				toggleDecorChildren += 1
			end
		end
		assertEqual(toggleDecorChildren, 0, "Minimalist toggle inner box should not contain checkmark/dot children")

		local hasFillTip = false
		for child in glassSliderInner._children do
			if child.ClassName == "Frame" then
				for sub in child._children do
					if sub.Name == "FillTip" then
						hasFillTip = true
					end
				end
			end
		end
		assertFalse(hasFillTip, "Slider fill should not include FillTip cap")

		local dropChevron: any = nil
		for child in dropInner._children do
			if child.Name == "DropdownChevron" then
				dropChevron = child
				break
			end
		end
		assertTrue(dropChevron ~= nil, "Expected dropdown chevron")
		assertEqual(dropChevron.Text, "v", "Expected Enum.Font.Code-safe 'v' dropdown chevron")
		assertEqual(dropChevron.Rotation, 0, "Closed dropdown chevron should have 0deg rotation")
		dropTrigger.MouseButton1Click:Fire()
		assertEqual(dropChevron.Rotation, 180, "Open dropdown chevron should rotate 180deg")
		dropTrigger.MouseButton1Click:Fire()
		assertEqual(dropChevron.Rotation, 0, "Closed dropdown chevron should restore 0deg rotation")

		local unloadInvoked = 0
		Library:OnUnload(function()
			unloadInvoked += 1
		end)
		Library:OnUnload(function()
			error("non-fatal callback error")
		end)
		Library:OnUnload(function()
			unloadInvoked += 1
		end)
		Library.OnUnloadCountCheck = function()
			return unloadInvoked
		end
	end)

	test("Unload disconnects all tracked signals, invokes OnUnload callbacks, and destroys ScreenGui", function()
		local screenGui = Library.ActiveWindow.MainFrame.Parent
		local checkUnload = Library.OnUnloadCountCheck
		Library:Unload()
		assertEqual(checkUnload(), 2, "Expected both healthy OnUnload callbacks to run despite an erroring callback")
		assertTrue(screenGui.Destroyed, "ScreenGui was not destroyed on Unload")
		assertNil(Library.ActiveWindow, "ActiveWindow reference remained after Unload")
		assertNil(Library.WatermarkFrame, "WatermarkFrame reference remained after Unload")
		assertNil(Library.KeybindFrame, "KeybindFrame reference remained after Unload")

		local liveBlurs = 0
		for child in serviceInstances.Lighting._children do
			if child.ClassName == "BlurEffect" and not child.Destroyed then
				liveBlurs += 1
			end
		end
		assertEqual(liveBlurs, 0, "BlurEffect in Lighting should be destroyed on Unload")

		local connectedCount = 0
		for _, sig in activeSignals do
			if sig.Connected then
				connectedCount += 1
			end
		end
		assertEqual(connectedCount, 0, "Leaked active signal connections after Unload")
	end)

	test("auto-unloads previous instance on script re-execution via getgenv", function()
		local libA = loadDevoidBundle(env)
		local winA = libA:CreateWindow({ Title = "First" })
		local guiA = winA.MainFrame.Parent
		assertEqual(mockGlobalEnv.__DEVOID_UI_ACTIVE, libA, "Expected first Library registered on getgenv()")

		local libB = loadDevoidBundle(env)
		assertTrue(guiA.Destroyed, "Re-executing DevoidUI should auto-destroy previous ScreenGui")
		assertNil(libA.ActiveWindow, "Re-executing DevoidUI should unload previous ActiveWindow")
		assertEqual(mockGlobalEnv.__DEVOID_UI_ACTIVE, libB, "Expected new Library registered on getgenv()")

		libB:Unload()
		assertNil(mockGlobalEnv.__DEVOID_UI_ACTIVE, "Unload should clear active getgenv() slot")
	end)

	test("supports Lowercase = false to preserve mixed-case titles and widget labels", function()
		local libMixed = loadDevoidBundle(env)
		local winMixed = libMixed:CreateWindow({
			Title = "DevoidPro",
			Lowercase = false,
		})
		local mixedTab = winMixed:AddTab("CombatHub", "C")
		local mixedGroup = mixedTab:AddLeftGroupbox("Aimbot Settings")
		local mixedBtn = mixedGroup:AddButton("Apply Config")
		assertEqual(mixedTab.NavTitle.Text, "CombatHub", "Lowercase = false should preserve tab casing")
		assertEqual(mixedGroup.Title, "Aimbot Settings", "Lowercase = false should preserve groupbox casing")
		assertEqual(mixedBtn.Instance.Text, "Apply Config", "Lowercase = false should preserve button casing")
		libMixed:Unload()
	end)

	test("supports SetTextScale, SetFontSizes, multi-weight FontPackInput, and label/slider typography polish", function()
		local function findDescendant(root: any, predicate: (any) -> boolean): any
			if not root or not root._children then
				return nil
			end
			for child in root._children do
				if predicate(child) then
					return child
				end
				local nested = findDescendant(child, predicate)
				if nested then
					return nested
				end
			end
			return nil
		end

		local libFont = loadDevoidBundle(env)
		local winFont = libFont:CreateWindow({
			Title = "TypographyHub",
			TextScale = 1.2,
		})
		assertEqual(libFont.Theme.TextScale, 1.2, "WindowConfig.TextScale should initialize Theme.TextScale")

		local typoTab = winFont:AddTab("visuals", "V")
		local typoGroup = typoTab:AddLeftGroupbox("typography")
		local standaloneLbl = typoGroup:AddLabel("Plain description")
		local pickerLbl = typoGroup:AddLabel("Highlight color")
		pickerLbl:AddColorPicker("TypoHighlight", { Default = Color3Mock.fromRGB(0, 200, 255) })
		local typoToggle = typoGroup:AddToggle("TypoToggle", { Text = "Master toggle", Default = true })
		local typoSlider = typoGroup:AddSlider("TypoSlider", {
			Text = "Very long compact slider caption",
			Default = 50,
			Min = 0,
			Max = 100,
			Compact = true,
		})

		local headerTitle = findDescendant(typoGroup.Body.Parent, function(inst)
			return inst.ClassName == "TextLabel" and inst.Name == "HeaderTitle"
		end)
		local standaloneText = findDescendant(standaloneLbl.Container, function(inst)
			return inst.ClassName == "TextLabel"
		end)
		local pickerText = findDescendant(pickerLbl.Container, function(inst)
			return inst.ClassName == "TextLabel"
		end)
		local toggleText = findDescendant(typoToggle.Container, function(inst)
			return inst.ClassName == "TextLabel"
		end)
		local sliderDisplay = findDescendant(typoSlider.Container, function(inst)
			return inst.ClassName == "TextLabel" and string.find(tostring(inst.Text), "50", 1, true) ~= nil
		end)

		assertTrue(headerTitle ~= nil, "Expected HeaderTitle inside groupbox")
		assertTrue(standaloneText ~= nil and pickerText ~= nil, "Expected TextLabels inside AddLabel rows")
		assertTrue(toggleText ~= nil, "Expected TextLabel inside Toggle row")
		assertTrue(sliderDisplay ~= nil, "Expected displayLabel inside compact Slider")

		assertEqual(standaloneText.TextColor3, libFont.Theme.Current.TextSecondary, "Standalone AddLabel should use TextSecondary")
		assertEqual(pickerText.TextColor3, libFont.Theme.Current.TextPrimary, "Interactive AddLabel with ColorPicker should adopt TextPrimary")
		assertEqual(sliderDisplay.TextTruncate, env.Enum.TextTruncate.AtEnd, "Compact Slider displayLabel should truncate with ellipsis at end")

		-- Verify SetTextScale clamping and live updates across roles
		assertTrue(libFont:SetTextScale(0.2), "Expected SetTextScale to clamp low values")
		assertEqual(libFont.Theme.TextScale, 0.75, "Expected TextScale lower clamp at 0.75")
		assertTrue(libFont:SetTextScale(5.0), "Expected SetTextScale to clamp high values")
		assertEqual(libFont.Theme.TextScale, 1.5, "Expected TextScale upper clamp at 1.50")

		assertTrue(libFont:SetTextScale(1.25), "Expected SetTextScale(1.25) to apply")
		assertEqual(headerTitle.TextSize, 18, "HeaderTitle 14 * 1.25 should round to 18")
		assertEqual(toggleText.TextSize, 15, "Toggle label 12 * 1.25 should round to 15")
		assertEqual(sliderDisplay.TextSize, 14, "Slider display 11 * 1.25 should round to 14")

		-- Verify SetFontSizes role-level overrides while resetting scale to 1.0
		assertTrue(libFont:SetTextScale(1), "Expected SetTextScale(1) reset")
		assertTrue(libFont:SetFontSizes({ Header = 16, Label = 13, Control = 12 }), "Expected SetFontSizes to apply")
		assertEqual(headerTitle.TextSize, 16, "Header role size should update live to 16")
		assertEqual(toggleText.TextSize, 13, "Label role size should update live to 13")
		assertEqual(sliderDisplay.TextSize, 12, "Control role size should update live to 12")
		assertEqual(libFont.Theme.RoleSizes.Title, 16, "Unmodified Title role should stay at default 16")

		-- Verify multi-weight FontPackInput assigns Primary, PrimaryMedium, and PrimaryBold distinctly
		local packPrimary = env.Font.fromEnum(env.Enum.Font.SourceSans)
		local packMedium = env.Font.fromEnum(env.Enum.Font.GothamMedium)
		local packBold = env.Font.fromEnum(env.Enum.Font.GothamBold)
		assertTrue(libFont:SetFont({
			Primary = packPrimary,
			PrimaryMedium = packMedium,
			PrimaryBold = packBold,
		}), "Expected multi-weight FontPackInput to apply")
		assertEqual(toggleText.FontFace, packPrimary, "Toggle label should receive Primary weight")
		assertEqual(typoTab.NavTitle.FontFace, packMedium, "NavTitle should receive PrimaryMedium weight")
		assertEqual(headerTitle.FontFace, packBold, "HeaderTitle should receive PrimaryBold weight")

		-- Verify Unload resets text scale and role sizes before next session
		libFont:Unload()
		local libReset = loadDevoidBundle(env)
		assertEqual(libReset.Theme.TextScale, 1, "Unload should reset TextScale to 1")
		assertEqual(libReset.Theme.RoleSizes.Header, 14, "Unload should reset Header role size to 14")
		libReset:Unload()
	end)

	test("supports WindowConfig.TextSizes, per-widget TextSize/FontRole overrides, runtime SetTextSize(nil) revert, and HUD typography", function()
		local function findDescendant(root: any, predicate: (any) -> boolean): any
			if not root or not root._children then
				return nil
			end
			for child in root._children do
				if predicate(child) then
					return child
				end
				local nested = findDescendant(child, predicate)
				if nested then
					return nested
				end
			end
			return nil
		end

		local libCustom = loadDevoidBundle(env)
		local winCustom = libCustom:CreateWindow({
			Title = "CustomTypography",
			TextSizes = { Label = 13, Control = 12 },
		})
		assertEqual(libCustom.Theme.RoleSizes.Label, 13, "WindowConfig.TextSizes should initialize Label role size")
		assertEqual(libCustom.Theme.RoleSizes.Control, 12, "WindowConfig.TextSizes should initialize Control role size")

		local monoPack = env.Font.fromEnum(env.Enum.Font.RobotoMono)
		assertTrue(libCustom:SetMonoFont(monoPack), "SetMonoFont should succeed")

		local tab = winCustom:AddTab("Typo", "T")
		local group = tab:AddLeftGroupbox("Controls")

		local defaultLabel = group:AddLabel("Default Label")
		local customLabel = group:AddLabel({
			Text = "Custom Label",
			TextSize = 18,
			FontRole = "Mono",
		})
		local customToggle = group:AddToggle("CustomToggle", {
			Text = "Custom Toggle",
			TextSize = 15,
			FontRole = "PrimaryBold",
		})
		local customKey = customToggle:AddKeyPicker("CustomKey", {
			Default = "F",
			Mode = "Toggle",
			TextSize = 14,
		})
		local customButton = group:AddButton({
			Text = "Custom Button",
			TextSize = 16,
		})
		local customSlider = group:AddSlider("CustomSlider", {
			Text = "Custom Slider",
			Default = 25,
			Min = 0,
			Max = 100,
			TextSize = 14,
		})
		local customDropdown = group:AddDropdown("CustomDropdown", {
			Text = "Custom Dropdown",
			Values = { "Alpha", "Beta" },
			Default = "Alpha",
			TextSize = 15,
		})
		local customInput = group:AddInput("CustomInput", {
			Text = "Custom Input",
			Default = "abc",
			TextSize = 14,
		})

		local defaultLabelNode = findDescendant(defaultLabel.Container, function(inst) return inst.ClassName == "TextLabel" end)
		local customLabelNode = findDescendant(customLabel.Container, function(inst) return inst.ClassName == "TextLabel" end)
		local toggleLabelNode = findDescendant(customToggle.Container, function(inst) return inst.ClassName == "TextLabel" end)
		local keyButtonNode = findDescendant(customToggle.Container, function(inst) return inst.ClassName == "TextButton" and inst.Text == "f" end)
		local buttonNode = customButton.Instance
		local sliderTitleNode = findDescendant(customSlider.Container, function(inst) return inst.ClassName == "TextLabel" and inst.Text == "custom slider" end)
		local dropTitleNode = findDescendant(customDropdown.Container, function(inst) return inst.ClassName == "TextLabel" and inst.Text == "custom dropdown" end)
		local inputTitleNode = findDescendant(customInput.Container, function(inst) return inst.ClassName == "TextLabel" and inst.Text == "custom input" end)

		assertEqual(defaultLabelNode.TextSize, 13, "Default label should use WindowConfig.TextSizes.Label (13)")
		assertEqual(customLabelNode.TextSize, 18, "Custom label should apply TextSize override (18)")
		assertEqual(customLabelNode.FontFace, monoPack, "Custom label should apply FontRole = Mono")
		assertEqual(toggleLabelNode.TextSize, 15, "Custom toggle should apply TextSize override (15)")
		assertEqual(toggleLabelNode.FontFace, libCustom.Theme.Fonts.PrimaryBold, "Custom toggle should apply PrimaryBold font role")
		assertEqual(keyButtonNode.TextSize, 14, "Custom KeyPicker should apply TextSize override (14)")
		assertEqual(buttonNode.TextSize, 16, "Custom button should apply TextSize override (16)")
		assertEqual(sliderTitleNode.TextSize, 14, "Custom slider should apply TextSize override (14)")
		assertEqual(dropTitleNode.TextSize, 15, "Custom dropdown should apply TextSize override (15)")
		assertEqual(inputTitleNode.TextSize, 14, "Custom input should apply TextSize override (14)")

		-- Changing global Label role size should update non-overridden widgets while keeping overrides intact
		local layoutCalls = 0
		libCustom.Theme.registerTextLayoutCallback("testLayout", function()
			layoutCalls += 1
		end)
		assertTrue(libCustom:SetFontSizes({ Label = 16 }), "SetFontSizes should succeed")
		assertEqual(defaultLabelNode.TextSize, 16, "Non-overridden label should update with Label role")
		assertEqual(customLabelNode.TextSize, 18, "Overridden label should remain pinned to its override base (18)")
		assertTrue(layoutCalls >= 1, "Text layout callback should fire on role size update")

		-- Global TextScale should still scale overridden widgets proportionally
		assertTrue(libCustom:SetTextScale(1.25), "SetTextScale(1.25) should succeed")
		assertEqual(customLabelNode.TextSize, 23, "Overridden label 18 * 1.25 should round to 23")
		assertTrue(libCustom:SetTextScale(1), "SetTextScale(1) reset should succeed")

		-- Runtime SetTextSize(newSize) and SetTextSize(nil) revert to role size
		assertTrue(customLabel:SetTextSize(20), "SetTextSize(20) should update override live")
		assertEqual(customLabelNode.TextSize, 20, "Custom label should update to 20")
		assertTrue(customLabel:SetTextSize(nil), "SetTextSize(nil) should clear override")
		assertEqual(customLabelNode.TextSize, 16, "Clearing override should revert to current Label role size (16)")
		assertTrue(customKey:SetTextSize(nil), "KeyPicker SetTextSize(nil) should clear override")
		assertEqual(keyButtonNode.TextSize, 12, "KeyPicker should revert to Control role size (12)")

		-- HUD Watermark and KeybindList TextSize & FontRole configuration
		libCustom:SetWatermarkConfig({ Text = "hud-v1", TextSize = 15, FontRole = "PrimaryBold" })
		local watermarkText = findDescendant(libCustom.WatermarkFrame, function(inst) return inst.Name == "WatermarkLabel" end)
		assertEqual(watermarkText.TextSize, 15, "WatermarkConfig.TextSize should apply (15)")
		assertEqual(watermarkText.FontFace, libCustom.Theme.Fonts.PrimaryBold, "WatermarkConfig.FontRole should apply")

		libCustom:SetKeybindListConfig({ TextSize = 14, FontRole = "Mono" })
		local emptyHudLabel = findDescendant(libCustom.KeybindFrame, function(inst) return inst.Name == "EmptyState" end)
		local keyRowNameLabel = findDescendant(libCustom.KeybindFrame, function(inst) return inst.Name == "NameLabel" end)
		assertEqual(emptyHudLabel.TextSize, 14, "KeybindListConfig.TextSize should apply to EmptyState")
		assertEqual(keyRowNameLabel.TextSize, 14, "KeybindListConfig.TextSize should apply to active keybind rows")
		assertEqual(keyRowNameLabel.FontFace, monoPack, "KeybindListConfig.FontRole should apply to active keybind rows")

		libCustom:Unload()
	end)

	test("dynamically reflows row heights, headers, popovers, HUD, and toasts on text size changes", function()
		local function findDescendant(root: any, predicate: (any) -> boolean): any
			if not root or not root._children then
				return nil
			end
			for child in root._children do
				if predicate(child) then
					return child
				end
				local nested = findDescendant(child, predicate)
				if nested then
					return nested
				end
			end
			return nil
		end

		local libReflow = loadDevoidBundle(env)
		local winReflow = libReflow:CreateWindow({
			Title = "ReflowWindow",
			FooterText = "ready",
		})
		local tab = winReflow:AddTab("General", "G")
		local group = tab:AddLeftGroupbox("Behavior")
		local tabbox = tab:AddRightTabbox("Modes")
		local subTab = tabbox:AddTab("Primary")

		local lbl = group:AddLabel("Row label")
		local tog = group:AddToggle("ReflowToggle", { Text = "Enable feature" })
		local key = tog:AddKeyPicker("ReflowKey", { Default = "Q", Mode = "Toggle" })
		local btn = group:AddButton({ Text = "Primary Action" })
		local subBtn = btn:AddButton({ Text = "Secondary" })
		local sld = group:AddSlider("ReflowSlider", { Text = "Strength", Default = 40, Min = 0, Max = 100 })
		local drp = group:AddDropdown("ReflowDrop", { Text = "Target", Values = { "Head", "Chest" }, Default = "Head" })
		local inp = group:AddInput("ReflowInput", { Text = "Label", Default = "value" })
		local subTog = subTab:AddToggle("SubToggle", { Text = "Sub option" })

		-- 1. Verify exact baseline Linoria pixel geometry at default sizes
		assertEqual(lbl.Container.Size.Y.Offset, 18, "Default Label row height should be 18px")
		assertEqual(tog.Container.Size.Y.Offset, 18, "Default Toggle row height should be 18px")
		assertEqual(btn.Container.Size.Y.Offset, 20, "Default Button row height should be 20px")
		assertEqual(sld.Container.Size.Y.Offset, 32, "Default Slider row height should be 32px")
		assertEqual(drp.Container.Size.Y.Offset, 38, "Default Dropdown row height should be 38px")
		assertEqual(inp.Container.Size.Y.Offset, 38, "Default Input row height should be 38px")

		local topHeader = findDescendant(winReflow.MainFrame, function(inst) return inst.Name == "TopHeader" end)
		local footerBar = findDescendant(winReflow.MainFrame, function(inst) return inst.Name == "FooterBar" end)
		local groupHeader = findDescendant(group.Container, function(inst) return inst.Name == "Header" end)
		local tabStrip = findDescendant(tabbox.Container, function(inst) return inst.Name == "TabStrip" end)
		assertEqual(topHeader.Size.Y.Offset, 44, "Default TopHeader height should be 44px")
		assertEqual(footerBar.Size.Y.Offset, 22, "Default FooterBar height should be 22px")
		assertEqual(groupHeader.Size.Y.Offset, 18, "Default Groupbox Header height should be 18px")
		assertEqual(tabStrip.Size.Y.Offset, 22, "Default Tabbox TabStrip height should be 22px")

		-- 2. Enlarge role sizes and verify all rows, chrome, HUD, and toasts expand cleanly
		assertTrue(libReflow:SetFontSizes({ Title = 24, Header = 20, Label = 18, Control = 16, Meta = 14 }), "SetFontSizes should apply")

		assertEqual(lbl.Container.Size.Y.Offset, 24, "Label row should expand to 18 + 6 = 24px")
		assertEqual(tog.Container.Size.Y.Offset, 24, "Toggle row should expand to 18 + 6 = 24px")
		assertEqual(btn.Container.Size.Y.Offset, 26, "Button row should expand to 18 + 8 = 26px")
		assertEqual(sld.Container.Size.Y.Offset, 44, "Slider row should expand when Label=18 (title 20 + gap 3 + bar 19 + 2 = 44)")
		assertEqual(drp.Container.Size.Y.Offset, 50, "Dropdown row should expand when Label=18 (title 21 + gap 3 + box 26 = 50)")
		assertEqual(inp.Container.Size.Y.Offset, 50, "Input row should expand when Label=18 (title 21 + gap 3 + box 26 = 50)")
		assertTrue(subTog.Container.Size.Y.Offset == 24, "Sub-tab toggle should also expand to 24px")

		local keyBadge = findDescendant(tog.Container, function(inst) return inst.Name == "KeyPicker_ReflowKey" end)
		assertEqual(keyBadge.Size.Y.Offset, 20, "KeyPicker badge should expand to 16 + 4 = 20px")

		assertEqual(groupHeader.Size.Y.Offset, 24, "Groupbox header should expand to 20 + 4 = 24px")
		assertEqual(group.Body.Position.Y.Offset, 14, "Groupbox Body.Position.Y should shift to halfHeader(12) + 2 = 14px")
		assertEqual(tabStrip.Size.Y.Offset, 28, "Tabbox TabStrip should expand to 20 + 8 = 28px")
		assertEqual(subTab.Body.Position.Y.Offset, 31, "Tabbox sub-tab Body.Position.Y should shift to 28 + 3 = 31px")
		assertEqual(topHeader.Size.Y.Offset, 56, "TopHeader should expand when Meta=14 (16) and Title=24 (28)")
		assertEqual(winReflow.PagesRoot.Position.Y.Offset, 56, "PagesRoot.Position.Y should track TopHeader height (56)")
		assertEqual(footerBar.Size.Y.Offset, 26, "FooterBar should expand when Meta=14 (14 + 12 = 26)")

		libReflow:SetWatermarkConfig({ Text = "hud-scaled", TextSize = 18 })
		assertEqual(libReflow.WatermarkFrame.Size.Y.Offset, 27, "Watermark should expand to 18 + 9 = 27px")
		libReflow:SetKeybindListConfig({ TextSize = 18 })
		local keyRow = findDescendant(libReflow.KeybindFrame, function(inst) return inst.Name == "KeyRow_ReflowKey" end)
		assertEqual(keyRow.Size.Y.Offset, 24, "Keybind HUD row should expand to 18 + 6 = 24px")

		libReflow:Notify("scaled toast", 5)
		local toastCard = findDescendant(libReflow.ActiveWindow.MainFrame.Parent, function(inst) return inst.Name == "Toast" end)
		assertEqual(toastCard.Size.Y.Offset, 28, "Toast card should expand to 18 + 10 = 28px")

		-- 3. Per-widget SetTextSize and revert with nil should reflow that row live (including split buttons)
		assertTrue(subBtn:SetTextSize(24), "Split sub-button SetTextSize(24) should succeed")
		assertEqual(btn.Container.Size.Y.Offset, 32, "Split button row should grow to max button height (24 + 8 = 32px)")
		assertTrue(subBtn:SetTextSize(nil), "Split sub-button SetTextSize(nil) should revert")
		assertEqual(btn.Container.Size.Y.Offset, 26, "Split button row should shrink back to 26px")

		assertTrue(key:SetTextSize(20), "KeyPicker SetTextSize(20) should succeed")
		assertEqual(keyBadge.Size.Y.Offset, 24, "KeyPicker badge should expand to 20 + 4 = 24px")

		libReflow:Unload()
	end)

	test("aligns Tabbox and Groupbox geometry and crisp 1px Frame border thickness", function()
		local function findChild(root: any, predicate: (any) -> boolean): any
			for child in root._children do
				if predicate(child) then
					return child
				end
			end
			return nil
		end

		local libAlign = loadDevoidBundle(env)
		local winAlign = libAlign:CreateWindow({ Title = "AlignCheck" })
		local tab = winAlign:AddTab("Combat", "combat")
		local leftGroup = tab:AddLeftGroupbox("Targeting")
		local rightTabbox = tab:AddRightTabbox("Filters")
		local subTab = rightTabbox:AddTab("Priority")
		rightTabbox:AddTab("Safety")

		local groupPad = findChild(leftGroup.Container, function(c) return c.ClassName == "UIPadding" end)
		local tabboxPad = findChild(rightTabbox.Container, function(c) return c.ClassName == "UIPadding" end)
		local groupInner = findChild(leftGroup.Container, function(c) return c.Name == "BoxInner" end)
		local tabboxInner = findChild(rightTabbox.Container, function(c) return c.Name == "BoxInner" end)

		local outerTop = findChild(tabboxInner, function(c) return c.Name == "OuterBorderTop" end)
		local outerLeft = findChild(tabboxInner, function(c) return c.Name == "OuterBorderLeft" end)
		local innerLeft = findChild(tabboxInner, function(c) return c.Name == "InnerBorderLeft" end)
		local highlightBar = findChild(tabboxInner, function(c) return c.Name == "HighlightBar" end)
		local tabStrip = findChild(tabboxInner, function(c) return c.Name == "TabStrip" end)

		assertEqual(groupPad.PaddingLeft.Offset, 0, "Groupbox left padding should be 0")
		assertEqual(groupPad.PaddingRight.Offset, 0, "Groupbox right padding should be 0")
		assertEqual(tabboxPad.PaddingLeft.Offset, 0, "Tabbox left padding should be 0 to match Groupbox")
		assertEqual(tabboxPad.PaddingRight.Offset, 0, "Tabbox right padding should be 0 to match Groupbox")
		assertEqual(tabboxPad.PaddingBottom.Offset, 0, "Tabbox bottom padding should be 0 to match Groupbox")
		assertEqual(tabboxPad.PaddingTop.Offset, groupPad.PaddingTop.Offset - outerTop.Size.Y.Offset, "Tabbox top padding should offset OuterBorderTop so HighlightBar aligns with Groupbox HeaderRule")
		assertEqual(tabboxPad.PaddingTop.Offset + highlightBar.Position.Y.Offset, groupPad.PaddingTop.Offset, "Tabbox HighlightBar and Groupbox HeaderRule must share the exact same Y baseline")
		assertEqual(tabboxInner.Size.X.Scale, 1, "Tabbox BoxInner should span full column width")
		assertEqual(tabboxInner.Size.X.Offset, 0, "Tabbox BoxInner should have zero horizontal offset")

		local outerStroke = findChild(rightTabbox.Container, function(c) return c.ClassName == "UIStroke" end)
		local innerStroke = findChild(tabboxInner, function(c) return c.ClassName == "UIStroke" end)
		assertNil(outerStroke, "Tabbox outer container must not use UIStroke")
		assertNil(innerStroke, "Tabbox inner container must not use UIStroke")

		assertTrue(outerTop ~= nil and outerTop.Size.Y.Offset == 1, "Tabbox top outer border should be 1px Frame")
		assertTrue(outerLeft ~= nil and outerLeft.Size.X.Offset == 1, "Tabbox left outer border should be 1px Frame")
		assertTrue(innerLeft ~= nil and innerLeft.Size.X.Offset == 1, "Tabbox left inner border should be 1px Frame")
		assertEqual(innerLeft.Position.Y.Offset, 3, "Tabbox InnerBorderLeft should start below 1px OuterBorderTop + 2px HighlightBar")
		assertEqual(highlightBar.Position.X.Offset, 1, "Tabbox HighlightBar should sit inside 1px outer border")
		assertEqual(highlightBar.Position.Y.Offset, 1, "Tabbox HighlightBar should sit directly below 1px top outer border")
		assertEqual(highlightBar.Size.Y.Offset, 2, "Tabbox HighlightBar should be 2px thick to match KeybindList and Groupbox")
		assertEqual(tabStrip.Position.X.Offset, 2, "Tabbox TabStrip should inset past 2px left border")
		assertEqual(tabStrip.Position.Y.Offset, 3, "Tabbox TabStrip should start below 1px OuterBorderTop + 2px HighlightBar")
		assertEqual(tabStrip.Size.X.Offset, -4, "Tabbox TabStrip should clear 2px left and 2px right borders")
		local groupHeaderTitle = findChild(findChild(groupInner, function(c) return c.Name == "Header" end), function(c) return c.Name == "HeaderTitle" end)
		local safetyTab = rightTabbox.Tabs.Safety
		assertEqual(groupHeaderTitle.TextSize, 14, "Groupbox HeaderTitle should default to 14px Header role")
		assertEqual(subTab.HeaderButton.TextSize, groupHeaderTitle.TextSize, "Tabbox HeaderButton TextSize must match Groupbox HeaderTitle TextSize")
		assertEqual(safetyTab.HeaderButton.TextSize, groupHeaderTitle.TextSize, "All Tabbox sub-tabs must match Groupbox HeaderTitle TextSize")
		assertEqual(subTab.Body.Position.Y.Offset, 25, "Tabbox sub-tab Body should sit at stripHeight + 3")

		-- Changing Label role must not decouple Tabbox headers from Groupbox Header role
		assertTrue(libAlign:SetFontSizes({ Label = 16 }), "SetFontSizes Label = 16 should succeed")
		assertEqual(subTab.HeaderButton.TextSize, groupHeaderTitle.TextSize, "Tabbox HeaderButton must stay matched to Groupbox on Label resize")
		assertEqual(subTab.HeaderButton.TextSize, 14, "Tabbox HeaderButton must remain 14px when only Label changes")

		assertTrue(libAlign:SetFontSizes({ Header = 20 }), "SetFontSizes Header = 20 should succeed")
		assertEqual(groupHeaderTitle.TextSize, 20, "Groupbox HeaderTitle should resize to 20px")
		assertEqual(subTab.HeaderButton.TextSize, 20, "Tabbox HeaderButton should resize to 20px")
		assertEqual(tabStrip.Size.Y.Offset, 28, "Tabbox TabStrip should resize to 20 + 8 = 28px")
		assertEqual(subTab.Body.Position.Y.Offset, 31, "Tabbox sub-tab Body should shift to 28 + 3 = 31px")
		assertEqual(tabboxPad.PaddingTop.Offset, groupPad.PaddingTop.Offset - outerTop.Size.Y.Offset, "Tabbox top padding should keep HighlightBar aligned with Groupbox after Header resize")
		assertEqual(tabboxPad.PaddingTop.Offset + highlightBar.Position.Y.Offset, groupPad.PaddingTop.Offset, "Tabbox HighlightBar and Groupbox HeaderRule must stay aligned on Y after Header resize")
		assertEqual(tabboxPad.PaddingTop.Offset, 10, "Tabbox top padding should resize to 10px for Header = 20")

		assertTrue(libAlign:SetTextScale(1.25), "SetTextScale 1.25 should succeed")
		assertEqual(groupHeaderTitle.TextSize, 25, "Groupbox HeaderTitle should scale to 25px")
		assertEqual(subTab.HeaderButton.TextSize, groupHeaderTitle.TextSize, "Tabbox HeaderButton should match Groupbox under TextScale")

		assertTrue(libAlign:SetTextScale(1), "SetTextScale 1 should succeed")
		assertTrue(libAlign:SetFontSizes({ Header = 10 }), "SetFontSizes Header = 10 should succeed")
		assertEqual(subTab.HeaderButton.TextSize, groupHeaderTitle.TextSize, "Tabbox and Groupbox should match when shrunk to 10px")
		assertEqual(tabStrip.Size.Y.Offset, 20, "Tabbox TabStrip should clamp cleanly to minHeight 20px when Header = 10")
		assertEqual(subTab.Body.Position.Y.Offset, 23, "Tabbox sub-tab Body should shift back to 20 + 3 = 23px")

		-- Empty Tabbox created before SetFontSizes must still update PaddingTop and StripHeight before AddTab is called
		local emptyTabbox = winAlign:AddTab("EmptyTabboxTab"):AddLeftTabbox("Empty")
		assertTrue(libAlign:SetFontSizes({ Header = 22 }), "SetFontSizes Header = 22 should notify layout even for empty Tabbox")
		local lateSub = emptyTabbox:AddTab("Late")
		local emptyPad = findChild(emptyTabbox.Container, function(c) return c.ClassName == "UIPadding" end)
		assertEqual(emptyPad.PaddingTop.Offset, 11, "Empty Tabbox top padding should update to 11px for Header = 22")
		assertEqual(lateSub.Body.Position.Y.Offset, 33, "Late Tabbox subtab Body should use updated stripHeight(30) + 3 = 33px")

		libAlign:Unload()
	end)

	test("supports full SearchConfig, custom search shortcut, TopHeader flex reflow, clear button, OnSearch, and dropdown filter options", function()
		local function findDescendant(root: any, predicate: (any) -> boolean): any
			if not root or not root._children then
				return nil
			end
			for child in root._children do
				if predicate(child) then
					return child
				end
				local nested = findDescendant(child, predicate)
				if nested then
					return nested
				end
			end
			return nil
		end

		local searchEvents: { { query: string, count: number } } = {}
		local libSearch = loadDevoidBundle(env)
		local winSearch = libSearch:CreateWindow({
			Title = "SearchHub",
			Search = {
				Width = 240,
				Height = 32,
				Placeholder = "Find Setting...",
				TextSize = 14,
				FontRole = "Mono",
				ShortcutKey = env.Enum.KeyCode.F,
				ShortcutModifier = env.Enum.KeyCode.LeftShift,
				ClearButton = true,
				AutoSwitchTab = false,
				OnSearch = function(query: string, matchCount: number)
					table.insert(searchEvents, { query = query, count = matchCount })
				end,
			},
		})

		local tabA = winSearch:AddTab("Combat", "C")
		local groupA = tabA:AddLeftGroupbox("Aim")
		local aimToggle = groupA:AddToggle("SearchAim", { Text = "Silent Aim" })

		local tabB = winSearch:AddTab("Visuals", "V")
		local groupB = tabB:AddLeftGroupbox("ESP")
		local espToggle = groupB:AddToggle("SearchEsp", { Text = "Player Box" })
		local filterDrop = groupB:AddDropdown("FilterDrop", {
			Text = "Items",
			Values = { "One", "Two" },
			Searchable = true,
			FilterPlaceholder = "type item...",
			FilterTextSize = 15,
		})

		local topHeader = findDescendant(winSearch.MainFrame, function(inst) return inst.Name == "TopHeader" end)
		local searchWrap = findDescendant(topHeader, function(inst) return inst.Name == "SearchWrap" end)
		local pill = findDescendant(topHeader, function(inst) return inst.Name == "ConfigStatusPill" end)
		local searchBox = findDescendant(searchWrap, function(inst) return inst.ClassName == "TextBox" end)
		local shortcutBadge = findDescendant(searchWrap, function(inst) return inst.Name == "ShortcutHint" end)
		local clearButton = findDescendant(searchWrap, function(inst) return inst.Name == "ClearSearch" end)
		local pageTitle = findDescendant(topHeader, function(inst) return inst.Position and inst.Position.X.Offset == 14 and inst.ClassName == "TextLabel" end)

		assertEqual(searchWrap.Size.X.Offset, 240, "SearchConfig.Width should size SearchWrap to 240px")
		assertEqual(searchWrap.Size.Y.Offset, 32, "SearchConfig.Height should size SearchWrap to 32px")
		assertEqual(topHeader.Size.Y.Offset, 44, "TopHeader should accommodate 32px search bar cleanly")
		assertEqual(pill.Position.X.Offset, -(14 + 240 + 8), "ConfigStatusPill should shift left of 240px SearchWrap")
		assertTrue(pageTitle.Size.X.Offset <= -262, "PageTitle clearance should adjust dynamically for 240px SearchWrap")
		assertEqual(searchBox.PlaceholderText, "find setting...", "SearchConfig.Placeholder should apply")
		assertEqual(searchBox.TextSize, 14, "SearchConfig.TextSize should apply (14)")
		assertEqual(searchBox.FontFace, libSearch.Theme.Fonts.Mono, "SearchConfig.FontRole = Mono should apply")
		assertEqual(shortcutBadge.Text, "shift+f", "ShortcutHint should auto-format Shift+F")
		assertTrue(shortcutBadge.Visible, "ShortcutHint should be visible initially")
		assertFalse(clearButton.Visible, "ClearSearch should stay hidden while query is empty")

		-- Verify custom Shift+F shortcut triggers Focus (and default Ctrl+K no longer triggers)
		local searchFocusedCount = 0
		searchBox.CaptureFocus = function()
			searchFocusedCount += 1
		end
		local prevIsKeyDown = serviceInstances.UserInputService.IsKeyDown
		serviceInstances.UserInputService.IsKeyDown = function(_, keyCode)
			return keyCode == env.Enum.KeyCode.LeftControl
		end
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.K,
		}, false)
		assertEqual(searchFocusedCount, 0, "Old Ctrl+K should not fire after rebinding to Shift+F")

		serviceInstances.UserInputService.IsKeyDown = function(_, keyCode)
			return keyCode == env.Enum.KeyCode.LeftShift
		end
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.F,
		}, false)
		serviceInstances.UserInputService.IsKeyDown = prevIsKeyDown
		assertEqual(searchFocusedCount, 1, "Custom Shift+F shortcut should focus SearchBox")

		-- AutoSwitchTab = false should filter rows without switching away from active tabA
		winSearch:SetSearchText("player box")
		assertEqual(searchBox.Text, "player box", "SetSearchText should populate SearchBox")
		assertTrue(clearButton.Visible, "ClearSearch should appear when query is non-empty")
		assertFalse(shortcutBadge.Visible, "ShortcutHint should hide when query is non-empty")
		assertFalse(aimToggle.Container.Visible, "Unmatched row in Tab A should hide")
		assertTrue(espToggle.Container.Visible, "Matched row in Tab B should stay visible")
		assertTrue(tabA.IsActive, "AutoSwitchTab = false should preserve active Tab A")
		assertTrue(#searchEvents >= 1 and searchEvents[#searchEvents].query == "player box" and searchEvents[#searchEvents].count == 1, "OnSearch should report query and matchCount")

		-- ClearSearch restores rows and fires OnSearch("", 0)
		winSearch:ClearSearch()
		assertEqual(searchBox.Text, "", "ClearSearch should empty SearchBox")
		assertTrue(aimToggle.Container.Visible, "ClearSearch should restore rows")
		assertFalse(clearButton.Visible, "ClearSearch should hide ClearSearch button")
		assertEqual(searchEvents[#searchEvents].query, "", "OnSearch should fire on clear")
		assertEqual(searchEvents[#searchEvents].count, 0, "OnSearch matchCount should be 0 on clear")

		-- Runtime SetSearchConfig: disable shortcut + hide badge, disable search bar
		winSearch:SetSearchConfig({
			ShortcutKey = false,
			ShowShortcutBadge = false,
			Placeholder = "quick jump",
			Width = 180,
		})
		assertEqual(searchBox.PlaceholderText, "quick jump", "SetSearchConfig should update Placeholder")
		assertEqual(searchWrap.Size.X.Offset, 180, "SetSearchConfig should resize SearchWrap to 180px")
		assertFalse(shortcutBadge.Visible, "ShortcutHint should hide when disabled")

		winSearch:SetSearchVisible(false)
		assertFalse(searchWrap.Visible, "SetSearchVisible(false) should hide SearchWrap")
		assertEqual(pill.Position.X.Offset, -14, "ConfigStatusPill should shift to -14 when SearchWrap is hidden")

		-- Verify searchable dropdown FilterPlaceholder & FilterTextSize
		local dropTrigger = findDescendant(filterDrop.Container, function(inst) return inst.ClassName == "TextButton" end)
		dropTrigger.MouseButton1Click:Fire()
		local filterBox = findDescendant(winSearch.MainFrame.Parent, function(inst)
			return inst.ClassName == "TextBox" and inst.PlaceholderText == "type item..."
		end)
		assertTrue(filterBox ~= nil, "Dropdown FilterPlaceholder should apply to popover filter box")
		assertEqual(filterBox.TextSize, 15, "Dropdown FilterTextSize should apply (15)")

		-- Verify custom FilterHeight, MenuWidth, and Searchable = false on > 6 items
		local sizedFilterDrop = groupB:AddDropdown("SizedFilterDrop", {
			Text = "Sized Filter",
			Values = { "Alpha", "Beta", "Gamma", "Delta", "Epsilon", "Zeta", "Eta", "Theta" },
			Searchable = true,
			FilterHeight = 32,
			MenuWidth = 280,
		})
		local sizedTrigger = findDescendant(sizedFilterDrop.Container, function(inst) return inst.ClassName == "TextButton" end)
		sizedTrigger.MouseButton1Click:Fire()
		local overlayLayer = findDescendant(winSearch.MainFrame.Parent, function(inst) return inst.Name == "OverlayLayer" end)
		local function getPopoverRoot(node: any): any?
			local cursor = node
			while cursor ~= nil and cursor.Parent ~= overlayLayer do
				cursor = cursor.Parent
			end
			return cursor
		end
		local sizedScroll = findDescendant(overlayLayer, function(inst) return inst.ClassName == "ScrollingFrame" and not inst.Destroyed end)
		local sizedMenu = getPopoverRoot(sizedScroll)
		local sizedFilterOuter = findDescendant(sizedMenu, function(inst) return inst.ClassName == "TextBox" end).Parent.Parent
		assertEqual(sizedMenu.Size.X.Offset, 280, "MenuWidth should set dropdown popover width to 280px")
		assertEqual(sizedFilterOuter.Size.Y.Offset, 32, "FilterHeight should set dropdown filter box height to 32px")

		local noFilterDrop = groupB:AddDropdown("NoFilterLongDrop", {
			Text = "No Filter Long",
			Values = { "1", "2", "3", "4", "5", "6", "7", "8" },
			Searchable = false,
		})
		local noFilterTrigger = findDescendant(noFilterDrop.Container, function(inst) return inst.ClassName == "TextButton" end)
		noFilterTrigger.MouseButton1Click:Fire()
		local noFilterScroll = findDescendant(overlayLayer, function(inst) return inst.ClassName == "ScrollingFrame" and not inst.Destroyed end)
		local noFilterMenu = getPopoverRoot(noFilterScroll)
		local suppressedFilter = findDescendant(noFilterMenu, function(inst) return inst.ClassName == "TextBox" end)
		assertNil(suppressedFilter, "Searchable = false should suppress filter box even when > 6 items")

		libSearch:Unload()
	end)

	test("uses crisp sharp Linoria-style square edges without UICorner rounding on components", function()
		local function hasCornerDescendant(root: any): boolean
			if not root or not root._children then
				return false
			end
			for child in root._children do
				if child.ClassName == "UICorner" then
					return true
				end
				if hasCornerDescendant(child) then
					return true
				end
			end
			return false
		end

		local libSharp = loadDevoidBundle(env)
		assertEqual(libSharp.Theme.CurrentFontName, "code", "Default Linoria font preset should be 'code'")
		assertEqual(libSharp.Theme.Fonts.Primary.Enum, env.Enum.Font.Code, "Primary font should default to Enum.Font.Code")
		assertEqual(libSharp.Theme.Fonts.Mono.Enum, env.Enum.Font.Code, "Mono font should default to Enum.Font.Code")
		local winSharp = libSharp:CreateWindow({ Title = "SharpHub" })
		local tabSharp = winSharp:AddTab("main", "M")
		local groupSharp = tabSharp:AddLeftGroupbox("controls")
		local lblSharp = groupSharp:AddLabel("Color & Bind")
		lblSharp:AddColorPicker("SharpCP", { Default = Color3Mock.fromRGB(255, 0, 0) })
		lblSharp:AddKeyPicker("SharpKP", { Default = "F" })
		local togSharp = groupSharp:AddToggle("SharpToggle", { Text = "Enable", Default = true })
		local btnSharp = groupSharp:AddButton("Run")
		local sldSharp = groupSharp:AddSlider("SharpSlider", { Text = "Speed", Default = 10, Min = 0, Max = 50 })
		local drpSharp = groupSharp:AddDropdown("SharpDrop", { Text = "Mode", Values = { "A", "B" }, Multi = true })
		local inpSharp = groupSharp:AddInput("SharpInput", { Text = "Name", Placeholder = "..." })

		for child in winSharp.MainFrame._children do
			assertTrue(child.ClassName ~= "UICorner", "MainWindow should have zero corner rounding")
		end
		assertFalse(hasCornerDescendant(groupSharp.Body.Parent), "Groupbox and all widget controls should have zero UICorner rounding")
		assertFalse(hasCornerDescendant(tabSharp.NavButton), "Sidebar nav button should have zero UICorner rounding")
		assertFalse(hasCornerDescendant(togSharp.Container), "Toggle should have zero UICorner rounding")
		assertFalse(hasCornerDescendant(btnSharp.Container), "Button should have zero UICorner rounding")
		assertFalse(hasCornerDescendant(sldSharp.Container), "Slider should have zero UICorner rounding")
		assertFalse(hasCornerDescendant(drpSharp.Container), "Dropdown should have zero UICorner rounding")
		assertFalse(hasCornerDescendant(inpSharp.Container), "Input should have zero UICorner rounding")

		-- Verify Linoria inner component structure: frameless KeyPicker, 28x14 ColorPicker swatch, BgCanvas toggle/slider/input troughs
		local kpOuter: any = nil
		local kpBtn: any = nil
		local cpSwatch: any = nil
		for child in lblSharp.Container._children do
			if child.ClassName == "Frame" then
				for attach in child._children do
					if attach.Name == "KeyPicker_SharpKP" then
						kpOuter = attach
						for sub in attach._children do
							if sub.ClassName == "Frame" then
								for leaf in sub._children do
									if leaf.ClassName == "TextButton" then
										kpBtn = leaf
										break
									end
								end
							end
						end
					elseif attach.Name == "ColorPicker_SharpCP" then
						cpSwatch = attach
					end
				end
			end
		end
		assertTrue(kpOuter ~= nil and kpOuter.ClassName == "Frame", "Linoria KeyPicker should render boxed PickOuter Frame")
		assertTrue(kpBtn ~= nil and kpBtn.Text == "f", "Linoria KeyPicker inner button should display key text")
		assertEqual(cpSwatch.Size.X.Offset, 28, "Linoria ColorPicker swatch should be 28px wide")
		assertEqual(cpSwatch.Size.Y.Offset, 14, "Linoria ColorPicker swatch should be 14px tall")

		local function firstFrameChild(parent: any, requiredName: string?): any
			for child in parent._children do
				if child.ClassName == "Frame" and (requiredName == nil or child.Name == requiredName) then
					return child
				end
			end
			return nil
		end

		local cpSwatchInner = firstFrameChild(cpSwatch)
		local cpHasGrad = false
		for child in cpSwatchInner._children do
			if child.ClassName == "UIGradient" then
				cpHasGrad = true
				break
			end
		end
		assertFalse(cpHasGrad, "Linoria ColorPicker swatch inner should use clean flat fill without UIGradient")

		local sharpToggleOuter = firstFrameChild(togSharp.Container, "ToggleOuter")
		local sharpToggleInner = firstFrameChild(sharpToggleOuter)
		local togHasGrad = false
		for child in sharpToggleInner._children do
			if child.ClassName == "UIGradient" then
				togHasGrad = true
				break
			end
		end
		assertFalse(togHasGrad, "Linoria Toggle checkbox inner should use flat fill without UIGradient")
		togSharp:SetValue(false)
		assertEqual(sharpToggleInner.BackgroundColor3, libSharp.Theme.Current.BgElevated, "Inactive Linoria Toggle checkbox should use MainColor (BgElevated)")

		local sharpSliderOuter = firstFrameChild(sldSharp.Container)
		local sharpSliderInner = firstFrameChild(sharpSliderOuter)
		assertEqual(sharpSliderOuter.Size.Y.Offset, 13, "Non-compact Linoria slider bar should be 13px tall")
		assertEqual(sharpSliderInner.BackgroundColor3, libSharp.Theme.Current.BgElevated, "Slider track should use MainColor (BgElevated)")
		assertEqual(sldSharp.DisplayLabel.Parent, sharpSliderInner, "Linoria non-compact slider label should sit centered inside SliderInner")

		local sharpInputOuter = firstFrameChild(inpSharp.Container)
		local sharpInputInner = firstFrameChild(sharpInputOuter)
		assertEqual(sharpInputInner.BackgroundColor3, libSharp.Theme.Current.BgElevated, "Linoria Input inner should use MainColor (BgElevated)")
		local inpHasGrad = false
		for child in sharpInputInner._children do
			if child.ClassName == "UIGradient" then
				inpHasGrad = true
				break
			end
		end
		assertTrue(inpHasGrad, "Linoria Input inner should carry 255->212 UIGradient bevel")

		libSharp:Unload()
	end)

	test("supports Linoria Tabbox, Button:AddTooltip, KeyPicker:OnClick/DoClick, 2-arg Notify, UDim2 Size, and global Toggles/Options", function()
		local libLinoria = loadDevoidBundle(env)
		assertEqual(mockGlobalEnv.Toggles, libLinoria.Toggles, "Expected getgenv().Toggles to register Library.Toggles")
		assertEqual(mockGlobalEnv.Options, libLinoria.Options, "Expected getgenv().Options to register Library.Options")

		local winLinoria = libLinoria:CreateWindow({
			Title = "LinoriaParity",
			Size = env.UDim2.fromOffset(620, 440),
		})
		assertEqual(winLinoria.MainFrame.Size.X.Offset, 620, "WindowConfig.Size should accept UDim2 width")
		assertEqual(winLinoria.MainFrame.Size.Y.Offset, 440, "WindowConfig.Size should accept UDim2 height")

		local mainTab = winLinoria:AddTab("Main", "main")
		mainTab:HideTab()
		assertFalse(mainTab.NavButton.Visible, "Tab:HideTab should hide navigation tile")
		mainTab:ShowTab()
		assertTrue(mainTab.NavButton.Visible, "Tab:ShowTab should restore navigation tile")

		local leftTabbox = mainTab:AddLeftTabbox("CombatTabbox")
		local subAim = leftTabbox:AddTab("Aimbot")
		local subSilent = leftTabbox:AddTab("Silent")
		assertTrue(subAim.Body.Visible, "First Tabbox subtab should start visible")
		assertFalse(subSilent.Body.Visible, "Second Tabbox subtab should start hidden")
		assertEqual(leftTabbox.Tabs.Aimbot, subAim, "Tabbox.Tabs should index subtabs by name")

		local subToggle = subAim:AddToggle("SubAimEnabled", { Text = "Enabled", Default = true })
		assertTrue(mockGlobalEnv.Toggles.SubAimEnabled ~= nil and subToggle.Value, "Toggle inside Tabbox should register in Toggles")

		subSilent:Show()
		assertFalse(subAim.Body.Visible, "Switching Tabbox subtab should hide previous subtab")
		assertTrue(subSilent.Body.Visible, "Switching Tabbox subtab should show target subtab")

		local sideGroup = mainTab:AddGroupbox({ Side = 2, Name = "RightParity" })
		local tipBtn = sideGroup:AddButton("Run Action", function() end):AddTooltip("Triggers action")
		assertTrue(tipBtn.AddButton ~= nil, "Button:AddTooltip should return the button object for chaining")

		local kpClicks = 0
		local kpLbl = sideGroup:AddLabel("ClickBind")
		local kp = kpLbl:AddKeyPicker("ParityKey", {
			Default = "G",
			Mode = "Toggle",
			Modes = { "Toggle", "Hold" },
		})
		kp:OnClick(function()
			kpClicks += 1
		end)
		kp:DoClick()
		assertEqual(kpClicks, 1, "KeyPicker:DoClick should trigger OnClick handler")

		-- 2-arg Linoria Notify(message, duration) without error
		libLinoria:Notify("Linoria 2-arg toast", 2)
		local screenGui = winLinoria.MainFrame.Parent
		local toastLayer: any = nil
		for child in screenGui._children do
			if child.Name == "ToastLayer" then
				toastLayer = child
				break
			end
		end
		local foundTwoArgLabel = false
		for slot in toastLayer._children do
			if slot.Name == "ToastSlot" then
				for toast in slot._children do
					for inner in toast._children do
						if inner.ClassName == "Frame" then
							for leaf in inner._children do
								if leaf.Name == "ToastLabel" and leaf.Text == "linoria 2-arg toast" then
									foundTwoArgLabel = true
								end
							end
						end
					end
				end
			end
		end
		assertTrue(foundTwoArgLabel, "2-arg Library:Notify(text, duration) should format title cleanly without numeric description")

		local saveBtn = sideGroup:AddButton({ Text = "Save Config", Style = "Success", Func = function() end })
		local accentBtn = sideGroup:AddButton({ Text = "Apply Profile", Style = "Accent", Func = function() end })
		local riskyBtn = sideGroup:AddButton({ Text = "Delete Config", Risky = true, DoubleClick = true, Func = function() end })
		local unloadStyleBtn = sideGroup:AddButton({ Text = "Unload Test", DoubleClick = true, Func = function() end })
		local warnBtn = sideGroup:AddButton({ Text = "Reset Cache", Style = "Warning", Func = function() end })
		local customColorBtn = sideGroup:AddButton({
			Text = "Custom Tint",
			TextColor = Color3Mock.fromRGB(120, 220, 255),
			Func = function() end,
		})
		assertEqual(saveBtn.Instance.TextColor3, libLinoria.Theme.Current.AccentPrimary, "Success button should adhere to active theme AccentPrimary")
		assertEqual(accentBtn.Instance.TextColor3, libLinoria.Theme.Current.AccentPrimary, "Accent button should adhere to active theme AccentPrimary")
		assertAlmostEqual(riskyBtn.Instance.TextColor3.R, 1, 0.01, "Risky/Danger button should use hardcoded bright red R")
		assertAlmostEqual(riskyBtn.Instance.TextColor3.G, 65 / 255, 0.01, "Risky/Danger button should use hardcoded bright red G")
		assertEqual(warnBtn.Instance.TextColor3, libLinoria.Theme.Current.StatusWarning, "Warning button should color text with StatusWarning")
		assertAlmostEqual(customColorBtn.Instance.TextColor3.R, 120 / 255, 0.01, "Custom TextColor should apply to button text")

		-- Switching theme presets updates save/accent and DoubleClick confirm dynamically while keeping Risky red fixed
		assertTrue(libLinoria:RegisterThemePreset("Crimson Slate", {
			AccentPrimary = Color3Mock.fromRGB(225, 68, 92),
			AccentHover = Color3Mock.fromRGB(238, 94, 116),
		}), "Expected RegisterThemePreset('Crimson Slate') to succeed")
		assertTrue(libLinoria:RegisterThemePreset("Nord", {
			AccentPrimary = Color3Mock.fromRGB(136, 192, 208),
			AccentHover = Color3Mock.fromRGB(163, 211, 224),
		}), "Expected RegisterThemePreset('Nord') to succeed")
		assertTrue(libLinoria.ThemeManager:ApplyPreset("Crimson Slate"), "Expected Crimson Slate preset switch")
		assertEqual(saveBtn.Instance.TextColor3, libLinoria.Theme.Current.AccentPrimary, "Save button text should become Crimson Slate AccentPrimary")
		assertEqual(accentBtn.Instance.TextColor3, libLinoria.Theme.Current.AccentPrimary, "Accent button text should become Crimson Slate AccentPrimary")
		assertAlmostEqual(riskyBtn.Instance.TextColor3.G, 65 / 255, 0.01, "Risky/Danger button text should remain hardcoded red across themes")
		assertAlmostEqual(customColorBtn.Instance.TextColor3.R, 120 / 255, 0.01, "Custom TextColor should not be overwritten by preset changes")

		-- Double-clicking standard/unload button highlights confirm prompt using theme AccentPrimary (not hardcoded yellow)
		unloadStyleBtn.Instance.MouseButton1Click:Fire()
		assertEqual(unloadStyleBtn.Instance.Text, "click again to confirm", "First click on DoubleClick unload button should prompt confirm")
		assertEqual(unloadStyleBtn.Instance.TextColor3, libLinoria.Theme.Current.AccentPrimary, "DoubleClick unload confirm should adhere to active theme AccentPrimary")
		assertTrue(libLinoria.ThemeManager:ApplyPreset("Nord"), "Expected Nord preset switch during confirm state")
		assertEqual(unloadStyleBtn.Instance.TextColor3, libLinoria.Theme.Current.AccentPrimary, "Confirm text should update live with theme changes")

		-- Hovering Risky button highlights border with hardcoded red
		riskyBtn.Instance.MouseEnter:Fire()
		local riskyOuter = riskyBtn.Container._children and nil
		for child in riskyBtn.Container._children do
			if child.ClassName == "Frame" then
				riskyOuter = child
				break
			end
		end
		local riskyStroke: any = nil
		for child in riskyOuter._children do
			if child.ClassName == "UIStroke" then
				riskyStroke = child
				break
			end
		end
		assertAlmostEqual(riskyStroke.Color.R, 1, 0.01, "Risky button hover border should highlight hardcoded red")
		assertAlmostEqual(riskyStroke.Color.G, 65 / 255, 0.01, "Risky button hover border G should remain hardcoded red")

		libLinoria:Unload()
		assertNil(mockGlobalEnv.Toggles, "Unload should clear global getgenv().Toggles slot")
		assertNil(mockGlobalEnv.Options, "Unload should clear global getgenv().Options slot")
	end)

	test("keeps MainWindow, Backdrop, and ShowcaseFlipCard hidden when AutoShow is false", function()
		local libHidden = loadDevoidBundle(env)
		local winHidden = libHidden:CreateWindow({
			Title = "HiddenShowcase",
			AutoShow = false,
			FlipAnimation = true,
		})
		assertFalse(winHidden.IsOpen, "AutoShow = false should leave Window.IsOpen false")
		assertFalse(winHidden.MainFrame.Visible, "AutoShow = false should leave MainFrame hidden")
		local gui = winHidden.MainFrame.Parent
		local flipCard: any = nil
		local dimBackdrop: any = nil
		for child in gui._children do
			if child.Name == "ShowcaseFlipCard" then
				flipCard = child
			elseif child.Name == "WindowBackdrop" then
				dimBackdrop = child
			end
		end
		assertTrue(flipCard ~= nil and not flipCard.Visible, "ShowcaseFlipCard should remain hidden when AutoShow = false")
		assertTrue(dimBackdrop ~= nil and not dimBackdrop.Visible, "WindowBackdrop should remain hidden when AutoShow = false")
		winHidden:SetVisible(true)
		assertTrue(winHidden.IsOpen and winHidden.MainFrame.Visible and dimBackdrop.Visible and not flipCard.Visible, "SetVisible(true) after AutoShow = false should flip open cleanly")
		libHidden:Unload()
	end)

	test("applies targeted O(K) token/surface updates, no-op guards, unified Ctrl+K, nested folders, and zero popover leaks", function()
		local libOpt = loadDevoidBundle(env)
		local winOpt = libOpt:CreateWindow({
			Title = "PerfAudit",
			AutoShow = true,
			FlipAnimation = false,
		})
		local tabOpt = winOpt:AddTab("General", "main")
		local groupOpt = tabOpt:AddLeftGroupbox("Controls")

		local toggleCalls = 0
		local optToggle = groupOpt:AddToggle("PerfToggle", {
			Text = "Perf Toggle",
			Default = false,
			Callback = function()
				toggleCalls += 1
			end,
		})
		local sliderCalls = 0
		local optSlider = groupOpt:AddSlider("PerfSlider", {
			Text = "Perf Slider",
			Default = 5,
			Min = 0,
			Max = 10,
			Rounding = 0,
			Callback = function()
				sliderCalls += 1
			end,
		})
		local optDrop = groupOpt:AddDropdown("PerfDrop", {
			Text = "Perf Drop",
			Values = { "Alpha", "Beta", "Gamma" },
			Default = "Alpha",
		})
		local optColor = groupOpt:AddLabel("Color Host"):AddColorPicker("PerfColor", {
			Title = "Perf Color",
			Default = Color3Mock.fromRGB(100, 150, 200),
			Transparency = 0.2,
		})
		local optKey = groupOpt:AddLabel("Key Host"):AddKeyPicker("PerfKey", {
			Default = "E",
			Mode = "Toggle",
		})

		-- No-op guards: setting the same value must not fire callbacks or allocate tweens.
		local tweensBeforeNoOp = tweenCreateCount
		optToggle:SetValue(false)
		optSlider:SetValue(5)
		assertEqual(toggleCalls, 0, "Setting unchanged Toggle value must not fire Callback")
		assertEqual(sliderCalls, 0, "Setting unchanged Slider value must not fire Callback")
		assertEqual(tweenCreateCount, tweensBeforeNoOp, "Setting unchanged Toggle/Slider value must not create Tweens")

		-- Targeted O(K) token refresh + derived BorderOuter propagation.
		local customCanvas = Color3Mock.fromRGB(60, 60, 70)
		libOpt.Theme.setToken("BgCanvas", customCanvas)
		assertAlmostEqual(winOpt.MainFrame.BackgroundColor3.R, customCanvas.R, 0.002, "MainWindow should adopt updated BgCanvas")
		local boxOuter = groupOpt.Container
		local boxInner: any = nil
		for child in boxOuter._children do
			if child.Name == "BoxInner" then
				boxInner = child
				break
			end
		end
		local outerBorderLeft: any = nil
		for child in boxInner._children do
			if child.Name == "OuterBorderLeft" then
				outerBorderLeft = child
				break
			end
		end
		assertAlmostEqual(outerBorderLeft.BackgroundColor3.R, customCanvas:Lerp(Color3Mock.new(0, 0, 0), 0.55).R, 0.005, "Derived BorderOuter should propagate when BgCanvas updates")

		-- Targeted surface refresh: changing WindowTransparency updates MainWindow without altering Groupbox SurfaceTransparency.
		libOpt:SetSurfaceStyle({ WindowTransparency = 0.25, SurfaceTransparency = 0.1, BlurSize = 0 })
		assertAlmostEqual(winOpt.MainFrame.BackgroundTransparency, 0.25, 0.002, "MainWindow should reflect WindowTransparency")
		assertAlmostEqual(boxInner.BackgroundTransparency, 0.1, 0.002, "Groupbox should reflect SurfaceTransparency")

		-- Unified Ctrl+K search shortcut works via Overlay's single InputBegan dispatcher.
		local searchFocused = false
		local searchBoxInst: any = nil
		for child in winOpt.MainFrame._children do
			if child.Name == "ContentArea" then
				for contentChild in child._children do
					if contentChild.Name == "TopHeader" then
						for headerChild in contentChild._children do
							if headerChild.Name == "SearchWrap" then
								for wrapChild in headerChild._children do
									if wrapChild.ClassName == "TextBox" then
										searchBoxInst = wrapChild
									end
								end
							end
						end
					end
				end
			end
		end
		assertTrue(searchBoxInst ~= nil, "Expected SearchBox inside TopHeader")
		searchBoxInst.CaptureFocus = function()
			searchFocused = true
		end
		local prevIsKeyDown = serviceInstances.UserInputService.IsKeyDown
		serviceInstances.UserInputService.IsKeyDown = function(_, keyCode)
			return keyCode == env.Enum.KeyCode.LeftControl
		end
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.K,
		}, false)
		serviceInstances.UserInputService.IsKeyDown = prevIsKeyDown
		assertTrue(searchFocused, "Ctrl+K through unified Overlay dispatcher should focus SearchBox")

		-- Zero-idle-drain InputChanged safety check when no drag or tooltip is active.
		serviceInstances.UserInputService.InputChanged:Fire({
			UserInputType = env.Enum.UserInputType.MouseMovement,
			Position = { X = 123, Y = 456 },
		})

		-- Open and close popovers + dismiss toast notifications cleanly (canceling timers and unbinding subtrees).
		local dropTrigger: any = nil
		for child in optDrop.Container._children do
			if child.ClassName == "Frame" then
				for inner in child._children do
					if inner.ClassName == "Frame" then
						for btn in inner._children do
							if btn.ClassName == "TextButton" then
								dropTrigger = btn
							end
						end
					end
				end
			end
		end
		dropTrigger.MouseButton1Click:Fire()
		dropTrigger.MouseButton1Click:Fire()

		local cancelBeforeToast = taskCancelCalls
		for i = 1, 17 do
			libOpt:Notify("Overflow", tostring(i), 5, "Info")
		end
		assertTrue(taskCancelCalls > cancelBeforeToast, "Overflowing toast queue should cancel superseded task.delay timers")

		-- Nested SaveManager folder tree creation ("Deep/Nested/Root" -> "Deep/Nested/Root/settings").
		libOpt.SaveManager:SetFolder("Deep/Nested/Root")
		assertTrue(virtualFolders["Deep"] and virtualFolders["Deep/Nested"] and virtualFolders["Deep/Nested/Root/settings"], "SaveManager should create nested folder hierarchies")

		-- All 6 embedded icons decode cleanly with valid PNG headers & IEND footers via Services.base64Decode.
		libOpt:SetIconFolder("DevoidPerfTest/icons")
		for _, iconStem in { "main", "combat", "visuals", "world", "misc", "settings" } do
			tabOpt = winOpt:AddTab("Icon_" .. iconStem, iconStem)
			assertTrue(tabOpt.IconImage.Visible, "Embedded icon '" .. iconStem .. "' should resolve")
			local written = virtualFiles["DevoidPerfTest/icons/" .. iconStem .. ".png"]
			assertTrue(
				type(written) == "string"
					and string.sub(written, 1, 8) == "\137PNG\r\n\26\n"
					and string.find(written, "IEND", 1, true) ~= nil,
				"Decoded PNG header/footer mismatch for " .. iconStem
			)
		end

		assertTrue(optColor ~= nil and optKey ~= nil, "ColorPicker and KeyPicker handles should exist")
		libOpt:Unload()
	end)

	test("supports typo-tolerant Damerau-Levenshtein matching and ranking in global search and multi-dropdown filters", function()
		local libFuzzy = loadDevoidBundle(env)
		local winFuzzy = libFuzzy:CreateWindow({
			Title = "FuzzySearch",
			AutoShow = true,
			FlipAnimation = false,
		})
		local combatTab = winFuzzy:AddTab("Combat", "combat")
		local miscTab = winFuzzy:AddTab("Misc", "misc")

		local combatBox = combatTab:AddLeftGroupbox("Aimbot")
		local silentToggle = combatBox:AddToggle("FuzzySilentAim", { Text = "Silent Aimbot", Default = false })
		local fovSlider = combatBox:AddSlider("FuzzyFov", { Text = "Aim FOV", Default = 90, Min = 10, Max = 180, Rounding = 0 })

		local miscBox = miscTab:AddLeftGroupbox("Movement")
		local walkSlider = miscBox:AddSlider("FuzzyWalk", { Text = "Walkspeed", Default = 16, Min = 16, Max = 100, Rounding = 0 })
		local hitboxMulti = miscBox:AddDropdown("FuzzyHitboxes", {
			Text = "Hitboxes",
			Multi = true,
			Searchable = true,
			Values = { "Head", "UpperTorso", "HumanoidRootPart", "RightHand", "ChamsTarget" },
			Default = { "Head" },
		})

		-- Locate TopHeader SearchBox
		local searchBox: any = nil
		for child in winFuzzy.MainFrame._children do
			if child.Name == "ContentArea" then
				for contentChild in child._children do
					if contentChild.Name == "TopHeader" then
						for headerChild in contentChild._children do
							if headerChild.Name == "SearchWrap" then
								for wrapChild in headerChild._children do
									if wrapChild.ClassName == "TextBox" then
										searchBox = wrapChild
										break
									end
								end
							end
						end
					end
				end
			end
		end
		assertTrue(searchBox ~= nil, "Expected TopHeader SearchBox")

		-- Transposition typo in global search ("wlak" -> "Walkspeed")
		searchBox.Text = "wlak"
		assertTrue(walkSlider.Container.Visible, "Expected 'wlak' transposition to match Walkspeed")
		assertFalse(silentToggle.Container.Visible, "Expected 'wlak' not to match Silent Aimbot")

		-- Multi-typo / insertion in global search ("aiombt" -> "Silent Aimbot", "aimbt fvo" -> "Aim FOV" in "Aimbot")
		searchBox.Text = "aiombt"
		assertTrue(silentToggle.Container.Visible, "Expected 'aiombt' transposition to match Silent Aimbot")
		searchBox.Text = "aimbt fvo"
		assertTrue(fovSlider.Container.Visible, "Expected multi-term typo 'aimbt fvo' to match 'Aim FOV' inside 'Aimbot'")
		assertFalse(silentToggle.Container.Visible, "Expected multi-term 'aimbt fvo' not to match Silent Aimbot without fov")

		-- Short queries (<3 chars) stay strictly exact substring to prevent fuzzy noise
		searchBox.Text = "wk"
		assertFalse(walkSlider.Container.Visible, "Expected 2-char query 'wk' not to fuzzy-match Walkspeed")

		-- Clear global search restores all controls
		searchBox.Text = ""
		assertTrue(silentToggle.Container.Visible and walkSlider.Container.Visible and hitboxMulti.Container.Visible, "Clearing search should restore all controls")

		-- Open Multi Dropdown popover and test fuzzy filtering + LayoutOrder ranking
		local multiTrigger: any = nil
		for child in hitboxMulti.Container._children do
			if child.ClassName == "Frame" then
				for inner in child._children do
					if inner.ClassName == "Frame" then
						for btn in inner._children do
							if btn.ClassName == "TextButton" then
								multiTrigger = btn
							end
						end
					end
				end
			end
		end
		multiTrigger.MouseButton1Click:Fire()

		local overlayLayer: any = nil
		for child in winFuzzy.MainFrame.Parent._children do
			if child.Name == "OverlayLayer" then
				overlayLayer = child
				break
			end
		end
		local listOuter: any = nil
		for child in overlayLayer._children do
			if child.ClassName == "Frame" and child.Name ~= "Tooltip" then
				listOuter = child
				break
			end
		end
		local listInner: any = nil
		for child in listOuter._children do
			if child.ClassName == "Frame" then
				listInner = child
				break
			end
		end
		local filterInput: any = nil
		local optionScroll: any = nil
		local function scanMenu(node: any)
			if not node or not node._children then
				return
			end
			for child in node._children do
				if child.ClassName == "ScrollingFrame" and not child.Destroyed then
					optionScroll = child
				elseif child.ClassName == "TextBox" and not child.Destroyed then
					filterInput = child
				end
				scanMenu(child)
			end
		end
		scanMenu(listInner)
		assertTrue(filterInput ~= nil and optionScroll ~= nil, "Expected filter TextBox and ScrollingFrame inside multi dropdown popover")

		local optionButtons: { [string]: any } = {}
		local emptyStateLabel: any = nil
		for child in optionScroll._children do
			if child.ClassName == "TextButton" then
				optionButtons[child.Text] = child
			elseif child.Name == "EmptySearchState" then
				emptyStateLabel = child
			end
		end
		assertTrue(emptyStateLabel ~= nil, "Expected EmptySearchState label in searchable dropdown")

		-- Exact/boundary hit vs fuzzy typo ranking in multi dropdown ("haed" -> "head")
		filterInput.Text = "haed"
		assertTrue(optionButtons["head"].Visible, "Expected 'haed' transposition to match 'head'")
		assertFalse(optionButtons["uppertorso"].Visible, "Expected 'haed' to filter out 'UpperTorso'")
		assertFalse(emptyStateLabel.Visible, "EmptySearchState should remain hidden when fuzzy hit exists")

		-- Typo matching substring/word inside longer multi-option ("chmas" -> "chamstarget")
		filterInput.Text = "chmas"
		assertTrue(optionButtons["chamstarget"].Visible, "Expected 'chmas' to match 'ChamsTarget' prefix")
		assertFalse(optionButtons["head"].Visible, "Expected 'chmas' to hide 'Head'")

		-- Ranking check: "head" vs "righthand" for query "head" -> exact "head" has lower LayoutOrder than fuzzy "righthand"
		filterInput.Text = "head"
		assertTrue(optionButtons["head"].Visible, "Exact 'head' should be visible")
		if optionButtons["righthand"].Visible then
			assertTrue(optionButtons["head"].LayoutOrder < optionButtons["righthand"].LayoutOrder, "Exact match should rank above fuzzy match")
		end

		-- Non-matching query displays EmptySearchState
		filterInput.Text = "zzzzzz"
		assertTrue(emptyStateLabel.Visible, "Expected EmptySearchState to show when no option matches")

		-- Clearing filter restores all items and original base LayoutOrders
		filterInput.Text = ""
		assertFalse(emptyStateLabel.Visible, "Clearing filter should hide EmptySearchState")
		assertTrue(optionButtons["head"].Visible and optionButtons["uppertorso"].Visible and optionButtons["chamstarget"].Visible, "Clearing filter should restore all dropdown items")
		assertEqual(optionButtons["head"].LayoutOrder, 1, "Clearing filter should restore base LayoutOrder for first item")

		libFuzzy:Unload()
	end)

	test("runs standalone dist/ThemeManager and dist/SaveManager end-to-end including UI buttons and persistence", function()
		local libStandalone = loadDevoidBundle(env)
		local themeMgr = loadThemeManagerBundle(env)
		local saveMgr = loadSaveManagerBundle(env)

		local win = libStandalone:CreateWindow({
			Title = "StandaloneMgr",
			AutoShow = true,
			FlipAnimation = false,
		})
		local mainTab = win:AddTab("Main", "main")
		local settingsTab = win:AddTab("Settings", "settings")

		local box = mainTab:AddLeftGroupbox("Controls")
		local tog = box:AddToggle("MgrToggle", { Text = "Enabled", Default = false })
		tog:AddKeyPicker("MgrKey", { Default = "Q", Mode = "Toggle", SyncToggleState = true })
		tog:AddColorPicker("MgrColor", { Default = Color3Mock.fromRGB(20, 200, 120), Transparency = 0.25 })
		box:AddSlider("MgrSlider", { Text = "Power", Default = 10, Min = 0, Max = 100, Rounding = 1 })
		box:AddDropdown("MgrSingle", { Text = "Mode", Values = { "Fast", "Safe" }, Default = "Fast" })
		box:AddDropdown("MgrMulti", { Text = "Parts", Values = { "Head", "Torso", "Arms" }, Multi = true, Default = { "Head" } })
		box:AddInput("MgrInput", { Text = "Tag", Default = "alpha" })

		libStandalone:RegisterThemePreset("Nord", {
			BgCanvas = Color3Mock.fromRGB(34, 39, 49),
			AccentPrimary = Color3Mock.fromRGB(136, 192, 208),
		})
		libStandalone:RegisterThemePreset("Dracula", {
			BgCanvas = Color3Mock.fromRGB(25, 26, 33),
			AccentPrimary = Color3Mock.fromRGB(189, 147, 249),
		})

		themeMgr:SetLibrary(libStandalone)
		themeMgr:SetFolder("StandaloneVerify")
		local themeGroup = themeMgr:BuildThemeSection(settingsTab)

		saveMgr:SetLibrary(libStandalone)
		saveMgr:SetFolder("StandaloneVerify")
		saveMgr:IgnoreThemeSettings()
		local configGroup = saveMgr:BuildConfigSection(settingsTab)

		-- Helper to locate TextButtons inside a groupbox by formatted button text
		local function findButtons(groupObj: any): { [string]: any }
			local out: { [string]: any } = {}
			local function scan(node: any)
				if node.ClassName == "TextButton" and node.Text ~= "" then
					out[node.Text] = node
				end
				if node._children then
					for child in node._children do
						scan(child)
					end
				end
			end
			scan(groupObj.Container)
			return out
		end

		local themeButtons = findButtons(themeGroup)
		local configButtons = findButtons(configGroup)

		-- 1. Built-in preset and font family dropdowns via Options
		libStandalone.Options.DevoidThemePreset:SetValue("nord")
		assertEqual(libStandalone.Theme.CurrentPresetName, "nord", "ThemeManager preset dropdown should apply Nord")
		libStandalone.Options.DevoidFontFamily:SetValue("sourcesans")
		assertEqual(libStandalone.Theme.CurrentFontName, "sourcesans", "ThemeManager font dropdown should update font")

		-- 2. Custom accent, surface, blur, and text scale + Save Custom Theme button
		local customAccent = Color3Mock.fromRGB(110, 210, 140)
		libStandalone.Options.DevoidAccentColor:SetValueRGB(customAccent, 0)
		libStandalone.Options.DevoidWindowTransparency:SetValue(0.30)
		libStandalone.Options.DevoidSurfaceTransparency:SetValue(0.15)
		libStandalone.Options.DevoidBackdropBlur:SetValue(10)
		libStandalone.Options.DevoidTextScale:SetValue(1.10)
		libStandalone.Options.DevoidThemeCustomName:SetValue("ocean_mint")
		themeButtons["save custom theme"].MouseButton1Click:Fire()

		assertTrue(virtualFiles["StandaloneVerify/themes/ocean_mint.json"] ~= nil, "Save Custom Theme button should write theme JSON")
		assertEqual(libStandalone.Options.DevoidThemeList.Value, "ocean_mint", "Saving custom theme should select it in DevoidThemeList")

		-- Switch to Dracula + Roboto then restore custom theme via Load Custom button
		themeMgr:ApplyPreset("Dracula")
		libStandalone.Options.DevoidFontFamily:SetValue("roboto")
		assertAlmostEqual(libStandalone.Theme.CurrentSurface.WindowTransparency, 0, 0.01, "ApplyPreset should reset surface transparency")
		libStandalone.Options.DevoidThemeList:SetValue("ocean_mint")
		themeButtons["load custom"].MouseButton1Click:Fire()
		assertAlmostEqual(libStandalone.Theme.Current.AccentPrimary.G, 210 / 255, 0.01, "Load Custom button should restore custom AccentPrimary")
		assertAlmostEqual(libStandalone.Theme.CurrentSurface.WindowTransparency, 0.30, 0.01, "Load Custom button should restore WindowTransparency")
		assertEqual(libStandalone.Theme.CurrentSurface.BlurSize, 10, "Load Custom button should restore BlurSize")
		assertAlmostEqual(libStandalone.Theme.TextScale, 1.10, 0.01, "Load Custom button should restore TextScale")
		assertEqual(libStandalone.Theme.CurrentFontName, "sourcesans", "Load Custom button should restore FontName")
		assertEqual(libStandalone.Options.DevoidFontFamily.Value, "sourcesans", "Load Custom button should sync DevoidFontFamily dropdown")

		-- Invalid single-dropdown value should be safely ignored
		libStandalone.Options.MgrSingle:SetValue("NonExistentMode")
		assertEqual(libStandalone.Options.MgrSingle.Value, "Fast", "Single dropdown should ignore values not present in Values")

		-- Double-click Delete Custom removes file and refreshes list
		themeButtons["delete custom"].MouseButton1Click:Fire()
		assertTrue(virtualFiles["StandaloneVerify/themes/ocean_mint.json"] ~= nil, "First click on DoubleClick delete custom should only confirm")
		themeButtons["delete custom"].MouseButton1Click:Fire()
		assertNil(virtualFiles["StandaloneVerify/themes/ocean_mint.json"], "Second click on delete custom should remove theme JSON")
		themeButtons["refresh themes"].MouseButton1Click:Fire()

		-- 3. SaveManager UI buttons: Create, Overwrite, Load, Autoload, Refresh, Delete, Unload (no Copy JSON / Import)
		assertNil(saveMgr.ExportToJson, "ExportToJson should be removed from SaveManager")
		assertNil(saveMgr.ImportFromJson, "ImportFromJson should be removed from SaveManager")
		assertNil(configButtons["copy json"], "Copy JSON button should be removed from BuildConfigSection")
		libStandalone.Toggles.MgrToggle:SetValue(true)
		libStandalone.Options.MgrSlider:SetValue(77.5)
		libStandalone.Options.MgrSingle:SetValue("Safe")
		libStandalone.Options.MgrMulti:SetValue({ Head = true, Arms = true })
		libStandalone.Options.MgrInput:SetValue("beta_tag")
		libStandalone.Options.MgrKey:SetValue({ "X", "Toggle" })

		libStandalone.Options.DevoidConfigName:SetValue("legit_profile")
		configButtons["create config"].MouseButton1Click:Fire()
		assertTrue(virtualFiles["StandaloneVerify/settings/legit_profile.json"] ~= nil, "Create Config button should write config JSON")
		assertEqual(libStandalone.Options.DevoidConfigList.Value, "legit_profile", "Create Config should select saved config")

		-- Set as Autoload & verify autoload.txt
		configButtons["set as autoload"].MouseButton1Click:Fire()
		assertEqual(virtualFiles["StandaloneVerify/settings/autoload.txt"], "legit_profile", "Set as Autoload button should write autoload.txt")

		-- Mutate controls and custom theme, then Load Config: controls restore while ignored theme colors stay intact
		libStandalone.Toggles.MgrToggle:SetValue(false)
		libStandalone.Options.MgrSlider:SetValue(12)
		libStandalone.Options.MgrSingle:SetValue("Fast")
		libStandalone.Options.MgrMulti:SetValue({ Torso = true })
		libStandalone.Options.MgrInput:SetValue("mutated")
		local accentBeforeLoad = libStandalone.Theme.Current.AccentPrimary

		configButtons["load config"].MouseButton1Click:Fire()
		assertTrue(libStandalone.Toggles.MgrToggle.Value, "Load Config should restore Toggle")
		assertAlmostEqual(libStandalone.Options.MgrSlider.Value, 77.5, 0.01, "Load Config should restore Slider")
		assertEqual(libStandalone.Options.MgrSingle.Value, "Safe", "Load Config should restore single Dropdown")
		assertTrue(libStandalone.Options.MgrMulti.Value.Arms == true and libStandalone.Options.MgrMulti.Value.Torso ~= true, "Load Config should restore Multi Dropdown")
		assertEqual(libStandalone.Options.MgrInput.Value, "beta_tag", "Load Config should restore Input")
		assertEqual(libStandalone.Options.MgrKey.Value, "X", "Load Config should restore KeyPicker key")
		assertEqual(libStandalone.Options.MgrKey.Mode, "Toggle", "Load Config should restore KeyPicker mode")
		assertEqual(libStandalone.Theme.Current.AccentPrimary.R, accentBeforeLoad.R, "IgnoreThemeSettings should prevent Load Config from overwriting theme tokens")

		-- Overwrite Config persists updated slider value
		libStandalone.Options.MgrSlider:SetValue(42)
		configButtons["overwrite config"].MouseButton1Click:Fire()
		libStandalone.Options.MgrSlider:SetValue(0)
		configButtons["load config"].MouseButton1Click:Fire()
		assertAlmostEqual(libStandalone.Options.MgrSlider.Value, 42, 0.01, "Overwrite Config should update stored config values")

		-- Verify LoadAutoloadConfig restores on a fresh library + SaveManager instance
		libStandalone:Unload()
		local libReboot = loadDevoidBundle(env)
		local saveReboot = loadSaveManagerBundle(env)
		local winReboot = libReboot:CreateWindow({ Title = "Reboot", AutoShow = false, FlipAnimation = false })
		local tabReboot = winReboot:AddTab("Main", "main")
		local boxReboot = tabReboot:AddLeftGroupbox("Controls")
		boxReboot:AddSlider("MgrSlider", { Text = "Power", Default = 10, Min = 0, Max = 100, Rounding = 1 })
		saveReboot:SetLibrary(libReboot)
		saveReboot:SetFolder("StandaloneVerify")
		local autoLoadedOk, autoLoadedName = saveReboot:LoadAutoloadConfig()
		assertTrue(autoLoadedOk and autoLoadedName == "legit_profile", "LoadAutoloadConfig should load autoloaded config on fresh instance")
		assertAlmostEqual(libReboot.Options.MgrSlider.Value, 42, 0.01, "Autoloaded config should populate fresh Slider control")

		-- Rebuild config section to verify Disable Autoload & DoubleClick Delete Config & Unload buttons
		local rebootSettings = winReboot:AddTab("Settings", "settings")
		local rebootConfigGroup = saveReboot:BuildConfigSection(rebootSettings)
		local rebootButtons = findButtons(rebootConfigGroup)
		rebootButtons["disable autoload"].MouseButton1Click:Fire()
		assertNil(virtualFiles["StandaloneVerify/settings/autoload.txt"], "Disable Autoload should delete autoload.txt")
		libReboot.Options.DevoidConfigList:SetValue("legit_profile")
		rebootButtons["delete config"].MouseButton1Click:Fire()
		assertTrue(virtualFiles["StandaloneVerify/settings/legit_profile.json"] ~= nil, "First click on DoubleClick delete config should confirm")
		rebootButtons["delete config"].MouseButton1Click:Fire()
		assertNil(virtualFiles["StandaloneVerify/settings/legit_profile.json"], "Second click on delete config should delete config file")
		rebootButtons["refresh list"].MouseButton1Click:Fire()

		-- Executor FileSystem write errors should return (false, err) cleanly without uncaught errors
		local prevWriteFile = env.writefile
		env.writefile = function()
			error("disk full")
		end
		local saveFail = loadSaveManagerBundle(env)
		saveFail:SetLibrary(libReboot)
		saveFail:SetFolder("StandaloneVerify")
		local errSaveOk, errSaveMsg = saveFail:Save("disk_full_test")
		env.writefile = prevWriteFile
		assertFalse(errSaveOk, "SaveManager:Save should return false when writefile errors")
		assertTrue(type(errSaveMsg) == "string" and errSaveMsg ~= "", "SaveManager:Save should return error message on writefile failure")

		-- Double-click Unload button cleanly tears down UI
		local rebootScreenGui = winReboot.MainFrame.Parent
		rebootButtons["unload"].MouseButton1Click:Fire()
		assertTrue(rebootScreenGui.Parent == hiddenGuiRoot and not rebootScreenGui.Destroyed, "First click on DoubleClick unload should not destroy ScreenGui")
		rebootButtons["unload"].MouseButton1Click:Fire()
		assertTrue(rebootScreenGui.Destroyed, "Second click on unload button should call Unload and destroy ScreenGui")

		-- Verify dynamic SaveManager path customization, traversal sanitization, and declarative UI layout
		local libDyn = loadDevoidBundle(env)
		local saveDyn = loadSaveManagerBundle(env)
		local winDyn = libDyn:CreateWindow({ Title = "DynCfg", AutoShow = false, FlipAnimation = false })
		local tabDyn = winDyn:AddTab("Config", "settings")
		local boxDyn = tabDyn:AddLeftGroupbox("Features")
		boxDyn:AddToggle("DynFeature", { Text = "Enabled", Default = false })

		saveDyn:SetLibrary(libDyn)
		saveDyn:Configure({
			Folder = "../../MyHub\\Games/../Profiles/",
			SubFolder = "./place_123/./configs/../active",
			AutoloadFile = "../boot_cfg.txt",
			IgnoreThemeSettings = true,
		})
		assertEqual(saveDyn:GetSettingsFolder(), "MyHub/Profiles/place_123/active", "Path normalization should strip traversal and normalize slashes")
		assertEqual(saveDyn:GetConfigPath("legit"), "MyHub/Profiles/place_123/active/legit.json", "GetConfigPath should use normalized folder + subfolder")
		assertEqual(saveDyn:GetAutoloadPath(), "MyHub/Profiles/place_123/active/boot_cfg.txt", "GetAutoloadPath should use sanitized AutoloadFile")

		-- Empty SubFolder stores configs directly inside Folder
		saveDyn:SetSubFolder("")
		assertEqual(saveDyn:GetSettingsFolder(), "MyHub/Profiles", "Empty SubFolder should store directly in Folder")
		saveDyn:SetSubFolder("profiles")

		local hookLog = { saved = "", loaded = "", deleted = "", autoload = "" }
		local customTabbox = tabDyn:AddRightTabbox("Manage")
		local customSubtab = customTabbox:AddTab("Presets")
		local dynSection = saveDyn:BuildConfigSection(customSubtab, {
			ShowUnload = false,
			ShowRefresh = false,
			ConfirmDelete = false,
			NotifyOnAction = false,
			NamePlaceholder = "profile id",
			AutoloadPrefix = "auto -> ",
			AutoloadNoneText = "off",
			Indexes = {
				NameInput = "CustomCfgName",
				ConfigList = "CustomCfgList",
			},
			Texts = {
				Create = "save new",
				Load = "apply",
				Delete = "remove",
			},
			Styles = {
				Load = "Accent",
			},
			Layout = {
				"Divider",
				"NameInput",
				"ConfigList",
				"Divider",
				"Divider",
				{ "Create", "Overwrite" },
				{ "Load", "Delete" },
				"AutoloadStatus",
				{ "SetAutoload", "DisableAutoload" },
				"Unload",
				"Divider",
			},
			OnSave = function(name) hookLog.saved = name end,
			OnLoad = function(name) hookLog.loaded = name end,
			OnDelete = function(name) hookLog.deleted = name end,
			OnAutoloadChange = function(name) hookLog.autoload = tostring(name) end,
		})
		assertEqual(dynSection, customSubtab, "BuildConfigSection should mount directly inside a Tabbox/Groupbox when passed one")
		local dynButtons = findButtons(dynSection)
		assertNil(dynButtons["unload"], "ShowUnload = false should omit unload button")
		assertNil(dynButtons["refresh list"], "ShowRefresh = false should omit refresh button")
		assertNil(dynButtons["copy json"], "Copy JSON button must not exist")
		assertTrue(dynButtons["save new"] ~= nil and dynButtons["apply"] ~= nil and dynButtons["remove"] ~= nil, "Custom button Texts should apply in split rows")
		assertTrue(dynButtons["save new"].Size.X.Scale == 0.5 or dynButtons["save new"].Parent ~= nil, "Split row buttons should render")

		-- Verify lazy divider sanitization (no leading, consecutive, or trailing dividers)
		local dividerCount = 0
		local lastChildWasDivider = false
		for child in customSubtab.Body._children do
			if child.Name == "Divider" then
				dividerCount += 1
				assertFalse(lastChildWasDivider, "Consecutive dividers should be collapsed")
				lastChildWasDivider = true
			else
				lastChildWasDivider = false
			end
		end
		assertEqual(dividerCount, 1, "Leading, consecutive, and trailing dividers should collapse to 1 active divider")

		libDyn.Toggles.DynFeature:SetValue(true)
		libDyn.Options.CustomCfgName:SetValue("ranked")
		dynButtons["save new"].MouseButton1Click:Fire()
		assertEqual(hookLog.saved, "ranked", "OnSave hook should receive saved config name")
		assertTrue(virtualFiles["MyHub/Profiles/profiles/ranked.json"] ~= nil, "Custom SubFolder should write JSON to custom path")

		dynButtons["set as autoload"].MouseButton1Click:Fire()
		assertEqual(hookLog.autoload, "ranked", "OnAutoloadChange hook should fire on SetAutoload")
		assertEqual(virtualFiles["MyHub/Profiles/profiles/boot_cfg.txt"], "ranked", "Custom AutoloadFile should store autoload name")

		libDyn.Toggles.DynFeature:SetValue(false)
		dynButtons["apply"].MouseButton1Click:Fire()
		assertTrue(libDyn.Toggles.DynFeature.Value, "Custom Load button should restore toggle value")
		assertEqual(hookLog.loaded, "ranked", "OnLoad hook should receive loaded config name")

		-- Single-click delete when ConfirmDelete = false also cleans up dangling autoload file
		dynButtons["remove"].MouseButton1Click:Fire()
		assertEqual(hookLog.deleted, "ranked", "OnDelete hook should fire on Delete")
		assertNil(virtualFiles["MyHub/Profiles/profiles/ranked.json"], "ConfirmDelete = false should delete on single click")
		assertNil(virtualFiles["MyHub/Profiles/profiles/boot_cfg.txt"], "Deleting active autoloaded config should clear autoload file")

		-- Minimal left-side layout without ConfigList falls back to NameInput for Load
		local tabMin = winDyn:AddTab("Minimal", "main")
		local minGroup = saveDyn:BuildConfigSection(tabMin, {
			Title = "quick save",
			Side = "Left",
			ShowConfigList = false,
			ShowAutoload = false,
			ShowOverwrite = false,
			ShowDelete = false,
			ShowRefresh = false,
			ShowUnload = false,
			Indexes = { NameInput = "QuickCfgName" },
			Layout = { "NameInput", { "Create", "Load" } },
		})
		assertEqual(minGroup.Container.Parent, tabMin.LeftColumn, "Side = 'Left' should mount groupbox in LeftColumn")
		local minButtons = findButtons(minGroup)
		libDyn.Toggles.DynFeature:SetValue(true)
		libDyn.Options.QuickCfgName:SetValue("solo")
		minButtons["create config"].MouseButton1Click:Fire()
		libDyn.Toggles.DynFeature:SetValue(false)
		minButtons["load config"].MouseButton1Click:Fire()
		assertTrue(libDyn.Toggles.DynFeature.Value, "Load should fall back to NameInput when ConfigList is disabled")
		libDyn:Unload()
	end)

	test("enforces configurable WindowConfig.MaxNotifications and live Library:SetMaxNotifications eviction", function()
		local libToast = loadDevoidBundle(env)
		local winToast = libToast:CreateWindow({
			Title = "ToastCap",
			AutoShow = false,
			FlipAnimation = false,
			MaxNotifications = 4,
		})
		local screenGui = winToast.MainFrame.Parent
		local toastLayer: any = nil
		for child in screenGui._children do
			if child.Name == "ToastLayer" then
				toastLayer = child
				break
			end
		end
		assertTrue(toastLayer ~= nil, "Expected ToastLayer inside ScreenGui")

		local function countVisibleSlots(): number
			local count = 0
			for child in toastLayer._children do
				if child.Name == "ToastSlot" then
					count += 1
				end
			end
			return count
		end

		for i = 1, 6 do
			libToast:Notify("Toast", tostring(i), 5, "Info")
		end
		assertEqual(countVisibleSlots(), 4, "WindowConfig.MaxNotifications = 4 should cap visible toast slots at 4")

		-- Lowering limit dynamically evicts oldest notifications immediately
		libToast:SetMaxNotifications(2)
		assertEqual(countVisibleSlots(), 2, "Lowering SetMaxNotifications(2) should immediately dismiss older excess toasts")

		-- Non-positive values clamp safely to 1 notification
		libToast:SetMaxNotifications(0)
		assertEqual(countVisibleSlots(), 1, "SetMaxNotifications(0) should clamp cleanly to minimum 1 toast")

		-- Raising limit allows more notifications again
		libToast:SetMaxNotifications(5)
		for i = 1, 5 do
			libToast:Notify("Expanded", tostring(i), 5, "Success")
		end
		assertEqual(countVisibleSlots(), 5, "Raising SetMaxNotifications(5) should allow 5 concurrent toasts")

		libToast:Unload()
	end)

	test("cross-environment adapter supports nil gethui, missing cloneref, SUNC aliases, explicit Parent, and missing FS", function()
		local function cloneTable(tbl)
			local copy = {}
			for k, v in tbl do
				copy[k] = v
			end
			return copy
		end

		-- 1. gethui returns nil (Real/Madium) + missing cloneref -> falls back to CoreGui, NEVER silently PlayerGui
		local envNilHui = setmetatable(cloneTable(env), { __index = getfenv() })
		envNilHui.cloneref = nil
		envNilHui.gethui = function()
			return nil
		end
		local coreGuiTarget = makeMockInstance("CoreGui")
		local playerGuiTarget = makeMockInstance("PlayerGui")
		local localPlayerWithGui: any = {
			Name = "TestUser",
			FindFirstChildOfClass = function(_, cls)
				if cls == "PlayerGui" then
					return playerGuiTarget
				end
				return nil
			end,
		}
		local servicesNilHui = cloneTable(serviceInstances)
		servicesNilHui.CoreGui = coreGuiTarget
		servicesNilHui.Players = {
			LocalPlayer = localPlayerWithGui,
			GetPlayers = function()
				return { localPlayerWithGui }
			end,
			PlayerAdded = makeSignal(),
			PlayerRemoving = makeSignal(),
		}
		envNilHui.game = {
			GetService = function(_, name)
				return servicesNilHui[name]
			end,
		}
		local libNilHui = loadDevoidBundle(envNilHui)
		local winNilHui = libNilHui:CreateWindow({ Title = "NilHui", AutoShow = false, FlipAnimation = false })
		assertEqual(winNilHui.MainFrame.Parent.Parent, coreGuiTarget, "Expected CoreGui fallback when gethui returns nil")
		libNilHui:Unload()

		-- Verify SUNC security: when gethui is nil and CoreGui denies Parent, do NOT silently leak into PlayerGui;
		-- require explicit WindowConfig.Parent for Studio/testing environments.
		local protectedCoreGui = {
			Name = "CoreGui",
			_children = setmetatable({}, {
				__newindex = function(_, _, val)
					if val ~= nil then
						error("CoreGui access denied")
					end
				end,
			}),
		}
		servicesNilHui.CoreGui = protectedCoreGui
		local envStudio = setmetatable(cloneTable(envNilHui), { __index = getfenv() })
		envStudio.getgenv = nil
		local libStudioBlocked = loadDevoidBundle(envStudio)
		local winStudioBlocked = libStudioBlocked:CreateWindow({ Title = "NoLeak", AutoShow = false, FlipAnimation = false })
		assertTrue(winStudioBlocked.MainFrame.Parent.Parent ~= playerGuiTarget, "Must NOT silently mount into PlayerGui when gethui and CoreGui fail")
		assertNil(next(playerGuiTarget._children), "PlayerGui must remain untouched when gethui and CoreGui fail")
		libStudioBlocked:Unload()

		local libStudioExplicit = loadDevoidBundle(envStudio)
		local winStudioExplicit = libStudioExplicit:CreateWindow({
			Title = "StudioExplicit",
			Parent = playerGuiTarget,
			AutoShow = false,
			FlipAnimation = false,
		})
		assertEqual(winStudioExplicit.MainFrame.Parent.Parent, playerGuiTarget, "Explicit WindowConfig.Parent should mount cleanly")
		libStudioExplicit:Unload()

		-- 2. SUNC alias-only executor (clonereference, get_hidden_gui, http_request without Success, toclipboard, base64decode)
		local aliasFiles: { [string]: string } = {}
		local aliasFolders: { [string]: boolean } = {}
		local aliasHiddenGui = makeMockInstance("Folder")
		local aliasClonerefCalls = 0
		local aliasClipboard = ""
		local envAlias = setmetatable(cloneTable(env), { __index = getfenv() })
		envAlias.cloneref = nil
		envAlias.clonereference = function(inst)
			aliasClonerefCalls += 1
			return inst
		end
		envAlias.gethui = nil
		envAlias.get_hidden_gui = function()
			return aliasHiddenGui
		end
		envAlias.request = nil
		envAlias.http_request = function(opts)
			return { StatusCode = 200, Body = validPngBytes, Url = opts.Url }
		end
		envAlias.setclipboard = nil
		envAlias.toclipboard = function(text)
			aliasClipboard = tostring(text)
		end
		envAlias.crypt = nil
		envAlias.base64decode = mockBase64Decode
		envAlias.isfolder = function(p) return aliasFolders[p] == true end
		envAlias.makefolder = function(p) aliasFolders[p] = true end
		envAlias.isfile = function(p) return aliasFiles[p] ~= nil end
		envAlias.readfile = function(p) return aliasFiles[p] end
		envAlias.writefile = function(p, c) aliasFiles[p] = c end
		envAlias.delfile = function(p) aliasFiles[p] = nil end
		envAlias.listfiles = function(folderPath)
			local prefix = folderPath .. "/"
			local out = { folderPath .. "/folder.json" }
			aliasFolders[folderPath .. "/folder.json"] = true
			for path in aliasFiles do
				if string.sub(path, 1, #prefix) == prefix then
					table.insert(out, path)
				end
			end
			return out
		end

		local libAlias = loadDevoidBundle(envAlias)
		local winAlias = libAlias:CreateWindow({ Title = "AliasEnv", AutoShow = false, FlipAnimation = false })
		assertTrue(aliasClonerefCalls >= 4, "Expected clonereference alias to wrap services")
		assertEqual(winAlias.MainFrame.Parent.Parent, aliasHiddenGui, "Expected get_hidden_gui alias to mount ScreenGui")
		local aliasTab = winAlias:AddTab("Net", "https://example.com/alias_icon.png")
		assertTrue(
			string.sub(aliasTab.IconImage.Image, 1, 17) == "rbxasset://custom",
			"Expected http_request (StatusCode-only) + getcustomasset to resolve HTTP icon"
		)
		local aliasGroup = aliasTab:AddLeftGroupbox("Config")
		aliasGroup:AddToggle("AliasToggle", { Text = "Enable", Default = true })
		libAlias.SaveManager:SetFolder("AliasTest")
		local savedAliasOk = libAlias.SaveManager:Save("cfg")
		assertTrue(savedAliasOk, "SaveManager:Save should succeed on alias executor")
		-- listfiles directory named folder.json must be excluded
		local cfgList = libAlias.SaveManager:RefreshConfigList()
		assertEqual(#cfgList, 1, "listJsonNames should skip folder entries ending in .json")
		assertEqual(cfgList[1], "cfg", "Expected only real config file in list")
		local deletedAliasOk = libAlias.SaveManager:Delete("cfg")
		assertTrue(deletedAliasOk, "SaveManager:Delete should use delfile")
		local cfgTab = winAlias:AddTab("Cfg", "settings")
		local cfgBox = libAlias.SaveManager:BuildConfigSection(cfgTab, { ShowUnload = false })
		local function clickButtonByText(rootNode, textValue)
			for child in rootNode._children do
				if child.ClassName == "TextButton" and child.Text == textValue then
					child.MouseButton1Click:Fire()
					return true
				end
				if clickButtonByText(child, textValue) then
					return true
				end
			end
			return false
		end
		assertFalse(clickButtonByText(cfgBox.Body, "copy json"), "Copy JSON button should not be present")
		libAlias.Options.DevoidConfigName:SetValue("alias_cfg")
		assertTrue(clickButtonByText(cfgBox.Body, "create config"), "Expected 'create config' button in config section")
		assertTrue(aliasFiles["AliasTest/settings/alias_cfg.json"] ~= nil, "create config should write via alias FS")
		libAlias:Unload()

		-- 3. Degraded environment with NO filesystem APIs and NO base64decode
		local envNoFs = setmetatable(cloneTable(env), { __index = getfenv() })
		envNoFs.isfolder = nil
		envNoFs.makefolder = nil
		envNoFs.isfile = nil
		envNoFs.readfile = nil
		envNoFs.writefile = nil
		envNoFs.delfile = nil
		envNoFs.listfiles = nil
		envNoFs.crypt = nil
		envNoFs.base64decode = nil

		local libNoFs = loadDevoidBundle(envNoFs)
		local winNoFs = libNoFs:CreateWindow({ Title = "NoFS", AutoShow = false, FlipAnimation = false })
		local tabNoFs = winNoFs:AddTab("Main", "main") -- embedded icon must not crash without FS
		assertFalse(tabNoFs.IconImage.Visible, "Embedded icon without FS should stay hidden cleanly and fall back to glyph")
		local noFsSaveOk = libNoFs.SaveManager:Save("x")
		assertFalse(noFsSaveOk, "SaveManager:Save should return false without FS")
		local noFsClearOk = libNoFs.SaveManager:ClearAutoload()
		assertTrue(noFsClearOk, "SaveManager:ClearAutoload should not throw without FS")
		local noFsThemeOk = libNoFs.ThemeManager:SaveCustomTheme("x")
		assertFalse(noFsThemeOk, "ThemeManager:SaveCustomTheme should return false without FS")
		libNoFs:Unload()
	end)

	test("fixes Hold keybind stuck state, KeyPicker race, Dropdown SetValues deps, Input double-fire, and search hidden rows", function()
		local libFix = loadDevoidBundle(env)
		local winFix = libFix:CreateWindow({ Title = "Fixes", AutoShow = true, FlipAnimation = false })
		local tabFix = winFix:AddTab("Core", "main")
		local groupFix = tabFix:AddLeftGroupbox("Controls")

		-- 1. Hold keybind releases even when InputEnded has gameProcessed = true
		local holdToggle = groupFix:AddToggle("HoldFeature", { Text = "Hold Feature", Default = false })
		local holdKey = holdToggle:AddKeyPicker("HoldKey", { Default = "G", Mode = "Hold", SyncToggleState = true })
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.G,
		}, false)
		assertTrue(holdKey:GetState(), "Hold keybind should activate on InputBegan")
		assertTrue(holdToggle.Value, "Synced toggle should activate on Hold InputBegan")
		serviceInstances.UserInputService.InputEnded:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.G,
		}, true)
		assertFalse(holdKey:GetState(), "Hold keybind must release even when InputEnded gameProcessed == true")
		assertFalse(holdToggle.Value, "Synced toggle must deactivate when Hold key releases with gameProcessed == true")

		-- 2. Starting KeyPicker capture on B cancels A
		local labelA = groupFix:AddLabel("Bind A")
		local keyA = labelA:AddKeyPicker("KeyA", { Default = "H", Mode = "Toggle" })
		local labelB = groupFix:AddLabel("Bind B")
		local keyB = labelB:AddKeyPicker("KeyB", { Default = "J", Mode = "Toggle" })
		local btnA: any, btnB: any
		for child in labelA.Container._children do
			for sub in child._children do
				if sub.Name == "KeyPicker_KeyA" then
					for inner in sub._children do
						for b in inner._children do
							if b.ClassName == "TextButton" then btnA = b end
						end
					end
				end
			end
		end
		for child in labelB.Container._children do
			for sub in child._children do
				if sub.Name == "KeyPicker_KeyB" then
					for inner in sub._children do
						for b in inner._children do
							if b.ClassName == "TextButton" then btnB = b end
						end
					end
				end
			end
		end
		btnA.MouseButton1Click:Fire()
		assertEqual(btnA.Text, "...", "KeyA should show '...' while listening")
		btnB.MouseButton1Click:Fire()
		assertEqual(btnA.Text, "h", "Starting KeyB capture should cancel KeyA and restore its badge text")
		assertEqual(btnB.Text, "...", "KeyB should show '...' while listening")
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.K,
		}, false)
		assertEqual(keyB.Value, "K", "KeyB should capture K")
		assertEqual(keyA.Value, "H", "KeyA should remain H")

		-- 3. Dropdown:SetValues pruning selected option notifies DependencyBox
		local modeDropdown = groupFix:AddDropdown("ModeDrop", {
			Text = "Mode",
			Values = { "Rage", "Legit" },
			Default = "Rage",
		})
		local depBox = groupFix:AddDependencyBox()
		depBox:SetupDependencies({ { modeDropdown, "Rage" } })
		assertTrue(depBox.Container.Visible, "DependencyBox should be visible when Rage is selected")
		modeDropdown:SetValues({ "Legit", "Semi" })
		assertFalse(depBox.Container.Visible, "DependencyBox should hide when SetValues prunes 'Rage'")

		-- 4. Input with Finished = false should not double-fire Callback on FocusLost
		local inputFireCount = 0
		local tagInput = groupFix:AddInput("LiveTag", {
			Text = "Live Tag",
			Default = "init",
			Callback = function()
				inputFireCount += 1
			end,
		})
		local tagTextBox: any
		for child in tagInput.Container._children do
			if child.ClassName == "Frame" then
				for inner in child._children do
					for sub in inner._children do
						if sub.ClassName == "TextBox" then tagTextBox = sub end
					end
				end
			end
		end
		tagTextBox.Text = "edited"
		assertEqual(inputFireCount, 1, "Live Text change should fire Callback once")
		tagTextBox.FocusLost:Fire()
		assertEqual(inputFireCount, 1, "FocusLost with unchanged text must not double-fire Callback")

		-- 5. Global search preserves developer SetVisible(false)
		local hiddenToggle = groupFix:AddToggle("SecretToggle", { Text = "SecretFeature", Default = false })
		hiddenToggle:SetVisible(false)
		assertFalse(hiddenToggle.Container.Visible, "SecretToggle should start hidden")
		local searchBoxInst: any
		for child in winFix.MainFrame._children do
			if child.Name == "ContentArea" then
				for cChild in child._children do
					if cChild.Name == "TopHeader" then
						for hChild in cChild._children do
							if hChild.Name == "SearchWrap" then
								for sChild in hChild._children do
									if sChild.ClassName == "TextBox" then searchBoxInst = sChild end
								end
							end
						end
					end
				end
			end
		end
		searchBoxInst.Text = "secret"
		assertFalse(hiddenToggle.Container.Visible, "Search must not reveal developer-hidden rows")
		searchBoxInst.Text = ""
		assertFalse(hiddenToggle.Container.Visible, "Clearing search must preserve developer-hidden rows")

		libFix:Unload()
	end)

	test("keeps open Player dropdown open and preserves search filter across PlayerAdded and PlayerRemoving", function()
		local function findDescendantLocal(root: any, predicate: (any) -> boolean): any
			if not root or not root._children then
				return nil
			end
			for child in root._children do
				if predicate(child) then
					return child
				end
				local nested = findDescendantLocal(child, predicate)
				if nested then
					return nested
				end
			end
			return nil
		end

		local function collectOptionTexts(scrollInst: any): { [string]: boolean }
			local found: { [string]: boolean } = {}
			for child in scrollInst._children do
				if child.ClassName == "TextButton" and child.Visible then
					found[child.Text] = true
				end
			end
			return found
		end

		local originalPlayers = table.clone(mockPlayers)
		local libLive = loadDevoidBundle(env)
		local winLive = libLive:CreateWindow({ Title = "PlayerLive", AutoShow = true, FlipAnimation = false })
		local tabLive = winLive:AddTab("Combat", "combat")
		local groupLive = tabLive:AddLeftGroupbox("Targets")

		local playerDrop = groupLive:AddDropdown("TargetPlayerLive", {
			Text = "Focus Player",
			SpecialType = "Player",
			ExcludeLocalPlayer = true,
			Searchable = true,
			AllowNull = true,
		})
		playerDrop:SetValue("ZetaPlayer")
		assertEqual(playerDrop.Value, "ZetaPlayer", "Initial selected player should be ZetaPlayer")

		local dropRow = findDescendantLocal(groupLive.Body, function(c) return c.Name == "Dropdown_TargetPlayerLive" end)
		local triggerBtn = findDescendantLocal(dropRow, function(c) return c.ClassName == "TextButton" end)
		triggerBtn.MouseButton1Click:Fire()

		local overlayLayer = findDescendantLocal(winLive.MainFrame.Parent, function(c) return c.Name == "OverlayLayer" end)
		local scrollInst = findDescendantLocal(overlayLayer, function(c) return c.ClassName == "ScrollingFrame" and not c.Destroyed end)
		local openPopover = scrollInst
		while openPopover ~= nil and openPopover.Parent ~= overlayLayer do
			openPopover = openPopover.Parent
		end
		assertTrue(openPopover ~= nil, "Clicking player dropdown should open popover")

		local filterBox = findDescendantLocal(openPopover, function(c) return c.ClassName == "TextBox" end)
		assertTrue(filterBox ~= nil and scrollInst ~= nil, "Searchable dropdown should expose TextBox and ScrollingFrame")
		local initialAlphaBtn = findDescendantLocal(scrollInst, function(c) return c.ClassName == "TextButton" and c.Text == "AlphaPlayer" end)
		assertTrue(initialAlphaBtn ~= nil, "Expected AlphaPlayer button with preserved casing in open dropdown")

		-- Simulate player joining while dropdown is open without typing filter first
		local bravo = { Name = "BravoPlayer" }
		table.insert(mockPlayers, bravo)
		serviceInstances.Players.PlayerAdded:Fire(bravo)

		assertFalse(openPopover.Destroyed, "PlayerAdded must NOT close open player dropdown")
		assertTrue(openPopover.Parent == overlayLayer, "Open popover must remain mounted in OverlayLayer after PlayerAdded")
		local reusedAlphaBtn = findDescendantLocal(scrollInst, function(c) return c.ClassName == "TextButton" and c.Text == "AlphaPlayer" end)
		assertEqual(reusedAlphaBtn, initialAlphaBtn, "Existing player option row should be reused without reallocation")
		local visibleAfterJoin = collectOptionTexts(scrollInst)
		assertTrue(visibleAfterJoin["BravoPlayer"] == true, "Newly joined player should appear with preserved casing in open menu")
		assertTrue(visibleAfterJoin["ZetaPlayer"] == true, "Existing player should remain visible with preserved casing in open menu")

		-- Type search filter while open, then fire PlayerAdded and PlayerRemoving
		filterBox.Text = "player"
		local charlie = { Name = "CharlieHero" }
		table.insert(mockPlayers, charlie)
		serviceInstances.Players.PlayerAdded:Fire(charlie)

		assertFalse(openPopover.Destroyed, "PlayerAdded while filtering must keep dropdown open")
		assertEqual(filterBox.Text, "player", "Search filter text must be preserved across PlayerAdded")
		local visibleFilteredJoin = collectOptionTexts(scrollInst)
		assertTrue(visibleFilteredJoin["BravoPlayer"] == true, "Filtered list should include matching player")
		assertNil(visibleFilteredJoin["CharlieHero"], "Filtered list should hide non-matching joined player")

		-- Remove currently selected ZetaPlayer while menu stays open
		for i = #mockPlayers, 1, -1 do
			if mockPlayers[i].Name == "ZetaPlayer" then
				table.remove(mockPlayers, i)
			end
		end
		serviceInstances.Players.PlayerRemoving:Fire({ Name = "ZetaPlayer" })

		assertFalse(openPopover.Destroyed, "PlayerRemoving must NOT close open player dropdown")
		assertNil(playerDrop.Value, "Removing selected ZetaPlayer with AllowNull should reset Value to nil")
		local visibleAfterLeave = collectOptionTexts(scrollInst)
		assertNil(visibleAfterLeave["ZetaPlayer"], "Departed player should be removed from open menu")
		assertTrue(visibleAfterLeave["AlphaPlayer"] == true, "Remaining matching players should stay visible")

		-- Re-clicking the dropdown trigger (InputBegan + MouseButton1Click) must toggle-close without snapping back open
		openPopover.AbsolutePosition = { X = 0, Y = 50 }
		openPopover.AbsoluteSize = { X = 200, Y = 100 }
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.MouseButton1,
			Position = { X = 10, Y = 10 },
		}, true)
		assertFalse(openPopover.Destroyed, "Mouse-down on open dropdown trigger should wait for click toggle")
		triggerBtn.MouseButton1Click:Fire()
		assertTrue(openPopover.Destroyed, "Re-clicking open dropdown trigger should close the popover")
		local reopenedScroll = findDescendantLocal(overlayLayer, function(c) return c.ClassName == "ScrollingFrame" and not c.Destroyed end)
		assertNil(reopenedScroll, "Closed dropdown must not immediately re-open on MouseButton1Click")

		-- Clicking outside both trigger and popover closes an open dropdown
		triggerBtn.MouseButton1Click:Fire()
		local reopenedScroll2 = findDescendantLocal(overlayLayer, function(c) return c.ClassName == "ScrollingFrame" and not c.Destroyed end)
		local reopenedPopover = if reopenedScroll2 and reopenedScroll2.Parent then reopenedScroll2.Parent.Parent else nil
		assertTrue(reopenedPopover ~= nil, "Dropdown should re-open cleanly on next click")
		reopenedPopover.AbsolutePosition = { X = 0, Y = 50 }
		reopenedPopover.AbsoluteSize = { X = 200, Y = 100 }
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.MouseButton1,
			Position = { X = 500, Y = 500 },
		}, false)
		assertTrue(reopenedPopover.Destroyed, "Clicking outside open dropdown should close it")

		-- Restore shared mockPlayers and clean up
		table.clear(mockPlayers)
		for _, p in originalPlayers do
			table.insert(mockPlayers, p)
		end
		libLive:Unload()
	end)

	test("exposes full developer customization APIs (Window, Theme, Font, Icons, Notifications, KeybindList, Widgets)", function()
		local customParent = makeMockInstance("Folder")
		local libCust = loadDevoidBundle(env)

		assertTrue(libCust:RegisterThemePreset("CyberMint", {
			BgCanvas = env.Color3.fromRGB(10, 14, 16),
			BgSidebar = env.Color3.fromRGB(14, 18, 22),
			BgSurface = env.Color3.fromRGB(20, 26, 30),
			BgElevated = env.Color3.fromRGB(28, 36, 42),
			BgHover = env.Color3.fromRGB(36, 46, 54),
			BorderSubtle = env.Color3.fromRGB(40, 50, 58),
			BorderStrong = env.Color3.fromRGB(64, 78, 90),
			TextPrimary = env.Color3.fromRGB(240, 248, 250),
			TextSecondary = env.Color3.fromRGB(180, 200, 208),
			TextMuted = env.Color3.fromRGB(120, 140, 150),
			TextOnAccent = env.Color3.fromRGB(10, 14, 16),
			AccentPrimary = env.Color3.fromRGB(52, 211, 153),
			AccentHover = env.Color3.fromRGB(110, 231, 183),
			StatusSuccess = env.Color3.fromRGB(52, 211, 153),
			StatusWarning = env.Color3.fromRGB(245, 158, 11),
			StatusDanger = env.Color3.fromRGB(244, 63, 94),
		}), "RegisterThemePreset should return true")

		assertTrue(libCust:RegisterFontPreset("StudioMono", env.Enum.Font.RobotoMono), "RegisterFontPreset should return true")
		libCust:RegisterIcon("custom_badge", "rbxassetid://99887766")

		local winCust = libCust:CreateWindow({
			Title = "CustomUI",
			Subtitle = "build 42",
			FooterText = "ready",
			Parent = customParent,
			LogoIcon = "custom_badge",
			ShowLogo = false,
			PresetPrefix = "config: ",
			PresetLabel = "none",
			NotificationPosition = "BottomRight",
			AutoShow = true,
			FlipAnimation = false,
		})
		assertEqual(winCust.MainFrame.Parent.Parent, customParent, "WindowConfig.Parent should mount ScreenGui into custom container")

		-- Verify hardcoded DEVOID wordmark in top-left BrandHeader (no picture badge or text label)
		local brandHeader: any = nil
		for child in winCust.MainFrame._children do
			if child.Name == "Sidebar" then
				for sChild in child._children do
					if sChild.Name == "BrandHeader" then
						brandHeader = sChild
						break
					end
				end
			end
		end
		assertTrue(brandHeader ~= nil, "Sidebar should include BrandHeader")
		local brandWatermark: any = nil
		local hasLogoBadge = false
		local hasBrandTextLabel = false
		for bChild in brandHeader._children do
			if bChild.Name == "DevoidWatermark" then
				brandWatermark = bChild
			elseif bChild.Name == "DevoidLogoBadge" then
				hasLogoBadge = true
			elseif bChild.ClassName == "TextLabel" then
				hasBrandTextLabel = true
			end
		end
		assertTrue(brandWatermark ~= nil and brandWatermark.ClassName == "ImageLabel", "BrandHeader should render DevoidWatermark ImageLabel")
		assertTrue(string.find(brandWatermark.Image, "devoid_wordmark.png", 1, true) ~= nil, "DevoidWatermark should hardcode embedded devoid_wordmark.png")
		assertFalse(hasLogoBadge, "BrandHeader must not render DevoidLogoBadge picture")
		assertFalse(hasBrandTextLabel, "BrandHeader must not render text title label")

		assertTrue(libCust:SetTheme("CyberMint"), "SetTheme by custom preset name should succeed")
		assertAlmostEqual(libCust.Theme.Current.AccentPrimary.G, 211 / 255, 0.01, "Custom preset AccentPrimary should apply")
		libCust:SetThemeToken("AccentPrimary", env.Color3.fromRGB(99, 102, 241))
		assertAlmostEqual(libCust.Theme.Current.AccentPrimary.B, 241 / 255, 0.01, "SetThemeToken should update AccentPrimary")
		assertTrue(libCust:SetFont("StudioMono"), "SetFont should accept custom registered font preset")

		local tab1 = winCust:AddTab("One", "custom_badge")
		local tab2 = winCust:AddTab("Two", "combat")
		assertEqual(tab1.IconImage.Image, "rbxassetid://99887766", "RegisterIcon should resolve in AddTab")
		assertTrue(winCust:SelectTab("Two"), "SelectTab by name should return true")
		assertTrue(tab2.IsActive, "SelectTab('Two') should activate tab Two")

		winCust:SetTitle("Renamed")
		winCust:SetSubtitle("v2")
		winCust:SetFooterText("footer active")
		winCust:SetPosition(env.UDim2.fromOffset(40, 50))
		assertEqual(winCust.MainFrame.Position.X.Offset, 40, "SetPosition should update MainFrame position")

		-- Verify PresetPrefix / PresetLabel + SaveManager preservation + SetPresetPrefix + SetConfigLabel
		local presetPillLabel: any = nil
		for child in winCust.MainFrame._children do
			if child.Name == "ContentArea" then
				for cChild in child._children do
					if cChild.Name == "TopHeader" then
						for hChild in cChild._children do
							if hChild.Name == "ConfigStatusPill" then
								for pChild in hChild._children do
									if pChild.ClassName == "TextLabel" then
										presetPillLabel = pChild
										break
									end
								end
							end
						end
					end
				end
			end
		end
		assertTrue(presetPillLabel ~= nil, "Expected ConfigStatusPill TextLabel in TopHeader")
		assertEqual(presetPillLabel.Text, "config: none", "PresetPrefix and PresetLabel should format initial pill text")
		winCust:SetConfigLabel("legit")
		assertEqual(presetPillLabel.Text, "config: legit", "SetConfigLabel with 1 arg should preserve configured PresetPrefix")
		winCust:SetPresetPrefix("profile // ")
		assertEqual(presetPillLabel.Text, "profile // legit", "SetPresetPrefix should update prefix while keeping active label")
		winCust:SetConfigLabel("custom status", "")
		assertEqual(presetPillLabel.Text, "custom status", "SetConfigLabel with prefixOverride should update full pill text")

		local grp = tab2:AddLeftGroupbox("Live Text")
		local tg = grp:AddToggle("Tg", { Text = "Old Toggle" })
		local sl = grp:AddSlider("Sl", { Text = "Old Slider", Default = 5, Min = 0, Max = 10, Compact = true })
		local dr = grp:AddDropdown("Dr", { Text = "Old Drop", Values = { "A", "B" } })
		local ip = grp:AddInput("Ip", { Text = "Old Input", Default = "x" })
		tg:SetText("New Toggle")
		sl:SetText("New Slider")
		dr:SetText("New Drop")
		ip:SetText("New Input")
		assertEqual(tg.Text, "New Toggle", "Toggle:SetText should update Text")
		assertTrue(string.find(sl.DisplayLabel.Text, "new slider", 1, true) ~= nil, "Compact Slider:SetText should update DisplayLabel")

		tg:AddKeyPicker("LiveKb", { Default = "K", Mode = "Toggle", SyncToggleState = true })
		tg:SetValue(true)

		local customAccent = env.Color3.fromRGB(0, 229, 240)
		libCust:SetKeybindListConfig({
			Title = "Active Binds",
			Width = 240,
			Draggable = false,
			Lowercase = false,
			ShowMode = false,
			AccentColor = customAccent,
		})
		assertEqual(libCust.KeybindFrame.Size.X.Offset, 240, "SetKeybindListConfig Width should resize KeybindList")

		local kbHeaderRule: any = nil
		local kbHeaderTitle: any = nil
		local kbBody: any = nil
		for _, child in libCust.KeybindFrame:GetDescendants() do
			if child.Name == "HeaderRule" then
				kbHeaderRule = child
			elseif child.Name == "HeaderTitle" then
				kbHeaderTitle = child
			elseif child.Name == "Body" and child.Parent and child.Parent.Name == "KeybindInner" then
				kbBody = child
			end
		end
		if kbBody == nil then
			for child in libCust.KeybindFrame._children do
				for innerChild in child._children do
					if innerChild.Name == "Body" then
						kbBody = innerChild
						break
					end
				end
			end
		end
		local kbRowName: any = nil
		local kbRowKeycap: any = nil
		local kbRowMode: any = nil
		for _, child in kbBody:GetDescendants() do
			if child.Name == "NameLabel" then
				kbRowName = child
			elseif child.Name == "KeycapLabel" then
				kbRowKeycap = child
			elseif child.Name == "ModeLabel" then
				kbRowMode = child
			end
		end
		assertTrue(kbHeaderRule.Visible, "HeaderRule should always remain visible")
		assertEqual(kbHeaderTitle.Position.Y.Offset, 2, "HeaderTitle should sit below 2px HeaderRule at Y = 2")
		assertEqual(kbBody.Position.Y.Offset, 21, "Default Keybind Body should sit at Y = 21")
		assertEqual(kbHeaderRule.BackgroundColor3, customAccent, "AccentColor should override HeaderRule color")
		assertEqual(kbRowKeycap.TextColor3, customAccent, "AccentColor should override KeycapLabel text color")
		assertFalse(kbRowMode.Visible, "ShowMode = false should hide ModeLabel")
		assertEqual(kbRowName.Size.X.Offset, -60, "ShowMode = false should expand NameLabel width")
		libCust:SetKeybindListConfig({ ShowMode = true })
		assertTrue(kbRowMode.Visible, "ShowMode = true should restore ModeLabel")

		local kbTacticalHeader = kbHeaderTitle.Parent
		libCust:SetKeybindListConfig({ HeaderTextSize = 14, CenterHeader = true })
		assertEqual(kbHeaderTitle.TextSize, 14, "HeaderTextSize should update HeaderTitle TextSize")
		assertEqual(kbTacticalHeader.Size.Y.Offset, 24, "HeaderTextSize = 14 should expand Header height to 24px")
		assertEqual(kbBody.Position.Y.Offset, 25, "Expanded Header should shift Body Y to 25px")
		assertEqual(kbHeaderTitle.TextXAlignment, env.Enum.TextXAlignment.Center, "CenterHeader = true should center HeaderTitle")

		libCust:SetKeybindListConfig({ HeaderAlignment = env.Enum.TextXAlignment.Right, CenterHeader = true })
		assertEqual(kbHeaderTitle.TextXAlignment, env.Enum.TextXAlignment.Right, "HeaderAlignment should take precedence over CenterHeader on HeaderTitle")

		libCust:SetKeybindListConfig({ CenterHeader = false })
		assertEqual(kbHeaderTitle.TextXAlignment, env.Enum.TextXAlignment.Left, "CenterHeader = false should restore Left alignment")

		assertEqual(kbRowKeycap.TextSize, 10, "Default KeycapLabel TextSize should be 10px")
		assertEqual(kbRowMode.TextSize, 10, "Default ModeLabel TextSize should be 10px")

		libCust:SetKeybindListConfig({
			KeycapTextSize = 14,
			ModeTextSize = 13,
			KeycapFontRole = "PrimaryBold",
			ModeFontRole = "PrimaryMedium",
		})
		assertEqual(kbRowKeycap.TextSize, 14, "KeycapTextSize should update KeycapLabel TextSize")
		assertEqual(kbRowMode.TextSize, 13, "ModeTextSize should update ModeLabel TextSize")
		assertEqual(kbRowKeycap.FontFace, libCust.Theme.Fonts.PrimaryBold, "KeycapFontRole should update KeycapLabel FontFace")
		assertEqual(kbRowMode.FontFace, libCust.Theme.Fonts.PrimaryMedium, "ModeFontRole should update ModeLabel FontFace")
		assertEqual(kbRowKeycap.Size.Y.Offset, 18, "KeycapLabel height should grow to 14 + 4 = 18px")
		assertEqual(kbRowMode.Size.Y.Offset, 17, "ModeLabel height should grow to 13 + 4 = 17px")
		assertEqual(kbRowName.Parent.Size.Y.Offset, 20, "Keybind row height should expand to 14 + 6 = 20px")

		grp:AddLabel("Extra"):AddKeyPicker("ExtraKb", { Default = "MouseButton2", Mode = "Hold" })
		local extraRow: any = nil
		for _, child in kbBody:GetDescendants() do
			if child.Name == "KeyRow_ExtraKb" then
				extraRow = child
				break
			end
		end
		assertTrue(extraRow ~= nil, "Expected newly added keybind row in KeybindList")
		local extraKeycap: any = nil
		local extraMode: any = nil
		for _, child in extraRow:GetDescendants() do
			if child.Name == "KeycapLabel" then
				extraKeycap = child
			elseif child.Name == "ModeLabel" then
				extraMode = child
			end
		end
		assertEqual(extraKeycap.TextSize, 14, "Newly registered keybind should inherit KeycapTextSize")
		assertEqual(extraMode.TextSize, 13, "Newly registered keybind should inherit ModeTextSize")
		assertEqual(extraKeycap.FontFace, libCust.Theme.Fonts.PrimaryBold, "Newly registered keybind should inherit KeycapFontRole")
		assertEqual(extraMode.FontFace, libCust.Theme.Fonts.PrimaryMedium, "Newly registered keybind should inherit ModeFontRole")

		-- Watermark defaults stay untouched (11px, 20px height, Left, AutomaticSize.X) and customize cleanly via applyWatermarkStyle
		local wmFrame = libCust.WatermarkFrame
		local wmInner: any = nil
		local wmLabel: any = nil
		for _, child in wmFrame:GetDescendants() do
			if child.Name == "WatermarkInner" then
				wmInner = child
			elseif child.Name == "WatermarkLabel" then
				wmLabel = child
			end
		end
		assertEqual(wmLabel.TextSize, 11, "Default Watermark TextSize should remain 11px")
		assertEqual(wmFrame.Size.Y.Offset, 20, "Default Watermark height should remain 20px")
		assertEqual(wmLabel.TextXAlignment, env.Enum.TextXAlignment.Left, "Default Watermark alignment should remain Left")
		assertEqual(wmFrame.AutomaticSize, env.Enum.AutomaticSize.X, "Default Watermark should auto-size horizontally")

		libCust:SetWatermarkConfig({ Width = 240, TextSize = 14, CenterText = true })
		assertEqual(wmFrame.AutomaticSize, env.Enum.AutomaticSize.None, "Fixed Watermark Width should disable AutomaticSize.X")
		assertEqual(wmFrame.Size.X.Offset, 240, "Watermark Width should resize WatermarkFrame to 240px")
		assertEqual(wmFrame.Size.Y.Offset, 23, "Watermark TextSize = 14 should expand height to 23px while keeping Width")
		assertEqual(wmLabel.Size.X.Scale, 1, "Fixed Watermark Width should stretch WatermarkLabel width to 100%")
		assertEqual(wmLabel.TextXAlignment, env.Enum.TextXAlignment.Center, "CenterText = true should center WatermarkLabel")

		libCust:SetWatermarkConfig({ TextAlignment = env.Enum.TextXAlignment.Right, CenterText = true })
		assertEqual(wmLabel.TextXAlignment, env.Enum.TextXAlignment.Right, "TextAlignment should take precedence over CenterText")

		libCust:SetWatermarkConfig({ Width = 0, CenterText = false })
		assertEqual(wmFrame.AutomaticSize, env.Enum.AutomaticSize.X, "Width = 0 should revert Watermark to AutomaticSize.X")
		assertEqual(wmFrame.Size.X.Offset, 0, "Auto-sized Watermark should reset X offset to 0")
		assertEqual(wmLabel.TextXAlignment, env.Enum.TextXAlignment.Left, "CenterText = false should restore Left alignment")

		-- Verify BottomRight notification anchor
		local toastLayer: any
		for child in winCust.MainFrame.Parent._children do
			if child.Name == "ToastLayer" then
				toastLayer = child
				break
			end
		end
		assertEqual(toastLayer.AnchorPoint.X, 1, "BottomRight ToastLayer AnchorPoint X should be 1")
		assertEqual(toastLayer.AnchorPoint.Y, 1, "BottomRight ToastLayer AnchorPoint Y should be 1")

		-- Broken BaseUrl falls back to embedded icon for built-in aliases while ignoring unknown 404 icons
		libCust:SetIconFolder("DevoidCust/icons")
		libCust:SetIconBaseUrl("https://cdn.example.com/broken/")
		local fallbackAliasTab = winCust:AddTab("HomeFallback", "home")
		local unknown404Tab = winCust:AddTab("Unknown404", "nonexistent_icon_404")
		assertTrue(fallbackAliasTab.IconImage.Visible and not fallbackAliasTab.GlyphLabel.Visible, "Broken BaseUrl should fall back to embedded icon for built-in alias 'home'")
		assertFalse(unknown404Tab.IconImage.Visible, "Unknown 404 icon should remain hidden")
		assertTrue(unknown404Tab.GlyphLabel.Visible, "Unknown 404 icon should keep fallback glyph visible")

		libCust:Unload()
	end)

	test("adapts across PC viewport sizes (small windowed, 720p, 1080p, 1440p, 4K), clamps drags/resizes, and prevents TopHeader overlap", function()
		local function findChildByName(root: any, targetName: string): any?
			for _, child in root:GetDescendants() do
				if child.Name == targetName then
					return child
				end
			end
			return nil
		end

		-- 1. 1080p default & 720p keep WindowScale == 1 and 760x520
		local libPc = loadDevoidBundle(env)
		local winPc = libPc:CreateWindow({
			Title = "ViewportPC",
			AutoShow = true,
			FlipAnimation = false,
			PresetLabel = "super_long_custom_preset_name",
		})
		local screenGui = winPc.MainFrame.Parent
		local winScale = findChildByName(winPc.MainFrame, "WindowScale")
		local topHeader = findChildByName(winPc.MainFrame, "TopHeader")
		local searchWrap = findChildByName(topHeader, "SearchWrap")
		local pill = findChildByName(topHeader, "ConfigStatusPill")
		local pageTitle = findChildByName(topHeader, "TextLabel")
		for child in topHeader._children do
			if child.ClassName == "TextLabel" and child.Position and child.Position.X.Offset == 14 then
				pageTitle = child
				break
			end
		end

		assertEqual(winScale.Scale, 1, "1080p viewport should keep WindowScale at 1.0")
		assertEqual(winPc.MainFrame.Size.X.Offset, 760, "Default width should be 760 at 1080p")
		assertEqual(winPc.MainFrame.Size.Y.Offset, 520, "Default height should be 520 at 1080p")

		screenGui.AbsoluteSize = env.Vector2.new(1280, 720)
		assertEqual(winScale.Scale, 1, "720p viewport should keep WindowScale at 1.0")
		assertEqual(winPc.MainFrame.Size.X.Offset, 760, "720p should still fit default 760 width")

		-- 2. 1440p and 4K scale cleanly, re-center, and honor SetScale(override) / SetScale(nil) / AutoScale = false
		screenGui.AbsoluteSize = env.Vector2.new(2560, 1440)
		assertAlmostEqual(winScale.Scale, 1.2, 0.001, "1440p viewport should scale WindowScale to 1.2")
		assertEqual(winPc.MainFrame.Position.X.Offset, -math.round((760 * 1.2) * 0.5), "Centered window should adjust X offset for 1.2 scale")

		screenGui.AbsoluteSize = env.Vector2.new(3840, 2160)
		assertAlmostEqual(winScale.Scale, 1.55, 0.001, "4K (2160p) viewport should scale WindowScale to 1.55")
		assertEqual(winPc.MainFrame.Position.X.Offset, -math.round((760 * 1.55) * 0.5), "Centered window should adjust X offset for 1.55 scale")

		libPc:SetScale(1.25)
		assertAlmostEqual(winScale.Scale, 1.25, 0.001, "Library:SetScale(1.25) should override AutoScale")
		libPc:SetScale(nil)
		assertAlmostEqual(winScale.Scale, 1.55, 0.001, "Library:SetScale(nil) should revert to AutoScale")

		-- 3. Small windowed PC sizes (640x480 and 500x360) clamp dimensions & scale down, then restore on 1920x1080
		screenGui.AbsoluteSize = env.Vector2.new(640, 480)
		assertEqual(winScale.Scale, 1, "640x480 should keep WindowScale at 1.0")
		assertTrue(winPc.MainFrame.Size.X.Offset <= 624, "640x480 should clamp window width inside 8px margins")
		assertTrue(winPc.MainFrame.Size.Y.Offset <= 464, "640x480 should clamp window height inside 8px margins")

		screenGui.AbsoluteSize = env.Vector2.new(500, 360)
		assertAlmostEqual(winScale.Scale, 0.8, 0.001, "500x360 compact window should scale down to 0.8")
		assertTrue(winPc.MainFrame.Size.X.Offset * winScale.Scale <= 484, "500x360 rendered width should stay within viewport")
		assertTrue(winPc.MainFrame.Size.Y.Offset * winScale.Scale <= 344, "500x360 rendered height should stay within viewport")

		screenGui.AbsoluteSize = env.Vector2.new(1920, 1080)
		assertEqual(winScale.Scale, 1, "Returning to 1080p should restore scale 1.0")
		assertEqual(winPc.MainFrame.Size.X.Offset, 760, "Returning to 1080p should restore desired 760 width")
		assertEqual(winPc.MainFrame.Size.Y.Offset, 520, "Returning to 1080p should restore desired 520 height")

		-- 4. Dragging MainWindow, Watermark, and KeybindList clamps inside viewport; shrinking pulls HUD back inside
		libPc:SetWatermarkVisibility(true)
		libPc:SetKeybindListVisibility(true)
		local wmFrame = libPc.WatermarkFrame
		local kbFrame = libPc.KeybindFrame

		topHeader.InputBegan:Fire({ UserInputType = env.Enum.UserInputType.MouseButton1, Position = { X = 100, Y = 20 } })
		serviceInstances.UserInputService.InputChanged:Fire({ UserInputType = env.Enum.UserInputType.MouseMovement, Position = { X = 9000, Y = 9000 } })
		serviceInstances.UserInputService.InputEnded:Fire({ UserInputType = env.Enum.UserInputType.MouseButton1 })
		local winLeft = winPc.MainFrame.Position.X.Scale * 1920 + winPc.MainFrame.Position.X.Offset
		local winTop = winPc.MainFrame.Position.Y.Scale * 1080 + winPc.MainFrame.Position.Y.Offset
		assertTrue(winLeft + winPc.MainFrame.Size.X.Offset <= 1920 - 8, "Dragged MainWindow right edge must clamp inside viewport")
		assertTrue(winTop + winPc.MainFrame.Size.Y.Offset <= 1080 - 8, "Dragged MainWindow bottom edge must clamp inside viewport")

		wmFrame.InputBegan:Fire({ UserInputType = env.Enum.UserInputType.MouseButton1, Position = { X = 20, Y = 65 } })
		serviceInstances.UserInputService.InputChanged:Fire({ UserInputType = env.Enum.UserInputType.MouseMovement, Position = { X = -5000, Y = -5000 } })
		serviceInstances.UserInputService.InputEnded:Fire({ UserInputType = env.Enum.UserInputType.MouseButton1 })
		assertTrue(wmFrame.Position.X.Offset >= 8 and wmFrame.Position.Y.Offset >= 8, "Dragged Watermark must clamp inside top-left margin")

		kbFrame.Position = env.UDim2.fromOffset(1700, 900)
		screenGui.AbsoluteSize = env.Vector2.new(800, 600)
		local kbLeft = kbFrame.Position.X.Scale * 800 + kbFrame.Position.X.Offset
		local kbTop = kbFrame.Position.Y.Scale * 600 + kbFrame.Position.Y.Offset
		assertTrue(kbLeft + kbFrame.AbsoluteSize.X <= 800 - 8, "Viewport shrink should pull KeybindList X inside 800x600")
		assertTrue(kbTop + kbFrame.AbsoluteSize.Y <= 600 - 8, "Viewport shrink should pull KeybindList Y inside 800x600")

		-- 5. TopHeader narrow-width resilience at MinSize (540px) with wide search (260px) and long preset pill
		screenGui.AbsoluteSize = env.Vector2.new(1920, 1080)
		pill.AbsoluteSize = env.Vector2.new(240, 22)
		winPc:SetSearchConfig({ Width = 260 })
		winPc:SetSize(env.Vector2.new(540, 380))
		local contentWidth = 540 - 86
		local titleWidth = contentWidth + pageTitle.Size.X.Offset
		assertTrue(titleWidth >= 80, "PageTitle should retain >= 80px width at MinSize with wide search and long pill")
		assertTrue(searchWrap.Size.X.Offset >= 96 and searchWrap.Size.X.Offset <= 260, "SearchWrap should shrink gracefully when needed")
		assertFalse(pill.Visible, "Preset pill should yield before PageTitle collapses below minimum width")

		winPc:SetSize(env.Vector2.new(760, 520))
		assertTrue(pill.Visible, "Preset pill should reappear once window widens again")
		libPc:Unload()

		-- 6. AutoScale = false & UDim2.fromScale(0.5, 0.6) window sizing
		local libScaleOff = loadDevoidBundle(env)
		local winScaleSize = libScaleOff:CreateWindow({
			Title = "ScaleSized",
			AutoShow = false,
			FlipAnimation = false,
			AutoScale = false,
			Size = env.UDim2.fromScale(0.5, 0.6),
		})
		local sg2 = winScaleSize.MainFrame.Parent
		local winScale2 = findChildByName(winScaleSize.MainFrame, "WindowScale")
		assertEqual(winScaleSize.MainFrame.Size.X.Offset, 960, "UDim2.fromScale(0.5, 0.6) should resolve X to 960px on 1920x1080")
		assertEqual(winScaleSize.MainFrame.Size.Y.Offset, 648, "UDim2.fromScale(0.5, 0.6) should resolve Y to 648px on 1920x1080")
		sg2.AbsoluteSize = env.Vector2.new(3840, 2160)
		assertEqual(winScale2.Scale, 1, "AutoScale = false should keep WindowScale at 1.0 even on 4K")
		libScaleOff:Unload()
	end)

	test("unlocks first-person mouse via Modal and renders Devoid-themed Linoria Drawing cursor with clean restore/teardown", function()
		local createdDrawings: { any } = {}
		local prevDrawing = env.Drawing
		local prevGetMouseLocation = serviceInstances.UserInputService.GetMouseLocation
		local prevMouseIconEnabled = serviceInstances.UserInputService.MouseIconEnabled

		local currentMousePos = { X = 120, Y = 240 }
		serviceInstances.UserInputService.GetMouseLocation = function()
			return currentMousePos
		end
		serviceInstances.UserInputService.MouseIconEnabled = false

		env.Drawing = {
			new = function(kind: string)
				local obj = {
					Kind = kind,
					Visible = false,
					Filled = false,
					Thickness = 1,
					Transparency = 1,
					ZIndex = 1,
					Color = env.Color3.new(0, 0, 0),
					PointA = env.Vector2.zero,
					PointB = env.Vector2.zero,
					PointC = env.Vector2.zero,
					Destroyed = false,
					Destroy = function(self)
						self.Destroyed = true
					end,
				}
				table.insert(createdDrawings, obj)
				return obj
			end,
		}

		local libMouse = loadDevoidBundle(env)
		local winMouse = libMouse:CreateWindow({
			Title = "MouseUnlock",
			AutoShow = false,
			FlipAnimation = false,
		})
		local modalBtn: any = nil
		for child in winMouse.MainFrame.Parent._children do
			if child.Name == "ModalUnlocker" then
				modalBtn = child
				break
			end
		end
		assertTrue(modalBtn ~= nil and modalBtn.ClassName == "TextButton", "Expected ModalUnlocker TextButton under ScreenGui")
		assertTrue(winMouse.MainFrame.Active, "MainWindow should set Active = true to sink pointer holds over the menu")
		assertFalse(modalBtn.Active, "ModalUnlocker must stay Active = false")
		assertFalse(modalBtn.Modal, "ModalUnlocker.Modal should start false when AutoShow = false")
		assertEqual(#createdDrawings, 0, "Closed window should not allocate cursor Drawings lazily until opened")

		winMouse:SetVisible(true)
		assertTrue(modalBtn.Modal, "ModalUnlocker.Modal should be true while window is open")
		assertEqual(#createdDrawings, 2, "Opening window should allocate fill and outline Triangle Drawings")
		local fillCursor = createdDrawings[1]
		local outlineCursor = createdDrawings[2]
		assertTrue(fillCursor.Filled and fillCursor.Visible, "Cursor fill Triangle should be filled and visible")
		assertFalse(outlineCursor.Filled, "Cursor outline Triangle should be unfilled")
		assertTrue(outlineCursor.Visible, "Cursor outline Triangle should be visible")
		assertEqual(fillCursor.Color, libMouse.Theme.Current.AccentPrimary, "Cursor fill should match Devoid AccentPrimary")
		assertEqual(outlineCursor.Color, libMouse.Theme.getColor("BorderOuter"), "Cursor outline should match Devoid BorderOuter")
		assertEqual(fillCursor.PointA.X, 120, "Cursor PointA X should track GetMouseLocation")
		assertEqual(fillCursor.PointA.Y, 240, "Cursor PointA Y should track GetMouseLocation")
		assertEqual(fillCursor.PointB.X, 136, "Cursor PointB X should offset +16")
		assertEqual(fillCursor.PointB.Y, 246, "Cursor PointB Y should offset +6")
		assertEqual(fillCursor.PointC.X, 126, "Cursor PointC X should offset +6")
		assertEqual(fillCursor.PointC.Y, 256, "Cursor PointC Y should offset +16")
		assertFalse(serviceInstances.UserInputService.MouseIconEnabled, "Native MouseIconEnabled should stay hidden while custom Drawing cursor renders")

		-- Switching Devoid theme updates cursor colors live on RenderStepped
		local emeraldAccent = env.Color3.fromRGB(52, 211, 153)
		local lightCanvas = env.Color3.fromRGB(220, 224, 230)
		libMouse:RegisterThemePreset("CursorEmerald", {
			BgCanvas = lightCanvas,
			AccentPrimary = emeraldAccent,
		})
		libMouse.ThemeManager:ApplyPreset("CursorEmerald")
		currentMousePos = { X = 300, Y = 400 }
		serviceInstances.RunService.RenderStepped:Fire(1 / 60)
		assertEqual(fillCursor.Color, emeraldAccent, "Cursor fill should track active Devoid AccentPrimary")
		local expectedEmeraldOutline = libMouse.Theme.getColor("BorderOuter")
		assertAlmostEqual(outlineCursor.Color.R, expectedEmeraldOutline.R, 0.001, "Cursor outline R should track active Devoid BorderOuter")
		assertAlmostEqual(outlineCursor.Color.G, expectedEmeraldOutline.G, 0.001, "Cursor outline G should track active Devoid BorderOuter")
		assertAlmostEqual(outlineCursor.Color.B, expectedEmeraldOutline.B, 0.001, "Cursor outline B should track active Devoid BorderOuter")
		assertEqual(outlineCursor.PointA.X, 300, "Cursor outline PointA should follow updated mouse location")

		-- Disabling custom cursor keeps Modal free and enables native MouseIconEnabled
		winMouse:SetCustomCursor(false)
		assertTrue(modalBtn.Modal, "ModalUnlocker should remain true when CustomCursor is disabled while open")
		assertFalse(fillCursor.Visible, "Cursor fill should hide when CustomCursor = false")
		assertFalse(outlineCursor.Visible, "Cursor outline should hide when CustomCursor = false")
		assertTrue(serviceInstances.UserInputService.MouseIconEnabled, "Native MouseIconEnabled should enable when CustomCursor = false")

		-- Re-enable custom cursor, then close window and verify full restore
		winMouse:SetCustomCursor(true)
		assertTrue(fillCursor.Visible, "Re-enabling CustomCursor should show cursor fill")
		winMouse:SetVisible(false)
		assertFalse(modalBtn.Modal, "Closing window should release ModalUnlocker.Modal")
		assertFalse(fillCursor.Visible, "Closing window should hide cursor fill")
		assertFalse(outlineCursor.Visible, "Closing window should hide cursor outline")
		assertFalse(serviceInstances.UserInputService.MouseIconEnabled, "Closing window should restore original MouseIconEnabled (false)")

		-- Moving mouse after close must not re-show cursor
		currentMousePos = { X = 50, Y = 50 }
		serviceInstances.RunService.RenderStepped:Fire(1 / 60)
		assertFalse(fillCursor.Visible, "RenderStepped while closed must not re-show cursor")

		-- Re-open then Unload while open must restore MouseIconEnabled and destroy Drawings
		winMouse:SetVisible(true)
		assertTrue(modalBtn.Modal, "Re-opening window should re-enable ModalUnlocker")
		libMouse:Unload()
		assertTrue(fillCursor.Destroyed and outlineCursor.Destroyed, "Unload must destroy both cursor Drawing triangles")
		assertFalse(serviceInstances.UserInputService.MouseIconEnabled, "Unload while open must restore original MouseIconEnabled")

		env.Drawing = prevDrawing
		serviceInstances.UserInputService.GetMouseLocation = prevGetMouseLocation
		serviceInstances.UserInputService.MouseIconEnabled = prevMouseIconEnabled
	end)

	test("closes ColorPicker popup when interacting with KeyPicker and supports anchor toggle-close on ColorPicker and KeyPicker", function()
		local function findDescendantLocal(root: any, predicate: (any) -> boolean): any
			if not root or not root._children then
				return nil
			end
			for child in root._children do
				if predicate(child) then
					return child
				end
				local nested = findDescendantLocal(child, predicate)
				if nested then
					return nested
				end
			end
			return nil
		end

		local libPop = loadDevoidBundle(env)
		local winPop = libPop:CreateWindow({ Title = "PopoverCheck", AutoShow = true, FlipAnimation = false })
		local tabPop = winPop:AddTab("Visuals", "visuals")
		local grpPop = tabPop:AddLeftGroupbox("ESP")
		local togPop = grpPop:AddToggle("EspTog", { Text = "Box ESP", Default = true })
		local cp = togPop:AddColorPicker("EspColor", { Title = "Box Color", Default = env.Color3.fromRGB(255, 100, 100) })
		togPop:AddKeyPicker("EspKey", { Default = "V", Mode = "Toggle" })

		local overlayLayer = findDescendantLocal(winPop.MainFrame.Parent, function(c) return c.Name == "OverlayLayer" end)
		local swatchWrap = findDescendantLocal(togPop.Container, function(c) return c.Name == "ColorPicker_EspColor" end)
		local swatchBtn = findDescendantLocal(swatchWrap, function(c) return c.ClassName == "TextButton" end)
		local keyWrap = findDescendantLocal(togPop.Container, function(c) return c.Name == "KeyPicker_EspKey" end)
		local keyBtn = findDescendantLocal(keyWrap, function(c) return c.ClassName == "TextButton" end)

		local function findActiveColorPickerPopover()
			return findDescendantLocal(overlayLayer, function(c)
				return c.ClassName == "Frame" and not c.Destroyed and findDescendantLocal(c, function(inner) return inner.Name == "HighlightBar" end) ~= nil
			end)
		end

		-- 1. ColorPicker open -> left-clicking KeyPicker closes ColorPicker popup
		swatchBtn.MouseButton1Click:Fire()
		local pickerPopup1 = findActiveColorPickerPopover()
		assertTrue(pickerPopup1 ~= nil, "Clicking ColorPicker swatch should open picker popup")
		assertTrue(pickerPopup1.Active, "ColorPicker popover should set Active = true to sink right-click holds")

		keyBtn.MouseButton1Click:Fire()
		assertTrue(pickerPopup1.Destroyed, "Clicking KeyPicker must close an already-open ColorPicker popup")
		assertEqual(keyBtn.Text, "...", "KeyPicker should enter listening mode after closing ColorPicker")
		-- Cancel listening via Escape
		serviceInstances.UserInputService.InputBegan:Fire({ KeyCode = env.Enum.KeyCode.Escape }, false)

		-- 2. ColorPicker open -> right-clicking KeyPicker (mode menu) closes ColorPicker popup
		swatchBtn.MouseButton1Click:Fire()
		local pickerPopup2 = findActiveColorPickerPopover()
		assertTrue(pickerPopup2 ~= nil, "ColorPicker popup should re-open cleanly")
		keyBtn.MouseButton2Click:Fire()
		assertTrue(pickerPopup2.Destroyed, "Right-clicking KeyPicker must close an already-open ColorPicker popup")

		local modePopup = findDescendantLocal(overlayLayer, function(c)
			return c.ClassName == "Frame" and not c.Destroyed and findDescendantLocal(c, function(inner) return inner.ClassName == "TextButton" and inner.Text == "toggle" end) ~= nil
		end)
		assertTrue(modePopup ~= nil, "Right-clicking KeyPicker should open KeyPicker mode menu")
		assertTrue(modePopup.Active, "KeyPicker mode popover should set Active = true to sink right-click holds")

		-- Re-right-clicking KeyPicker (InputBegan + MouseButton2Click) toggles mode menu closed cleanly
		modePopup.AbsolutePosition = { X = 0, Y = 50 }
		modePopup.AbsoluteSize = { X = 76, Y = 60 }
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.MouseButton2,
			Position = { X = 10, Y = 10 },
		}, true)
		assertFalse(modePopup.Destroyed, "MouseButton2 down on KeyPicker anchor should wait for click toggle")
		keyBtn.MouseButton2Click:Fire()
		assertTrue(modePopup.Destroyed, "Re-right-clicking KeyPicker should toggle mode menu closed")

		-- 3. Re-clicking ColorPicker swatch (InputBegan + MouseButton1Click) toggles ColorPicker closed cleanly
		swatchBtn.MouseButton1Click:Fire()
		local pickerPopup3 = findActiveColorPickerPopover()
		assertTrue(pickerPopup3 ~= nil, "ColorPicker should open on swatch click")
		pickerPopup3.AbsolutePosition = { X = 0, Y = 50 }
		pickerPopup3.AbsoluteSize = { X = 230, Y = 260 }
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.MouseButton1,
			Position = { X = 10, Y = 10 },
		}, true)
		assertFalse(pickerPopup3.Destroyed, "MouseButton1 down on ColorPicker swatch should wait for click toggle")
		swatchBtn.MouseButton1Click:Fire()
		assertTrue(pickerPopup3.Destroyed, "Re-clicking ColorPicker swatch should toggle popup closed")
		assertNil(findActiveColorPickerPopover(), "Closed ColorPicker popup must not immediately re-open")

		-- 4. ColorPicker:SetVisible(false) closes any open ColorPicker popup
		swatchBtn.MouseButton1Click:Fire()
		local pickerPopup4 = findActiveColorPickerPopover()
		assertTrue(pickerPopup4 ~= nil, "ColorPicker should open before SetVisible(false)")
		cp:SetVisible(false)
		assertTrue(pickerPopup4.Destroyed, "ColorPicker:SetVisible(false) must close its open popup")

		libPop:Unload()
	end)
end)

describe("DEVOID Custom Loader Screen & Separate-Thread Sync", function()
	local function findDescendantByName(root: any, targetName: string): any?
		for _, child in root:GetDescendants() do
			if child.Name == targetName then
				return child
			end
		end
		return nil
	end

	local function pumpFrames(count: number, dt: number)
		for _ = 1, count do
			serviceInstances.RunService.RenderStepped:Fire(dt)
		end
	end

	test("resolves embedded DEVOID transparent PNG wordmark via getcustomasset and honors custom Logo override", function()
		local libLoader = loadDevoidBundle(env)
		local loader = libLoader:CreateLoader({
			MinDuration = 1.0,
			HoldCompleteDuration = 0,
			ExitDuration = 0,
		})

		local loaderRoot = findDescendantByName(loader.ScreenGui, "LoaderRoot")
		local logoStage = findDescendantByName(loader.ScreenGui, "LogoStage")
		local logoScale = findDescendantByName(loader.ScreenGui, "LogoScale")
		local loadingInfo = findDescendantByName(loader.ScreenGui, "LoadingInfo")
		local scanlineScroller = findDescendantByName(loader.ScreenGui, "ScanlineScroller")
		local brandImage = findDescendantByName(loader.ScreenGui, "BrandLogoImage")
		local cyanImage = findDescendantByName(loader.ScreenGui, "ChromaticCyan")
		local magentaImage = findDescendantByName(loader.ScreenGui, "ChromaticMagenta")
		assertEqual(loaderRoot.ClassName, "Frame", "LoaderRoot should use native Frame during loading to prevent CanvasGroup text blur")
		assertEqual(loadingInfo.ClassName, "Frame", "LoadingInfo should use native Frame to keep monospace labels sharp")
		assertTrue(brandImage ~= nil and brandImage.ClassName == "ImageLabel", "BrandLogoImage should be an ImageLabel")
		assertTrue(string.find(brandImage.Image, "devoid_wordmark.png", 1, true) ~= nil, "Embedded DEVOID wordmark should resolve with .png extension")
		assertEqual(logoStage.BackgroundTransparency, 1, "Wordmark LogoStage should remain frameless and transparent")
		assertTrue(logoScale ~= nil and logoScale.ClassName == "UIScale", "LogoStage should include UIScale for entrance settle")
		assertTrue(scanlineScroller ~= nil, "ScanlineScroller should drive single-container scanline motion")
		assertEqual(findDescendantByName(loader.ScreenGui, "MetaTopLeft"), nil, "MetaTopLeft should be removed for corner-free composition")
		assertEqual(findDescendantByName(loader.ScreenGui, "MetaTopRight"), nil, "MetaTopRight should be removed for corner-free composition")
		assertEqual(findDescendantByName(loader.ScreenGui, "MetaBottomLeft"), nil, "MetaBottomLeft should be removed")
		assertEqual(findDescendantByName(loader.ScreenGui, "MetaBottomRight"), nil, "MetaBottomRight should be removed")
		assertEqual(findDescendantByName(loader.ScreenGui, "RecIndicator"), nil, "RecIndicator should be removed")
		assertEqual(cyanImage.Image, brandImage.Image, "ChromaticCyan should share resolved brand wordmark")
		assertEqual(magentaImage.Image, brandImage.Image, "ChromaticMagenta should share resolved brand wordmark")
		assertEqual(loader.ScreenGui.Parent, hiddenGuiRoot, "Loader ScreenGui should mount inside gethui()")

		-- Pumping past Beat 3 (0.22s) reveals the LoadingInfo console and settles LogoScale.
		pumpFrames(4, 0.1) -- 0.4s
		assertTrue(loadingInfo.Visible, "LoadingInfo console should become visible on Beat 3")
		assertEqual(loadingInfo.Position.Y.Offset, 0, "LoadingInfo console should slide to Y=0 on Beat 3")
		assertEqual(logoScale.Scale, 1, "LogoScale should settle to 1 after Beat 2")

		-- Verify palm-free horizon, UIGradient sunset cutouts (no rectangular stripe frames), and VHS glitch window (0.65s..0.79s)
		local sunDisc = findDescendantByName(loader.ScreenGui, "SunDisc")
		local sunGradient = nil
		if sunDisc ~= nil then
			for child in sunDisc._children do
				if child.ClassName == "UIGradient" then
					sunGradient = child
					break
				end
			end
		end
		assertEqual(findDescendantByName(loader.ScreenGui, "LeftPalm"), nil, "Loader should not render blocky LeftPalm silhouette")
		assertEqual(findDescendantByName(loader.ScreenGui, "RightPalm"), nil, "Loader should not render blocky RightPalm silhouette")
		assertEqual(findDescendantByName(loader.ScreenGui, "StripeHost"), nil, "Sunset should not use rectangular StripeHost child frames")
		assertTrue(sunGradient ~= nil and sunGradient.Transparency ~= nil, "SunDisc should use UIGradient Transparency cutouts")
		assertTrue(#sunGradient.Transparency <= 20, "SunDisc UIGradient NumberSequence must stay within Roblox 20-keypoint limit")
		local prevTime = -1
		local cutoutCount = 0
		for _, kp in sunGradient.Transparency do
			assertTrue(kp.Time >= prevTime, "SunDisc Transparency keypoints must be ordered")
			prevTime = kp.Time
			if kp.Value == 1 then
				cutoutCount += 1
			end
		end
		assertTrue(cutoutCount >= 4, "SunDisc should carve transparent horizontal sunset slices")

		local sunsetLayer = findDescendantByName(loader.ScreenGui, "SunsetLayer")
		local waterColumn = findDescendantByName(loader.ScreenGui, "WaterReflectionColumn")
		local groundBase = findDescendantByName(loader.ScreenGui, "GroundBase")
		local firstShimmer = findDescendantByName(loader.ScreenGui, "WaterShimmer_1")
		assertTrue(waterColumn ~= nil and sunsetLayer ~= nil, "WaterReflectionColumn should exist alongside SunsetLayer")
		assertEqual(waterColumn.Size.X.Scale, sunsetLayer.Size.X.Scale, "WaterReflectionColumn should share SunsetLayer width scale")
		assertEqual(waterColumn.Size.Y.Scale, sunsetLayer.Size.Y.Scale, "WaterReflectionColumn should share SunsetLayer aspect scale")
		assertTrue(waterColumn.ZIndex > groundBase.ZIndex, "WaterReflectionColumn should render above GroundBase veil")
		assertEqual(firstShimmer.Parent, waterColumn, "WaterShimmer ribbons should parent to WaterReflectionColumn")

		local glitchA = findDescendantByName(loader.ScreenGui, "TrackingGlitchA")
		local glitchHead = findDescendantByName(loader.ScreenGui, "TrackingHeadSwitch")

		pumpFrames(6, 0.05) -- 0.70s: inside initial 0.65s..0.79s VHS glitch burst
		assertTrue(glitchA.Visible, "TrackingGlitchA should be visible during VHS glitch burst")
		assertTrue(glitchHead.Visible, "TrackingHeadSwitch should be visible during VHS glitch burst")
		assertTrue(cyanImage.ImageTransparency < 1, "ChromaticCyan should split visibly during VHS glitch burst")
		assertTrue(sunGradient.Offset.Y ~= 0, "SunDisc UIGradient Offset should drift smoothly")
		assertEqual(waterColumn.Position.X.Offset, sunsetLayer.Position.X.Offset, "WaterReflectionColumn should sync X glitch slip with SunsetLayer")

		pumpFrames(3, 0.05) -- 0.85s: cleanly past 0.79s burst end
		assertFalse(glitchA.Visible, "TrackingGlitchA should hide after VHS glitch burst")
		assertFalse(glitchHead.Visible, "TrackingHeadSwitch should hide after VHS glitch burst")
		assertEqual(cyanImage.ImageTransparency, 1, "ChromaticCyan should reset to transparent after glitch burst")
		assertEqual(waterColumn.Position.X.Offset, 0, "WaterReflectionColumn should reset X slip after VHS glitch burst")
		loader:Destroy()

		local customLoader = libLoader:ShowLoader({
			Logo = "rbxassetid://123456789",
			MinDuration = 0.5,
		})
		local customBrandImage = findDescendantByName(customLoader.ScreenGui, "BrandLogoImage")
		assertEqual(customBrandImage.Image, "rbxassetid://123456789", "Custom Logo override should apply directly")
		libLoader:Unload()
	end)

	test("waits for separate worker thread to finish before completing and reveals hidden window", function()
		local originalSpawn = env.task.spawn
		env.task.spawn = function(fnOrThread, ...)
			if type(fnOrThread) == "thread" then
				local ok, err = coroutine.resume(fnOrThread, ...)
				if not ok then
					error(err, 0)
				end
				return fnOrThread
			end
			local co = coroutine.create(fnOrThread)
			local ok, err = coroutine.resume(co, ...)
			if not ok then
				error(err, 0)
			end
			return co
		end

		local libSync = loadDevoidBundle(env)
		local win = libSync:CreateWindow({
			Title = "devoid",
			AutoShow = false,
			FlipAnimation = false,
		})
		assertFalse(win.IsOpen, "Window with AutoShow = false should begin hidden")

		local workerThread: thread? = nil
		local onCompleteCalled = false
		local loader = libSync:CreateLoader({
			MinDuration = 1.0,
			HoldCompleteDuration = 0.2,
			ExitDuration = 0,
			Task = function(handle)
				handle:Step(0.30, "Installing oth hooks...")
				workerThread = coroutine.running()
				coroutine.yield()
				handle:Step(0.95, "Finalizing modules...")
			end,
			OnComplete = function()
				onCompleteCalled = true
			end,
		})

		-- Pump well past MinDuration while worker thread is still yielded.
		pumpFrames(20, 0.1)
		local percentLabel = findDescendantByName(loader.ScreenGui, "PercentLabel")
		local titleLabel = findDescendantByName(loader.ScreenGui, "TitleLabel")
		local pctNumeric = tonumber(string.match(percentLabel.Text, "^(%d+)%%$")) or 0
		assertTrue(loader.IsActive, "Loader must remain active while worker thread is unfinished")
		assertFalse(onCompleteCalled, "OnComplete must not fire before worker thread finishes")
		assertFalse(win.IsOpen, "Main window must stay hidden while worker thread is unfinished")
		assertTrue(pctNumeric <= 96, "Progress must stay capped at <= 96% while worker thread runs")

		-- Resume worker thread so hooking/loading finishes.
		assertTrue(workerThread ~= nil, "Worker coroutine should have been captured")
		local okResume, resumeErr = coroutine.resume(workerThread :: thread)
		assertTrue(okResume, "Worker coroutine resume should succeed: " .. tostring(resumeErr))

		-- Loader should enter INITIALIZATION COMPLETE and hold before revealing window.
		assertEqual(titleLabel.Text, "INITIALIZATION COMPLETE", "TitleLabel should switch to INITIALIZATION COMPLETE")
		assertEqual(percentLabel.Text, "100%", "PercentLabel should reach 100% upon completion")

		pumpFrames(4, 0.1)
		assertTrue(onCompleteCalled, "OnComplete should fire after HoldCompleteDuration")
		assertTrue(loader.IsCompleted, "LoaderHandle.IsCompleted should be true")
		assertFalse(loader.IsActive, "LoaderHandle.IsActive should be false after teardown")
		assertTrue(win.IsOpen, "Hidden window should automatically reveal upon loader completion")
		assertTrue(loader.ScreenGui.Destroyed, "Loader ScreenGui should be destroyed after exit")

		env.task.spawn = originalSpawn
		libSync:Unload()
	end)

	test("enforces MinDuration barrier when worker finishes immediately and supports multiple AttachTask + Wait", function()
		local originalSpawn = env.task.spawn
		env.task.spawn = function(fnOrThread, ...)
			if type(fnOrThread) == "thread" then
				local ok, err = coroutine.resume(fnOrThread, ...)
				if not ok then
					error(err, 0)
				end
				return fnOrThread
			end
			local co = coroutine.create(fnOrThread)
			local ok, err = coroutine.resume(co, ...)
			if not ok then
				error(err, 0)
			end
			return co
		end

		local libMin = loadDevoidBundle(env)
		local completed = false
		local loader = libMin:CreateLoader({
			MinDuration = 1.0,
			HoldCompleteDuration = 0,
			ExitDuration = 0,
			Task = function(handle)
				handle:SetProgress(1, "Instant worker done")
			end,
			OnComplete = function()
				completed = true
			end,
		})

		pumpFrames(5, 0.1) -- 0.5s < 1.0s
		assertFalse(completed, "Loader must honor MinDuration even when worker completes immediately")
		pumpFrames(6, 0.1) -- 1.1s >= 1.0s
		assertTrue(completed, "Loader should complete once MinDuration is met")

		-- Verify multiple AttachTask barrier + Wait() wakeup
		local secondLoader = libMin:CreateLoader({
			MinDuration = 0.2,
			HoldCompleteDuration = 0,
			ExitDuration = 0,
		})
		local threadA: thread? = nil
		local threadB: thread? = nil
		secondLoader:AttachTask(function()
			threadA = coroutine.running()
			coroutine.yield()
		end)
		secondLoader:AttachTask(function()
			threadB = coroutine.running()
			coroutine.yield()
		end)

		local waitSucceeded: boolean? = nil
		local waiterCo = coroutine.create(function()
			local ok = secondLoader:Wait()
			waitSucceeded = ok
		end)
		coroutine.resume(waiterCo)

		pumpFrames(5, 0.1)
		coroutine.resume(threadA :: thread)
		assertTrue(secondLoader.IsActive, "Loader must wait until all attached tasks finish")
		assertNil(waitSucceeded, "Wait() must remain yielded until last attached task completes")

		coroutine.resume(threadB :: thread)
		assertTrue(secondLoader.IsCompleted, "Loader should complete after final attached task finishes")
		assertEqual(waitSucceeded, true, "Wait() should resume with true on completion")

		env.task.spawn = originalSpawn
		libMin:Unload()
	end)

	test("handles worker faults cleanly and Library:Unload tears down an active loader", function()
		local libErr = loadDevoidBundle(env)
		local capturedErr: string? = nil
		local loader = libErr:CreateLoader({
			MinDuration = 1.0,
			Task = function()
				error("hook signature mismatch")
			end,
			OnError = function(msg)
				capturedErr = msg
			end,
		})

		assertTrue(loader.IsFailed, "LoaderHandle.IsFailed should be true after Task error")
		assertFalse(loader.IsActive, "LoaderHandle.IsActive should be false on fault")
		assertTrue(capturedErr ~= nil and string.find(capturedErr :: string, "hook signature mismatch", 1, true) ~= nil, "OnError should receive fault message")

		local titleLabel = findDescendantByName(loader.ScreenGui, "TitleLabel")
		local dismissBtn = findDescendantByName(loader.ScreenGui, "DismissButton")
		assertEqual(titleLabel.Text, "INITIALIZATION FAULT", "TitleLabel should indicate fault on error")
		assertTrue(dismissBtn.Visible, "Dismiss button should become visible on error")

		libErr:Unload()
		assertTrue(loader.ScreenGui.Destroyed, "Library:Unload should destroy an active loader ScreenGui")
	end)

	test("supports custom loading text and runtime SetTitle", function()
		local libText = loadDevoidBundle(env)
		local loader = libText:CreateLoader({
			Title = "Booting Hub",
			InitialStatus = "Mounting hooks",
			StatusPrefix = "> ",
			ShowCursor = false,
			CompleteTitle = "Hub Ready",
			CompleteStatus = "Opening menu",
			MinDuration = 0,
			HoldCompleteDuration = 0,
			ExitDuration = 0,
		})

		local titleLabel = findDescendantByName(loader.ScreenGui, "TitleLabel")
		local statusLabel = findDescendantByName(loader.ScreenGui, "StatusLabel")

		assertEqual(titleLabel.Text, "BOOTING HUB", "Custom Title should apply in uppercase")
		assertEqual(statusLabel.Text, "> MOUNTING HOOKS", "InitialStatus and StatusPrefix should apply")

		loader:SetTitle("Loading Modules")
		assertEqual(titleLabel.Text, "LOADING MODULES", "SetTitle should update TitleLabel dynamically")

		loader:Finish()
		assertEqual(titleLabel.Text, "HUB READY", "Custom CompleteTitle should apply on finish")
		assertEqual(statusLabel.Text, "> OPENING MENU", "Custom CompleteStatus should apply on finish")
		libText:Unload()
	end)

	test("supports LoaderConfig typography overrides (TextScale, sizes, Font, TitleFont)", function()
		local libTypoLoader = loadDevoidBundle(env)
		local customFont = env.Font.fromEnum(env.Enum.Font.RobotoMono)
		local customTitleFont = env.Enum.Font.BuilderSansBold
		local loader = libTypoLoader:CreateLoader({
			Title = "Typography Loader",
			TextScale = 1.25,
			TitleTextSize = 20,
			StatusTextSize = 16,
			Font = customFont,
			TitleFont = customTitleFont,
			MinDuration = 0,
			HoldCompleteDuration = 0,
			ExitDuration = 0,
		})

		local headerRow = findDescendantByName(loader.ScreenGui, "HeaderRow")
		local statusRow = findDescendantByName(loader.ScreenGui, "StatusRow")
		local titleLabel = findDescendantByName(loader.ScreenGui, "TitleLabel")
		local statusLabel = findDescendantByName(loader.ScreenGui, "StatusLabel")

		assertEqual(titleLabel.TextSize, 25, "Loader TitleTextSize 20 * 1.25 should scale to 25")
		assertEqual(statusLabel.TextSize, 20, "Loader StatusTextSize 16 * 1.25 should scale to 20")
		assertEqual(titleLabel.Font, customTitleFont, "Loader TitleFont Enum.Font should apply")
		assertEqual(statusLabel.FontFace, customFont, "Loader Font userdata should apply to StatusLabel")
		assertEqual(headerRow.Size.Y.Offset, 33, "Loader HeaderRow should expand to 25 + 8 = 33px")
		assertEqual(statusRow.Size.Y.Offset, 28, "Loader StatusRow should expand to 20 + 8 = 28px")

		loader:Finish()
		libTypoLoader:Unload()
	end)

	test("enforces P0/P1 robustness fixes (Input SetValue, Dropdown Default/no-op, KeyPicker sync, search SetText, HUD lowercase, ThemeManager path, Unload re-init, Loader fault idle)", function()
		local libRobust = loadDevoidBundle(env)
		local winRobust = libRobust:CreateWindow({
			Title = "Robustness",
			AutoShow = true,
			FlipAnimation = false,
			Lowercase = false,
		})
		local tabRobust = winRobust:AddTab("Core", "main")
		local grpRobust = tabRobust:AddLeftGroupbox("Checks")

		-- 1. Input:SetValue with Finished = false must fire Callback/Changed exactly once
		local liveFireCount = 0
		local liveInput = grpRobust:AddInput("RobustInput", {
			Text = "Original Input",
			Default = "start",
			Callback = function()
				liveFireCount += 1
			end,
		})
		liveInput:SetValue("next")
		assertEqual(liveFireCount, 1, "Input:SetValue with Finished = false must fire Callback exactly once")

		-- 2. Multi-select Dropdown.Default must not alias Dropdown.Value when SetValues prunes
		local multiDrop = grpRobust:AddDropdown("RobustMulti", {
			Text = "Multi",
			Values = { "Alpha", "Beta", "Gamma" },
			Default = { "Alpha", "Gamma" },
			Multi = true,
		})
		multiDrop:SetValues({ "Alpha", "Beta" })
		assertTrue(multiDrop.Default["Gamma"] == true, "Pruning Dropdown.Values must not mutate Dropdown.Default")

		-- 3. Single-select Dropdown:SetValue no-op guard
		local singleDropCalls = 0
		local singleDrop = grpRobust:AddDropdown("RobustSingle", {
			Text = "Single",
			Values = { "One", "Two" },
			Default = "One",
			Callback = function()
				singleDropCalls += 1
			end,
		})
		singleDrop:SetValue("One")
		assertEqual(singleDropCalls, 0, "Single-select Dropdown:SetValue with unchanged value must be a no-op")

		-- 4. KeyPicker:SetValue({ key, mode }) notifies dependents once with updated key+mode
		local depNotifyCount = 0
		local kpLabel = grpRobust:AddLabel("Bind Label")
		local kp = kpLabel:AddKeyPicker("RobustKey", { Default = "E", Mode = "Toggle" })
		local kpDep = grpRobust:AddDependencyBox()
		kpDep:SetupDependencies({ { kp, true } })
		local origUpdate = kpDep.Update
		kpDep.Update = function(self)
			depNotifyCount += 1
			return origUpdate(self)
		end
		kp:SetValue({ "F", "Hold" })
		assertEqual(kp.Value, "F", "KeyPicker value should update to F")
		assertEqual(kp.Mode, "Hold", "KeyPicker mode should update to Hold")
		assertEqual(depNotifyCount, 1, "KeyPicker:SetValue({ key, mode }) must notify dependents once")

		-- 5. SetText() updates global search index immediately
		local searchToggle = grpRobust:AddToggle("SearchRenameToggle", { Text = "OldName", Default = false })
		searchToggle:SetText("QuantumAim")
		winRobust:SetSearchText("quantum")
		assertTrue(searchToggle.Container.Visible, "Renamed widget must match updated search query")
		winRobust:ClearSearch()

		-- 6. HUD inherits WindowConfig.Lowercase = false
		libRobust:SetWatermark("MixedWatermark")
		local wmLabel = findDescendantByName(libRobust.WatermarkFrame, "WatermarkLabel")
		assertEqual(wmLabel.Text, "MixedWatermark", "Watermark should inherit WindowConfig.Lowercase = false")

		-- 7. ThemeManager sanitizes '..' path traversal
		libRobust.ThemeManager:SetFolder("../escape/Themes")
		assertEqual(libRobust.ThemeManager.Folder, "escape/Themes", "ThemeManager:SetFolder must strip '..' traversal")

		-- 8. Unload followed by fresh CreateWindow re-initializes cleanly
		libRobust:Unload()
		local winReinit = libRobust:CreateWindow({ Title = "Reinit", AutoShow = true, FlipAnimation = false })
		assertTrue(winReinit.MainFrame.Parent ~= nil and winReinit.IsOpen, "Library:CreateWindow after Unload should re-initialize cleanly")

		-- 9. Loader stops mutating atmospheric frames on RenderStepped after Fail()
		local faultLoader = libRobust:CreateLoader({
			MinDuration = 1.0,
			Task = function()
				error("simulated fault")
			end,
		})
		local eqBar1 = findDescendantByName(faultLoader.ScreenGui, "EqBar_1")
		local eqSizeBefore = eqBar1.Size.Y.Offset
		pumpFrames(5, 0.05)
		assertEqual(eqBar1.Size.Y.Offset, eqSizeBefore, "Loader must idle RenderStepped atmospheric mutations after Fail()")

		libRobust:Unload()
	end)

	test("renders KeybindList HeaderTitle with TextSecondary color (matches watermark)", function()
		local lib = loadDevoidBundle(env)
		local win = lib:CreateWindow({ Title = "HeaderColorTest", AutoShow = true, FlipAnimation = false })
		local grp = win:AddTab("Main"):AddLeftGroupbox("Binds")
		local tg = grp:AddToggle("HeaderColorToggle", { Text = "Active Bind", Default = false })
		local picker = tg:AddKeyPicker("HeaderColorKb", { Default = "F", Mode = "Toggle", SyncToggleState = true })

		local title = findDescendantByName(lib.KeybindFrame, "HeaderTitle")
		assertTrue(title ~= nil, "Expected HeaderTitle in KeybindList")
		assertEqual(title.TextColor3, lib.Theme.Current.TextSecondary, "HeaderTitle should use TextSecondary")

		tg:SetValue(true)
		assertEqual(title.TextColor3, lib.Theme.Current.TextSecondary, "HeaderTitle color must remain unchanged when bind becomes active")
		tg:SetValue(false)
		assertEqual(title.TextColor3, lib.Theme.Current.TextSecondary, "HeaderTitle color must remain unchanged when bind becomes inactive")

		picker:SetValue({ "None", "Toggle" })
		assertEqual(title.TextColor3, lib.Theme.Current.TextSecondary, "HeaderTitle color must remain unchanged when list is empty")

		local updatedSecondary = env.Color3.fromRGB(200, 204, 215)
		lib:SetThemeToken("TextSecondary", updatedSecondary)
		assertEqual(title.TextColor3, updatedSecondary, "HeaderTitle should follow TextSecondary theme token updates")

		lib:Unload()
	end)

	test("dynamically expands KeybindList width by default and supports AutoWidth/MaxWidth/Width customization", function()
		local lib = loadDevoidBundle(env)
		local win = lib:CreateWindow({ Title = "AutoWidthTest", AutoShow = true, FlipAnimation = false })
		local grp = win:AddTab("Main"):AddLeftGroupbox("Binds")
		local shortToggle = grp:AddToggle("ShortToggle", { Text = "ESP", Default = false })
		shortToggle:AddKeyPicker("ShortKb", { Text = "ESP", Default = "E", Mode = "Toggle", SyncToggleState = true })

		local kbFrame = lib.KeybindFrame
		local headerTitle = findDescendantByName(kbFrame, "HeaderTitle")
		local emptyLabel = findDescendantByName(kbFrame, "EmptyState")
		local shortRow = findDescendantByName(kbFrame, "KeyRow_ShortKb")
		local shortName = findDescendantByName(shortRow, "NameLabel")
		assertTrue(headerTitle ~= nil and emptyLabel ~= nil and shortName ~= nil, "Expected KeybindList labels")

		-- Default AutoWidth = true keeps short content at the 210px baseline with no truncation
		assertEqual(kbFrame.Size.X.Offset, 210, "Default KeybindList width should start at 210px")
		assertEqual(shortName.TextTruncate, env.Enum.TextTruncate.None, "Short keybind name should not truncate under AutoWidth")
		assertEqual(headerTitle.TextTruncate, env.Enum.TextTruncate.None, "HeaderTitle should not truncate under AutoWidth")
		assertEqual(emptyLabel.TextTruncate, env.Enum.TextTruncate.None, "EmptyState should not truncate under AutoWidth")

		-- Very long keybind label expands the panel width and keeps TextTruncate = None
		local longText = "Extremely Long Tactical Ballistics Prediction Override Toggle"
		local longToggle = grp:AddToggle("LongToggle", { Text = longText, Default = true })
		local longPicker = longToggle:AddKeyPicker("LongKb", { Text = longText, Default = "LeftShift", Mode = "Toggle", SyncToggleState = true })
		local longRow = findDescendantByName(kbFrame, "KeyRow_LongKb")
		local longName = findDescendantByName(longRow, "NameLabel")
		local expandedWidth = kbFrame.Size.X.Offset
		assertTrue(expandedWidth > 210, "Long keybind label should expand KeybindList beyond 210px")
		assertEqual(longName.TextTruncate, env.Enum.TextTruncate.None, "Long keybind label must not truncate with ellipsis under default AutoWidth")
		assertEqual(shortName.TextTruncate, env.Enum.TextTruncate.None, "Sibling rows should also remain untruncated")

		-- Unbinding the long entry shrinks KeybindList back down to baseline
		longPicker:SetValue({ "None", "Toggle" })
		assertEqual(kbFrame.Size.X.Offset, 210, "Removing the long keybind should shrink KeybindList back to 210px")

		-- Re-bind near right viewport edge clamps Position so expanded panel remains on screen
		local screenGui = win.MainFrame.Parent
		screenGui.AbsoluteSize = env.Vector2.new(800, 600)
		kbFrame.Position = env.UDim2.fromOffset(700, 200)
		longPicker:SetValue({ "LeftShift", "Toggle" })
		local expandedRight = kbFrame.Position.X.Offset + kbFrame.Size.X.Offset
		assertTrue(expandedRight <= 800 - 8, "Dynamic expansion near viewport edge should clamp panel inside viewport")
		screenGui.AbsoluteSize = env.Vector2.new(1920, 1080)

		-- MaxWidth caps expansion and switches only overflowing text to AtEnd
		lib:SetKeybindListConfig({ MaxWidth = 280 })
		assertEqual(kbFrame.Size.X.Offset, 280, "MaxWidth should cap KeybindList expansion")
		assertEqual(longName.TextTruncate, env.Enum.TextTruncate.AtEnd, "Capped row label should truncate with AtEnd")
		assertEqual(headerTitle.TextTruncate, env.Enum.TextTruncate.None, "Short header should remain untruncated under MaxWidth")

		-- Clearing MaxWidth with 0 restores full expansion and ignores stale TextBounds
		longName.TextBounds = { X = 120, Y = 12 }
		lib:SetKeybindListConfig({ MaxWidth = 0 })
		assertEqual(kbFrame.Size.X.Offset, expandedWidth, "MaxWidth = 0 should restore full dynamic width ignoring stale TextBounds")
		assertEqual(longName.TextTruncate, env.Enum.TextTruncate.None, "Cleared MaxWidth should restore TextTruncate.None")

		-- AutoWidth = false enforces fixed Width and enables AtEnd truncation
		lib:SetKeybindListConfig({ AutoWidth = false, Width = 220 })
		assertEqual(kbFrame.Size.X.Offset, 220, "AutoWidth = false should lock KeybindList to Width")
		assertEqual(longName.TextTruncate, env.Enum.TextTruncate.AtEnd, "Fixed width mode should truncate row labels")
		assertEqual(headerTitle.TextTruncate, env.Enum.TextTruncate.AtEnd, "Fixed width mode should truncate HeaderTitle")
		assertEqual(emptyLabel.TextTruncate, env.Enum.TextTruncate.AtEnd, "Fixed width mode should truncate EmptyState")

		-- Re-enabling AutoWidth with Width = 260 uses 260 as floor and still expands for long text
		lib:SetKeybindListConfig({ AutoWidth = true, Width = 260 })
		assertEqual(kbFrame.Size.X.Offset, expandedWidth, "AutoWidth = true should expand past Width floor for long labels")
		longPicker:SetValue({ "None", "Toggle" })
		assertEqual(kbFrame.Size.X.Offset, 260, "AutoWidth = true should hold Width floor when content is shorter")

		-- Long header title and larger HeaderTextSize expand the panel dynamically
		lib:SetKeybindListConfig({ Title = "Active Keybind Overrides Status Dashboard", HeaderTextSize = 14 })
		assertTrue(kbFrame.Size.X.Offset > 260, "Long header title should expand KeybindList under AutoWidth")
		assertEqual(headerTitle.TextTruncate, env.Enum.TextTruncate.None, "Expanded header title must not truncate")

		-- Width = 0 resets base floor back to 210px when content is short
		lib:SetKeybindListConfig({ Title = "keys", HeaderTextSize = 10, Width = 0 })
		assertEqual(kbFrame.Size.X.Offset, 210, "Width = 0 should reset base width floor to 210px")

		lib:Unload()
	end)

	test("preserves actual player name casing by default and supports PreserveValueCase customization", function()
		local function findDescendant(root: any, predicate: (any) -> boolean): any
			if root == nil then
				return nil
			end
			for _, child in root:GetDescendants() do
				if predicate(child) then
					return child
				end
			end
			return nil
		end

		local function findValueLabel(dropObj: any): any
			return findDescendant(dropObj.Container, function(inst)
				return inst.ClassName == "TextLabel" and inst.Parent ~= dropObj.Container and inst.Name ~= "DropdownChevron"
			end)
		end

		local function getOptionTexts(overlayLayer: any): { [string]: boolean }
			local texts: { [string]: boolean } = {}
			local scroll = findDescendant(overlayLayer, function(inst) return inst.ClassName == "ScrollingFrame" and not inst.Destroyed end)
			if scroll ~= nil then
				for _, child in scroll:GetDescendants() do
					if child.ClassName == "TextButton" and child.Visible then
						texts[child.Text] = true
					end
				end
			end
			return texts
		end

		local lib = loadDevoidBundle(env)
		local win = lib:CreateWindow({ Title = "CaseTest", AutoShow = true, FlipAnimation = false })
		local grp = win:AddTab("Main"):AddLeftGroupbox("Targets")
		local overlayLayer = findDescendantByName(win.MainFrame.Parent, "OverlayLayer")

		-- 1. Default SpecialType = "Player" preserves exact casing even when Window.Lowercase = true
		local defaultPlayer = grp:AddDropdown("DefaultPlayerCase", {
			Text = "Target",
			Values = {},
			SpecialType = "Player",
			ExcludeLocalPlayer = true,
			Default = "AlphaPlayer",
		})
		assertEqual(findValueLabel(defaultPlayer).Text, "AlphaPlayer", "Single player summary should preserve case by default")
		local defaultTrigger = findDescendant(defaultPlayer.Container, function(inst) return inst.ClassName == "TextButton" end)
		defaultTrigger.MouseButton1Click:Fire()
		local defaultTexts = getOptionTexts(overlayLayer)
		assertTrue(defaultTexts["AlphaPlayer"] == true and defaultTexts["ZetaPlayer"] == true, "Player dropdown options should preserve case by default")
		defaultTrigger.MouseButton1Click:Fire()

		-- 2. Multi-select player dropdown also preserves case in summary and rows
		local multiPlayer = grp:AddDropdown("MultiPlayerCase", {
			Text = "Targets",
			Values = {},
			SpecialType = "Player",
			ExcludeLocalPlayer = true,
			Multi = true,
			Default = { "AlphaPlayer", "ZetaPlayer" },
		})
		local multiValueLabel = findValueLabel(multiPlayer)
		assertEqual(multiValueLabel.Text, "AlphaPlayer, ZetaPlayer", "Multi player summary should preserve case by default")

		-- 3. PreserveValueCase = false opts Player dropdown back into Common.formatText (lowercase)
		local lowerPlayer = grp:AddDropdown("LowerPlayerCase", {
			Text = "Lower Target",
			Values = {},
			SpecialType = "Player",
			ExcludeLocalPlayer = true,
			PreserveValueCase = false,
			Default = "AlphaPlayer",
		})
		assertEqual(findValueLabel(lowerPlayer).Text, "alphaplayer", "PreserveValueCase = false should lowercase single summary")
		local lowerTrigger = findDescendant(lowerPlayer.Container, function(inst) return inst.ClassName == "TextButton" end)
		lowerTrigger.MouseButton1Click:Fire()
		local lowerTexts = getOptionTexts(overlayLayer)
		assertTrue(lowerTexts["alphaplayer"] == true and lowerTexts["zetaplayer"] == true, "PreserveValueCase = false should lowercase player options")
		lowerTrigger.MouseButton1Click:Fire()

		-- 4. Non-Player dropdown keeps lowercase default and supports PreserveValueCase = true opt-in
		local regularLower = grp:AddDropdown("RegularLowerCase", {
			Text = "Mode",
			Values = { "HeadShot", "BodyShot" },
			Default = "HeadShot",
		})
		assertEqual(findValueLabel(regularLower).Text, "headshot", "Non-Player dropdown should keep lowercase default")

		local regularPreserved = grp:AddDropdown("RegularPreservedCase", {
			Text = "Mode Exact",
			Values = { "HeadShot", "BodyShot" },
			Default = "HeadShot",
			PreserveValueCase = true,
		})
		assertEqual(findValueLabel(regularPreserved).Text, "HeadShot", "PreserveValueCase = true should preserve non-Player dropdown values")

		-- 5. Case-insensitive filtering still matches preserved-case player names
		local filterPlayer = grp:AddDropdown("FilterPlayerCase", {
			Text = "Search Target",
			Values = {},
			SpecialType = "Player",
			ExcludeLocalPlayer = true,
			Searchable = true,
		})
		local filterTrigger = findDescendant(filterPlayer.Container, function(inst) return inst.ClassName == "TextButton" end)
		filterTrigger.MouseButton1Click:Fire()
		local searchBox = findDescendant(overlayLayer, function(inst) return inst.ClassName == "TextBox" end)
		searchBox.Text = "alpha"
		local filteredTexts = getOptionTexts(overlayLayer)
		assertTrue(filteredTexts["AlphaPlayer"] == true, "Case-insensitive filter should match preserved-case AlphaPlayer")
		assertNil(filteredTexts["ZetaPlayer"], "Non-matching player should remain filtered out")

		lib:Unload()
	end)

	test("assigns strictly increasing LayoutOrder to KeybindList rows in registration order", function()
		local lib = loadDevoidBundle(env)
		local win = lib:CreateWindow({ Title = "KeybindOrderTest", AutoShow = true, FlipAnimation = false })
		local grp = win:AddTab("Main"):AddLeftGroupbox("Binds")

		grp:AddToggle("FirstT", { Text = "First", Default = false }):AddKeyPicker("OrderFirst", { Default = "Q", Mode = "Toggle", SyncToggleState = true })
		grp:AddToggle("HiddenT", { Text = "Hidden", Default = false }):AddKeyPicker("OrderHidden", { Default = "W", Mode = "Toggle", NoUI = true })
		grp:AddToggle("SecondT", { Text = "Second", Default = false }):AddKeyPicker("OrderSecond", { Default = "E", Mode = "Toggle", SyncToggleState = true })
		grp:AddToggle("ThirdT", { Text = "Third", Default = false }):AddKeyPicker("OrderThird", { Default = "R", Mode = "Toggle", SyncToggleState = true })

		local emptyLabel = findDescendantByName(lib.KeybindFrame, "EmptyState")
		local row1 = findDescendantByName(lib.KeybindFrame, "KeyRow_OrderFirst")
		local row2 = findDescendantByName(lib.KeybindFrame, "KeyRow_OrderSecond")
		local row3 = findDescendantByName(lib.KeybindFrame, "KeyRow_OrderThird")
		assertEqual(emptyLabel.LayoutOrder, 0, "EmptyState should remain at LayoutOrder 0")
		assertEqual(row1.LayoutOrder, 1, "First registered keybind row should have LayoutOrder 1")
		assertEqual(row2.LayoutOrder, 2, "Second visible keybind row should have LayoutOrder 2 without gaps from NoUI")
		assertEqual(row3.LayoutOrder, 3, "Third visible keybind row should have LayoutOrder 3")

		lib:Unload()

		-- Re-initialization resets monotonic counter back to 1
		local lib2 = loadDevoidBundle(env)
		local win2 = lib2:CreateWindow({ Title = "KeybindOrderReset", AutoShow = true, FlipAnimation = false })
		local grp2 = win2:AddTab("Main"):AddLeftGroupbox("Binds")
		grp2:AddToggle("ResetT", { Text = "Reset", Default = false }):AddKeyPicker("OrderAfterReset", { Default = "F", Mode = "Toggle", SyncToggleState = true })
		local resetRow = findDescendantByName(lib2.KeybindFrame, "KeyRow_OrderAfterReset")
		assertEqual(resetRow.LayoutOrder, 1, "Hud.reset should reset keybind LayoutOrder counter to 1")
		lib2:Unload()
	end)

	test("supports generic SaveManager custom data hooks with backwards compatibility", function()
		local lib = loadDevoidBundle(env)
		local saveManager = lib.SaveManager
		saveManager:SetFolder("DevoidCustomHookTest")
		saveManager:SetSubFolder("settings")

		local panelPos = { xs = 0, xo = 120, ys = 0, yo = 88 }
		local enabledFlag = false
		local zeroCount = 0
		local emptyText = ""
		local omittedValue: any = nil
		local missingInFileCalled = false
		local receivedPanel: any = nil
		local receivedFlag: any = nil
		local receivedZero: any = nil
		local receivedText: any = nil

		saveManager:RegisterCustomData("hudPanel", function()
			return panelPos
		end, function(val)
			receivedPanel = val
		end)
		saveManager:RegisterCustomData("falseFlag", function()
			return enabledFlag
		end, function(val)
			receivedFlag = val
		end)
		saveManager:RegisterCustomData("zeroCount", function()
			return zeroCount
		end, function(val)
			receivedZero = val
		end)
		saveManager:RegisterCustomData("emptyText", function()
			return emptyText
		end, function(val)
			receivedText = val
		end)
		saveManager:RegisterCustomData("omittedKey", function()
			return omittedValue
		end, function()
			missingInFileCalled = true
		end)

		local saveOk, savedName = saveManager:Save("custom_cfg")
		assertTrue(saveOk, tostring(savedName))

		local rawJson = virtualFiles[saveManager:GetConfigPath("custom_cfg")]
		assertTrue(rawJson ~= nil, "Expected saved JSON file")
		local decoded = parseJson(rawJson)
		assertEqual(decoded.version, 1, "Schema version must stay 1")
		assertTrue(type(decoded.custom) == "table", "Expected custom table in saved payload")
		assertNil(decoded.custom.omittedKey, "Getter returning nil must omit key from payload.custom")
		assertEqual(decoded.custom.falseFlag, false, "Boolean false must be persisted")
		assertEqual(decoded.custom.zeroCount, 0, "Number 0 must be persisted")
		assertEqual(decoded.custom.emptyText, "", "Empty string must be persisted")
		assertEqual(decoded.custom.hudPanel.xo, 120, "Custom table field xo mismatch")

		-- Inject an unknown custom key to confirm Load ignores keys without handlers.
		decoded.custom.unregisteredKey = { foo = "bar" }
		virtualFiles[saveManager:GetConfigPath("custom_cfg")] = encodeJsonValue(decoded)

		local loadOk, loadErr = saveManager:Load("custom_cfg")
		assertTrue(loadOk, tostring(loadErr))
		assertEqual(receivedPanel.xo, 120, "hudPanel setter received wrong xo")
		assertEqual(receivedPanel.yo, 88, "hudPanel setter received wrong yo")
		assertEqual(receivedFlag, false, "falseFlag setter must receive false")
		assertEqual(receivedZero, 0, "zeroCount setter must receive 0")
		assertEqual(receivedText, "", "emptyText setter must receive empty string")
		assertFalse(missingInFileCalled, "Setter must not be called for keys missing from file")

		-- Verify legacy JSON without payload.custom loads cleanly.
		local legacyPath = saveManager:GetConfigPath("legacy_cfg")
		virtualFiles[legacyPath] = encodeJsonValue({ version = 1, objects = {} })
		local legacyOk, legacyErr = saveManager:Load("legacy_cfg")
		assertTrue(legacyOk, tostring(legacyErr))

		-- Verify empty/all-nil custom data omits payload.custom completely.
		saveManager:UnregisterCustomData("hudPanel")
		saveManager:UnregisterCustomData("falseFlag")
		saveManager:UnregisterCustomData("zeroCount")
		saveManager:UnregisterCustomData("emptyText")
		local emptySaveOk, emptySaveErr = saveManager:Save("all_nil_cfg")
		assertTrue(emptySaveOk, tostring(emptySaveErr))
		local allNilDecoded = parseJson(virtualFiles[saveManager:GetConfigPath("all_nil_cfg")])
		assertNil(allNilDecoded.custom, "payload.custom must be omitted when all getters return nil")

		-- Unregister cleanup and keep registered keys intact across Library:Unload().
		saveManager:RegisterCustomData("persistsAcrossUnload", function()
			return 42
		end, function() end)
		-- Invalid registration args must fail explicitly instead of silently dropping data.
		local badKeyOk = pcall(function()
			saveManager:RegisterCustomData("", function() return 1 end, function() end)
		end)
		assertFalse(badKeyOk, "RegisterCustomData must reject empty string key")
		local badGetterOk = pcall(function()
			saveManager:RegisterCustomData("bad", nil :: any, function() end)
		end)
		assertFalse(badGetterOk, "RegisterCustomData must reject non-function getter")
		local badSetterOk = pcall(function()
			saveManager:RegisterCustomData("bad", function() return 1 end, nil :: any)
		end)
		assertFalse(badSetterOk, "RegisterCustomData must reject non-function setter")

		-- Re-entrant unregister inside an earlier getter must not crash Save.
		saveManager:RegisterCustomData("aaaMutator", function()
			saveManager:UnregisterCustomData("zzzTarget")
			return "ok"
		end, function() end)
		saveManager:RegisterCustomData("zzzTarget", function()
			error("Should not be called after unregister by aaaMutator")
		end, function() end)
		local reentrantOk, reentrantErr = saveManager:Save("reentrant_cfg")
		assertTrue(reentrantOk, tostring(reentrantErr))
		saveManager:UnregisterCustomData("aaaMutator")

		lib:Unload()
		assertTrue(saveManager.CustomData.persistsAcrossUnload ~= nil, "Library:Unload must not silently drop CustomData keys")
		saveManager:UnregisterCustomData("omittedKey")
		saveManager:UnregisterCustomData("persistsAcrossUnload")
	end)

	test("fires HUD OnPositionChanged once per real drag, ignores clicks and A->B->A, and clamps positions", function()
		local lib = loadDevoidBundle(env)
		local win = lib:CreateWindow({ Title = "HudDragTest", AutoShow = true, FlipAnimation = false })
		local screenGui = win.MainFrame.Parent
		screenGui.AbsoluteSize = { X = 1280, Y = 720 }

		local wmFrame = lib.WatermarkFrame
		local kbFrame = lib.KeybindFrame
		local kbHeader = findDescendantByName(kbFrame, "Header")
		wmFrame.AbsoluteSize = { X = 180, Y = 20 }
		kbFrame.AbsoluteSize = { X = 210, Y = 80 }
		wmFrame.AnchorPoint = { X = 0, Y = 0 }
		kbFrame.AnchorPoint = { X = 0, Y = 0 }

		local wmChanges = {}
		local kbChanges = {}

		lib:SetWatermarkConfig({
			Position = env.UDim2.fromOffset(5000, -400),
			OnPositionChanged = function(pos)
				table.insert(wmChanges, pos)
			end,
		})
		-- Clamped immediately to 1280-180-8=1092, 8 without firing OnPositionChanged.
		assertEqual(wmFrame.Position.X.Offset, 1092, "Watermark out-of-bounds X must clamp immediately")
		assertEqual(wmFrame.Position.Y.Offset, 8, "Watermark out-of-bounds Y must clamp immediately")
		assertEqual(#wmChanges, 0, "Programmatic Watermark Position must not fire OnPositionChanged")

		lib:SetKeybindListConfig({
			Position = env.UDim2.fromOffset(-500, 4000),
			OnPositionChanged = function(pos)
				table.insert(kbChanges, pos)
			end,
		})
		assertEqual(kbFrame.Position.X.Offset, 8, "KeybindList out-of-bounds X must clamp immediately")
		assertEqual(kbFrame.Position.Y.Offset, 632, "KeybindList out-of-bounds Y must clamp immediately")
		assertEqual(#kbChanges, 0, "Programmatic KeybindList Position must not fire OnPositionChanged")

		-- ClampFramePosition helper for custom external HUD panels.
		local customPanel = makeMockInstance("Frame")
		customPanel.AbsoluteSize = { X = 200, Y = 100 }
		customPanel.AnchorPoint = { X = 0, Y = 0 }
		local clampedCustom = lib:ClampFramePosition(customPanel, env.UDim2.fromOffset(1500, 900), 10)
		assertEqual(clampedCustom.X.Offset, 1070, "Library:ClampFramePosition X clamp mismatch")
		assertEqual(clampedCustom.Y.Offset, 610, "Library:ClampFramePosition Y clamp mismatch")

		-- Reset to safe interior coordinates for drag tests.
		lib:SetWatermarkConfig({ Position = env.UDim2.fromOffset(100, 100) })
		lib:SetKeybindListConfig({ Position = env.UDim2.fromOffset(100, 200) })

		local uis = serviceInstances.UserInputService
		local mb1 = env.Enum.UserInputType.MouseButton1
		local mouseMove = env.Enum.UserInputType.MouseMovement

		-- 1. Plain non-drag click on Watermark does NOT fire callback.
		wmFrame.InputBegan:Fire({ UserInputType = mb1, Position = { X = 110, Y = 110 } })
		uis.InputEnded:Fire({ UserInputType = mb1 }, false)
		assertEqual(#wmChanges, 0, "Non-drag click on Watermark must not fire OnPositionChanged")

		-- 2. A -> B -> A drag returns to startPosition and does NOT fire callback.
		wmFrame.InputBegan:Fire({ UserInputType = mb1, Position = { X = 110, Y = 110 } })
		uis.InputChanged:Fire({ UserInputType = mouseMove, Position = { X = 210, Y = 160 } })
		uis.InputChanged:Fire({ UserInputType = mouseMove, Position = { X = 110, Y = 110 } })
		uis.InputEnded:Fire({ UserInputType = mb1 }, false)
		assertEqual(#wmChanges, 0, "A->B->A drag returning to start position must not fire OnPositionChanged")

		-- 3. Real drag on Watermark fires exactly once on release, even if InputEnded repeats.
		wmFrame.InputBegan:Fire({ UserInputType = mb1, Position = { X = 110, Y = 110 } })
		uis.InputChanged:Fire({ UserInputType = mouseMove, Position = { X = 180, Y = 140 } })
		uis.InputChanged:Fire({ UserInputType = mouseMove, Position = { X = 260, Y = 170 } })
		assertEqual(#wmChanges, 0, "OnPositionChanged must not fire during drag moves")
		uis.InputEnded:Fire({ UserInputType = mb1 }, false)
		uis.InputEnded:Fire({ UserInputType = mb1 }, false)
		assertEqual(#wmChanges, 1, "Real Watermark drag must fire OnPositionChanged exactly once")
		assertEqual(wmChanges[1].X.Offset, 250, "Watermark final X offset mismatch")
		assertEqual(wmChanges[1].Y.Offset, 160, "Watermark final Y offset mismatch")

		-- 4. Real drag on KeybindList fires once; interrupted drag by Watermark also fires once.
		kbHeader.InputBegan:Fire({ UserInputType = mb1, Position = { X = 120, Y = 210 } })
		uis.InputChanged:Fire({ UserInputType = mouseMove, Position = { X = 220, Y = 260 } })
		-- Interrupt KeybindList drag by starting a Watermark drag.
		wmFrame.InputBegan:Fire({ UserInputType = mb1, Position = { X = 260, Y = 170 } })
		assertEqual(#kbChanges, 1, "Interrupted KeybindList drag must fire OnPositionChanged once")
		assertEqual(kbChanges[1].X.Offset, 200, "KeybindList interrupted X offset mismatch")
		assertEqual(kbChanges[1].Y.Offset, 250, "KeybindList interrupted Y offset mismatch")

		-- Mid-drag Library:Unload() must not fire stale drag-end callbacks.
		uis.InputChanged:Fire({ UserInputType = mouseMove, Position = { X = 400, Y = 300 } })
		lib:Unload()
		assertEqual(#wmChanges, 1, "Library:Unload mid-drag must not fire stale OnPositionChanged callback")
	end)

	test("clamps HUD Position against updated Width in the same configure call", function()
		local lib = loadDevoidBundle(env)
		local win = lib:CreateWindow({ Title = "HudOrderTest", AutoShow = true, FlipAnimation = false })
		local screenGui = win.MainFrame.Parent
		screenGui.AbsoluteSize = { X = 1280, Y = 720 }

		lib.WatermarkFrame.AbsoluteSize = { X = 100, Y = 20 }
		lib.WatermarkFrame.AnchorPoint = { X = 0, Y = 0 }
		lib:SetWatermarkConfig({
			Width = 320,
			Position = env.UDim2.fromOffset(1200, 50),
		})
		assertEqual(lib.WatermarkFrame.Position.X.Offset, 952, "Watermark must clamp against new Width (1280 - 320 - 8)")

		lib.KeybindFrame.AbsoluteSize = { X = 150, Y = 80 }
		lib.KeybindFrame.AnchorPoint = { X = 0, Y = 0 }
		lib:SetKeybindListConfig({
			Width = 300,
			AutoWidth = false,
			Position = env.UDim2.fromOffset(1200, 50),
		})
		assertEqual(lib.KeybindFrame.Position.X.Offset, 972, "KeybindList must clamp against new Width (1280 - 300 - 8)")

		lib:Unload()
	end)
end)

describe("Built-in CozetteVector Default Font Loader", function()
	local URL_PRIMARY = "https://github.com/the-moonwitch/Cozette/releases/download/v.3.0.0/CozetteVector.ttf"
	local URL_FALLBACK = "https://github.com/slavfox/Cozette/releases/latest/download/CozetteVector.ttf"

	local function makeValidFontBytes(header: string?): string
		return (header or "\0\1\0\0") .. string.rep("F", 1020)
	end

	local function createFontTestEnv(overrides: { [string]: any }?)
		local files: { [string]: string } = {}
		local folders: { [string]: boolean } = {}
		local genvTable: { [string]: any } = {}
		local counters = {
			http = 0,
			read = 0,
			write = 0,
			asset = 0,
			fontNew = 0,
		}
		local requestedUrls: { string } = {}
		local fontNewCalls: { { family: any, weight: any, style: any } } = {}

		local envCopy: { [string]: any } = {}
		for k, v in env do
			envCopy[k] = v
		end
		local clonedEnv = setmetatable(envCopy, { __index = getfenv() })
		clonedEnv.getgenv = function()
			return genvTable
		end
		clonedEnv.isfolder = function(path: string)
			return folders[path] == true
		end
		clonedEnv.makefolder = function(path: string)
			folders[path] = true
		end
		clonedEnv.isfile = function(path: string)
			return files[path] ~= nil
		end
		clonedEnv.readfile = function(path: string)
			counters.read += 1
			return files[path]
		end
		clonedEnv.writefile = function(path: string, contents: string)
			counters.write += 1
			files[path] = contents
		end
		clonedEnv.delfile = function(path: string)
			files[path] = nil
		end
		clonedEnv.listfiles = function(folderPath: string)
			local prefix = folderPath .. "/"
			local out = {}
			for path in files do
				if string.sub(path, 1, #prefix) == prefix then
					table.insert(out, path)
				end
			end
			return out
		end
		clonedEnv.getcustomasset = function(path: string)
			counters.asset += 1
			return "rbxasset://custom/" .. path
		end
		clonedEnv.request = function(opts: { Url: string })
			counters.http += 1
			table.insert(requestedUrls, opts.Url)
			if opts.Url == URL_PRIMARY then
				return { Success = true, StatusCode = 200, Body = makeValidFontBytes("\0\1\0\0") }
			end
			return { Success = false, StatusCode = 404, Body = "" }
		end
		clonedEnv.Font = {
			fromEnum = env.Font.fromEnum,
			new = function(family: any, weight: any, style: any)
				counters.fontNew += 1
				table.insert(fontNewCalls, { family = family, weight = weight, style = style })
				return env.Font.new(family, weight, style)
			end,
		}

		if overrides ~= nil then
			for key, value in overrides do
				if value == false then
					clonedEnv[key] = nil
				else
					clonedEnv[key] = value
				end
			end
		end

		return clonedEnv, files, folders, genvTable, counters, requestedUrls, fontNewCalls
	end

	local function collectTextInstances(root: any, out: { any })
		if not root or not root._children then
			return
		end
		for child in root._children do
			if child.ClassName == "TextLabel" or child.ClassName == "TextButton" or child.ClassName == "TextBox" then
				table.insert(out, child)
			end
			collectTextInstances(child, out)
		end
	end

	test("downloads, validates, caches, and applies CozetteVector to Window, HUD, and notifications", function()
		local testEnv, files, folders, genvTable, counters, requestedUrls, fontNewCalls = createFontTestEnv()
		local lib = loadDevoidBundle(testEnv)

		assertEqual(counters.http, 1, "Expected 1 HTTP request on cold CozetteVector load")
		assertEqual(requestedUrls[1], URL_PRIMARY, "Expected primary GitHub release URL first")
		assertTrue(folders["devoid"] and folders["devoid/fonts"], "Expected devoid/fonts folder tree created")
		assertTrue(files["devoid/fonts/CozetteVector.ttf"] ~= nil, "Expected CozetteVector.ttf saved")
		assertTrue(files["devoid/fonts/CozetteVector.json"] ~= nil, "Expected CozetteVector.json saved")

		local decodedJson = parseJson(files["devoid/fonts/CozetteVector.json"])
		assertEqual(decodedJson.name, "CozetteVector", "Expected JSON font name 'CozetteVector'")
		assertEqual(#decodedJson.faces, 1, "Expected single Regular face in JSON")
		assertEqual(decodedJson.faces[1].name, "Regular", "Expected Regular face name")
		assertEqual(decodedJson.faces[1].weight, 400, "Expected weight 400")
		assertEqual(decodedJson.faces[1].style, "normal", "Expected style 'normal'")
		assertEqual(decodedJson.faces[1].assetId, "rbxasset://custom/devoid/fonts/CozetteVector.ttf", "Expected TTF custom asset URI")

		assertEqual(#fontNewCalls, 1, "Expected Font.new called once")
		assertEqual(fontNewCalls[1].family, "rbxasset://custom/devoid/fonts/CozetteVector.json", "Expected JSON custom asset URI in Font.new")
		assertEqual(fontNewCalls[1].weight, testEnv.Enum.FontWeight.Regular, "Expected Enum.FontWeight.Regular")
		assertEqual(fontNewCalls[1].style, testEnv.Enum.FontStyle.Normal, "Expected Enum.FontStyle.Normal")

		assertEqual(lib.Theme.CurrentFontName, "cozettevector", "CurrentFontName should default to 'cozettevector'")
		assertTrue(lib.Theme.FontPresets.cozettevector ~= nil, "Expected 'cozettevector' font preset registered")
		local presetList = lib.Theme.getFontPresetNames()
		local hasPreset = false
		for _, name in presetList do
			if name == "cozettevector" then
				hasPreset = true
				break
			end
		end
		assertTrue(hasPreset, "getFontPresetNames should contain 'cozettevector'")
		assertEqual(lib.Theme.Fonts.Primary, genvTable._DevoidUiCozetteVectorFont, "Primary font should match getgenv cache")
		assertEqual(lib.Theme.Fonts.PrimaryMedium, lib.Theme.Fonts.Primary, "PrimaryMedium should match CozetteVector")
		assertEqual(lib.Theme.Fonts.PrimaryBold, lib.Theme.Fonts.Primary, "PrimaryBold should match CozetteVector")
		assertEqual(lib.Theme.Fonts.Mono, lib.Theme.Fonts.Primary, "Mono font should match CozetteVector")

		local win = lib:CreateWindow({ Title = "Devoid", Subtitle = "v1", AutoShow = true, FlipAnimation = false })
		local tab = win:AddTab("main", "main")
		local group = tab:AddLeftGroupbox("controls")
		local tog = group:AddToggle("TestTog", { Text = "Enable", Default = true })
		tog:AddKeyPicker("TestKey", { Default = "F", Mode = "Toggle", SyncToggleState = true })
		group:AddSlider("TestSlider", { Text = "Speed", Default = 10, Min = 0, Max = 50, Compact = true })
		group:AddDropdown("TestDrop", { Text = "Mode", Values = { "A", "B" }, Default = "A" })
		group:AddInput("TestInput", { Text = "Name", Default = "abc" })
		group:AddButton({ Text = "Run" })

		lib:SetWatermark("devoid | test")
		lib:SetWatermarkVisibility(true)
		lib:SetKeybindListVisibility(true)
		lib:Notify("Ready", "CozetteVector active", 3, "Success")

		local textInstances = {}
		collectTextInstances(win.MainFrame.Parent, textInstances)
		assertTrue(#textInstances > 10, "Expected UI text instances created")
		for _, inst in textInstances do
			if inst.FontFace ~= nil then
				assertEqual(inst.FontFace, lib.Theme.Fonts.Primary, "All UI text instances should default to CozetteVector")
			end
		end

		-- SetFont and SetMonoFont overrides continue working normally
		assertTrue(lib:SetFont("code"), "SetFont('code') override should succeed")
		assertEqual(lib.Theme.CurrentFontName, "code", "CurrentFontName should update to 'code'")
		assertEqual(lib.Theme.Fonts.Primary.Enum, testEnv.Enum.Font.Code, "Primary should switch to Code")
		assertEqual(lib.Theme.Fonts.Mono, genvTable._DevoidUiCozetteVectorFont, "Mono should remain CozetteVector until SetMonoFont")
		assertTrue(lib:SetMonoFont("robotomono"), "SetMonoFont('robotomono') should succeed")
		assertEqual(lib.Theme.Fonts.Mono.Enum, testEnv.Enum.Font.RobotoMono, "Mono should switch to RobotoMono")
		assertTrue(lib:SetFont("cozettevector"), "SetFont('cozettevector') should restore CozetteVector")
		assertEqual(lib.Theme.Fonts.Primary, genvTable._DevoidUiCozetteVectorFont, "Primary should restore cached CozetteVector")

		lib:Unload()
	end)

	test("reuses getgenv() cached Font on re-execute with zero HTTP, file, or asset calls", function()
		local testEnv, _, _, genvTable, counters = createFontTestEnv()
		local firstLib = loadDevoidBundle(testEnv)
		local cachedFont = genvTable._DevoidUiCozetteVectorFont
		assertTrue(cachedFont ~= nil, "Expected _DevoidUiCozetteVectorFont populated")

		local httpBefore = counters.http
		local readBefore = counters.read
		local writeBefore = counters.write
		local assetBefore = counters.asset
		local fontNewBefore = counters.fontNew

		local secondLib = loadDevoidBundle(testEnv)
		assertEqual(counters.http, httpBefore, "Re-execute should trigger 0 HTTP requests")
		assertEqual(counters.read, readBefore, "Re-execute should trigger 0 file reads")
		assertEqual(counters.write, writeBefore, "Re-execute should trigger 0 file writes")
		assertEqual(counters.asset, assetBefore, "Re-execute should trigger 0 getcustomasset calls")
		assertEqual(counters.fontNew, fontNewBefore, "Re-execute should trigger 0 Font.new calls")
		assertEqual(secondLib.Theme.CurrentFontName, "cozettevector", "Re-execute should keep 'cozettevector' active")
		assertEqual(secondLib.Theme.Fonts.Primary, cachedFont, "Re-execute Primary should reuse cached Font")
		assertEqual(secondLib.Theme.Fonts.Mono, cachedFont, "Re-execute Mono should reuse cached Font")
		assertTrue(secondLib.Theme.FontPresets.cozettevector ~= nil, "Re-execute should register 'cozettevector' preset")

		firstLib:Unload()
		secondLib:Unload()
	end)

	test("reuses valid on-disk TTF without HTTP when getgenv() cache is empty", function()
		local testEnv, files, folders, _, counters = createFontTestEnv()
		folders["devoid"] = true
		folders["devoid/fonts"] = true
		files["devoid/fonts/CozetteVector.ttf"] = makeValidFontBytes("OTTO")

		local lib = loadDevoidBundle(testEnv)
		assertEqual(counters.http, 0, "Valid cached TTF on disk should trigger 0 HTTP requests")
		assertEqual(counters.read, 1, "Expected cached TTF read once")
		assertEqual(lib.Theme.CurrentFontName, "cozettevector", "Should load CozetteVector from disk cache")
		assertTrue(files["devoid/fonts/CozetteVector.json"] ~= nil, "Should refresh CozetteVector.json")
		lib:Unload()
	end)

	test("falls back to second URL and accepts all valid SFNT/OTF magic headers", function()
		for _, magic in { "\0\1\0\0", "true", "ttcf", "OTTO" } do
			local requested: { string } = {}
			local testEnv = createFontTestEnv({
				request = function(opts: { Url: string })
					table.insert(requested, opts.Url)
					if opts.Url == URL_PRIMARY then
						return "executor network error string"
					end
					return { StatusCode = 206, Body = makeValidFontBytes(magic) }
				end,
			})
			local lib = loadDevoidBundle(testEnv)
			assertEqual(#requested, 2, "Should try primary URL then fallback URL")
			assertEqual(requested[1], URL_PRIMARY, "First URL mismatch")
			assertEqual(requested[2], URL_FALLBACK, "Fallback URL mismatch")
			assertEqual(lib.Theme.CurrentFontName, "cozettevector", "Expected CozetteVector loaded for magic " .. magic)
			lib:Unload()
		end
	end)

	test("supports http_request, http.request, getgenv().httprequest, getsynasset, and partial FS APIs", function()
		-- 1. http_request + getsynasset + missing delfile/listfiles
		local envHttpReq = createFontTestEnv({
			request = false,
			getcustomasset = false,
			delfile = false,
			listfiles = false,
			http_request = function(_)
				return { Success = true, Body = makeValidFontBytes("\0\1\0\0") }
			end,
			getsynasset = function(path: string)
				return "rbxasset://syn/" .. path
			end,
		})
		local lib1 = loadDevoidBundle(envHttpReq)
		assertEqual(lib1.Theme.CurrentFontName, "cozettevector", "Expected http_request + getsynasset to succeed")
		lib1:Unload()

		-- 2. http.request
		local envHttpTable = createFontTestEnv({
			request = false,
			http = {
				request = function(_)
					return { StatusCode = 200, Body = makeValidFontBytes("ttcf") }
				end,
			},
		})
		local lib2 = loadDevoidBundle(envHttpTable)
		assertEqual(lib2.Theme.CurrentFontName, "cozettevector", "Expected http.request to succeed")
		lib2:Unload()

		-- 3. getgenv().httprequest
		local envGenvReq, _, _, genvTable = createFontTestEnv({
			request = false,
		})
		genvTable.httprequest = function(_)
			return { StatusCode = 200, Body = makeValidFontBytes("true") }
		end
		local lib3 = loadDevoidBundle(envGenvReq)
		assertEqual(lib3.Theme.CurrentFontName, "cozettevector", "Expected getgenv().httprequest to succeed")
		lib3:Unload()
	end)

	test("falls back silently to Enum.Font.Code on HTTP, validation, missing API, or Font.new failure", function()
		local failureCases: { { name: string, overrides: { [string]: any } } } = {
			{
				name = "all HTTP requests fail with error string",
				overrides = {
					request = function() return "connection refused" end,
				},
			},
			{
				name = "HTTP returns < 1024 bytes",
				overrides = {
					request = function() return { Success = true, StatusCode = 200, Body = "\0\1\0\0" .. string.rep("A", 100) } end,
				},
			},
			{
				name = "HTTP returns invalid magic header",
				overrides = {
					request = function() return { Success = true, StatusCode = 200, Body = "<html>" .. string.rep("X", 2048) } end,
				},
			},
			{
				name = "missing writefile",
				overrides = { writefile = false },
			},
			{
				name = "missing getcustomasset and getsynasset",
				overrides = { getcustomasset = false, getsynasset = false },
			},
			{
				name = "Font.new throws error",
				overrides = {
					Font = {
						fromEnum = env.Font.fromEnum,
						new = function() error("Font.new failed") end,
					},
				},
			},
		}

		for _, case in failureCases do
			local testEnv, files, _, genvTable = createFontTestEnv(case.overrides)
			local lib = loadDevoidBundle(testEnv)
			assertEqual(lib.Theme.CurrentFontName, "code", case.name .. ": should fall back to 'code'")
			assertEqual(lib.Theme.Fonts.Primary.Enum, testEnv.Enum.Font.Code, case.name .. ": Primary should be Enum.Font.Code")
			assertEqual(lib.Theme.Fonts.Mono.Enum, testEnv.Enum.Font.Code, case.name .. ": Mono should be Enum.Font.Code")
			assertNil(genvTable._DevoidUiCozetteVectorFont, case.name .. ": should not cache failed font")
			if case.name == "HTTP returns < 1024 bytes" or case.name == "HTTP returns invalid magic header" then
				assertNil(files["devoid/fonts/CozetteVector.ttf"], case.name .. ": invalid bytes must not be written to disk")
			end
			lib:Unload()
		end
	end)
end)

print("\n=======================================================")
print(string.format("DevoidUI Contract Suite: %d Total | %d Passed | %d Failed", testCount, passCount, failCount))
print("=======================================================")
if failCount > 0 then
	error(string.format("Test suite failed with %d error(s)", failCount), 0)
end
