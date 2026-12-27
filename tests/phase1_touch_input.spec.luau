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

-- Isolated Roblox + SUNC virtual environment with deterministic timer queue & multi-touch doubles.
local env = setmetatable({}, { __index = getfenv() })
local activeSignals: { { Connected: boolean } } = {}
local mockClockSeconds = 0
local scheduledTimers: { { id: number, fireAt: number, fn: () -> (), cancelled: boolean } } = {}
local nextTimerId = 0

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

local function advanceMockClock(deltaSeconds: number)
	mockClockSeconds += deltaSeconds
	while true do
		local dueIndex: number? = nil
		local earliest = math.huge
		for idx, timer in scheduledTimers do
			if not timer.cancelled and timer.fireAt <= mockClockSeconds and timer.fireAt < earliest then
				earliest = timer.fireAt
				dueIndex = idx
			end
		end
		if dueIndex == nil then
			break
		end
		local timer = table.remove(scheduledTimers, dueIndex) :: any
		if timer and not timer.cancelled then
			timer.fn()
		end
	end
end

local function resetMockTimers()
	mockClockSeconds = 0
	table.clear(scheduledTimers)
	nextTimerId = 0
end

local focusedTextBox: any = nil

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
		_absoluteSize = if className == "ScreenGui" then { X = 1280, Y = 720 } else { X = 200, Y = 32 },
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
	function instance:CaptureFocus()
		self._capturedFocus = true
	end
	function instance:ReleaseFocus(submitted: boolean?)
		self._releasedFocus = true
		if focusedTextBox == self then
			focusedTextBox = nil
		end
		self.FocusLost:Fire(submitted == true)
	end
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
	delay = function(seconds, fn)
		nextTimerId += 1
		local timer = {
			id = nextTimerId,
			fireAt = mockClockSeconds + (seconds or 0),
			fn = fn,
			cancelled = false,
		}
		table.insert(scheduledTimers, timer)
		return timer
	end,
	cancel = function(handle)
		if type(handle) == "table" then
			handle.cancelled = true
		end
	end,
}

