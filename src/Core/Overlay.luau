--!strict

local Services = require("./Services")
local Registry = require("./Registry")
local Input = require("./Input")
local Layout = require("./Layout")
local Theme = require("./Theme")
local Common = require("../Components/Common")
local Types = require("../Types")

local Overlay = {}

local NOTIFICATION_TONE_TOKENS: { [string]: string } = {
	Info = "AccentPrimary",
	Success = "AccentPrimary",
	Warning = "StatusWarning",
	Danger = "StatusDanger",
}

Overlay.tween = Common.tween
Overlay.tweenTheme = Common.tweenTheme

function Overlay.animatePopoverIn(popover: GuiObject)
	local targetPos = popover.Position
	popover.Position = UDim2.new(
		targetPos.X.Scale,
		targetPos.X.Offset,
		targetPos.Y.Scale,
		targetPos.Y.Offset - 6
	)
	Overlay.tween(popover, 0.12, { Position = targetPos })
end

function Overlay.hideTooltip()
	Registry.activeTooltipTarget = nil
	if Registry.tooltipFrame then
		Registry.tooltipFrame.Visible = false
	end
end

function Overlay.positionTooltip(pointerX: number, pointerY: number)
	local overlayLayer = Registry.overlayLayer
	local tooltipFrame = Registry.tooltipFrame
	if not overlayLayer or not tooltipFrame then
		return
	end

	local layerPos = overlayLayer.AbsolutePosition
	local layerSize = overlayLayer.AbsoluteSize
	local tipSize = tooltipFrame.AbsoluteSize
	local localX = pointerX - layerPos.X
	local localY = pointerY - layerPos.Y
	local targetX = localX + 14
	local targetY = localY + 16

	if layerSize.X > 0 and targetX + tipSize.X > layerSize.X - 8 then
		targetX = math.max(8, localX - tipSize.X - 10)
	end
	if layerSize.Y > 0 and targetY + tipSize.Y > layerSize.Y - 8 then
		targetY = math.max(8, localY - tipSize.Y - 10)
	end

	tooltipFrame.Position = UDim2.fromOffset(math.round(targetX), math.round(targetY))
end

function Overlay.bindTooltip(target: GuiObject, text: string?)
	if text == nil or text == "" then
		return
	end
	local displayText = Common.formatText(text)

	Registry.trackSignal(target.MouseEnter:Connect(function()
		if not Input.hasHoverPointer() or Registry.activeDrag ~= nil or Registry.isUnloaded then
			return
		end
		local tooltipFrame = Registry.tooltipFrame
		local tooltipLabel = Registry.tooltipLabel
		if not tooltipFrame or not tooltipLabel then
			return
		end
		Registry.activeTooltipTarget = target
		tooltipLabel.Text = displayText
		tooltipFrame.Visible = true
		local mouseLocation = Services.UserInputService:GetMouseLocation()
		local inset = Services.GuiService:GetGuiInset()
		Overlay.positionTooltip(mouseLocation.X - inset.X, mouseLocation.Y - inset.Y)
	end))

	Registry.trackSignal(target.MouseLeave:Connect(function()
		if Registry.activeTooltipTarget == target then
			Overlay.hideTooltip()
		end
	end))
end

local function cancelBlurReset(active: Registry.ActivePopover)
	if active.blurResetHandle ~= nil then
		pcall(task.cancel, active.blurResetHandle)
		active.blurResetHandle = nil
	end
end

local function clearDismissedKeyboardFlag(active: Registry.ActivePopover)
	active.dismissedKeyboardThisFrame = false
	cancelBlurReset(active)
end

local function markPopoverTextBoxEdited(active: Registry.ActivePopover, viewportSize: Vector2?)
	active.hadTextBoxFocus = true
	if active.keyboardViewportWidth == nil then
		local resolvedViewport = viewportSize or Registry.viewportSize
		if resolvedViewport ~= nil then
			active.keyboardViewportWidth = resolvedViewport.X
		end
	end
end

local function disconnectPopoverInput(active: Registry.ActivePopover)
	cancelBlurReset(active)
	if active.inputConn then
		active.inputConn:Disconnect()
		active.inputConn = nil
	end
	active.focusedTextBox = nil
	active.lastInternalInput = nil
