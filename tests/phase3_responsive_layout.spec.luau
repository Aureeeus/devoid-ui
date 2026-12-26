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

-- Isolated Roblox + SUNC virtual environment with dynamic ScreenGui size & GuiInset.
local env = setmetatable({}, { __index = getfenv() })
local activeSignals: { { Connected: boolean } } = {}
local currentTopInset = 0
local currentScreenSize = { X = 1920, Y = 1080 }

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
		ScrollBarThickness = 3,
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
local mockPlayers = { { Name = "LayoutTester" } }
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

local loadDevoidBundle = require("./harness/DevoidUITestBundle")

local function findDescendant(root: any, predicate: (inst: any) -> boolean): any?
	for _, child in root:GetDescendants() do
		if predicate(child) then
			return child
		end
	end
	return nil
end

local function resetEnv(touchEnabled: boolean, mouseEnabled: boolean, width: number?, height: number?, topInset: number?)
	table.clear(activeSignals)
	currentScreenSize = { X = width or 1920, Y = height or 1080 }
	currentTopInset = if topInset ~= nil then topInset else 0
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

describe("Phase 3: Breakpoint Classification, Density & Event-Driven OnLayoutChanged", function()
	test("classifies Desktop, Compact Tablet, Phone Landscape, and Phone Portrait cleanly with developer overrides", function()
		resetEnv(false, true, 1920, 1080, 0)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "Breakpoints",
			AutoShow = true,
			FlipAnimation = false,
		})
		local screenGui = window.MainFrame.Parent

		assertEqual(Library:GetLayoutMode(), "Desktop", "1920x1080 Desktop should classify as Desktop")
		assertEqual(Library:GetDensity(), "Compact", "Desktop should default to Compact density")

		local layoutEvents: { { layout: string, density: string } } = {}
		local unsubscribe = Library:OnLayoutChanged(function(layout, density)
			table.insert(layoutEvents, { layout = layout, density = density })
		end)

		-- Switch to Touch Tablet (1024x768 -> Compact layout + Touch density)
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Touch)
		screenGui.AbsoluteSize = env.Vector2.new(1024, 768)
		assertEqual(Library:GetLayoutMode(), "Compact", "1024x768 Touch should classify as Compact")
		assertEqual(Library:GetDensity(), "Touch", "Touch mode should auto-select Touch density")

		-- Phone Landscape (844x390 Touch -> Mobile layout)
		screenGui.AbsoluteSize = env.Vector2.new(844, 390)
		assertEqual(Library:GetLayoutMode(), "Mobile", "844x390 Touch should classify as Mobile")

		-- Phone Portrait (390x844 Touch -> Mobile layout)
		screenGui.AbsoluteSize = env.Vector2.new(390, 844)
		assertEqual(Library:GetLayoutMode(), "Mobile", "390x844 Touch should classify as Mobile")
		assertTrue(#layoutEvents >= 3, "OnLayoutChanged should emit events on transitions")

		-- Invalid overrides rejected; valid manual overrides apply synchronously
		assertFalse(Library:SetLayoutMode("UltraWide" :: any), "Invalid LayoutMode must return false")
		assertFalse(Library:SetDensity("Tiny" :: any), "Invalid DensityMode must return false")
		assertTrue(Library:SetLayoutMode("Desktop"), "Manual SetLayoutMode('Desktop') should succeed")
		assertEqual(Library:GetLayoutMode(), "Desktop", "Manual LayoutMode override should stick")

		unsubscribe()
		local countBefore = #layoutEvents
		assertTrue(Library:SetDensity("Compact"), "SetDensity('Compact') should succeed")
		assertEqual(#layoutEvents, countBefore, "Unsubscribed layout listener must not receive further events")

		Library:Unload()
	end)
end)

