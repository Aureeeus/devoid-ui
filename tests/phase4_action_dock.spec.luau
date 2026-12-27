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

-- Isolated Roblox + SUNC virtual environment with JSON filesystem & multi-touch doubles.
local env = setmetatable({}, { __index = getfenv() })
local activeSignals: { { Connected: boolean } } = {}
local virtualFiles: { [string]: string } = {}
local virtualFolders: { [string]: boolean } = {}
local currentTopInset = 24
local currentScreenSize = { X = 844, Y = 390 }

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
				pos += 1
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
local mockPlayers = { { Name = "DockTester" } }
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
env.cloneref = function(inst) return inst end
env.gethui = function() return hiddenGuiRoot end
env.getgenv = function() return {} end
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
	currentScreenSize = { X = width or 844, Y = height or 390 }
	currentTopInset = if topInset ~= nil then topInset else 24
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

describe("Phase 4: ActionDock Pinning Lifecycle & Auto Visibility", function()
	test("hides empty dock, creates/removes chips via PinToMobile/SetPinned/Popover, and switches with InputMode", function()
		resetEnv(true, false, 844, 390, 24)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "DockLifecycle",
			AutoShow = true,
			FlipAnimation = false,
		})
		local tab = window:AddTab("Combat")
		local group = tab:AddLeftGroupbox("Actions")
		local togA = group:AddToggle("FlyTog", { Text = "Fly", Default = false })
		local kpA = togA:AddKeyPicker("FlyKey", {
			Default = "F",
			Mode = "Toggle",
			SyncToggleState = true,
			PinToMobile = true,
		})
		local lblB = group:AddLabel("Burst")
		local kpB = lblB:AddKeyPicker("BurstKey", {
			Default = "B",
			Mode = "Keypress",
		})

		local dockFrame = Library:GetActionDockFrame() :: any
		assertTrue(dockFrame ~= nil, "ActionDock frame should initialize")
		assertTrue(dockFrame.Visible, "ActionDock should appear automatically in Touch mode with pinned action")
		assertEqual(#Library:GetPinnedActions(), 1, "Expected 1 initial pinned action")
		assertEqual(Library:GetPinnedActions()[1], "FlyKey", "Initial pinned action should be FlyKey")

		-- Switching to Desktop hides Auto dock; switching back to Touch restores it
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.MouseMovement)
		assertFalse(dockFrame.Visible, "Auto ActionDock should hide on Desktop")
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Touch)
		assertTrue(dockFrame.Visible, "Auto ActionDock should reappear on Touch")

		-- Pin BurstKey from Touch KeyPicker popover
		local keyOuterB = findDescendant(lblB.Container, function(c) return c.Name == "KeyPicker_BurstKey" end)
		local keyBtnB = findDescendant(keyOuterB, function(c) return c.ClassName == "TextButton" end)
		local overlayLayer = findDescendant(window.MainFrame.Parent, function(c) return c.Name == "OverlayLayer" end)
		assertEqual(keyBtnB.Text, "dock", "Unpinned Touch KeyPicker badge should start with 'dock'")
		keyBtnB.MouseButton1Click:Fire()
		local pinBtn = findDescendant(overlayLayer, function(c) return c.Name == "PinAction" end)
		assertTrue(pinBtn ~= nil, "Touch KeyPicker popover must expose PinAction")
		assertEqual(pinBtn.Text, "pin to dock", "Unpinned action should show 'pin to dock'")
		pinBtn.MouseButton1Click:Fire()

		assertTrue(kpB:IsPinned(), "BurstKey should become pinned after tapping PinAction")
		assertEqual(keyBtnB.Text, "pinned", "Pinned Touch KeyPicker badge should update immediately to 'pinned'")
		assertEqual(#Library:GetPinnedActions(), 2, "Expected 2 pinned actions")
		assertTrue(findDescendant(dockFrame, function(c) return c.Name == "ActionChip_BurstKey" end) ~= nil, "BurstKey chip must be mounted")

		-- Unpinning both hides the dock cleanly and destroys chip instances
		kpA:SetPinned(false)
		kpB:SetPinned(false)
		assertEqual(#Library:GetPinnedActions(), 0, "Expected 0 pinned actions after unpinning")
		assertFalse(dockFrame.Visible, "Empty ActionDock must auto-hide")
		assertNil(findDescendant(dockFrame, function(c) return c.Name == "ActionChip_FlyKey" end), "Unpinned chip must be destroyed")

		Library:Unload()
	end)
end)