end

function Overlay.closeActivePopover(exceptContainer: GuiObject?)
	Overlay.hideTooltip()
	local active = Registry.activePopover
	if not active or active.container == exceptContainer then
		return
	end
	disconnectPopoverInput(active)
	Registry.activePopover = nil
	active.close()
end

function Overlay.registerPopover(
	container: GuiObject,
	closeFn: () -> (),
	anchor: GuiObject?,
	anchorButton: Enum.UserInputType?
)
	Overlay.closeActivePopover(container)
	-- Sink pointer clicks and holds on popovers that extend outside MainWindow bounds.
	container.Active = true
	local entry: Registry.ActivePopover = {
		container = container,
		anchor = anchor,
		anchorButton = anchorButton,
		close = closeFn,
		lastInternalInput = nil,
		inputConn = nil,
		focusedTextBox = nil,
		hadTextBoxFocus = false,
		keyboardViewportWidth = nil,
		dismissedKeyboardThisFrame = false,
		handlingTouchUnfocus = false,
		blurResetHandle = nil,
	}
	-- Record direct/bubbled GuiObject presses on the container so mobile TextBox taps never misclassify as outside hits.
	entry.inputConn = container.InputBegan:Connect(function(input: InputObject)
		if Registry.activePopover == entry and Input.isDismissPointer(input.UserInputType) then
			entry.lastInternalInput = input
		end
	end)
	Registry.activePopover = entry
end

function Overlay.unregisterPopover(container: GuiObject)
	local active = Registry.activePopover
	if active and active.container == container then
		disconnectPopoverInput(active)
		Registry.activePopover = nil
	end
end

function Overlay.bindPopoverTextBox(container: GuiObject, textBox: TextBox)
	local function getEntryIfActive(): Registry.ActivePopover?
		local active = Registry.activePopover
		if active and active.container == container and active.container.Parent ~= nil then
			return active
		end
		return nil
	end

	textBox.Focused:Connect(function()
		local active = getEntryIfActive()
		if not active then
			return
		end
		active.focusedTextBox = textBox
		markPopoverTextBoxEdited(active)
		clearDismissedKeyboardFlag(active)
	end)

	textBox.FocusLost:Connect(function(enterPressed: boolean?)
		local active = getEntryIfActive()
		if not active then
			return
		end
		if active.focusedTextBox == textBox then
			active.focusedTextBox = nil
		end
		active.hadTextBoxFocus = true
		if enterPressed ~= true and Input.isTouchMode() and not active.handlingTouchUnfocus then
			-- Absorb same-frame outside Touch dismissal when native TextBox blur runs right before InputBegan.
			active.dismissedKeyboardThisFrame = true
			cancelBlurReset(active)
			active.blurResetHandle = task.delay(0, function()
				if Registry.activePopover == active then
					active.dismissedKeyboardThisFrame = false
					active.blurResetHandle = nil
				end
			end)
		end
	end)
end

function Overlay.placeBelowAnchor(popover: GuiObject, anchor: GuiObject, widthOffset: number?, estimatedHeight: number?)
	local overlayLayer = Registry.overlayLayer
	if not overlayLayer then
		return
	end

	local layerPos = overlayLayer.AbsolutePosition
	local anchorPos = anchor.AbsolutePosition
	local anchorSize = anchor.AbsoluteSize
	local layerSize = Common.getViewportSize(overlayLayer) or overlayLayer.AbsoluteSize
	local popoverSize = popover.AbsoluteSize

	local relativeX = anchorPos.X - layerPos.X
	local relativeY = anchorPos.Y - layerPos.Y

	local targetWidth = math.max(popoverSize.X, popover.Size.X.Offset)
	if widthOffset ~= nil and widthOffset > 0 then
		targetWidth = math.max(anchorSize.X + widthOffset, 150)
	end
	local popoverHeight = math.max(popoverSize.Y, estimatedHeight or 0)

	local targetX = relativeX
	local targetY = relativeY + anchorSize.Y + 2
	local topSafeMargin = math.max(8, Layout.getTopSafeInset() + 8)

	if layerSize.X > 0 then
		targetX = math.clamp(targetX, 8, math.max(8, layerSize.X - targetWidth - 8))
	end
	if layerSize.Y > 0 and popoverHeight > 0 then
		if (targetY + popoverHeight > layerSize.Y - 8) and (relativeY > popoverHeight + topSafeMargin) then
			targetY = relativeY - popoverHeight - 2
		end
		targetY = math.clamp(targetY, topSafeMargin, math.max(topSafeMargin, layerSize.Y - popoverHeight - 8))
	end

	popover.Position = UDim2.fromOffset(math.round(targetX), math.round(targetY))
