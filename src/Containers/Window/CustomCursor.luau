--!strict

local Services = require("../../Core/Services")
local Registry = require("../../Core/Registry")
local Input = require("../../Core/Input")
local Theme = require("../../Core/Theme")

local CustomCursor = {}

function CustomCursor.new(screenGui: ScreenGui, initialEnabled: boolean | "Auto")
	-- Keeps Roblox's cursor unlocked in first-person / LockCenter camera games while the UI is open.
	local modalButton = Theme.create("TextButton", {
		Name = "ModalUnlocker",
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = "",
		Active = false,
		Selectable = false,
		Visible = true,
		Modal = false,
		ZIndex = 0,
		Parent = screenGui,
	}) :: TextButton

	local cursorState = {
		enabled = initialEnabled ~= false,
		isWindowOpen = false,
		active = false,
		hasSavedMouseIcon = false,
		savedMouseIconEnabled = true,
		cachedAccentColor = nil :: Color3?,
		cachedBgCanvas = nil :: Color3?,
		cachedOutlineColor = nil :: Color3?,
		lastMouseX = -1,
		lastMouseY = -1,
		fill = nil :: any,
		outline = nil :: any,
		connection = nil :: RBXScriptConnection?,
	}

	local function ensureDrawings(): boolean
		if cursorState.fill ~= nil and cursorState.outline ~= nil then
			return true
		end
		local fill = Services.createDrawing("Triangle")
		if fill == nil then
			return false
		end
		local outline = Services.createDrawing("Triangle")
		if outline == nil then
			Services.destroyDrawing(fill)
			return false
		end

		fill.Thickness = 1
		fill.Filled = true
		fill.Transparency = 1
		fill.ZIndex = 1000
		fill.Visible = false

		outline.Thickness = 1
		outline.Filled = false
		outline.Transparency = 1
		outline.ZIndex = 1001
		outline.Visible = false

		cursorState.fill = fill
		cursorState.outline = outline
		return true
	end

	local function updateFrame()
		if not cursorState.active or Registry.isUnloaded or screenGui.Parent == nil then
			return
		end
		local userInput = Services.UserInputService
		if userInput.MouseIconEnabled then
			userInput.MouseIconEnabled = false
		end

		local fill = cursorState.fill
		local outline = cursorState.outline
		local accentColor = Theme.Current.AccentPrimary
		if cursorState.cachedAccentColor ~= accentColor then
			cursorState.cachedAccentColor = accentColor
			fill.Color = accentColor
		end
		local bgCanvas = Theme.Current.BgCanvas
		if cursorState.cachedBgCanvas ~= bgCanvas or cursorState.cachedOutlineColor == nil then
			cursorState.cachedBgCanvas = bgCanvas
			local outlineColor = Theme.getColor("BorderOuter")
			cursorState.cachedOutlineColor = outlineColor
			outline.Color = outlineColor
		end

		local mousePos = userInput:GetMouseLocation()
		local mouseX = mousePos.X
		local mouseY = mousePos.Y
		if cursorState.lastMouseX ~= mouseX or cursorState.lastMouseY ~= mouseY or not fill.Visible then
			cursorState.lastMouseX = mouseX
			cursorState.lastMouseY = mouseY
			local pointA = Vector2.new(mouseX, mouseY)
			local pointB = Vector2.new(mouseX + 16, mouseY + 6)
			local pointC = Vector2.new(mouseX + 6, mouseY + 16)
			fill.PointA = pointA
			fill.PointB = pointB
			fill.PointC = pointC
			outline.PointA = pointA
			outline.PointB = pointB
			outline.PointC = pointC
		end
		if not fill.Visible then
			fill.Visible = true
		end
		if not outline.Visible then
			outline.Visible = true
		end
	end

	local function stopLoop()
		cursorState.active = false
		cursorState.lastMouseX = -1
		cursorState.lastMouseY = -1
		if cursorState.connection ~= nil then
			cursorState.connection:Disconnect()
			cursorState.connection = nil
		end
		if cursorState.fill ~= nil then
			cursorState.fill.Visible = false
		end
		if cursorState.outline ~= nil then
			cursorState.outline.Visible = false
		end
	end

	local controller = {}

	function controller.sync(isOpen: boolean)
		cursorState.isWindowOpen = isOpen == true
		local isTouch = Input.isTouchMode()
		modalButton.Modal = cursorState.isWindowOpen and not isTouch

		if not cursorState.isWindowOpen or isTouch then
			stopLoop()
			if cursorState.hasSavedMouseIcon then
				Services.UserInputService.MouseIconEnabled = cursorState.savedMouseIconEnabled
				cursorState.hasSavedMouseIcon = false
			end
			return
		end

		if not cursorState.hasSavedMouseIcon then
			cursorState.savedMouseIconEnabled = Services.UserInputService.MouseIconEnabled == true
			cursorState.hasSavedMouseIcon = true
		end

		if cursorState.enabled and ensureDrawings() then
			cursorState.active = true
			if cursorState.connection == nil then
				cursorState.connection = Services.RunService.RenderStepped:Connect(updateFrame)
			end
			updateFrame()
		else
			stopLoop()
			Services.UserInputService.MouseIconEnabled = true
		end
	end

	function controller.setEnabled(nextEnabled: boolean | "Auto", isWindowOpen: boolean)
		cursorState.enabled = nextEnabled ~= false
		if isWindowOpen then
			controller.sync(true)
		end
	end

	local unsubscribeInputMode = Input.onModeChanged(function()
		if cursorState.isWindowOpen then
			controller.sync(true)
		end
	end)

	table.insert(Registry.unloadCallbacks, function()
		unsubscribeInputMode()
		controller.sync(false)
		Services.destroyDrawing(cursorState.fill)
		Services.destroyDrawing(cursorState.outline)
		cursorState.fill = nil
		cursorState.outline = nil
	end)

	return controller
end

return CustomCursor