describe("Phase 4: All 4 KeyPicker Modes & Simultaneous Multi-Touch Hold Isolation", function()
	test("handles Toggle, Hold, Keypress, Always and isolates concurrent multi-finger Hold chips", function()
		resetEnv(true, false, 844, 390, 24)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "MultiHold",
			AutoShow = false,
			FlipAnimation = false,
		})
		local tab = window:AddTab("Combat")
		local group = tab:AddLeftGroupbox("Binds")

		local toggleEvents: { boolean } = {}
		local tog = group:AddToggle("SpeedTog", { Text = "Speed", Default = false })
		local kpToggle = tog:AddKeyPicker("SpeedKey", {
			Mode = "Toggle",
			SyncToggleState = true,
			PinToMobile = true,
			Callback = function(v) table.insert(toggleEvents, v) end,
		})

		local holdAEvents: { boolean } = {}
		local kpHoldA = group:AddLabel("Aim"):AddKeyPicker("AimKey", {
			Mode = "Hold",
			PinToMobile = true,
			Callback = function(v) table.insert(holdAEvents, v) end,
		})

		local holdBEvents: { boolean } = {}
		local kpHoldB = group:AddLabel("Peek"):AddKeyPicker("PeekKey", {
			Mode = "Hold",
			PinToMobile = true,
			Callback = function(v) table.insert(holdBEvents, v) end,
		})

		local keypressEvents: { boolean } = {}
		local kpPress = group:AddLabel("Dash"):AddKeyPicker("DashKey", {
			Mode = "Keypress",
			PinToMobile = true,
			Callback = function(v) table.insert(keypressEvents, v) end,
		})

		local kpAlways = group:AddLabel("ESP"):AddKeyPicker("EspKey", {
			Mode = "Always",
			PinToMobile = true,
		})

		local dockFrame = Library:GetActionDockFrame() :: any
		local function getChipParts(idx: string)
			local chip = findDescendant(dockFrame, function(c) return c.Name == "ActionChip_" .. idx end)
			local btn = findDescendant(chip, function(c) return c.Name == "ChipButton" end)
			local rail = findDescendant(chip, function(c) return c.Name == "StatusRail" end)
			return chip, btn, rail
		end

		local _, togBtn, togRail = getChipParts("SpeedKey")
		local _, holdABtn, holdARail = getChipParts("AimKey")
		local _, holdBBtn, holdBRail = getChipParts("PeekKey")
		local _, pressBtn, _ = getChipParts("DashKey")
		local _, alwaysBtn, alwaysRail = getChipParts("EspKey")

		-- 1. Toggle mode: tap activates, updates SyncToggleState + StatusRail AccentPrimary
		local tToggle = makeTouchInput(100, 350)
		togBtn.InputBegan:Fire(tToggle)
		serviceInstances.UserInputService.InputEnded:Fire(tToggle, false)
		assertTrue(kpToggle:GetState(), "Toggle chip tap should activate Toggle KeyPicker")
		assertTrue(tog.Value, "SyncToggleState toggle should sync to true")
		assertEqual(togRail.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Active Toggle chip StatusRail should highlight AccentPrimary")

		-- 2. Simultaneous Multi-Touch Hold isolation: hold AimKey (touchA) + PeekKey (touchB) at once
		local touchA = makeTouchInput(160, 350)
		local touchB = makeTouchInput(220, 350)
		holdABtn.InputBegan:Fire(touchA)
		holdBBtn.InputBegan:Fire(touchB)
		assertTrue(kpHoldA:GetState(), "AimKey Hold should activate on touchA")
		assertTrue(kpHoldB:GetState(), "PeekKey Hold should activate on touchB")
		assertEqual(holdARail.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Active AimKey rail should use AccentPrimary")
		assertEqual(holdBRail.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Active PeekKey rail should use AccentPrimary")

		-- Release touchA ONLY -> AimKey releases while PeekKey stays active!
		serviceInstances.UserInputService.InputEnded:Fire(touchA, false)
		assertFalse(kpHoldA:GetState(), "Releasing touchA must deactivate AimKey")
		assertTrue(kpHoldB:GetState(), "Releasing touchA must NOT deactivate concurrent PeekKey")

		-- Release touchB -> PeekKey releases cleanly
		serviceInstances.UserInputService.InputEnded:Fire(touchB, false)
		assertFalse(kpHoldB:GetState(), "Releasing touchB must deactivate PeekKey")
		assertEqual(#holdAEvents, 2, "AimKey should fire true then false")
		assertEqual(#holdBEvents, 2, "PeekKey should fire true then false")

		-- 3. Keypress mode fires true on press and false on release
		local touchPress = makeTouchInput(280, 350)
		pressBtn.InputBegan:Fire(touchPress)
		assertTrue(kpPress:GetState(), "Keypress chip should be active while held")
		serviceInstances.UserInputService.InputEnded:Fire(touchPress, false)
		assertFalse(kpPress:GetState(), "Keypress chip should release on InputEnded")
		assertEqual(#keypressEvents, 2, "Keypress should fire true then false")

		-- 4. Always mode renders active and ignores taps
		assertEqual(alwaysRail.BackgroundColor3, Library.Theme.Current.AccentPrimary, "Always chip should render active")
		local touchAlways = makeTouchInput(340, 350)
		alwaysBtn.InputBegan:Fire(touchAlways)
		serviceInstances.UserInputService.InputEnded:Fire(touchAlways, false)
		assertTrue(kpAlways:GetState(), "Always chip must remain active on tap")

		Library:Unload()
	end)
end)

describe("Phase 4: ActionDock Customization, Dragging & Viewport Clamping", function()
	test("applies ActionDockConfig orientation/metrics/colors, drags via DragHandle, and clamps on resize", function()
		resetEnv(false, true, 1280, 720, 0)
		local Library = loadDevoidBundle(env)
		local posEvents: { any } = {}
		local customAccent = Color3Mock.fromRGB(0, 230, 160)

		local window = Library:CreateWindow({
			Title = "DockCustom",
			AutoShow = false,
			FlipAnimation = false,
			ActionDock = {
				Enabled = "Always",
				Orientation = "Vertical",
				ShowMode = true,
				ButtonHeight = 44,
				MinButtonWidth = 88,
				Spacing = 6,
				AccentColor = customAccent,
				Position = env.UDim2.fromOffset(300, 300),
				OnPositionChanged = function(pos)
					table.insert(posEvents, pos)
				end,
			},
		})
		local tab = window:AddTab("Misc")
		local group = tab:AddLeftGroupbox("Utils")
		group:AddLabel("Freecam"):AddKeyPicker("FreecamKey", {
			Text = "Freecam",
			Mode = "Toggle",
			PinToMobile = true,
		})

		local dockFrame = Library:GetActionDockFrame() :: any
		local chip = findDescendant(dockFrame, function(c) return c.Name == "ActionChip_FreecamKey" end)
		local chipLabel = findDescendant(chip, function(c) return c.Name == "ChipLabel" end)
		local chipContainer = findDescendant(dockFrame, function(c) return c.Name == "ChipContainer" end)
		local chipLayout = findDescendant(chipContainer, function(c) return c.ClassName == "UIListLayout" end)
		local dragHandle = findDescendant(dockFrame, function(c) return c.Name == "DragHandle" end)

		assertTrue(dockFrame.Visible, "Enabled = 'Always' should show dock on Desktop")
		assertEqual(chipLayout.FillDirection, env.Enum.FillDirection.Vertical, "Vertical orientation should set Vertical FillDirection")
		assertEqual(chipLayout.Padding.Offset, 6, "Custom Spacing = 6 should apply")
		assertEqual(chip.Size.X.Offset, 88, "Custom MinButtonWidth = 88 should apply")
		assertEqual(chip.Size.Y.Offset, 44, "Custom ButtonHeight = 44 should apply")
		local labelConstraint = findDescendant(chipLabel, function(c) return c.ClassName == "UISizeConstraint" and c.Parent == chipLabel end)
		assertTrue(labelConstraint ~= nil, "UISizeConstraint must live on ChipLabel so ChipInner fills 100% of ChipOuter width")
		assertEqual(labelConstraint.MinSize.X, 86, "ChipLabel MinSize.X must equal MinButtonWidth - 2 (86) to prevent empty inner gap")
		assertEqual(chipLabel.Text, "freecam · toggle", "ShowMode = true should display mode suffix")

		-- Dragging via DragHandle repositions & emits OnPositionChanged once
		local dragInput = makeTouchInput(305, 305)
		dragHandle.InputBegan:Fire(dragInput)
		dragInput.Position = { X = 405, Y = 355, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(dragInput)
		assertEqual(#posEvents, 0, "OnPositionChanged must wait until drag release")
		serviceInstances.UserInputService.InputEnded:Fire(dragInput, false)
		assertEqual(#posEvents, 1, "DragHandle release must emit OnPositionChanged once")
		assertEqual(dockFrame.Position.X.Offset, 400, "Dock X should move +100px")

		-- Shrink viewport to 360x300 -> clamps dock inside bounds
		local screenGui = window.MainFrame.Parent
		screenGui.AbsoluteSize = env.Vector2.new(360, 300)
		assertTrue(dockFrame.Position.X.Offset <= 360 - 8, "Viewport shrink should clamp ActionDock X")

		-- Unmoved ActionDock re-anchors cleanly centered across viewport rotation/resize
		Library:Unload()
		resetEnv(true, false, 844, 390, 24)
		local LibraryRot = loadDevoidBundle(env)
		local winRot = LibraryRot:CreateWindow({ Title = "DockRotate", AutoShow = false, FlipAnimation = false })
		winRot:AddTab("T"):AddLeftGroupbox("G"):AddLabel("A"):AddKeyPicker("AK", { PinToMobile = true })
		local dockRot = LibraryRot:GetActionDockFrame() :: any
		local sgRot = winRot.MainFrame.Parent
		sgRot.AbsoluteSize = env.Vector2.new(300, 844)
		sgRot.AbsoluteSize = env.Vector2.new(844, 390)
		assertEqual(dockRot.Position.X.Scale, 0.5, "Unmoved ActionDock should re-anchor centered at X.Scale = 0.5 after rotation")
		assertEqual(dockRot.Position.X.Offset, 0, "Unmoved ActionDock should re-anchor centered at X.Offset = 0 after rotation")
		LibraryRot:Unload()
	end)
end)

describe("Phase 4: Config Persistence (Serializer + SaveManager) & Unload Drain", function()
	test("round-trips pinned KeyPickers via SaveManager, preserves legacy compatibility, and drains active holds on Unload", function()
		resetEnv(true, false, 844, 390, 24)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "DockPersist",
			AutoShow = false,
			FlipAnimation = false,
		})
		local tab = window:AddTab("Config")
		local group = tab:AddLeftGroupbox("Binds")
		local kp1 = group:AddLabel("Fly"):AddKeyPicker("FlyKey", {
			Default = "F",
			Mode = "Toggle",
			PinToMobile = true,
		})
		local kp2 = group:AddLabel("Noclip"):AddKeyPicker("NoclipKey", {
			Default = "N",
			Mode = "Hold",
			PinToMobile = false,
		})

		local saveMgr = Library.SaveManager
		saveMgr:SetFolder("DevoidTest")
		local okSave = saveMgr:Save("mobile_dock")
		assertTrue(okSave, "SaveManager:Save should succeed")

		-- Verify unpinned entry omits `pinned` in JSON while pinned entry includes `"pinned":true`
		local rawJson = virtualFiles["DevoidTest/settings/mobile_dock.json"]
		assertTrue(rawJson ~= nil, "Saved JSON file should exist")
		assertTrue(string.find(rawJson, '"pinned":true', 1, true) ~= nil, "Pinned KeyPicker should serialize pinned=true")

		-- Swap pins in memory, then load legacy payload without pinned field -> cleanly unpins both
		kp1:SetPinned(false)
		kp2:SetPinned(true)
		virtualFiles["DevoidTest/settings/legacy.json"] = '{"version":1,"objects":[{"type":"KeyPicker","idx":"FlyKey","key":"G","mode":"Hold"}]}'
		local okLegacy = saveMgr:Load("legacy")
		assertTrue(okLegacy, "Loading legacy config without pinned field should succeed")
		assertFalse(kp1:IsPinned(), "Legacy KeyPicker entry without pinned must default to unpinned")

		-- Reload saved config -> restores FlyKey pinned and NoclipKey unpinned, preserving keys and updating Touch pills
		local okReload = saveMgr:Load("mobile_dock")
		assertTrue(okReload, "Reloading mobile_dock config should succeed")
		assertTrue(kp1:IsPinned(), "Reloaded config must restore FlyKey pinned = true")
		assertFalse(kp2:IsPinned(), "Reloaded config must keep NoclipKey pinned = false")
		assertEqual(kp1.Value, "F", "Reloaded config must preserve desktop keybind 'F' in memory")
		assertEqual(kp2.Value, "N", "Reloaded config must preserve desktop keybind 'N' in memory")
		local kp1Badge = findDescendant(group.Body, function(c) return c.Name == "KeyPicker_FlyKey" end)
		local kp1Btn = findDescendant(kp1Badge, function(c) return c.ClassName == "TextButton" end)
		local kp2Badge = findDescendant(group.Body, function(c) return c.Name == "KeyPicker_NoclipKey" end)
		local kp2Btn = findDescendant(kp2Badge, function(c) return c.ClassName == "TextButton" end)
		assertEqual(kp1Btn.Text, "pinned", "SaveManager reload must refresh FlyKey Touch badge to 'pinned'")
		assertEqual(kp2Btn.Text, "dock", "SaveManager reload must refresh NoclipKey Touch badge to 'dock'")
		assertEqual(#Library:GetPinnedActions(), 1, "GetPinnedActions should reflect reloaded pins")

		-- Verify Unload drains active Hold touch without leaving stuck state or dangling signals
		kp2:SetPinned(true)
		local dockFrame = Library:GetActionDockFrame() :: any
		local holdBtn = findDescendant(dockFrame, function(c) return c.Name == "ActionChip_NoclipKey" end)
		local hitBtn = findDescendant(holdBtn, function(c) return c.Name == "ChipButton" end)
		hitBtn.InputBegan:Fire(makeTouchInput(200, 350))
		assertTrue(kp2:GetState(), "NoclipKey Hold should be active before Unload")

		Library:Unload()
		assertFalse(kp2:GetState(), "Library:Unload must drain active Hold touch releases cleanly")
		assertNil(Library:GetActionDockFrame(), "Unload must clear ActionDockFrame")
		assertEqual(#Library:GetPinnedActions(), 0, "Unload must clear actionDockEntries")
		for _, sig in activeSignals do
			assertFalse(sig.Connected, "Unload must disconnect all tracked signals")
		end
	end)
end)

describe("Phase 4: Floating Layout Mode, Live Reparenting, Cascade & Locked Multi-Touch", function()
	test("reparents chips cleanly between Dock and Floating, spaces non-overlapping cascade, and keeps locked multi-touch active", function()
		resetEnv(true, false, 844, 390, 24)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "FloatingSwitch",
			AutoShow = false,
			FlipAnimation = false,
		})
		local tab = window:AddTab("Combat")
		local group = tab:AddLeftGroupbox("Binds")

		local tog = group:AddToggle("SpeedTog", { Text = "Speed", Default = false })
		local kpA = tog:AddKeyPicker("SpeedKey", {
			Mode = "Toggle",
			SyncToggleState = true,
			PinToMobile = true,
		})
		local kpB = group:AddLabel("Aim"):AddKeyPicker("AimKey", {
			Mode = "Hold",
			PinToMobile = true,
		})
		local kpC = group:AddLabel("Peek"):AddKeyPicker("PeekKey", {
			Mode = "Hold",
			PinToMobile = true,
		})

		assertEqual(Library:GetActionDockLayout(), "Dock", "Default ActionDock layout must remain 'Dock'")
		assertTrue(Library:IsActionDockLocked(), "ActionDock must default to Locked = true")
		assertFalse(Library:SetActionDockLayout("InvalidLayout" :: any), "Invalid layout string must return false")

		local dockFrame = Library:GetActionDockFrame() :: any
		local hudLayer = dockFrame.Parent
		local floatingLayer = findDescendant(hudLayer, function(c) return c.Name == "ActionDockFloating" end)
		local chipContainer = findDescendant(dockFrame, function(c) return c.Name == "ChipContainer" end)
		local chipA = findDescendant(dockFrame, function(c) return c.Name == "ActionChip_SpeedKey" end)
		local chipB = findDescendant(dockFrame, function(c) return c.Name == "ActionChip_AimKey" end)
		local chipC = findDescendant(dockFrame, function(c) return c.Name == "ActionChip_PeekKey" end)
		local btnA = findDescendant(chipA, function(c) return c.Name == "ChipButton" end)
		local btnB = findDescendant(chipB, function(c) return c.Name == "ChipButton" end)
		local btnC = findDescendant(chipC, function(c) return c.Name == "ChipButton" end)

		-- Switch live to Floating -> reuses existing chip instances (no recreation) and swaps container visibility
		assertTrue(Library:SetActionDockLayout("Floating"), "SetActionDockLayout('Floating') should succeed")
		assertEqual(Library:GetActionDockLayout(), "Floating", "GetActionDockLayout should report 'Floating'")
		assertFalse(dockFrame.Visible, "Docked bar must hide in Floating layout")
		assertTrue(floatingLayer.Visible, "Floating layer must become visible in Touch mode with pinned actions")
		assertEqual(chipA.Parent, floatingLayer, "ChipA must reparent to ActionDockFloating")
		assertEqual(chipB.Parent, floatingLayer, "ChipB must reparent to ActionDockFloating")
		assertEqual(chipC.Parent, floatingLayer, "ChipC must reparent to ActionDockFloating")

		-- Verify non-overlapping default vertical cascade in right thumb zone (slot 1 sits cleanly above slot 0)
		local yA = chipA.Position.Y.Scale * 390 + chipA.Position.Y.Offset
		local yB = chipB.Position.Y.Scale * 390 + chipB.Position.Y.Offset
		local yC = chipC.Position.Y.Scale * 390 + chipC.Position.Y.Offset
		assertTrue(yB + 36 <= yA, "Floating slot 1 must stack cleanly above slot 0 without Y overlap")
		assertTrue(yC + 36 <= yB, "Floating slot 2 must stack cleanly above slot 1 without Y overlap")

		-- Desktop Auto mode hides Floating layer; Touch restores it
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.MouseMovement)
		assertFalse(floatingLayer.Visible, "Auto Floating layer must hide on Desktop")
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Touch)
		assertTrue(floatingLayer.Visible, "Auto Floating layer must reappear on Touch")

		-- Locked Floating mode fires Toggle and concurrent multi-touch Hold cleanly without dragging
		local startPosA = chipA.Position
		local touchToggle = makeTouchInput(760, 260)
		btnA.InputBegan:Fire(touchToggle)
		touchToggle.Position = { X = 700, Y = 220, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(touchToggle)
		serviceInstances.UserInputService.InputEnded:Fire(touchToggle, false)
		assertTrue(kpA:GetState(), "Locked floating Toggle chip must trigger on tap")
		assertEqual(chipA.Position, startPosA, "Locked floating chip must NOT drag on pointer move")

		local holdTouchB = makeTouchInput(760, 215)
		local holdTouchC = makeTouchInput(760, 175)
		btnB.InputBegan:Fire(holdTouchB)
		btnC.InputBegan:Fire(holdTouchC)
		assertTrue(kpB:GetState(), "Floating Hold chip B should activate on holdTouchB")
		assertTrue(kpC:GetState(), "Floating Hold chip C should activate concurrently on holdTouchC")
		serviceInstances.UserInputService.InputEnded:Fire(holdTouchB, false)
		assertFalse(kpB:GetState(), "Releasing holdTouchB must deactivate chip B")
		assertTrue(kpC:GetState(), "Releasing holdTouchB must NOT deactivate concurrent chip C")
		serviceInstances.UserInputService.InputEnded:Fire(holdTouchC, false)
		assertFalse(kpC:GetState(), "Releasing holdTouchC must deactivate chip C")

		-- Switch back to Dock -> reparents back cleanly and hides Floating layer
		assertTrue(Library:SetActionDockLayout("Dock"), "Switching back to 'Dock' should succeed")
		assertTrue(dockFrame.Visible, "Docked bar must reappear on switching back to 'Dock'")
		assertFalse(floatingLayer.Visible, "Floating layer must hide when switched back to 'Dock'")
		assertEqual(chipA.Parent, chipContainer, "ChipA must reparent back to ChipContainer")

		Library:Unload()
	end)
end)

describe("Phase 4: Floating Edit Lock/Unlock, Drag Clamp, Position APIs & Unload Reset", function()
	test("drains active Hold on unlock, prevents trigger while dragging, clamps to safe inset, and resets cleanly on Unload", function()
		resetEnv(true, false, 844, 390, 24)
		local Library = loadDevoidBundle(env)
		local btnEvents: { { idx: string, pos: any } } = {}

		local window = Library:CreateWindow({
			Title = "FloatingEdit",
			AutoShow = false,
			FlipAnimation = false,
			ActionDock = {
				Layout = "Floating",
				Locked = true,
				ButtonPositions = {
					HoldKey = env.UDim2.fromOffset(180, 160),
				},
				OnButtonPositionChanged = function(idx, pos)
					table.insert(btnEvents, { idx = idx, pos = pos })
				end,
			},
		})
		local tab = window:AddTab("Combat")
		local kp = tab:AddLeftGroupbox("Actions"):AddLabel("Hold"):AddKeyPicker("HoldKey", {
			Mode = "Hold",
			PinToMobile = true,
		})

		local dockFrame = Library:GetActionDockFrame() :: any
		local floatingLayer = findDescendant(dockFrame.Parent, function(c) return c.Name == "ActionDockFloating" end)
		local chip = findDescendant(floatingLayer, function(c) return c.Name == "ActionChip_HoldKey" end)
		local btn = findDescendant(chip, function(c) return c.Name == "ChipButton" end)
		local rail = findDescendant(chip, function(c) return c.Name == "StatusRail" end)

		assertEqual(chip.Position.X.Offset, 180, "Pre-configured ButtonPositions X should apply on chip creation")
		assertEqual(chip.Position.Y.Offset, 160, "Pre-configured ButtonPositions Y should apply on chip creation")

		-- Start active Hold while locked, then unlock -> active Hold drains immediately & chip shows edit StatusWarning
		local activeHold = makeTouchInput(190, 170)
		btn.InputBegan:Fire(activeHold)
		assertTrue(kp:GetState(), "HoldKey must activate while Floating mode is Locked")

		Library:SetActionDockLocked(false)
		assertFalse(Library:IsActionDockLocked(), "SetActionDockLocked(false) must unlock layout")
		assertFalse(kp:GetState(), "Unlocking layout mid-hold must drain active Hold touch cleanly")
		assertEqual(rail.BackgroundColor3, Library.Theme.Current.StatusWarning, "Unlocked edit mode must highlight chip rail with StatusWarning")
		serviceInstances.UserInputService.InputEnded:Fire(activeHold, false)

		-- Dragging unlocked floating chip moves it without triggering Hold, clamps Y to top safe inset (24 + 8 = 32), and fires callback once
		local dragTouch = makeTouchInput(190, 170)
		btn.InputBegan:Fire(dragTouch)
		assertFalse(kp:GetState(), "Touching unlocked floating chip must NOT trigger Hold keybind")
		dragTouch.Position = { X = 290, Y = 5, Z = 0 } -- deltaX=+100 -> 280; deltaY=-165 -> -5 (clamps to 32)
		serviceInstances.UserInputService.InputChanged:Fire(dragTouch)
		assertEqual(#btnEvents, 0, "OnButtonPositionChanged must wait until drag release")
		serviceInstances.UserInputService.InputEnded:Fire(dragTouch, false)

		assertEqual(#btnEvents, 1, "Releasing floating drag must invoke OnButtonPositionChanged once")
		assertEqual(btnEvents[1].idx, "HoldKey", "OnButtonPositionChanged must report dragged KeyPicker Idx")
		assertEqual(chip.Position.X.Offset, 280, "Dragged floating chip X should move to 280")
		assertEqual(chip.Position.Y.Offset, 32, "Dragged floating chip top Y must clamp below GuiInset (24 + 8 = 32)")
		assertEqual(Library:GetActionButtonPositions().HoldKey.X.Offset, 280, "GetActionButtonPositions must persist dragged position")

		-- Re-lock restores normal border & Hold behavior
		Library:SetActionDockLocked(true)
		assertTrue(Library:IsActionDockLocked(), "SetActionDockLocked(true) must re-lock")
		assertEqual(rail.BackgroundColor3, Library.Theme.Current.BorderStrong, "Locked idle chip must restore BorderStrong rail")
		local testHold = makeTouchInput(290, 40)
		btn.InputBegan:Fire(testHold)
		assertTrue(kp:GetState(), "Locked floating chip must trigger Hold keybind again")
		serviceInstances.UserInputService.InputEnded:Fire(testHold, false)
		assertFalse(kp:GetState(), "Releasing Hold touch must deactivate")

		-- Runtime SetActionButtonPosition, viewport shrink clamping & ResetActionButtonPositions
		assertTrue(Library:SetActionButtonPosition("HoldKey", env.UDim2.fromOffset(780, 300)), "SetActionButtonPosition should succeed")
		local screenGui = window.MainFrame.Parent
		screenGui.AbsoluteSize = env.Vector2.new(400, 300)
		assertTrue(chip.Position.X.Offset + 56 <= 400 - 8, "Viewport shrink must clamp floating chip inside 400px width")

		Library:ResetActionButtonPositions()
		assertNil(Library:GetActionButtonPositions().HoldKey, "ResetActionButtonPositions must clear stored positions")

		-- Unload & fresh re-init resets Floating defaults back to Dock + Locked
		Library:Unload()
		resetEnv(true, false, 844, 390, 24)
		local Library2 = loadDevoidBundle(env)
		Library2:CreateWindow({ Title = "FreshDock", AutoShow = false, FlipAnimation = false })
		assertEqual(Library2:GetActionDockLayout(), "Dock", "Fresh re-init must reset ActionDock layout to 'Dock'")
		assertTrue(Library2:IsActionDockLocked(), "Fresh re-init must reset ActionDock Locked to true")
		assertNil(next(Library2:GetActionButtonPositions()), "Fresh re-init must clear floating button positions")
		Library2:Unload()
	end)
end)

print("\n=======================================================")
print(string.format("Phase 4 ActionDock Suite: %d Total | %d Passed | %d Failed", testCount, passCount, failCount))
print("=======================================================")
if failCount > 0 then
	error(string.format("Phase 4 ActionDock suite failed with %d error(s)", failCount), 0)
end