end

local function resolveInputKeyName(input: InputObject): string?
	if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
		return input.KeyCode.Name
	end
	if
		input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.MouseButton2
		or input.UserInputType == Enum.UserInputType.MouseButton3
	then
		return input.UserInputType.Name
	end
	return nil
end

local function applyToastLayerLayout(animatePosition: boolean)
	local toastLayer = Registry.toastLayer
	local toastLayout = Registry.toastListLayout
	if not toastLayer or not toastLayout then
		return
	end
	local position = Registry.notificationPosition
	local isRight = position == "TopRight" or position == "BottomRight"
	local isBottom = position == "BottomLeft" or position == "BottomRight"
	local watermarkVisible = Registry.watermarkFrame ~= nil and Registry.watermarkFrame.Visible == true
	local topY = if position == "TopLeft" and watermarkVisible then 96 else 68

	toastLayer.AnchorPoint = Vector2.new(if isRight then 1 else 0, if isBottom then 1 else 0)
	toastLayout.HorizontalAlignment = if isRight then Enum.HorizontalAlignment.Right else Enum.HorizontalAlignment.Left
	toastLayout.VerticalAlignment = if isBottom then Enum.VerticalAlignment.Bottom else Enum.VerticalAlignment.Top

	local targetPosition = UDim2.new(
		if isRight then 1 else 0,
		if isRight then -12 else 12,
		if isBottom then 1 else 0,
		if isBottom then -12 else topY
	)
	if animatePosition then
		Overlay.tween(toastLayer, 0.16, { Position = targetPosition })
	else
		Registry.cancelTween(toastLayer)
		toastLayer.Position = targetPosition
	end
end

local function isSearchModifierActive(modifierKey: Enum.KeyCode?): boolean
	if modifierKey == nil then
		return true
	end
	local inputService = Services.UserInputService
	if modifierKey == Enum.KeyCode.LeftControl or modifierKey == Enum.KeyCode.RightControl then
		return inputService:IsKeyDown(Enum.KeyCode.LeftControl) or inputService:IsKeyDown(Enum.KeyCode.RightControl)
	elseif modifierKey == Enum.KeyCode.LeftShift or modifierKey == Enum.KeyCode.RightShift then
		return inputService:IsKeyDown(Enum.KeyCode.LeftShift) or inputService:IsKeyDown(Enum.KeyCode.RightShift)
	elseif modifierKey == Enum.KeyCode.LeftAlt or modifierKey == Enum.KeyCode.RightAlt then
		return inputService:IsKeyDown(Enum.KeyCode.LeftAlt) or inputService:IsKeyDown(Enum.KeyCode.RightAlt)
	end
	return inputService:IsKeyDown(modifierKey)
end

local function isPointInsideGui(point: Vector2 | Vector3, gui: GuiObject): boolean
	local pos = gui.AbsolutePosition
	local size = gui.AbsoluteSize
	return point.X >= pos.X and point.X <= pos.X + size.X and point.Y >= pos.Y and point.Y <= pos.Y + size.Y
end

local function matchesAnchorPointer(anchorButton: Enum.UserInputType?, inputType: Enum.UserInputType): boolean
	if anchorButton == nil or inputType == anchorButton then
		return true
	end
	return (anchorButton == Enum.UserInputType.MouseButton1 and inputType == Enum.UserInputType.Touch)
		or (anchorButton == Enum.UserInputType.Touch and inputType == Enum.UserInputType.MouseButton1)
end