describe("Phase 3: Single-Column Tab Collapse & Zero Widget Reparenting", function()
	test("collapses two-column tabs into vertical single column below breakpoint and restores cleanly on Desktop", function()
		resetEnv(false, true, 1280, 720, 0)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "Columns",
			AutoShow = true,
			FlipAnimation = false,
		})
		local tab = window:AddTab("Combat")
		local leftGroup = tab:AddLeftGroupbox("Aim")
		local rightGroup = tab:AddRightGroupbox("Misc")
		local tog = leftGroup:AddToggle("TestTog", { Text = "Enable" })
		local leftGroupParentBefore = leftGroup.Container.Parent
		local rightGroupParentBefore = rightGroup.Container.Parent
		local screenGui = window.MainFrame.Parent

		assertFalse(window:IsSingleColumn(), "1280x720 Desktop must start in two-column mode")
		assertFalse(tab:IsSingleColumn(), "Tab must start in two-column mode")
		assertAlmostEqual(tab.LeftColumn.Size.X.Scale, 0.5, 0.001, "Desktop LeftColumn should be 0.5 width")
		assertAlmostEqual(tab.RightColumn.Size.X.Scale, 0.5, 0.001, "Desktop RightColumn should be 0.5 width")
		assertEqual(tab.RightColumn.AnchorPoint.X, 1, "Desktop RightColumn should anchor to right edge")

		-- Shrink to Phone Portrait (390x844) -> contentWidth = 374 - 58 = 316 < 420 -> single column
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.Touch)
		screenGui.AbsoluteSize = env.Vector2.new(390, 844)

		assertTrue(window:IsSingleColumn(), "390px phone portrait must collapse into single-column mode")
		assertTrue(tab:IsSingleColumn(), "Tab must reflect single-column state")
		assertAlmostEqual(tab.LeftColumn.Size.X.Scale, 1, 0.001, "Single-column LeftColumn must expand to full width")
		assertAlmostEqual(tab.RightColumn.Size.X.Scale, 1, 0.001, "Single-column RightColumn must expand to full width")
		assertEqual(tab.RightColumn.AnchorPoint.X, 0, "Single-column RightColumn should left-align under LeftColumn")
		local columnsContainer = tab.LeftColumn.Parent
		local stackLayout = findDescendant(columnsContainer, function(c)
			return c.ClassName == "UIListLayout" and c.Parent == columnsContainer
		end)
		assertTrue(stackLayout ~= nil, "Single-column mode should mount UIListLayout on Columns")

		-- Verify zero widget reparenting: toggle & groupboxes keep exact same parents!
		assertEqual(leftGroup.Container.Parent, leftGroupParentBefore, "LeftGroupbox must remain inside same parent without reparenting")
		assertEqual(rightGroup.Container.Parent, rightGroupParentBefore, "RightGroupbox must remain inside same parent without reparenting")
		assertEqual(leftGroup.Container.Parent, tab.LeftColumn, "LeftGroupbox Container must remain directly inside LeftColumn")
		assertEqual(rightGroup.Container.Parent, tab.RightColumn, "RightGroupbox Container must remain directly inside RightColumn")
		assertEqual(tog.Container.Parent, leftGroup.Body, "Toggle container must stay inside LeftGroupbox Body")

		-- Custom SingleColumnBreakpoint override (disable collapse via 0, then re-enable at 500)
		Library:SetResponsiveConfig({ SingleColumnBreakpoint = 0 })
		assertFalse(window:IsSingleColumn(), "SingleColumnBreakpoint = 0 should disable single-column collapse")
		Library:SetResponsiveConfig({ SingleColumnBreakpoint = 420 })
		assertTrue(window:IsSingleColumn(), "Restoring breakpoint 420 should re-collapse on 390px")

		-- Widen back to Desktop (1280x720) -> restores two-column side-by-side and detaches stackLayout
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.MouseMovement)
		screenGui.AbsoluteSize = env.Vector2.new(1280, 720)
		assertFalse(window:IsSingleColumn(), "Widening back to 1280x720 must restore two-column layout")
		assertAlmostEqual(tab.LeftColumn.Size.X.Scale, 0.5, 0.001, "Restored LeftColumn should be 0.5 width")
		assertEqual(tab.RightColumn.AnchorPoint.X, 1, "Restored RightColumn should anchor right")
		assertEqual(stackLayout.Parent, nil, "Restored two-column mode must detach stack UIListLayout")

		Library:Unload()
		assertTrue(stackLayout.Destroyed, "Library:Unload must destroy detached stackLayout to prevent leaks")
	end)
end)