local guidCounter = 0
local lastClipboardText = ""
local mockGuiInset = { X = 0, Y = 0 }
local mockPlayers = { { Name = "LocalTester" } }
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
		GetFocusedTextBox = function() return focusedTextBox end,
		GetMouseLocation = function() return { X = 120, Y = 240 } end,
	},
	GuiService = {
		GetGuiInset = function()
			return { X = mockGuiInset.X, Y = mockGuiInset.Y }, { X = mockGuiInset.X, Y = mockGuiInset.Y }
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
env.setclipboard = function(text) lastClipboardText = tostring(text) end

local createdDrawings: { any } = {}
env.Drawing = {
	new = function(kind: string)
		local obj = {
			Kind = kind,
			Visible = false,
			Filled = false,
			Thickness = 1,
			Transparency = 1,
			ZIndex = 1,
			Color = Color3Mock.new(0, 0, 0),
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

local function makeMouseButton1Input(x: number, y: number)
	return {
		UserInputType = env.Enum.UserInputType.MouseButton1,
		KeyCode = env.Enum.KeyCode.Unknown,
		Position = { X = x, Y = y, Z = 0 },
	}
end

local function resetEnvForTest(touchEnabled: boolean, mouseEnabled: boolean, keyboardEnabled: boolean?)
	resetMockTimers()
	table.clear(createdDrawings)
	table.clear(activeSignals)
	lastClipboardText = ""
	focusedTextBox = nil
	mockGuiInset = { X = 0, Y = 0 }
	serviceInstances.UserInputService.InputBegan:Clear()
	serviceInstances.UserInputService.InputChanged:Clear()
	serviceInstances.UserInputService.InputEnded:Clear()
	serviceInstances.UserInputService.LastInputTypeChanged:Clear()
	serviceInstances.RunService.RenderStepped:Clear()
	serviceInstances.RunService.Heartbeat:Clear()
	serviceInstances.UserInputService.TouchEnabled = touchEnabled
	serviceInstances.UserInputService.MouseEnabled = mouseEnabled
	serviceInstances.UserInputService.KeyboardEnabled = keyboardEnabled
	serviceInstances.UserInputService.MouseIconEnabled = true
end

describe("Phase 1: Event-Driven InputMode & Developer Customization APIs", function()
	test("detects Android/emulator spoofed-mouse Touch vs touchscreen Windows laptop cleanly on startup", function()
		resetEnvForTest(true, true, false)
		local LibraryAndroid = loadDevoidBundle(env)
		LibraryAndroid:CreateWindow({ Title = "AndroidStartup", AutoShow = false, FlipAnimation = false })
		assertEqual(LibraryAndroid:GetInputMode(), "Touch", "Touch + MouseEnabled + KeyboardEnabled=false must resolve to Touch")
		assertTrue(LibraryAndroid:IsTouchInput(), "IsTouchInput() must be true for keyboardless Touch device")
		LibraryAndroid:Unload()

		resetEnvForTest(true, true, true)
		local LibraryLaptop = loadDevoidBundle(env)
		LibraryLaptop:CreateWindow({ Title = "LaptopStartup", AutoShow = false, FlipAnimation = false })
		assertEqual(LibraryLaptop:GetInputMode(), "Desktop", "Touch + MouseEnabled + KeyboardEnabled=true must remain Desktop")
		assertFalse(LibraryLaptop:IsTouchInput(), "IsTouchInput() must stay false for touchscreen laptop")
		LibraryLaptop:Unload()
	end)

	test("auto-detects Touch vs Desktop, reacts to LastInputTypeChanged, and supports manual overrides + clamping", function()
		resetEnvForTest(true, false)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "Phase1",
			AutoShow = false,
			FlipAnimation = false,
			LongPressDuration = 0.35,
			TouchDragThreshold = 10,
		})
		assertTrue(window ~= nil, "Window should be created")
		assertEqual(Library:GetInputMode(), "Touch", "Touch-only device should auto-resolve to Touch mode")
		assertTrue(Library:IsTouchInput(), "IsTouchInput() should return true in Touch mode")
		assertEqual(Library:GetInputModePreference(), "Auto", "Default preference should be Auto")

		local modeEvents: { string } = {}
		local unsubscribe = Library:OnInputModeChanged(function(nextMode)
			table.insert(modeEvents, nextMode)
		end)

		-- Switching via LastInputTypeChanged in Auto mode triggers event-driven transition
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.MouseMovement)
		assertEqual(Library:GetInputMode(), "Desktop", "MouseMovement should switch Auto mode to Desktop")
		assertEqual(#modeEvents, 1, "Mode change listener should fire once on transition")
		assertEqual(modeEvents[1], "Desktop", "Listener should receive 'Desktop'")

		-- Repeated desktop input should NOT fire duplicate transition events
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Keyboard)
		assertEqual(#modeEvents, 1, "Duplicate same-mode LastInputTypeChanged must not re-fire listeners")

		-- Touch input switches back to Touch
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Touch)
		assertEqual(Library:GetInputMode(), "Touch", "Touch input should switch Auto mode back to Touch")
		assertEqual(#modeEvents, 2, "Listener should receive second transition")
		assertEqual(modeEvents[2], "Touch", "Listener should receive 'Touch'")

		-- Manual Desktop override blocks LastInputTypeChanged auto-switching
		assertTrue(Library:SetInputMode("Desktop"), "SetInputMode('Desktop') should succeed")
		assertEqual(#modeEvents, 3, "SetInputMode('Desktop') should notify transition from Touch to Desktop")
		assertEqual(Library:GetInputMode(), "Desktop", "Manual override should resolve to Desktop")
		assertEqual(Library:GetInputModePreference(), "Desktop", "Preference should reflect manual override")
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Touch)
		assertEqual(Library:GetInputMode(), "Desktop", "Manual Desktop override must ignore Touch auto-detection")

		-- Invalid mode rejected
		assertFalse(Library:SetInputMode("Gamepad" :: any), "Unsupported InputMode string should return false")

		-- Unsubscribe stops further callbacks
		unsubscribe()
		assertTrue(Library:SetInputMode("Touch"), "SetInputMode('Touch') should succeed")
		assertEqual(#modeEvents, 3, "Unsubscribed listener must not receive further events")

		-- Clamping & validation for developer timing/threshold setters
		assertTrue(Library:SetLongPressDuration(0.05), "SetLongPressDuration should accept finite number and clamp")
		assertFalse(Library:SetLongPressDuration(0 / 0), "SetLongPressDuration should reject NaN")
		assertTrue(Library:SetTouchDragThreshold(100), "SetTouchDragThreshold should accept finite number and clamp")
		assertFalse(Library:SetTouchDragThreshold(math.huge), "SetTouchDragThreshold should reject Infinity")

		Library:Unload()
	end)
end)

describe("Phase 1: Multi-Touch Pointer Isolation on Window, Resize & HUD", function()
	test("isolates active Touch drag on MainWindow, ResizeGrip, and Watermark from concurrent secondary touches", function()
		resetEnvForTest(true, false)
		local Library = loadDevoidBundle(env)
		local watermarkChanges: { any } = {}
		Library:SetWatermarkConfig({
			Position = env.UDim2.fromOffset(20, 20),
			OnPositionChanged = function(pos)
				table.insert(watermarkChanges, pos)
			end,
		})
		Library:SetWatermarkVisibility(true)

		local window = Library:CreateWindow({
			Title = "MultiTouch",
			Size = env.Vector2.new(700, 480),
			Position = env.UDim2.fromOffset(100, 100),
			AutoShow = true,
			FlipAnimation = false,
		})
		local topHeader = findDescendant(window.MainFrame, function(c) return c.Name == "TopHeader" end)
		local resizeGrip = findDescendant(window.MainFrame, function(c) return c.Name == "ResizeGrip" end)

		-- 1. MainWindow drag locked to touchA while touchB moves and ends elsewhere
		local touchA = makeTouchInput(150, 120)
		local touchB = makeTouchInput(40, 40)
		topHeader.InputBegan:Fire(touchA)

		-- Unrelated touchB moves & ends: must NOT move window or cancel touchA
		touchB.Position = { X = 900, Y = 900, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(touchB)
		assertEqual(window.MainFrame.Position.X.Offset, 100, "Secondary touch movement must not move window")
		serviceInstances.UserInputService.InputEnded:Fire(touchB, false)

		-- Now touchA moves +60px X, +40px Y
		touchA.Position = { X = 210, Y = 160, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(touchA)
		assertEqual(window.MainFrame.Position.X.Offset, 160, "Tracked touchA should move MainFrame X")
		assertEqual(window.MainFrame.Position.Y.Offset, 140, "Tracked touchA should move MainFrame Y")
		serviceInstances.UserInputService.InputEnded:Fire(touchA, false)

		-- Subsequent movement after touchA ended does nothing
		touchA.Position = { X = 300, Y = 300, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(touchA)
		assertEqual(window.MainFrame.Position.X.Offset, 160, "MainFrame must stop dragging after touchA ends")

		-- 2. ResizeGrip drag via Touch with touchB isolation
		local resizeTouch = makeTouchInput(860, 620)
		local strayTouch = makeTouchInput(10, 10)
		resizeGrip.InputBegan:Fire(resizeTouch)
		strayTouch.Position = { X = 200, Y = 200, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(strayTouch)
		assertEqual(window.MainFrame.Size.X.Offset, 700, "Stray touch must not resize window")

		resizeTouch.Position = { X = 900, Y = 660, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(resizeTouch)
		assertEqual(window.MainFrame.Size.X.Offset, 740, "Tracked touch should widen window")
		assertEqual(window.MainFrame.Size.Y.Offset, 520, "Tracked touch should heighten window")
		serviceInstances.UserInputService.InputEnded:Fire(resizeTouch, false)

		-- 3. Watermark HUD drag via Touch fires OnPositionChanged on release
		local wmFrame = Library.WatermarkFrame
		local wmTouch = makeTouchInput(30, 30)
		wmFrame.InputBegan:Fire(wmTouch)
		wmTouch.Position = { X = 110, Y = 80, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(wmTouch)
		assertEqual(#watermarkChanges, 0, "OnPositionChanged must wait until drag release")
		serviceInstances.UserInputService.InputEnded:Fire(wmTouch, false)
		assertEqual(#watermarkChanges, 1, "Watermark touch release should emit OnPositionChanged once")
		assertEqual(wmFrame.Position.X.Offset, 100, "Watermark X should update from Touch drag")

		Library:Unload()
	end)
end)

describe("Phase 1: Slider 3-State Touch FSM & Desktop Parity", function()
	test("handles quick tap, drag past deadzone, and stationary long-press exact edit without mutating pre-hold value", function()
		resetEnvForTest(true, false)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "SliderTouch",
			AutoShow = true,
			FlipAnimation = false,
			LongPressDuration = 0.40,
			TouchDragThreshold = 8,
		})
		local tab = window:AddTab("Main")
		local group = tab:AddLeftGroupbox("Sliders")
		local slider = group:AddSlider("Speed", {
			Text = "Speed",
			Default = 25,
			Min = 0,
			Max = 100,
			Rounding = 0,
		})

		local sliderOuter = findDescendant(slider.DisplayLabel.Parent.Parent, function(c) return true end) -- sanity via parent chain
		local sliderInner = slider.DisplayLabel.Parent
		sliderOuter = sliderInner.Parent
		sliderOuter.AbsolutePosition = { X = 100, Y = 100 }
		sliderOuter.AbsoluteSize = { X = 200, Y = 15 }
		local hitButton = findDescendant(sliderInner, function(c) return c.ClassName == "TextButton" end)
		local editBox = findDescendant(sliderInner, function(c) return c.ClassName == "TextBox" end)

		-- 1. Quick tap at 75% (X = 250) -> updates on release without triggering editBox
		local tapTouch = makeTouchInput(250, 108)
		hitButton.InputBegan:Fire(tapTouch)
		assertEqual(slider.Value, 25, "Slider value must not mutate on Touch InputBegan before tap/drag resolves")
		advanceMockClock(0.10)
		assertFalse(editBox.Visible, "Short hold (< LongPressDuration) must not open exact editBox")
		serviceInstances.UserInputService.InputEnded:Fire(tapTouch, false)
		assertEqual(slider.Value, 75, "Quick tap release should jump slider to 75")
		advanceMockClock(0.50)
		assertFalse(editBox.Visible, "Cancelled tap timer must never fire after release")

		-- 2. Drag past threshold cancels long-press and scrubs live while ignoring stray touch
		local dragTouch = makeTouchInput(250, 108)
		local strayTouch = makeTouchInput(10, 10)
		hitButton.InputBegan:Fire(dragTouch)

		-- Micro jitter < 8px must NOT start drag or cancel long-press
		dragTouch.Position = { X = 254, Y = 110, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(dragTouch)
		assertEqual(slider.Value, 75, "Sub-threshold micro jitter should not scrub slider")

		-- Stray touch moves far away: must be ignored
		strayTouch.Position = { X = 100, Y = 108, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(strayTouch)
		assertEqual(slider.Value, 75, "Secondary touch must not scrub active slider")

		-- Real drag to 200px (50%) -> cancels long-press and scrubs to 50
		dragTouch.Position = { X = 200, Y = 108, Z = 0 }
		serviceInstances.UserInputService.InputChanged:Fire(dragTouch)
		assertEqual(slider.Value, 50, "Drag past threshold should scrub slider to 50")
		advanceMockClock(0.50)
		assertFalse(editBox.Visible, "Dragging past threshold must cancel long-press timer")
		serviceInstances.UserInputService.InputEnded:Fire(dragTouch, false)

		-- 3. Stationary long-press opens exact editBox while keeping Value == 50, commits typed value
		local holdTouch = makeTouchInput(120, 108) -- 10% position, but user intends long-press, not jump to 10!
		hitButton.InputBegan:Fire(holdTouch)
		advanceMockClock(0.45)
		assertTrue(editBox.Visible, "Stationary long-press must open exact editBox")
		assertEqual(slider.Value, 50, "Long-press must preserve original slider value (50) instead of jumping to tap X")
		serviceInstances.UserInputService.InputEnded:Fire(holdTouch, false)
		assertEqual(slider.Value, 50, "Releasing after long-press must not trigger quick-tap jump")

		editBox.Text = "88"
		editBox.FocusLost:Fire(true)
		assertFalse(editBox.Visible, "editBox should hide on FocusLost")
		assertEqual(slider.Value, 88, "Exact typed value 88 should commit on FocusLost")

		-- 4. Desktop right-click still opens editBox
		hitButton.MouseButton2Click:Fire()
		assertTrue(editBox.Visible, "Desktop MouseButton2Click should still open exact editBox")
		editBox.FocusLost:Fire(false)

		Library:Unload()
	end)
end)

describe("Phase 1: KeyPicker Touch Dock Pill, Live Mode Transitions & Popover", function()
	test("renders touch dock/pinned pill while preserving desktop bind, switches live, and omits desktop-only popover actions", function()
		resetEnvForTest(true, false)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "KeyPickerTouch",
			AutoShow = true,
			FlipAnimation = false,
		})
		local tab = window:AddTab("Main")
		local group = tab:AddLeftGroupbox("Binds")
		local toggle = group:AddToggle("Fly", { Text = "Fly", Default = false })
		local keyPicker = toggle:AddKeyPicker("FlyKey", {
			Default = "F6",
			Mode = "Toggle",
			SyncToggleState = true,
		})
		local desktopOnly = group:AddToggle("SilentOnly", { Text = "NoUI", Default = false }):AddKeyPicker("NoUiKey", {
			Default = "RightShift",
			Mode = "Hold",
			PinToMobile = true,
			NoUI = true,
		})

		local keyOuter = findDescendant(toggle.Container, function(c) return c.Name == "KeyPicker_FlyKey" end)
		local keyInner = findDescendant(keyOuter, function(c) return c.Name == "BoxInner" or c.ClassName == "Frame" end)
		local keyStroke = findDescendant(keyOuter, function(c) return c.ClassName == "UIStroke" and c.Parent == keyOuter end)
		local keyButton = findDescendant(keyOuter, function(c) return c.ClassName == "TextButton" end)
		local overlayLayer = findDescendant(window.MainFrame.Parent, function(c) return c.Name == "OverlayLayer" end)

		local noUiOuter = findDescendant(group.Body, function(c) return c.Name == "KeyPicker_NoUiKey" end)
		local noUiButton = findDescendant(noUiOuter, function(c) return c.ClassName == "TextButton" end)

		-- 1. Initial Touch startup renders 'pin' (not 'f6') while preserving desktop keyPicker.Value
		assertEqual(keyButton.Text, "pin", "Initial Touch KeyPicker must show 'pin', never raw bind name")
		assertEqual(keyPicker.Value, "F6", "Touch display must preserve desktop Value 'F6' in memory")
		assertEqual(keyButton.TextColor3, Library.Theme.Current.TextSecondary, "Unpinned touch pill should use TextSecondary")
		assertEqual(keyStroke.Color, Library.Theme.getColor("BorderOuter"), "Unpinned touch pill should use BorderOuter")

		-- NoUI keypickers remain ineligible for ActionDock and never flash raw key names on Touch
		assertFalse(desktopOnly:IsPinned(), "NoUI KeyPicker must stay ineligible for ActionDock pinning")
		assertEqual(noUiButton.Text, "hold", "NoUI KeyPicker on Touch should show mode instead of raw 'RightShift'")

		-- 2. Tapping KeyPicker opens Touch popover with modes + touch-sized PinAction, zero BindKeyAction/ClearKeyAction
		keyButton.MouseButton1Click:Fire()
		assertEqual(keyButton.Text, "pin", "Touch tap must not trap KeyPicker in '...' listening state")

		local holdBtn = findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Text == "hold" end)
		local pinBtn = findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Name == "PinAction" end)
		local bindBtn = findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Name == "BindKeyAction" end)
		local clearBtn = findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Name == "ClearKeyAction" end)
		assertTrue(holdBtn ~= nil and pinBtn ~= nil, "Touch KeyPicker popover must expose mode choices and PinAction")
		assertEqual(holdBtn.Size.Y.Offset, 28, "Touch mode popover items must scale to 28px Touch density height")
		assertEqual(pinBtn.Text, "pin to dock", "Unpinned Touch popover must offer 'pin to dock'")
		assertNil(bindBtn, "Touch popover must omit desktop BindKeyAction")
		assertNil(clearBtn, "Touch popover must omit desktop ClearKeyAction")

		-- Select 'hold' mode -> Mode updates and popover closes
		holdBtn.MouseButton1Click:Fire()
		assertEqual(keyPicker.Mode, "Hold", "Selecting mode in touch popover should update Mode to Hold")

		-- Pin via Touch popover -> badge updates to 'pinned' using the exact same neutral styling as 'pin'
		keyButton.MouseButton1Click:Fire()
		pinBtn = findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Name == "PinAction" end)
		pinBtn.MouseButton1Click:Fire()
		assertTrue(keyPicker:IsPinned(), "Clicking PinAction must pin KeyPicker")
		assertEqual(keyButton.Text, "pinned", "Pinned Touch KeyPicker pill must render 'pinned'")
		assertEqual(keyButton.TextColor3, Library.Theme.Current.TextSecondary, "Pinned pill text must match 'pin' TextSecondary styling")
		assertEqual(keyStroke.Color, Library.Theme.getColor("BorderOuter"), "Pinned pill border must match 'pin' BorderOuter styling")
		assertEqual(keyInner.BackgroundColor3, Library.Theme.Current.BgSurface, "Pinned pill surface must match 'pin' BgSurface styling")

		-- MouseLeave on Touch preserves neutral border cleanly
		keyButton.MouseLeave:Fire()
		assertEqual(keyStroke.Color, Library.Theme.getColor("BorderOuter"), "MouseLeave in Touch mode must keep BorderOuter stroke")

		-- Programmatic SetPinned(false) reverts pill cleanly back to 'pin'
		keyPicker:SetPinned(false)
		assertEqual(keyButton.Text, "pin", "Unpinning must revert Touch pill back to 'pin'")
		assertEqual(keyButton.TextColor3, Library.Theme.Current.TextSecondary, "Unpinned pill must restore TextSecondary")

		-- NoUI popover on Touch omits PinAction
		noUiButton.MouseButton1Click:Fire()
		assertNil(findDescendant(overlayLayer, function(c) return c.Name == "PinAction" end), "NoUI popover must omit PinAction")

		-- 3. Live Desktop <-> Touch switching: Desktop restores 'f6' and enters listening; switching to Touch cancels '...' + closes popover cleanly
		Library:SetInputMode("Desktop")
		assertEqual(keyButton.Text, "f6", "Switching to Desktop must restore saved 'f6' bind label")

		-- Desktop right-click mode popover closes automatically when switching live into Touch
		keyButton.MouseButton2Click:Fire()
		assertTrue(findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Text == "keypress" end) ~= nil, "Desktop mode popover should open")
		Library:SetInputMode("Touch")
		assertNil(findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Text == "keypress" end), "Switching to Touch must dismiss open Desktop mode popover")

		-- Switching into Touch while listening cancels '...' and renders touch pill immediately
		Library:SetInputMode("Desktop")
		keyButton.MouseButton1Click:Fire()
		assertEqual(keyButton.Text, "...", "Desktop click should enter '...' listening state directly")
		Library:SetInputMode("Touch")
		assertEqual(keyButton.Text, "pin", "Switching to Touch must cancel listening '...' and restore touch pill")
		Library:SetInputMode("Desktop")
		keyButton.MouseButton1Click:Fire()
		serviceInstances.UserInputService.InputBegan:Fire({
			UserInputType = env.Enum.UserInputType.Keyboard,
			KeyCode = env.Enum.KeyCode.G,
		}, false)
		assertEqual(keyPicker.Value, "G", "Desktop keyboard capture should bind 'G'")
		assertEqual(keyButton.Text, "g", "Desktop badge should show new 'g' key")

		Library:Unload()
		for _, sig in activeSignals do
			assertFalse(sig.Connected, "Unload must disconnect all tracked signals cleanly")
		end
	end)
end)

describe("Phase 1: ColorPicker Touch Drag, Inline Copy/Paste & Outside-Touch Dismissal", function()
	test("supports touch dragging on SV/Hue/Alpha and inline Copy/Paste buttons across color pickers", function()
		resetEnvForTest(true, false)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "ColorTouch",
			AutoShow = true,
			FlipAnimation = false,
		})
		local tab = window:AddTab("Visuals")
		local group = tab:AddLeftGroupbox("Colors")
		local labelA = group:AddLabel("Primary")
		local cpA = labelA:AddColorPicker("ColorA", {
			Title = "Primary Color",
			Default = Color3Mock.fromRGB(200, 40, 80),
			Transparency = 0.2,
		})
		local labelB = group:AddLabel("Secondary")
		local cpB = labelB:AddColorPicker("ColorB", {
			Title = "Secondary Color",
			Default = Color3Mock.fromRGB(10, 20, 30),
			Transparency = 0,
		})

		local overlayLayer = findDescendant(window.MainFrame.Parent, function(c) return c.Name == "OverlayLayer" end)
		local swatchA = findDescendant(labelA.Container, function(c) return c.Name == "ColorPicker_ColorA" end)
		local swatchBtnA = findDescendant(swatchA, function(c) return c.ClassName == "TextButton" end)
		swatchA.AbsolutePosition = { X = 260, Y = 50 }
		swatchA.AbsoluteSize = { X = 28, Y = 14 }
		swatchBtnA.AbsolutePosition = { X = 260, Y = 50 }
		swatchBtnA.AbsoluteSize = { X = 28, Y = 14 }

		swatchBtnA.MouseButton1Click:Fire()
		local copyBtn = findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Name == "CopyColorButton" end)
		local pasteBtn = findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Name == "PasteColorButton" end)
		assertTrue(copyBtn ~= nil and pasteBtn ~= nil, "ColorPicker popover must expose inline Copy and Paste buttons")

		-- Locate SV, Hue, Alpha interactive surfaces inside the popover
		local pickerOuter = copyBtn.Parent.Parent.Parent.Parent
		pickerOuter.AbsolutePosition = { X = 100, Y = 100 }
		pickerOuter.AbsoluteSize = { X = 230, Y = 298 }

		-- Touch drag on SV box (svOuter is 200x200)
		local svSurface = findDescendant(pickerOuter, function(c)
			return c.ClassName == "TextButton" and c.Parent and c.Parent.Parent and c.Parent.Parent.Size.X.Offset == 200
		end)
		local svOuter = svSurface.Parent.Parent
		svOuter.AbsolutePosition = { X = 104, Y = 128 }
		svOuter.AbsoluteSize = { X = 200, Y = 200 }

		local svTouch = makeTouchInput(204, 178) -- sat = 0.5, val = 0.75
		svSurface.InputBegan:Fire(svTouch)
		local _, sat1, val1 = Color3Mock.toHSV(cpA.Value)
		assertAlmostEqual(sat1, 0.5, 0.02, "Touch InputBegan on SV should update saturation")
		assertAlmostEqual(val1, 0.75, 0.02, "Touch InputBegan on SV should update brightness")

		svTouch.Position = { X = 304, Y = 128, Z = 0 } -- sat = 1.0, val = 1.0
		serviceInstances.UserInputService.InputChanged:Fire(svTouch)
		local _, sat2, val2 = Color3Mock.toHSV(cpA.Value)
		assertAlmostEqual(sat2, 1.0, 0.02, "Touch drag on SV should update saturation to 1.0")
		assertAlmostEqual(val2, 1.0, 0.02, "Touch drag on SV should update brightness to 1.0")
		serviceInstances.UserInputService.InputEnded:Fire(svTouch, false)

		-- Inline Copy -> close via outside Touch -> open ColorB -> inline Paste
		copyBtn.MouseButton1Click:Fire()
		assertTrue(string.sub(lastClipboardText, 1, 1) == "#", "Inline Copy should write hex color to clipboard")

		serviceInstances.UserInputService.InputBegan:Fire(makeTouchInput(10, 10), false)
		assertTrue(pickerOuter.Destroyed, "Outside Touch must dismiss open ColorPicker popover")

		local swatchB = findDescendant(labelB.Container, function(c) return c.Name == "ColorPicker_ColorB" end)
		local swatchBtnB = findDescendant(swatchB, function(c) return c.ClassName == "TextButton" end)
		swatchBtnB.MouseButton1Click:Fire()

		local pasteBtnB = findDescendant(overlayLayer, function(c) return c.ClassName == "TextButton" and c.Name == "PasteColorButton" end)
		pasteBtnB.MouseButton1Click:Fire()
		assertAlmostEqual(cpB.Value.R, cpA.Value.R, 0.01, "Inline Paste must apply copied Red channel")
		assertAlmostEqual(cpB.Value.G, cpA.Value.G, 0.01, "Inline Paste must apply copied Green channel")
		assertAlmostEqual(cpB.Value.B, cpA.Value.B, 0.01, "Inline Paste must apply copied Blue channel")

		Library:Unload()
	end)