local function getFocusedPopoverTextBox(active: Registry.ActivePopover): TextBox?
	if active.focusedTextBox ~= nil and active.focusedTextBox.Parent ~= nil then
		return active.focusedTextBox
	end
	local focused = Input.getFocusedTextBox()
	if focused == nil then
		return nil
	end
	-- Walk .Parent directly so both real Roblox Instances and lightweight test doubles work uniformly.
	local cursor: any = focused
	while cursor ~= nil do
		if cursor == active.container then
			return focused
		end
		cursor = cursor.Parent
	end
	return nil
end

function Overlay.shouldPreservePopoverOnResize(viewportSize: Vector2?): boolean
	local active = Registry.activePopover
	if not active or active.container.Parent == nil or not active.container.Visible then
		return false
	end
	if getFocusedPopoverTextBox(active) ~= nil then
		markPopoverTextBoxEdited(active, viewportSize)
		return true
	end
	-- Soft keyboard Enter/Done or hide-keyboard blurs the TextBox right before ScreenGui.AbsoluteSize restores height.
	if Input.isTouchMode() and active.hadTextBoxFocus then
		if viewportSize == nil or active.keyboardViewportWidth == nil or math.abs(viewportSize.X - active.keyboardViewportWidth) <= 2 then
			return true
		end
	end
	return false
end

function Overlay.clampActivePopover(viewportSize: Vector2?)
	local active = Registry.activePopover
	local overlayLayer = Registry.overlayLayer
	if not active or not overlayLayer or active.container.Parent == nil or not active.container.Visible then
		return
	end
	local layerSize = viewportSize or Common.getViewportSize(overlayLayer) or overlayLayer.AbsoluteSize
	local topSafeMargin = math.max(8, Layout.getTopSafeInset() + 8)
	active.container.Position = Common.clampFramePosition(
		active.container,
		active.container.Position,
		active.container.AbsoluteSize,
		layerSize,
		8,
		topSafeMargin
	)
end