describe("Phase 3: Slim Mobile Sidebar, Shortcut Suppression & Safe-Area Window Bounds", function()
	test("narrows sidebar, hides nav labels and ctrl+k in Mobile Touch mode, and respects GuiInset", function()
		resetEnv(true, false, 390, 844, 48)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "MobileChrome",
			AutoShow = true,
			FlipAnimation = false,
			Responsive = {
				CompactSidebarWidth = 54,
				HideSidebarLabelsOnMobile = true,
				SafeAreaPadding = true,
			},
		})
		local tab = window:AddTab("Visuals", "V")
		local sidebar = findDescendant(window.MainFrame, function(c) return c.Name == "Sidebar" end)
		local contentArea = findDescendant(window.MainFrame, function(c) return c.Name == "ContentArea" end)
		local shortcutHint = findDescendant(window.MainFrame, function(c) return c.Name == "ShortcutHint" end)
		local winScale = findDescendant(window.MainFrame, function(c) return c.Name == "WindowScale" end)
		local screenGui = window.MainFrame.Parent

		assertEqual(winScale.Scale, 1, "Mobile touch auto-scale should preserve crisp 1.0 scale on 390px width")
		assertEqual(window:GetSidebarWidth(), 54, "Mobile layout should apply custom CompactSidebarWidth (54)")
		assertEqual(sidebar.Size.X.Offset, 54, "Sidebar frame width should match 54px")
		assertEqual(contentArea.Position.X.Offset, 54, "ContentArea should start at 54px")
		assertFalse(tab.NavTitle.Visible, "NavTitle should hide cleanly on slim mobile sidebar")
		assertFalse(shortcutHint.Visible, "ctrl+k ShortcutHint must hide in Touch mode")
		assertTrue(window.MainFrame.Position.Y.Offset >= 56, "Centered Mobile window must clear GuiInset (48 + 8 = 56)")
		assertTrue(window.MainFrame.Size.Y.Offset <= 844 - 48 - 16, "Mobile window height must account for safe top inset")

		-- Switch to Desktop -> restores 86px sidebar, tab labels, and ctrl+k
		serviceInstances.UserInputService.LastInputTypeChanged:Fire(env.Enum.UserInputType.MouseMovement)
		screenGui.AbsoluteSize = env.Vector2.new(1280, 720)

		assertEqual(window:GetSidebarWidth(), 86, "Desktop layout must restore 86px sidebar width")
		assertTrue(tab.NavTitle.Visible, "Desktop layout must restore tab NavTitle labels")
		assertTrue(shortcutHint.Visible, "Desktop layout must restore ctrl+k ShortcutHint")

		Library:Unload()
	end)
end)

describe("Phase 3: Viewport-Safe Popovers (ColorPicker & Dropdown)", function()
	test("proportionally shrinks ColorPicker and clamps Dropdown inside short landscape phone viewports", function()
		resetEnv(true, false, 667, 375, 58)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "ShortPhone",
			AutoShow = true,
			FlipAnimation = false,
		})
		local tab = window:AddTab("Visuals")
		local group = tab:AddLeftGroupbox("Pickers")
		local lbl = group:AddLabel("Accent")
		lbl:AddColorPicker("PhoneCP", {
			Title = "Accent Color",
			Default = Color3Mock.fromRGB(120, 80, 255),
		})
		local drop = group:AddDropdown("PhoneDrop", {
			Text = "Target",
			Values = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15" },
			MenuWidth = 500,
			MaxVisibleItems = 15,
		})

		local screenGui = window.MainFrame.Parent
		local overlayLayer = findDescendant(screenGui, function(c) return c.Name == "OverlayLayer" end)
		overlayLayer.AbsoluteSize = { X = 667, Y = 375 }

		-- Place anchor near bottom edge to force clamp & proportional scaling
		local swatch = findDescendant(lbl.Container, function(c) return c.Name == "ColorPicker_PhoneCP" end)
		local swatchBtn = findDescendant(swatch, function(c) return c.ClassName == "TextButton" end)
		swatch.AbsolutePosition = { X = 560, Y = 330 }
		swatch.AbsoluteSize = { X = 28, Y = 14 }
		swatchBtn.AbsolutePosition = { X = 560, Y = 330 }
		swatchBtn.AbsoluteSize = { X = 28, Y = 14 }

		swatchBtn.MouseButton1Click:Fire()
		local cpPopover = findDescendant(overlayLayer, function(c) return c.Name == "CopyColorButton" end).Parent.Parent.Parent.Parent
		assertTrue(cpPopover.Size.X.Offset < 230, "Short 375px landscape screen with 58px GuiInset should scale ColorPicker narrower than 230px")
		assertTrue(cpPopover.Size.Y.Offset <= 375 - 66 - 16, "ColorPicker height must fit comfortably inside safe 375px viewport")
		assertTrue(cpPopover.Position.Y.Offset >= 66, "Clamped ColorPicker top must clear safe GuiInset (58 + 8 = 66)")
		assertTrue(cpPopover.Position.Y.Offset + cpPopover.Size.Y.Offset <= 375 - 8, "Clamped ColorPicker bottom must stay inside viewport")
		assertTrue(cpPopover.Position.X.Offset + cpPopover.Size.X.Offset <= 667 - 8, "Clamped ColorPicker right edge must stay inside viewport")

		-- Now test Dropdown clamping on narrow portrait phone (360x375)
		screenGui.AbsoluteSize = env.Vector2.new(360, 375)
		overlayLayer.AbsoluteSize = { X = 360, Y = 375 }
		local dropTrigger = findDescendant(drop.Container, function(c) return c.ClassName == "TextButton" end)
		dropTrigger.AbsolutePosition = { X = 40, Y = 120 }
		dropTrigger.AbsoluteSize = { X = 280, Y = 28 }
		dropTrigger.MouseButton1Click:Fire()

		local scroll = findDescendant(overlayLayer, function(c) return c.ClassName == "ScrollingFrame" and not c.Destroyed end)
		local listOuter = scroll.Parent.Parent.Parent
		assertTrue(listOuter.Size.X.Offset <= 360 - 16, "Dropdown width 500 should clamp to viewport width - 16 (344)")
		assertTrue(scroll.Parent.Size.Y.Offset < 375, "Dropdown scroll host height must clamp within 375px viewport")
		assertEqual(scroll.ScrollBarThickness, 5, "Touch density should use 5px scrollbar on Dropdown")

		Library:Unload()
	end)