end)

describe("Phase 1: CustomCursor, Modal, Hover Suppression & Unload Cleanup", function()
	test("suppresses CustomCursor, Modal, and hover/tooltips in Touch mode and cleans up listeners on Unload", function()
		resetEnvForTest(true, false)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "CursorTouch",
			AutoShow = true,
			FlipAnimation = false,
			CustomCursor = "Auto",
		})
		local tab = window:AddTab("Test")
		local group = tab:AddLeftGroupbox("Hover")
		local btn = group:AddButton({
			Text = "Action",
			Tooltip = "Helpful tip",
		})

		local screenGui = window.MainFrame.Parent
		local modalBtn = findDescendant(screenGui, function(c) return c.Name == "ModalUnlocker" end)
		local tooltipFrame = findDescendant(screenGui, function(c) return c.Name == "Tooltip" end)

		-- In Touch mode: Modal off, CustomCursor lazy/unallocated, MouseIconEnabled untouched, MouseEnter tooltip blocked
		assertFalse(modalBtn.Modal, "Touch mode must keep ModalUnlocker.Modal = false")
		assertTrue(serviceInstances.UserInputService.MouseIconEnabled, "Touch mode must not hide OS MouseIconEnabled")
		assertEqual(#createdDrawings, 0, "Touch mode must not allocate CustomCursor drawings")

		local actionBtn = findDescendant(btn.Container, function(c) return c.ClassName == "TextButton" end)
		actionBtn.MouseEnter:Fire()
		assertFalse(tooltipFrame.Visible, "MouseEnter tooltip must be suppressed in Touch mode")

		-- Switch to Desktop live while window is open -> CustomCursor & Modal activate
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.MouseMovement)
		assertTrue(modalBtn.Modal, "Switching to Desktop mode while open must activate Modal")
		assertFalse(serviceInstances.UserInputService.MouseIconEnabled, "Switching to Desktop mode must hide OS cursor for CustomCursor")
		assertTrue(#createdDrawings >= 2 and createdDrawings[1].Visible, "CustomCursor triangle should become visible in Desktop mode")

		actionBtn.MouseEnter:Fire()
		assertTrue(tooltipFrame.Visible, "MouseEnter tooltip should activate in Desktop mode")

		-- Switch back to Touch live -> CustomCursor hides & OS cursor restores
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Touch)
		assertFalse(modalBtn.Modal, "Switching back to Touch must deactivate Modal")
		assertFalse(createdDrawings[1].Visible, "Switching back to Touch must hide CustomCursor drawing")
		assertTrue(serviceInstances.UserInputService.MouseIconEnabled, "Switching back to Touch must restore MouseIconEnabled")

		-- Unload disconnects LastInputTypeChanged & resets Input state across re-init
		local signalCountBeforeUnload = 0
		for _, sig in activeSignals do
			if sig.Connected then
				signalCountBeforeUnload += 1
			end
		end
		assertTrue(signalCountBeforeUnload > 0, "Expected active tracked signals before Unload")

		Library:Unload()
		for _, sig in activeSignals do
			assertFalse(sig.Connected, "Library:Unload must disconnect all tracked signals including LastInputTypeChanged")
		end

		-- Fresh re-init on Desktop defaults
		resetEnvForTest(false, true)
		local Library2 = loadDevoidBundle(env)
		assertEqual(Library2:GetInputMode(), "Desktop", "Re-init after Unload should reflect fresh Desktop environment")
		assertEqual(Library2:GetInputModePreference(), "Auto", "Re-init after Unload should reset preference to Auto")
		Library2:Unload()
	end)