function Overlay.init(screenGui: ScreenGui)
	local hudLayer = Theme.create("Frame", {
		Name = "HudLayer",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Hud,
		Parent = screenGui,
	}) :: Frame

	local overlayLayer = Theme.create("Frame", {
		Name = "OverlayLayer",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Popover,
		Parent = screenGui,
	}) :: Frame

	local tooltipOuter = Theme.create("Frame", {
		Name = "Tooltip",
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = Registry.zLayers.Tooltip,
		Parent = overlayLayer,
	}) :: Frame
	Theme.create("UIStroke", {
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = tooltipOuter,
	}, {
		Color = "BorderOuter",
	})
	Theme.create("UISizeConstraint", {
		MaxSize = Vector2.new(220, 400),
		Parent = tooltipOuter,
	})

	local tooltipInner = Theme.create("Frame", {
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BorderSizePixel = 1,
		BorderMode = Enum.BorderMode.Inset,
		ClipsDescendants = true,
		ZIndex = Registry.zLayers.Tooltip + 1,
		Parent = tooltipOuter,
	}, {
		BackgroundColor3 = "BgSurface",
		BorderColor3 = "BorderStrong",
	}) :: Frame
	Theme.registerSurface(tooltipInner, { BackgroundTransparency = "SurfaceTransparency" })

	local tooltipLabel = Theme.create("TextLabel", {
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		Text = "",
		TextSize = 11,
		FontFace = Theme.Fonts.Primary,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = Registry.zLayers.Tooltip + 2,
		Parent = tooltipInner,
	}, {
		TextColor3 = "TextPrimary",
	}) :: TextLabel
	Common.addPadding(tooltipLabel, 5, 8, 5, 8)
	Theme.create("UISizeConstraint", {
		MaxSize = Vector2.new(218, 390),
		Parent = tooltipLabel,
	})

	local toastLayer = Theme.create("Frame", {
		Name = "ToastLayer",
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.fromOffset(12, 68),
		Size = UDim2.new(0, 440, 1, -104),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Toast,
		Parent = screenGui,
	}) :: Frame

	local toastListLayout = Theme.create("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Top,
		Padding = UDim.new(0, 4),
		Parent = toastLayer,
	}) :: UIListLayout

	Registry.hudLayer = hudLayer
	Registry.overlayLayer = overlayLayer
	Registry.tooltipFrame = tooltipOuter
	Registry.tooltipLabel = tooltipLabel
	Registry.toastLayer = toastLayer
	Registry.toastListLayout = toastListLayout
	applyToastLayerLayout(false)
	Input.init()
	Layout.init()

	-- Centralized O(1) dispatcher for popovers, keypickers, search shortcut, and window toggles.
	Registry.trackSignal(Services.UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if Registry.listeningKeyPicker then
			local capture = Registry.listeningKeyPicker
			capture.onInput(input)
			return
		end

		if input.KeyCode == Enum.KeyCode.Escape then
			Overlay.closeActivePopover()
			return
		end

		if Input.isDismissPointer(input.UserInputType) then
			local active = Registry.activePopover
			if active and active.container.Parent ~= nil and active.container.Visible then
				local recordedInternal = active.lastInternalInput == input
				active.lastInternalInput = nil
				-- Skip closing on matching pointer press over the anchor trigger so its click handler toggles cleanly.
				local insideContainer = recordedInternal or isPointInsideGui(input.Position, active.container)
				local matchesAnchorButton = matchesAnchorPointer(active.anchorButton, input.UserInputType)
				local insideTriggerAnchor = matchesAnchorButton
					and active.anchor ~= nil
					and active.anchor.Parent ~= nil
					and isPointInsideGui(input.Position, active.anchor)
				if not insideContainer and not insideTriggerAnchor then
					-- On Touch, tapping away from an active TextBox hides the keyboard while keeping the typed string & popover open.
					if Input.isTouchMode() then
						local focusedBox = getFocusedPopoverTextBox(active)
						if focusedBox ~= nil then
							markPopoverTextBoxEdited(active)
							active.handlingTouchUnfocus = true
							active.focusedTextBox = nil
							Input.releaseTextBoxFocus(focusedBox)
							active.handlingTouchUnfocus = false
							return
						end
						if active.dismissedKeyboardThisFrame then
							clearDismissedKeyboardFlag(active)
							return
						end
					end
					Overlay.closeActivePopover()
				end
			end
		end

		if gameProcessed then
			return
		end

		if
			Registry.searchShortcutKey ~= nil
			and input.KeyCode == Registry.searchShortcutKey
			and Registry.onSearchShortcut ~= nil
			and isSearchModifierActive(Registry.searchShortcutModifier)
		then
			Registry.onSearchShortcut()
			return
		end

		if input.KeyCode == Registry.toggleKey and Registry.mainWindow then
			Registry.mainWindow:SetVisible(not Registry.mainWindow.IsOpen)
			return
		end

		local keyName = resolveInputKeyName(input)
		if not keyName then
			return
		end
		local bucket = Registry.keybindBuckets[keyName]
		if bucket then
			for entry in bucket do
				entry.onInputBegan()
			end
		end
	end))

	Registry.trackSignal(Services.UserInputService.InputChanged:Connect(function(input)
		local dragHandler = Registry.activeDrag
		if dragHandler ~= nil then
			local dragInput = Registry.activeDragInput
			local isTrackedTouch = dragInput ~= nil and dragInput.UserInputType == Enum.UserInputType.Touch
			if isTrackedTouch then
				if input ~= dragInput then
					return
				end
			elseif input.UserInputType ~= Enum.UserInputType.MouseMovement then
				return
			end
			if Registry.activeTooltipTarget ~= nil then
				Overlay.hideTooltip()
			end
			local position = input.Position
			dragHandler(position.X, position.Y)
			return
		end

		if input.UserInputType ~= Enum.UserInputType.MouseMovement or not Input.hasHoverPointer() then
			return
		end
		local tooltipTarget = Registry.activeTooltipTarget
		if tooltipTarget == nil then
			return
		end
		if tooltipTarget.Parent == nil or not tooltipTarget.Visible then
			Overlay.hideTooltip()
		else
			local position = input.Position
			Overlay.positionTooltip(position.X, position.Y)
		end
	end))

	Registry.trackSignal(Services.UserInputService.InputEnded:Connect(function(input, _gameProcessed)
		local touchRelease = Registry.activeTouchReleases[input]
		if touchRelease ~= nil then
			Registry.activeTouchReleases[input] = nil
			touchRelease()
		end

		local dragInput = Registry.activeDragInput
		if dragInput ~= nil and dragInput.UserInputType == Enum.UserInputType.Touch then
			if input == dragInput then
				Registry.endDrag(nil, input)
			end
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
			Registry.endDrag(nil)
		end

		-- Always dispatch InputEnded regardless of gameProcessed so Hold keybinds never stick when focus changes.
		local keyName = resolveInputKeyName(input)
		if not keyName then
			return
		end
		local bucket = Registry.keybindBuckets[keyName]
		if bucket then
			for entry in bucket do
				entry.onInputEnded()
			end
		end
	end))