end)

describe("Phase 3: Event-Driven Touch Density Reflow & Unload Cleanup", function()
	test("updates row, box, slider, and scrollbar metrics live when Density switches between Compact and Touch", function()
		resetEnv(false, true, 1280, 720, 0)
		local Library = loadDevoidBundle(env)
		local window = Library:CreateWindow({
			Title = "DensityReflow",
			AutoShow = true,
			FlipAnimation = false,
		})
		local tab = window:AddTab("General")
		local group = tab:AddLeftGroupbox("Controls")
		local tog = group:AddToggle("DenTog", { Text = "Toggle" })
		local btn = group:AddButton({ Text = "Press" })
		local sldFull = group:AddSlider("DenSldFull", { Text = "Full", Default = 10, Min = 0, Max = 100 })
		local sldCompact = group:AddSlider("DenSldCompact", { Text = "Compact", Default = 10, Min = 0, Max = 100, Compact = true })
		local inp = group:AddInput("DenInp", { Text = "Input" })

		-- Compact baseline
		assertEqual(tog.Container.Size.Y.Offset, 18, "Compact toggle row height should be 18px")
		assertEqual(btn.Container.Size.Y.Offset, 20, "Compact button height should be 20px")
		assertEqual(sldCompact.Container.Size.Y.Offset, 17, "Compact slider row height should be 15 + 2 = 17px")
		assertEqual(tab.Page.ScrollBarThickness, 3, "Compact scrollbar thickness should be 3px")

		local leftColumnLayout = findDescendant(tab.LeftColumn, function(c) return c.ClassName == "UIListLayout" and c.Parent == tab.LeftColumn end)
		assertEqual(leftColumnLayout.Padding.Offset, 10, "Compact density columnGap should be 10px")

		-- Switch to Touch density -> live reflow without recreating widgets
		assertTrue(Library:SetDensity("Touch"), "SetDensity('Touch') should succeed")
		assertEqual(tog.Container.Size.Y.Offset, 28, "Touch density should expand toggle row height to 28px")
		assertEqual(btn.Container.Size.Y.Offset, 28, "Touch density should expand button height to 28px")
		assertEqual(sldCompact.Container.Size.Y.Offset, 26, "Touch density should expand compact slider row to 24 + 2 = 26px")
		assertTrue(sldFull.Container.Size.Y.Offset >= 40, "Touch density should expand full slider track to 22px (row >= 40px)")
		assertTrue(inp.Container.Size.Y.Offset >= 46, "Touch density should expand input box to 28px (row >= 46px)")
		assertEqual(tab.Page.ScrollBarThickness, 5, "Touch density should thicken Tab scrollbar to 5px")
		assertEqual(leftColumnLayout.Padding.Offset, 8, "Touch density columnGap should tighten to 8px")

		-- Switch back to Compact density -> shrinks cleanly
		assertTrue(Library:SetDensity("Compact"), "SetDensity('Compact') should succeed")
		assertEqual(tog.Container.Size.Y.Offset, 18, "Reverting to Compact density should restore 18px toggle height")
		assertEqual(btn.Container.Size.Y.Offset, 20, "Reverting to Compact density should restore 20px button height")
		assertEqual(leftColumnLayout.Padding.Offset, 10, "Reverting to Compact density should restore 10px columnGap")

		Library:Unload()
		for _, sig in activeSignals do
			assertFalse(sig.Connected, "Unload must disconnect all tracked signals")
		end

		-- Fresh re-init resets responsive defaults cleanly
		resetEnv(false, true, 1280, 720, 0)
		local Library2 = loadDevoidBundle(env)
		assertEqual(Library2:GetLayoutMode(), "Desktop", "Re-init after Unload should reset LayoutMode")
		assertEqual(Library2:GetDensity(), "Compact", "Re-init after Unload should reset Density")
		Library2:Unload()
	end)
end)

print("\n=======================================================")
print(string.format("Phase 3 Responsive Layout Suite: %d Total | %d Passed | %d Failed", testCount, passCount, failCount))
print("=======================================================")
if failCount > 0 then
	error(string.format("Phase 3 Responsive Layout suite failed with %d error(s)", failCount), 0)
end