end)

describe("Phase 1: Mobile Soft-Keyboard & Popover TextBox Focus Retention", function()
	test("keeps searchable Dropdown open across GuiInset Touch hits, soft-keyboard Viewport resize, and virtual Keyboard events", function()
		resetEnvForTest(true, false, false)
		mockGuiInset = { X = 0, Y = 58 }
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({ Title = "KeyboardDropdown", AutoShow = true, FlipAnimation = false })
		local screenGui = window.MainFrame.Parent
		screenGui.AbsoluteSize = { X = 844, Y = 390 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()

		local tab = window:AddTab("Combat")
		local group = tab:AddLeftGroupbox("Aimbot")
		local drop = group:AddDropdown("TargetPart", {
			Values = { "Head", "Torso", "HumanoidRootPart", "LeftArm", "RightArm", "LeftLeg", "RightLeg", "UpperTorso" },
			Default = 1,
			Text = "Target Part",
		})

		local overlayLayer = findDescendant(screenGui, function(c) return c.Name == "OverlayLayer" end)
		local triggerBtn = findDescendant(drop.Container, function(c) return c.ClassName == "TextButton" end)
		triggerBtn.AbsolutePosition = { X = 40, Y = 110 }
		triggerBtn.AbsoluteSize = { X = 220, Y = 28 }
		triggerBtn.MouseButton1Click:Fire()

		local searchBox = findDescendant(overlayLayer, function(c) return c.ClassName == "TextBox" and not c.Destroyed end)
		assertTrue(searchBox ~= nil, "Searchable Dropdown should create searchBox")
		assertTrue(searchBox.Active, "Dropdown searchBox must set Active = true for Touch focus capture")
		local filterOuter = searchBox.Parent.Parent
		local listInner = filterOuter.Parent
		local listOuter = listInner.Parent
		assertTrue(filterOuter.Size.Y.Offset >= 28, "Touch density should give Dropdown searchBox >= 28px tap target height")

		-- Simulate tapping searchBox near top of popover in Roblox AbsolutePosition/InputBegan space
		listOuter.AbsolutePosition = { X = 40, Y = 140 }
		listOuter.AbsoluteSize = { X = 220, Y = 200 }
		local searchBoxTap = makeTouchInput(60, 146)
		serviceInstances.UserInputService.InputBegan:Fire(searchBoxTap, true)
		assertFalse(listOuter.Destroyed, "Touch inside searchBox under GuiInset offset must NOT dismiss Dropdown popover")

		-- Also verify direct/bubbled container.InputBegan marks internal touch even before geometry settles
		listOuter.AbsolutePosition = { X = 900, Y = 900 }
		local bubbledTap = makeTouchInput(60, 90)
		listOuter.InputBegan:Fire(bubbledTap)
		serviceInstances.UserInputService.InputBegan:Fire(bubbledTap, true)
		assertFalse(listOuter.Destroyed, "Bubbled container.InputBegan must guard internal TextBox taps from dismissal")

		-- Restore geometry & simulate mobile soft keyboard opening: focus searchBox, shrink ScreenGui height, fire IME Keyboard event
		listOuter.AbsolutePosition = { X = 40, Y = 140 }
		listOuter.AbsoluteSize = { X = 220, Y = 200 }
		focusedTextBox = searchBox
		screenGui.AbsoluteSize = { X = 844, Y = 195 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
		assertFalse(listOuter.Destroyed, "Soft-keyboard ScreenGui resize must NOT close Dropdown while searchBox is focused")

		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Keyboard)
		assertEqual(Library:GetInputMode(), "Touch", "Virtual Keyboard event with KeyboardEnabled=false must stay in Touch mode")
		serviceInstances.UserInputService.KeyboardEnabled = true
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Keyboard)
		assertEqual(Library:GetInputMode(), "Touch", "Virtual Keyboard event while Touch TextBox is focused must stay in Touch mode")
		serviceInstances.UserInputService.KeyboardEnabled = false

		-- Filter text live and tap filtered option "Head" to commit and dismiss cleanly
		searchBox.Text = "head"
		local scrollInst = findDescendant(overlayLayer, function(c) return c.ClassName == "ScrollingFrame" and not c.Destroyed end)
		local headOption = findDescendant(scrollInst, function(c)
			return c.ClassName == "TextButton" and string.lower(c.Text) == "head" and c.Visible
		end)
		assertTrue(headOption ~= nil, "Filtered Head option should remain visible while typing")
		focusedTextBox = nil
		headOption.MouseButton1Click:Fire()
		assertEqual(drop.Value, "Head", "Tapping filtered option must commit selected value")
		assertTrue(listOuter.Destroyed, "Selecting an option should close Dropdown popover cleanly")

		-- When no popover TextBox is focused, ScreenGui resize still closes open Dropdown popovers cleanly
		triggerBtn.MouseButton1Click:Fire()
		local scrollAgain = findDescendant(overlayLayer, function(c) return c.ClassName == "ScrollingFrame" and not c.Destroyed end)
		local popoverAgain = scrollAgain.Parent.Parent.Parent
		assertFalse(popoverAgain.Destroyed, "Dropdown should re-open cleanly")
		screenGui.AbsoluteSize = { X = 844, Y = 390 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
		assertTrue(popoverAgain.Destroyed, "Viewport resize without focused popover TextBox should close popover cleanly")

		Library:Unload()
	end)

	test("keeps ColorPicker hexInput/rgbInput focused across soft-keyboard resize and dismisses on outside Touch", function()
		resetEnvForTest(true, false, false)
		mockGuiInset = { X = 0, Y = 58 }
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({ Title = "KeyboardColorPicker", AutoShow = true, FlipAnimation = false })
		local screenGui = window.MainFrame.Parent
		screenGui.AbsoluteSize = { X = 844, Y = 390 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()

		local tab = window:AddTab("Visuals")
		local group = tab:AddLeftGroupbox("Theme")
		local lbl = group:AddLabel("Accent")
		local cp = lbl:AddColorPicker("AccentHex", {
			Default = Color3Mock.fromRGB(255, 0, 0),
			Title = "Accent",
		})

		local overlayLayer = findDescendant(screenGui, function(c) return c.Name == "OverlayLayer" end)
		local swatchBtn = findDescendant(findDescendant(lbl.Container, function(c) return c.Name == "ColorPicker_AccentHex" end), function(c)
			return c.ClassName == "TextButton"
		end)
		swatchBtn.MouseButton1Click:Fire()

		local hexInput: any = nil
		local rgbInput: any = nil
		for _, inst in overlayLayer:GetDescendants() do
			if inst.ClassName == "TextBox" and not inst.Destroyed then
				if string.sub(inst.Text, 1, 1) == "#" then
					hexInput = inst
				else
					rgbInput = inst
				end
			end
		end
		assertTrue(hexInput ~= nil and rgbInput ~= nil, "ColorPicker popover should expose hexInput and rgbInput TextBoxes")
		assertTrue(hexInput.Active and rgbInput.Active, "hexInput and rgbInput must set Active = true")

		local pickerOuter = hexInput.Parent.Parent.Parent.Parent
		pickerOuter.AbsolutePosition = { X = 120, Y = 90 }
		pickerOuter.AbsoluteSize = { X = 230, Y = 290 }

		focusedTextBox = hexInput
		local insidePickerTap = makeTouchInput(140, 100)
		serviceInstances.UserInputService.InputBegan:Fire(insidePickerTap, true)
		assertFalse(pickerOuter.Destroyed, "Touch inside ColorPicker must NOT close popover")

		screenGui.AbsoluteSize = { X = 844, Y = 200 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
		assertFalse(pickerOuter.Destroyed, "Soft-keyboard resize while hexInput is focused must NOT dismiss ColorPicker")

		hexInput.Text = "#00ff00"
		focusedTextBox = nil
		hexInput.FocusLost:Fire(true)
		assertAlmostEqual(cp.Value.G, 1, 0.01, "Submitting hexInput should update ColorPicker Green channel")

		-- Restoring viewport height after keyboard Done must keep ColorPicker open
		screenGui.AbsoluteSize = { X = 844, Y = 390 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
		assertFalse(pickerOuter.Destroyed, "Keyboard close viewport restore after hexInput Done must NOT close ColorPicker")

		serviceInstances.UserInputService.InputBegan:Fire(makeTouchInput(500, 300), false)
		assertTrue(pickerOuter.Destroyed, "Tapping outside ColorPicker after keyboard closes must close popover cleanly")

		Library:Unload()
	end)

	test("preserves Dropdown searchBox string and stays open on keyboard Done or tapping away in Touch mode", function()
		resetEnvForTest(true, false, false)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({ Title = "TapAwayDropdown", AutoShow = true, FlipAnimation = false })
		local screenGui = window.MainFrame.Parent
		screenGui.AbsoluteSize = { X = 844, Y = 390 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()

		local tab = window:AddTab("Combat")
		local group = tab:AddLeftGroupbox("Aim")
		local drop = group:AddDropdown("Parts", {
			Values = { "Head", "Torso", "UpperTorso", "LeftArm", "RightArm", "LeftLeg", "RightLeg" },
			Default = 1,
			Text = "Target",
		})

		local overlayLayer = findDescendant(screenGui, function(c) return c.Name == "OverlayLayer" end)
		local triggerBtn = findDescendant(drop.Container, function(c) return c.ClassName == "TextButton" end)
		triggerBtn.AbsolutePosition = { X = 40, Y = 110 }
		triggerBtn.AbsoluteSize = { X = 220, Y = 28 }
		triggerBtn.MouseButton1Click:Fire()

		local searchBox = findDescendant(overlayLayer, function(c) return c.ClassName == "TextBox" and not c.Destroyed end)
		local listOuter = searchBox.Parent.Parent.Parent.Parent
		listOuter.AbsolutePosition = { X = 40, Y = 140 }
		listOuter.AbsoluteSize = { X = 220, Y = 200 }

		-- 1. Focus searchBox, open soft keyboard, type query, then press Enter/Done
		focusedTextBox = searchBox
		searchBox.Focused:Fire()
		screenGui.AbsoluteSize = { X = 844, Y = 195 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
		searchBox.Text = "torso"

		focusedTextBox = nil
		searchBox.FocusLost:Fire(true)
		screenGui.AbsoluteSize = { X = 844, Y = 390 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
		assertFalse(listOuter.Destroyed, "Pressing keyboard Done must NOT auto-close Dropdown when viewport restores")
		assertEqual(searchBox.Text, "torso", "Typed filter string must remain in searchBox after pressing Done")

		local scrollInst = findDescendant(overlayLayer, function(c) return c.ClassName == "ScrollingFrame" and not c.Destroyed end)
		local headRow = findDescendant(scrollInst, function(c) return c.ClassName == "TextButton" and string.lower(c.Text) == "head" end)
		local torsoRow = findDescendant(scrollInst, function(c) return c.ClassName == "TextButton" and string.lower(c.Text) == "torso" end)
		assertFalse(headRow.Visible, "Non-matching row must remain filtered out")
		assertTrue(torsoRow.Visible, "Matching row must remain visible so user can pick after Done")

		-- 2. Tap away from keyboard (Order 1: InputBegan fires while searchBox is still focused)
		focusedTextBox = searchBox
		searchBox._releasedFocus = false
		searchBox.Focused:Fire()
		screenGui.AbsoluteSize = { X = 844, Y = 195 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()

		serviceInstances.UserInputService.InputBegan:Fire(makeTouchInput(500, 300), false)
		assertTrue(searchBox._releasedFocus, "Tapping away from active TextBox should dismiss soft keyboard via ReleaseFocus")
		assertNil(focusedTextBox, "ReleaseFocus should clear focusedTextBox")
		assertFalse(listOuter.Destroyed, "First tap away from keyboard must NOT auto-close Dropdown")
		assertEqual(searchBox.Text, "torso", "Typed string must remain in searchBox after tapping away")

		screenGui.AbsoluteSize = { X = 844, Y = 390 }
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
		assertFalse(listOuter.Destroyed, "Restoring viewport after tapping away must NOT auto-close Dropdown")

		-- Now that keyboard is dismissed, tapping outside closes Dropdown cleanly
		serviceInstances.UserInputService.InputBegan:Fire(makeTouchInput(500, 300), false)
		assertTrue(listOuter.Destroyed, "Second outside tap after keyboard hides should close Dropdown")

		-- 3. Tap away from keyboard (Order 2: FocusLost(false) blurs TextBox right before same-frame InputBegan)
		triggerBtn.MouseButton1Click:Fire()
		local searchBox2 = findDescendant(overlayLayer, function(c) return c.ClassName == "TextBox" and not c.Destroyed end)
		local listOuter2 = searchBox2.Parent.Parent.Parent.Parent
		listOuter2.AbsolutePosition = { X = 40, Y = 140 }
		listOuter2.AbsoluteSize = { X = 220, Y = 200 }

		focusedTextBox = searchBox2
		searchBox2.Focused:Fire()
		searchBox2.Text = "arm"
		focusedTextBox = nil
		searchBox2.FocusLost:Fire(false)
		serviceInstances.UserInputService.InputBegan:Fire(makeTouchInput(500, 300), false)
		assertFalse(listOuter2.Destroyed, "Same-frame FocusLost(false) + outside Touch must dismiss keyboard without closing Dropdown")
		assertEqual(searchBox2.Text, "arm", "Typed string must remain across same-frame blur + Touch")

		advanceMockClock(0)
		serviceInstances.UserInputService.InputBegan:Fire(makeTouchInput(500, 300), false)
		assertTrue(listOuter2.Destroyed, "Next-frame outside Touch must close Dropdown after keyboard blur")

		Library:Unload()
	end)
end)

print("\n=======================================================")
print(string.format("Phase 1 Touch Suite: %d Total | %d Passed | %d Failed", testCount, passCount, failCount))
print("=======================================================")
if failCount > 0 then
	error(string.format("Phase 1 Touch suite failed with %d error(s)", failCount), 0)
end