end

function Overlay.setNotificationPosition(position: Types.NotificationPosition)
	if position ~= "TopLeft" and position ~= "TopRight" and position ~= "BottomLeft" and position ~= "BottomRight" then
		return
	end
	Registry.notificationPosition = position
	applyToastLayerLayout(false)
end

function Overlay.syncToastOffset(_watermarkVisible: boolean)
	if Registry.notificationPosition ~= "TopLeft" then
		return
	end
	applyToastLayerLayout(true)
end

local function evictOverflowToasts()
	while Registry.activeToastCount > Registry.maxNotifications and Registry.activeToastHead <= Registry.activeToastTail do
		local oldest = Registry.activeToastQueue[Registry.activeToastHead]
		if oldest then
			oldest.dismiss()
		else
			Registry.activeToastHead += 1
		end
	end
end

function Overlay.setMaxNotifications(limit: number)
	if type(limit) ~= "number" or limit ~= limit or math.abs(limit) == math.huge then
		return
	end
	Registry.maxNotifications = math.max(1, math.floor(limit))
	evictOverflowToasts()
end

function Overlay.notify(
	title: string,
	description: (string | number)?,
	durationSeconds: number?,
	tone: Types.NotificationTone?
)
	if type(description) == "number" then
		durationSeconds = description
		description = nil
	end
	local toastLayer = Registry.toastLayer
	if not toastLayer then
		return
	end

	local toneToken = NOTIFICATION_TONE_TOKENS[tone or "Info"] or "AccentPrimary"
	local titleText = Common.formatText(title)
	local descriptionText = if type(description) == "string" and description ~= ""
		then Common.formatText(description)
		else ""
	local messageText = if descriptionText ~= ""
		then string.format("%s: %s", titleText, descriptionText)
		else titleText

	Registry.toastOrderCounter += 1
	local slot = Theme.create("Frame", {
		Name = "ToastSlot",
		LayoutOrder = Registry.toastOrderCounter,
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = Registry.zLayers.Toast,
		Parent = toastLayer,
	}) :: Frame

	local isRightAligned = Registry.notificationPosition == "TopRight" or Registry.notificationPosition == "BottomRight"
	local entryPos = if isRightAligned then UDim2.new(1, 220, 0, 0) else UDim2.fromOffset(-220, 0)
	local restingPos = if isRightAligned then UDim2.new(1, 0, 0, 0) else UDim2.fromOffset(0, 0)

	-- Omit constraints on cardOuter so it tracks cardInner pixel-for-pixel with zero overhang.
	local cardOuter, cardInner = Common.createSurfaceBox(
		slot,
		UDim2.fromOffset(0, 22),
		entryPos,
		"BgElevated",
		Registry.zLayers.Toast
	)
	cardOuter.Name = "Toast"
	if isRightAligned then
		cardOuter.AnchorPoint = Vector2.new(1, 0)
	end
	cardOuter.AutomaticSize = Enum.AutomaticSize.X
	cardInner.Size = UDim2.new(0, 0, 1, 0)
	cardInner.AutomaticSize = Enum.AutomaticSize.X
	cardInner.ClipsDescendants = true
	Common.addHudDepth(cardInner)
	local cardConstraint = Theme.create("UISizeConstraint", {
		MaxSize = Vector2.new(420, 22),
		Parent = cardInner,
	}) :: UISizeConstraint

	Theme.create("Frame", {
		Name = "AccentRail",
		Position = UDim2.fromOffset(-1, -1),
		Size = UDim2.new(0, 3, 1, 2),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Toast + 3,
		Parent = cardInner,
	}, {
		BackgroundColor3 = toneToken,
	})

	local toastLabel = Theme.create("TextLabel", {
		Name = "ToastLabel",
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = messageText,
		TextSize = 12,
		FontFace = Theme.Fonts.Primary,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = Registry.zLayers.Toast + 2,
		Parent = cardInner,
	}, {
		TextColor3 = "TextPrimary",
	}) :: TextLabel
	Common.applyTextStroke(toastLabel)
	Common.addPadding(toastLabel, 0, 10, 0, 10)
	local labelConstraint = Theme.create("UISizeConstraint", {
		MaxSize = Vector2.new(416, 22),
		Parent = toastLabel,
	}) :: UISizeConstraint

	local lastToastHeight = -1
	local function getToastHeight(): number
		return Common.computeLineHeight(toastLabel.TextSize, 10, 22)
	end
	local function syncToastLayout(animateSlot: boolean)
		local nextHeight = getToastHeight()
		if nextHeight == lastToastHeight then
			return
		end
		lastToastHeight = nextHeight
		cardOuter.Size = UDim2.fromOffset(0, nextHeight)
		cardConstraint.MaxSize = Vector2.new(420, nextHeight)
		labelConstraint.MaxSize = Vector2.new(416, nextHeight)
		if animateSlot then
			Overlay.tween(slot, 0.22, { Size = UDim2.new(1, 0, 0, nextHeight) }, nil, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
		else
			slot.Size = UDim2.new(1, 0, 0, nextHeight)
		end
	end

	syncToastLayout(true)
	Overlay.tween(cardOuter, 0.28, { Position = restingPos }, nil, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)

	Registry.activeToastTail += 1
	local queueIndex = Registry.activeToastTail
	local entry: Registry.ToastEntry = {
		queueIndex = queueIndex,
		dismissed = false,
		timerThread = nil,
		dismiss = nil :: any,
	}

	Theme.registerTextLayoutCallback(slot, function()
		if not entry.dismissed then
			syncToastLayout(false)
		end
	end)

	local function destroyToastSlot()
		Theme.unbindSubtree(slot)
		if slot.Parent ~= nil then
			slot:Destroy()
		end
	end

	entry.dismiss = function()
		if entry.dismissed then
			return
		end
		entry.dismissed = true

		local pendingThread = entry.timerThread
		if pendingThread ~= nil then
			entry.timerThread = nil
			-- task.cancel must not cancel the currently executing timer thread itself.
			if pendingThread ~= coroutine.running() then
				task.cancel(pendingThread)
			end
		end

		-- Guard against stale task.delay callbacks firing after Unload() + re-init.
		if Registry.activeToastQueue[entry.queueIndex] == entry then
			Registry.activeToastQueue[entry.queueIndex] = nil
			Registry.activeToastCount = math.max(0, Registry.activeToastCount - 1)
			while Registry.activeToastHead <= Registry.activeToastTail and Registry.activeToastQueue[Registry.activeToastHead] == nil do
				Registry.activeToastHead += 1
			end
			if Registry.activeToastHead > Registry.activeToastTail then
				Registry.activeToastHead = 1
				Registry.activeToastTail = 0
			end
		end

		if Registry.isUnloaded or slot.Parent == nil then
			destroyToastSlot()
			return
		end

		local exitDistance = math.max(260, cardOuter.AbsoluteSize.X + 24)
		local exitPos = if isRightAligned then UDim2.new(1, exitDistance, 0, 0) else UDim2.fromOffset(-exitDistance, 0)
		Overlay.tween(cardOuter, 0.24, { Position = exitPos }, function()
			if Registry.isUnloaded or not slot.Parent then
				destroyToastSlot()
				return
			end
			Overlay.tween(slot, 0.16, { Size = UDim2.new(1, 0, 0, 0) }, destroyToastSlot, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
		end, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
	end

	Registry.activeToastQueue[queueIndex] = entry
	Registry.activeToastCount += 1
	evictOverflowToasts()

	local lifetime = durationSeconds or 3.5
	entry.timerThread = task.delay(lifetime, entry.dismiss)
end

return Overlay
