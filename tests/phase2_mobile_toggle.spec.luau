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

-- Isolated Roblox + SUNC virtual environment with multi-touch & GuiInset simulation.
local env = setmetatable({}, { __index = getfenv() })
local activeSignals: { { Connected: boolean } } = {}
local validPngBytes = "\137PNG\r\n\26\nMOCK_PNG_DATA"
local virtualFiles: { [string]: string } = {}
local virtualFolders: { [string]: boolean } = {}
local currentTopInset = 58
local currentScreenSize = { X = 1280, Y = 720 }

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
			for _, conn in table.clone(listeners) do
				if conn.Connected then
					conn.fn(...)
				end
			end
		end,
		Clear = function()
			table.clear(listeners)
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
		Modal = false,
		TextBounds = { X = 0, Y = 0 },
		AbsolutePosition = { X = 0, Y = 0 },
		_absoluteSize = if className == "ScreenGui"
			then { X = currentScreenSize.X, Y = currentScreenSize.Y }
			else { X = 200, Y = 32 },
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
	return Color3Mock.new(h, s, v)
end
function Color3Mock.toHSV(c: any)
	return c.R, c.G, c.B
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
		return { fn = fn }
	end,
	cancel = function(_) end,
}

local guidCounter = 0
local mockPlayers = { { Name = "MobileTester" } }
local serviceInstances: { [string]: any } = {
	Players = {
		LocalPlayer = mockPlayers[1],
		GetPlayers = function() return mockPlayers end,
		PlayerAdded = makeSignal(),
		PlayerRemoving = makeSignal(),
	},
	Teams = {
		GetTeams = function() return {} end,
		ChildAdded = makeSignal(),
		ChildRemoved = makeSignal(),
	},
	UserInputService = {
		TouchEnabled = false,
		MouseEnabled = true,
		MouseIconEnabled = true,
		InputBegan = makeSignal(),
		InputChanged = makeSignal(),
		InputEnded = makeSignal(),
		LastInputTypeChanged = makeSignal(),
		IsKeyDown = function() return false end,
		GetMouseLocation = function() return { X = 0, Y = 0 } end,
	},
	GuiService = {
		GetGuiInset = function()
			return { X = 0, Y = currentTopInset }, { X = 0, Y = 0 }
		end,
	},
	TweenService = {
		Create = function(_, target, _, props)
			local completed = makeSignal()
			return {
				Completed = completed,
				Cancel = function() end,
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
env.cloneref = function(inst) return inst end
env.gethui = function() return hiddenGuiRoot end
env.getgenv = function() return {} end
env.getcustomasset = function(path) return "rbxasset://custom/" .. path end
env.request = function() return { Success = true, StatusCode = 200, Body = validPngBytes } end
env.isfolder = function(path) return virtualFolders[path] == true end
env.makefolder = function(path) virtualFolders[path] = true end
env.isfile = function(path) return virtualFiles[path] ~= nil end
env.readfile = function(path) return virtualFiles[path] end
env.writefile = function(path, contents) virtualFiles[path] = contents end
env.delfile = function(path) virtualFiles[path] = nil end
env.listfiles = function(_) return {} end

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

local function findDescendant(root: any, predicate: (inst: any) -> boolean): any?
	for _, child in root:GetDescendants() do
		if predicate(child) then
			return child
		end
	end
	return nil
end

local function makeTouchInput(x: number, y: number)
	return {
		UserInputType = env.Enum.UserInputType.Touch,
		KeyCode = env.Enum.KeyCode.Unknown,
		Position = { X = x, Y = y, Z = 0 },
	}
end

local function resetEnv(touchEnabled: boolean, mouseEnabled: boolean, width: number?, height: number?, topInset: number?)
	table.clear(activeSignals)
	table.clear(virtualFiles)
	table.clear(virtualFolders)
	currentScreenSize = { X = width or 1280, Y = height or 720 }
	currentTopInset = if topInset ~= nil then topInset else 58
	serviceInstances.UserInputService.InputBegan:Clear()
	serviceInstances.UserInputService.InputChanged:Clear()
	serviceInstances.UserInputService.InputEnded:Clear()
	serviceInstances.UserInputService.LastInputTypeChanged:Clear()
	serviceInstances.RunService.RenderStepped:Clear()
	serviceInstances.RunService.Heartbeat:Clear()
	serviceInstances.UserInputService.TouchEnabled = touchEnabled
	serviceInstances.UserInputService.MouseEnabled = mouseEnabled
	serviceInstances.UserInputService.MouseIconEnabled = true
end

describe("Phase 2: MobileToggle & MinimizeButton Auto Visibility + Desktop Parity", function()
	test("shows MobileToggle and MinimizeWindowButton automatically in Touch mode and preserves Desktop TopHeader offsets", function()
		-- 1. Desktop startup: both hidden, SearchWrap stays at -14
		resetEnv(false, true, 1280, 720, 0)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "Parity",
			AutoShow = true,
			FlipAnimation = false,
		})
		local toggleFrame = Library:GetMobileToggleFrame()
		local toggleIcon = findDescendant(toggleFrame, function(c) return c.Name == "ToggleIcon" end)
		local toggleLabel = findDescendant(toggleFrame, function(c) return c.Name == "ToggleLabel" end)
		local searchWrap = findDescendant(window.MainFrame, function(c) return c.Name == "SearchWrap" end)
		local minimizeBtn = findDescendant(window.MainFrame, function(c) return c.Name == "MinimizeWindowButton" end)
		local minimizeVisual = findDescendant(minimizeBtn, function(c) return c.Name == "MinimizeVisual" end)
		local minimizeBar = findDescendant(minimizeVisual, function(c) return c.Name == "MinimizeBar" end)

		assertTrue(toggleFrame ~= nil, "MobileToggle frame must be initialized in HudLayer")
		assertTrue(toggleIcon.Visible, "MobileToggle must render hardcoded DEVOID logo inside its container by default")
		assertTrue(string.find(toggleIcon.Image, "devoid_wordmark", 1, true) ~= nil, "Default MobileToggle logo must resolve BuiltinBrand devoid_wordmark")
		assertEqual(toggleIcon.ImageColor3.R, 1, "Default logo must preserve full-color R=1 without accent tinting")
		assertEqual(toggleIcon.ImageColor3.G, 1, "Default logo must preserve full-color G=1 without accent tinting")
		assertEqual(toggleIcon.ImageColor3.B, 1, "Default logo must preserve full-color B=1 without accent tinting")
		assertFalse(toggleLabel.Visible, "Logo-only default MobileToggle must hide fallback text label")
		assertEqual(toggleFrame.Size.X.Offset, 72, "Default logo MobileToggle width must be 72px")
		assertEqual(toggleFrame.Size.Y.Offset, 44, "Default logo MobileToggle height must be 44px")
		assertFalse(toggleFrame.Visible, "MobileToggle must stay hidden on Desktop in Auto mode")
		assertFalse(minimizeBtn.Visible, "MinimizeWindowButton must stay hidden on Desktop in Auto mode")
		assertEqual(minimizeBtn.Size.X.Offset, 44, "MinimizeWindowButton must keep 44px Fitts's Law hit width")
		assertEqual(minimizeBtn.Size.Y.Offset, 44, "MinimizeWindowButton must keep 44px Fitts's Law hit height")
		assertEqual(minimizeBtn.Text, "", "MinimizeWindowButton must use vector bar glyph instead of '×' text")
		assertEqual(minimizeVisual.Size.X.Offset, 26, "MinimizeVisual must match SearchWrap 26px height/width")
		assertEqual(minimizeVisual.Size.Y.Offset, 26, "MinimizeVisual must match SearchWrap 26px height")
		assertEqual(minimizeBar.Size.X.Offset, 10, "MinimizeBar must be 10px wide")
		assertEqual(minimizeBar.Size.Y.Offset, 2, "MinimizeBar must be 2px thick")
		assertEqual(minimizeBar.Position.Y.Offset, 3, "MinimizeBar must use +3px downward optical nudge")
		assertEqual(searchWrap.Position.X.Offset, -14, "Desktop SearchWrap right offset must remain -14")

		-- 2. Live switch to Touch via LastInputTypeChanged reveals MobileToggle while keeping MinimizeWindowButton hidden (reclaims TopHeader space)
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Touch)
		assertTrue(toggleFrame.Visible, "MobileToggle must appear automatically when switching to Touch")
		assertFalse(minimizeBtn.Visible, "MinimizeWindowButton must stay hidden in Auto when DEVOID logo toggle remains visible")
		assertEqual(searchWrap.Position.X.Offset, -14, "SearchWrap must retain full -14 offset when MinimizeWindowButton is omitted")

		-- 3. Enabling HideWhenOpen or disabling MobileToggle in Touch mode reveals MinimizeWindowButton automatically via event
		Library:SetMobileToggleConfig({ HideWhenOpen = true })
		assertFalse(toggleFrame.Visible, "HideWhenOpen = true must hide open window's MobileToggle")
		assertTrue(minimizeBtn.Visible, "MinimizeWindowButton must appear automatically when MobileToggle hides while open")
		assertEqual(searchWrap.Position.X.Offset, -48, "SearchWrap should shift left to -48 (14 + 26 + 8) to clear MinimizeVisual")

		Library:SetMobileToggleConfig({ HideWhenOpen = false })
		assertTrue(toggleFrame.Visible, "HideWhenOpen = false must restore MobileToggle visibility")
		assertFalse(minimizeBtn.Visible, "Restoring visible DEVOID logo must hide redundant MinimizeWindowButton")
		assertEqual(searchWrap.Position.X.Offset, -14, "SearchWrap must restore to -14 when MinimizeWindowButton hides")

		assertTrue(Library:SetMobileToggleVisibility(false), "Disabling MobileToggle should succeed")
		assertFalse(toggleFrame.Visible, "Disabled MobileToggle must remain hidden")
		assertTrue(minimizeBtn.Visible, "Disabling MobileToggle on Touch must auto-show MinimizeWindowButton as exit route")
		assertEqual(searchWrap.Position.X.Offset, -48, "SearchWrap should clear auto-shown MinimizeVisual")

		assertTrue(Library:SetMobileToggleVisibility("Auto"), "Restoring Auto MobileToggle should succeed")
		assertTrue(toggleFrame.Visible, "Auto MobileToggle must reappear on Touch")
		assertFalse(minimizeBtn.Visible, "Restoring Auto MobileToggle must hide redundant MinimizeWindowButton")
		assertEqual(searchWrap.Position.X.Offset, -14, "SearchWrap must reclaim -14 offset")

		-- 4. Live switch back to Desktop restores hidden state & -14 offset
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.MouseMovement)
		assertFalse(toggleFrame.Visible, "MobileToggle must hide when switching back to Desktop")
		assertFalse(minimizeBtn.Visible, "MinimizeWindowButton must hide when switching back to Desktop")
		assertEqual(searchWrap.Position.X.Offset, -14, "Desktop SearchWrap offset must restore to -14")

		Library:Unload()
	end)
end)

describe("Phase 2: Developer Customization & Concentric Visual Craft", function()
	test("applies MobileToggleConfig, clamping, concentric corners, icons, and runtime visibility overrides", function()
		resetEnv(false, true, 1280, 720, 44)
		local Library = loadDevoidBundle(env)
		local customAccent = Color3Mock.fromRGB(0, 220, 180)

		local window = Library:CreateWindow({
			Title = "CustomMobile",
			AutoShow = false,
			FlipAnimation = false,
			ShowMinimizeButton = true,
			MobileToggle = {
				Enabled = "Always",
				Text = "Menu",
				Lowercase = false,
				Size = env.Vector2.new(96, 48),
				CornerRadius = 10,
				AccentColor = customAccent,
				Position = env.UDim2.fromOffset(40, 10), -- Y=10 should clamp to top safe inset (44 + 8 = 52)
			},
		})

		local toggleFrame = Library:GetMobileToggleFrame() :: any
		local inner = findDescendant(toggleFrame, function(c) return c.Name == "MobileToggleInner" end)
		local label = findDescendant(toggleFrame, function(c) return c.Name == "ToggleLabel" end)
		local accentRule = findDescendant(toggleFrame, function(c) return c.Name == "AccentRule" end)
		local minimizeBtn = findDescendant(window.MainFrame, function(c) return c.Name == "MinimizeWindowButton" end)

		assertTrue(toggleFrame.Visible, "Enabled = 'Always' must show MobileToggle even on Desktop")
		assertTrue(minimizeBtn.Visible, "ShowMinimizeButton = true must show MinimizeWindowButton even on Desktop")
		assertEqual(toggleFrame.Size.X.Offset, 96, "Custom Size.X should apply")
		assertEqual(toggleFrame.Size.Y.Offset, 48, "Custom Size.Y should apply")
		assertEqual(label.Text, "Menu", "Lowercase = false should preserve 'Menu' casing")
		assertEqual(toggleFrame.Position.Y.Offset, 52, "Top position must clamp below safe GuiInset (44 + 8)")
		assertEqual(accentRule.BackgroundColor3, customAccent, "Custom AccentColor should apply to AccentRule")

		-- Concentric corner geometry: outer=10 -> inner=9
		local outerCorner = findDescendant(toggleFrame, function(c) return c.ClassName == "UICorner" and c.Parent == toggleFrame end)
		local innerCorner = findDescendant(inner, function(c) return c.ClassName == "UICorner" and c.Parent == inner end)
		assertEqual(outerCorner.CornerRadius.Offset, 10, "Outer CornerRadius should equal 10")
		assertEqual(innerCorner.CornerRadius.Offset, 9, "Inner CornerRadius must follow concentric R_outer - 1 = 9")

		-- Runtime SetMobileToggleConfig icon + auto-sizing + SetMobileToggleVisibility + SetMinimizeButtonMode / SetCloseButtonMode alias
		Library:SetMobileToggleConfig({
			Icon = "rbxassetid://999888",
			CornerRadius = 0,
		})
		-- Verify Desktop-only custom icon uses AccentPrimary tint and 16x16 pairing alongside Text
		local iconImg = findDescendant(toggleFrame, function(c) return c.Name == "ToggleIcon" end)
		assertTrue(iconImg.Visible, "Custom Icon should display on MobileToggle")
		assertEqual(iconImg.Image, "rbxassetid://999888", "Resolved Icon asset should apply")
		assertEqual(iconImg.ImageColor3, Library.Theme.Current.AccentPrimary, "Custom monochrome Icon should use AccentPrimary by default")
		assertNil(findDescendant(toggleFrame, function(c) return c.ClassName == "UICorner" and c.Parent == toggleFrame end), "CornerRadius = 0 should remove outer UICorner")

		assertTrue(Library:SetMobileToggleVisibility(false), "SetMobileToggleVisibility(false) should succeed")
		assertFalse(toggleFrame.Visible, "SetMobileToggleVisibility(false) should hide MobileToggle")
		assertFalse(Library:SetMobileToggleVisibility("InvalidMode" :: any), "Invalid visibility mode should return false")

		-- MobileToggle honors Responsive.SafeAreaPadding as SSOT
		Library:SetResponsiveConfig({ SafeAreaPadding = false })
		Library:SetMobileToggleConfig({ Position = env.UDim2.fromOffset(40, 10) })
		assertEqual(toggleFrame.Position.Y.Offset, 10, "SafeAreaPadding = false should allow Y=10 without inset clamp")

		window:SetMinimizeButtonMode(false)
		assertFalse(minimizeBtn.Visible, "SetMinimizeButtonMode(false) should hide MinimizeWindowButton")
		window:SetCloseButtonMode(true)
		assertTrue(minimizeBtn.Visible, "Backwards-compatible SetCloseButtonMode(true) alias must show MinimizeWindowButton")

		Library:Unload()

		-- Verify backwards-compatible ShowCloseButton = true WindowConfig option
		resetEnv(false, true, 1280, 720, 0)
		local LibraryCompat = loadDevoidBundle(env)
		local compatWindow = LibraryCompat:CreateWindow({
			Title = "CompatCloseAlias",
			AutoShow = false,
			FlipAnimation = false,
			ShowCloseButton = true,
		})
		local compatMinBtn = findDescendant(compatWindow.MainFrame, function(c) return c.Name == "MinimizeWindowButton" end)
		assertTrue(compatMinBtn.Visible, "Legacy ShowCloseButton = true must remain supported as an alias")
		LibraryCompat:Unload()

		-- Verify clearing Text = "" restores hardcoded devoid_wordmark logo at 72x44 and explicit IconColor overrides tint
		resetEnv(true, false, 844, 390, 24)
		local LibraryLogoToggle = loadDevoidBundle(env)
		LibraryLogoToggle:CreateWindow({
			Title = "RestoreLogo",
			AutoShow = false,
			FlipAnimation = false,
			MobileToggle = { Text = "Menu" },
		})
		local restoreFrame = LibraryLogoToggle:GetMobileToggleFrame() :: any
		local restoreIcon = findDescendant(restoreFrame, function(c) return c.Name == "ToggleIcon" end)
		local restoreLabel = findDescendant(restoreFrame, function(c) return c.Name == "ToggleLabel" end)
		assertFalse(restoreIcon.Visible, "Explicit Text without Icon should hide default wordmark")
		assertEqual(restoreLabel.Text, "menu", "Explicit Text should render on MobileToggle")

		LibraryLogoToggle:SetMobileToggleConfig({ Text = "" })
		assertTrue(restoreIcon.Visible, "Clearing Text back to '' must restore default devoid_wordmark logo")
		assertFalse(restoreLabel.Visible, "Restored logo mode must hide fallback label")
		assertEqual(restoreFrame.Size.X.Offset, 72, "Restored logo width must be 72px")
		assertEqual(restoreFrame.Size.Y.Offset, 44, "Restored logo height must be 44px")
		assertEqual(restoreIcon.ImageColor3.R, 1, "Restored logo must preserve R=1 full-color artwork")
		assertEqual(restoreIcon.ImageColor3.G, 1, "Restored logo must preserve G=1 full-color artwork")
		assertEqual(restoreIcon.ImageColor3.B, 1, "Restored logo must preserve B=1 full-color artwork")

		local explicitTint = Color3Mock.fromRGB(0, 240, 200)
		LibraryLogoToggle:SetMobileToggleConfig({ IconColor = explicitTint })
		assertEqual(restoreIcon.ImageColor3, explicitTint, "Explicit IconColor must override default WHITE logo tint")
		LibraryLogoToggle:Unload()
	end)
end)

describe("Phase 2: Tap vs Drag FSM, Multi-Touch Isolation & Edge Snapping", function()
	test("toggles window on tap, drags safely with multi-touch isolation, and snaps to nearest edge", function()
		resetEnv(true, false, 844, 390, 20)
		local Library = loadDevoidBundle(env)
		local posEvents: { any } = {}
		local toggleEvents: { boolean } = {}

		local window = Library:CreateWindow({
			Title = "TapOrDrag",
			AutoShow = false,
			FlipAnimation = false,
			TouchDragThreshold = 8,
			MobileToggle = {
				Text = "UI",
				Position = env.UDim2.fromOffset(120, 80),
				SnapToEdge = true,
				OnPositionChanged = function(pos)
					table.insert(posEvents, pos)
				end,
				OnToggle = function(isOpen)
					table.insert(toggleEvents, isOpen)
				end,
			},
		})

		local toggleFrame = Library:GetMobileToggleFrame() :: any
		local hitButton = findDescendant(toggleFrame, function(c) return c.Name == "HitButton" end)
		local accentRule = findDescendant(toggleFrame, function(c) return c.Name == "AccentRule" end)

		assertNil(findDescendant(toggleFrame, function(c) return c.Name == "StatusDot" end), "MobileToggle must not render unnecessary circular StatusDot pill")
		assertFalse(window.IsOpen, "Window should start closed")
		assertEqual(accentRule.BackgroundTransparency, 0.45, "Closed state AccentRule should use subtle 0.45 transparency")

		-- 1. Quick tap (< 8px jitter) toggles window open without firing OnPositionChanged
		local tapTouch = makeTouchInput(140, 100)
		hitButton.InputBegan:Fire(tapTouch)
		tapTouch.Position = { X = 143, Y = 102, Z = 0 } -- ~3.6px < 8px
		serviceInstances.UserInputService.InputChanged:Fire(tapTouch)
		serviceInstances.UserInputService.InputEnded:Fire(tapTouch, false)

		assertTrue(window.IsOpen, "Tapping MobileToggle must open closed window")
		assertEqual(#toggleEvents, 1, "OnToggle should fire once on tap")
		assertTrue(toggleEvents[1], "OnToggle should report true")
		assertEqual(#posEvents, 0, "Sub-threshold tap must not fire OnPositionChanged")
		assertEqual(accentRule.BackgroundTransparency, 0, "Open state AccentRule should become full opacity")

		-- 2. Drag past threshold with concurrent secondary touchB interference -> moves & snaps to left edge without toggling window
		local dragTouch = makeTouchInput(140, 100)
		local strayTouch = makeTouchInput(600, 300)
		hitButton.InputBegan:Fire(dragTouch)

		strayTouch.Position = { X = 750, Y = 350, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(strayTouch)
		assertEqual(toggleFrame.Position.X.Offset, 120, "Secondary touch must not drag MobileToggle")
		serviceInstances.UserInputService.InputEnded:Fire(strayTouch, false)
		assertTrue(window.IsOpen, "Ending secondary touch must not trigger tap toggle")

		dragTouch.Position = { X = 220, Y = 150, Z = 0 } -- +80px X, +50px Y -> X=200 (left half of 844px)
		serviceInstances.UserInputService.InputChanged:Fire(dragTouch)
		assertEqual(toggleFrame.Position.X.Offset, 200, "Tracked dragTouch should update X while dragging")
		serviceInstances.UserInputService.InputEnded:Fire(dragTouch, false)

		assertTrue(window.IsOpen, "Dragging MobileToggle must NOT toggle window visibility")
		assertEqual(#toggleEvents, 1, "Dragging must NOT fire OnToggle")
		assertEqual(#posEvents, 1, "Releasing real drag must fire OnPositionChanged once")
		assertEqual(toggleFrame.Position.X.Offset, 8, "SnapToEdge = true on left half should snap to left 8px margin")

		-- 3. Draggable = false locks position while still toggling cleanly on tap
		Library:SetMobileToggleConfig({ Draggable = false })
		local lockedTouch = makeTouchInput(20, 140)
		hitButton.InputBegan:Fire(lockedTouch)
		lockedTouch.Position = { X = 300, Y = 200, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(lockedTouch)
		serviceInstances.UserInputService.InputEnded:Fire(lockedTouch, false)

		assertEqual(toggleFrame.Position.X.Offset, 8, "Draggable = false must prevent repositioning")
		assertFalse(window.IsOpen, "Draggable = false tap must still toggle window closed")
		assertEqual(#toggleEvents, 2, "OnToggle should fire when closing via MobileToggle")

		Library:Unload()
	end)

	test("moves freely anywhere inside viewport bounds by default without sticking to edges and clamps out-of-bounds drags", function()
		resetEnv(true, false, 844, 390, 24)
		local Library = loadDevoidBundle(env)
		local freePosEvents: { any } = {}

		local window = Library:CreateWindow({
			Title = "FreeMoveClamp",
			AutoShow = false,
			FlipAnimation = false,
			TouchDragThreshold = 8,
			MobileToggle = {
				Position = env.UDim2.fromOffset(100, 100),
				OnPositionChanged = function(pos)
					table.insert(freePosEvents, pos)
				end,
			},
		})

		local toggleFrame = Library:GetMobileToggleFrame() :: any
		local hitButton = findDescendant(toggleFrame, function(c) return c.Name == "HitButton" end)

		-- 1. Drag into center of screen -> stays right where dropped without snapping to left/right edge
		local freeTouch = makeTouchInput(120, 120)
		hitButton.InputBegan:Fire(freeTouch)
		freeTouch.Position = { X = 380, Y = 200, Z = 0 } -- +260 X, +80 Y -> (360, 180)
		serviceInstances.UserInputService.InputChanged:Fire(freeTouch)
		serviceInstances.UserInputService.InputEnded:Fire(freeTouch, false)

		assertEqual(toggleFrame.Position.X.Offset, 360, "Default free drag must keep center X=360 without edge snapping")
		assertEqual(toggleFrame.Position.Y.Offset, 180, "Default free drag must keep Y=180")
		assertEqual(#freePosEvents, 1, "Free drag release must emit OnPositionChanged once")
		assertEqual(freePosEvents[1].X.Offset, 360, "OnPositionChanged must report exact free X=360")
		assertFalse(window.IsOpen, "Dragging must not toggle window visibility")

		-- 2. Drag far past top-left out-of-bounds -> clamps to left margin (8) & top GuiInset safe margin (24 + 8 = 32)
		local clampTopLeft = makeTouchInput(380, 190)
		hitButton.InputBegan:Fire(clampTopLeft)
		clampTopLeft.Position = { X = -400, Y = -200, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(clampTopLeft)
		serviceInstances.UserInputService.InputEnded:Fire(clampTopLeft, false)

		assertEqual(toggleFrame.Position.X.Offset, 8, "Top-left out-of-bounds drag must clamp X to margin 8")
		assertEqual(toggleFrame.Position.Y.Offset, 32, "Top-left out-of-bounds drag must clamp Y to safe GuiInset (24 + 8 = 32)")

		-- 3. Drag far past bottom-right out-of-bounds -> clamps to (844 - 72 - 8 = 764, 390 - 44 - 8 = 338)
		local clampBottomRight = makeTouchInput(20, 40)
		hitButton.InputBegan:Fire(clampBottomRight)
		clampBottomRight.Position = { X = 1400, Y = 900, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(clampBottomRight)
		serviceInstances.UserInputService.InputEnded:Fire(clampBottomRight, false)

		assertEqual(toggleFrame.Position.X.Offset, 764, "Bottom-right out-of-bounds drag must clamp X inside 844px viewport")
		assertEqual(toggleFrame.Position.Y.Offset, 338, "Bottom-right out-of-bounds drag must clamp Y inside 390px viewport")

		Library:Unload()
	end)
end)

describe("Phase 2: HideWhenOpen, TopHeader Minimize Flow, Viewport Resize & Unload", function()
	test("hides toggle while open when HideWhenOpen = true, minimizes via TopHeader button, clamps on resize, and cleans up on Unload", function()
		resetEnv(true, false, 900, 420, 24)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "HideWhenOpenFlow",
			AutoShow = false,
			FlipAnimation = false,
			MobileToggle = {
				HideWhenOpen = true,
				Position = env.UDim2.fromOffset(800, 350),
			},
		})

		local toggleFrame = Library:GetMobileToggleFrame() :: any
		local hitButton = findDescendant(toggleFrame, function(c) return c.Name == "HitButton" end)
		local minimizeBtn = findDescendant(window.MainFrame, function(c) return c.Name == "MinimizeWindowButton" end)
		local minimizeBar = findDescendant(minimizeBtn, function(c) return c.Name == "MinimizeBar" end)
		local searchWrap = findDescendant(window.MainFrame, function(c) return c.Name == "SearchWrap" end)
		local pageTitle = findDescendant(window.MainFrame, function(c) return c.Name == "TopHeader" end)
		local screenGui = window.MainFrame.Parent

		assertTrue(toggleFrame.Visible, "HideWhenOpen toggle must be visible while window is closed")

		-- Tap MobileToggle to open -> MobileToggle hides; TopHeader MinimizeWindowButton minimizes -> MobileToggle returns
		local openTouch = makeTouchInput(810, 360)
		hitButton.InputBegan:Fire(openTouch)
		serviceInstances.UserInputService.InputEnded:Fire(openTouch, false)
		assertTrue(window.IsOpen, "Tap should open window")
		assertFalse(toggleFrame.Visible, "HideWhenOpen = true must hide MobileToggle while window is open")

		-- Verify TopHeader SearchWrap clears MinimizeVisual without overlap
		assertTrue(minimizeBtn.Visible, "MinimizeWindowButton must be visible in Touch mode")
		assertEqual(searchWrap.Position.X.Offset, -48, "SearchWrap must sit 8px left of 26px MinimizeVisual (-14 - 26 - 8 = -48)")
		assertTrue(pageTitle ~= nil, "TopHeader should remain mounted")

		-- Verify pressed state highlights MinimizeBar with AccentPrimary, and click resets it back to TextSecondary
		local pressTouch = makeTouchInput(875, 22)
		minimizeBtn.InputBegan:Fire(pressTouch)
		assertEqual(minimizeBar.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Pressed MinimizeBar must highlight with AccentPrimary")
		minimizeBtn.MouseButton1Click:Fire()
		assertEqual(minimizeBar.BackgroundColor3, Library.Theme.Current.TextSecondary, "MinimizeBar must reset back to TextSecondary after minimize")
		assertFalse(window.IsOpen, "MinimizeWindowButton click must minimize MainWindow")
		assertTrue(toggleFrame.Visible, "MobileToggle must reappear after minimizing window via MinimizeWindowButton")

		-- Shrinking viewport (e.g. rotation to portrait 390x844) clamps custom MobileToggle position inside new width
		screenGui.AbsoluteSize = env.Vector2.new(390, 844)
		assertTrue(toggleFrame.Position.X.Offset + 72 <= 390 - 8, "Viewport shrink must clamp 72px MobileToggle inside 390px width")

		Library:Unload()
		assertNil(Library:GetMobileToggleFrame(), "Unload must clear MobileToggleFrame reference")
		for _, sig in activeSignals do
			assertFalse(sig.Connected, "Unload must disconnect all tracked signals")
		end

		-- Fresh Desktop re-init verifies MobileToggle state reset cleanly
		resetEnv(false, true, 1280, 720, 0)
		local Library2 = loadDevoidBundle(env)
		Library2:CreateWindow({ Title = "FreshDesktop", AutoShow = false, FlipAnimation = false })
		local toggle2 = Library2:GetMobileToggleFrame() :: any
		assertFalse(toggle2.Visible, "Re-init on Desktop must reset MobileToggle mode to Auto (hidden on Desktop)")
		Library2:Unload()
	end)
end)

describe("Phase 2: Degraded Environment Logo Fallback", function()
	test("falls back cleanly to compact 'd' text glyph when base64decode/getcustomasset is unavailable", function()
		resetEnv(true, false, 844, 390, 24)
		local degradedEnv = setmetatable(table.clone(env), { __index = getfenv() })
		degradedEnv.crypt = nil
		degradedEnv.base64decode = nil
		degradedEnv.getcustomasset = nil

		local LibraryDegraded = loadDevoidBundle(degradedEnv)
		LibraryDegraded:CreateWindow({
			Title = "DegradedLogoFallback",
			AutoShow = false,
			FlipAnimation = false,
		})

		local toggleFrame = LibraryDegraded:GetMobileToggleFrame() :: any
		local toggleIcon = findDescendant(toggleFrame, function(c) return c.Name == "ToggleIcon" end)
		local toggleLabel = findDescendant(toggleFrame, function(c) return c.Name == "ToggleLabel" end)

		assertTrue(toggleFrame.Visible, "Degraded Touch environment must still display MobileToggle")
		assertFalse(toggleIcon.Visible, "Unresolved logo must keep ToggleIcon hidden cleanly")
		assertTrue(toggleLabel.Visible, "Degraded fallback must display ToggleLabel instead of blank box")
		assertEqual(toggleLabel.Text, "d", "Degraded fallback label must render compact 'd' glyph")
		assertEqual(toggleFrame.Size.X.Offset, 44, "Degraded text fallback must compact to 44px width")
		assertEqual(toggleFrame.Size.Y.Offset, 44, "Degraded text fallback must keep 44px Fitts's Law height")

		LibraryDegraded:Unload()
	end)
end)

print("\n=======================================================")
print(string.format("Phase 2 MobileToggle Suite: %d Total | %d Passed | %d Failed", testCount, passCount, failCount))
print("=======================================================")
if failCount > 0 then
	error(string.format("Phase 2 MobileToggle suite failed with %d error(s)", failCount), 0)
end
