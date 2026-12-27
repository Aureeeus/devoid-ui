--!strict

local Services = require("../../Core/Services")
local Registry = require("../../Core/Registry")
local Input = require("../../Core/Input")
local Layout = require("../../Core/Layout")
local Theme = require("../../Core/Theme")
local Overlay = require("../../Core/Overlay")
local Serializer = require("../../Core/Serializer")
local Hud = require("../../Containers/Hud")
local ActionDock = require("../../Containers/ActionDock")
local Common = require("../Common")
local Shared = require("./Shared")
local Types = require("../../Types")

local Pickers = {}

local SATURATION_TRANSPARENCY = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(1, 1),
})

local VALUE_TRANSPARENCY = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(1, 0),
})

local HUE_COLOR_SEQUENCE = ColorSequence.new({
	ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 0, 0)),
	ColorSequenceKeypoint.new(0.17, Color3.fromRGB(255, 255, 0)),
	ColorSequenceKeypoint.new(0.33, Color3.fromRGB(0, 255, 0)),
	ColorSequenceKeypoint.new(0.50, Color3.fromRGB(0, 255, 255)),
	ColorSequenceKeypoint.new(0.67, Color3.fromRGB(0, 0, 255)),
	ColorSequenceKeypoint.new(0.83, Color3.fromRGB(255, 0, 255)),
	ColorSequenceKeypoint.new(1.00, Color3.fromRGB(255, 0, 0)),
})

local ALPHA_TRANSPARENCY = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(1, 1),
})

function Pickers.createKeyPickerAttachment(
	widgetContext: Shared.WidgetContext,
	attachmentContainer: Frame,
	idx: string,
	config: Types.KeyPickerConfig,
	syncToggleObject: Types.ControlObject<boolean>?
)
	local defaultKey = config.Default or "None"
	local allowedModes: { string } = config.Modes or { "Always", "Toggle", "Hold", "Keypress" }
	local defaultMode = config.Mode or allowedModes[1] or "Toggle"
	local isListening = false
	local currentActive = if defaultMode == "Always"
		then true
		elseif config.SyncToggleState and syncToggleObject then syncToggleObject.Value == true
		else false

	local keyPicker: any = {
		Type = "KeyPicker",
		Idx = idx,
		Text = config.Text or (syncToggleObject and (syncToggleObject :: any).Text) or idx,
		Value = defaultKey,
		Mode = defaultMode,
		Default = defaultKey,
		SyncToggleState = config.SyncToggleState == true,
		Pinned = (config.PinToMobile == true) and not (config.NoUI == true),
		NoUI = config.NoUI == true,
		Ignore = config.Ignore,
		Changed = nil,
		ChangedCallback = config.ChangedCallback,
		ClickCallback = nil :: ((active: boolean) -> ())?,
	}

	local pickOuter, pickInner, pickStroke = Common.createLinoriaBox(
		attachmentContainer,
		UDim2.fromOffset(28, 15),
		nil,
		"BgSurface",
		Registry.zLayers.Base + 2,
		false,
		true
	)
	pickOuter.Name = "KeyPicker_" .. idx
	pickOuter.AutomaticSize = Enum.AutomaticSize.X
	pickInner.Size = UDim2.fromScale(0, 1)
	pickInner.AutomaticSize = Enum.AutomaticSize.X
	Common.addPadding(pickInner, 0, 6, 0, 6)

	local pickButton = Theme.create("TextButton", {
		Size = UDim2.new(0, 16, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		TextSize = 11,
		ZIndex = Registry.zLayers.Base + 4,
		Parent = pickInner,
	}, nil, "Mono") :: TextButton
	Common.applyTextStroke(pickButton)
	local activeTextSize = config.TextSize
	local activeFontRole = config.FontRole
	Shared.applyOptionalTypography({ pickButton }, activeTextSize, activeFontRole)

	local lastPickHeight = -1
	local function syncKeyPickerHeight()
		local nextHeight = Common.computeLineHeight(pickButton.TextSize, 4, 15)
		if nextHeight == lastPickHeight then
			return
		end
		lastPickHeight = nextHeight
		pickOuter.Size = UDim2.fromOffset(28, nextHeight)
	end
	syncKeyPickerHeight()
	Theme.registerTextLayoutCallback(pickOuter, syncKeyPickerHeight)

	Common.bindHoverHighlight(pickButton, pickStroke, "AccentPrimary", function()
		return Input.hasHoverPointer() and not isListening
	end)
	Overlay.bindTooltip(pickButton, config.Tooltip)

	local function refreshBadgeText(instant: boolean?)
		local nextText: string
		local textToken: string
		local borderToken: string
		local bgToken: string

		if Input.isTouchMode() then
			if keyPicker.NoUI then
				nextText = Common.formatText(tostring(keyPicker.Mode))
				textToken = "TextSecondary"
				borderToken = "BorderOuter"
				bgToken = "BgSurface"
			elseif keyPicker.Pinned then
				nextText = Common.formatText("pinned")
				textToken = "AccentPrimary"
				borderToken = "AccentPrimary"
				bgToken = "BgHover"
			else
				nextText = Common.formatText("dock")
				textToken = "TextSecondary"
				borderToken = "BorderOuter"
				bgToken = "BgSurface"
			end
		elseif isListening then
			nextText = "..."
			textToken = "AccentPrimary"
			borderToken = "AccentPrimary"
			bgToken = "BgHover"
		else
			nextText = Common.formatKeyName(keyPicker.Value)
			textToken = "TextPrimary"
			borderToken = "BorderOuter"
			bgToken = "BgSurface"
		end

		pickButton.Text = nextText
		Theme.register(pickButton, { TextColor3 = textToken })
		if instant then
			Theme.register(pickStroke, { Color = borderToken })
			Theme.register(pickInner, { BackgroundColor3 = bgToken })
		else
			Common.tweenBorderToken(pickStroke, "Color", borderToken)
			Overlay.tweenTheme(pickInner, { BackgroundColor3 = bgToken }, 0.10)
		end
	end
	refreshBadgeText(true)

	keyPicker._setActiveFromToggle = function(active: boolean)
		if keyPicker.Mode == "Always" then
			return
		end
		currentActive = active == true
		Hud.updateKeybind(keyPicker)
		ActionDock.syncKeybind(keyPicker)
		Registry.notifyDependents(keyPicker)
	end

	if keyPicker.SyncToggleState and syncToggleObject then
		local list = (syncToggleObject :: any)._syncedKeyPickers
		if list then
			table.insert(list, keyPicker)
		end
	end

	local function applyModeTransition(newMode: string): boolean
		keyPicker.Mode = newMode
		if newMode == "Always" then
			currentActive = true
		elseif newMode == "Hold" or newMode == "Keypress" then
			currentActive = false
		end
		if keyPicker.SyncToggleState and syncToggleObject then
			syncToggleObject:SetValue(currentActive)
		end
		return true
	end

	local function setMode(newMode: string)
		applyModeTransition(newMode)
		refreshBadgeText()
		Hud.updateKeybind(keyPicker)
		ActionDock.syncKeybind(keyPicker)
		Registry.notifyDependents(keyPicker)
		if config.Callback then
			task.spawn(config.Callback, currentActive)
		end
	end

	local keyEntry: Registry.KeybindEntry = {
		key = defaultKey,
		onInputBegan = function()
			if keyPicker.Mode == "Toggle" then
				currentActive = not currentActive
			elseif keyPicker.Mode == "Hold" or keyPicker.Mode == "Keypress" then
				currentActive = true
			else
				return
			end
			if keyPicker.SyncToggleState and syncToggleObject then
				syncToggleObject:SetValue(currentActive)
			end
			Hud.updateKeybind(keyPicker)
			ActionDock.syncKeybind(keyPicker)
			Registry.notifyDependents(keyPicker)
			if config.Callback then
				task.spawn(config.Callback, currentActive)
			end
			if keyPicker.ClickCallback then
				task.spawn(keyPicker.ClickCallback, currentActive)
			end
		end,
		onInputEnded = function()
			if keyPicker.Mode ~= "Hold" and keyPicker.Mode ~= "Keypress" then
				return
			end
			if not currentActive then
				return
			end
			currentActive = false
			if keyPicker.SyncToggleState and syncToggleObject then
				syncToggleObject:SetValue(false)
			end
			Hud.updateKeybind(keyPicker)
			ActionDock.syncKeybind(keyPicker)
			Registry.notifyDependents(keyPicker)
			if config.Callback then
				task.spawn(config.Callback, false)
			end
		end,
	}

	Registry.bindKeyEntry(keyEntry, defaultKey)

	function keyPicker:_triggerBegan()
		keyEntry.onInputBegan()
	end

	function keyPicker:_triggerEnded()
		keyEntry.onInputEnded()
	end

	function keyPicker:SetPinned(pinned: boolean)
		if keyPicker.NoUI then
			return
		end
		local nextPinned = pinned == true
		if keyPicker.Pinned == nextPinned then
			return
		end
		keyPicker.Pinned = nextPinned
		ActionDock.syncKeybind(keyPicker)
		refreshBadgeText()
	end

	function keyPicker:IsPinned(): boolean
		return keyPicker.Pinned == true
	end

	function keyPicker:GetState(): boolean
		if keyPicker.Mode == "Always" then
			return true
		end
		return currentActive
	end

	function keyPicker:SetValue(data: any)
		local modeChanged = false
		if type(data) == "table" then
			keyPicker.Value = tostring(data[1] or "None")
			if type(data[2]) == "string" and data[2] ~= keyPicker.Mode then
				modeChanged = applyModeTransition(data[2])
			end
		elseif type(data) == "string" then
			keyPicker.Value = data
		end
		if (keyPicker.Value == "None" or keyPicker.Value == "") and (keyPicker.Mode == "Hold" or keyPicker.Mode == "Keypress") then
			currentActive = false
		end
		Registry.bindKeyEntry(keyEntry, keyPicker.Value)
		refreshBadgeText()
		Hud.updateKeybind(keyPicker)
		ActionDock.syncKeybind(keyPicker)
		Registry.notifyDependents(keyPicker)
		if modeChanged and config.Callback then
			task.spawn(config.Callback, currentActive)
		end
		if keyPicker.Changed then
			task.spawn(keyPicker.Changed, keyPicker.Value)
		end
	end

	function keyPicker:OnChanged(callback: (value: any) -> ())
		keyPicker.Changed = callback
	end

	function keyPicker:OnClick(callback: (active: boolean) -> ())
		keyPicker.ClickCallback = callback
	end

	function keyPicker:DoClick()
		keyEntry.onInputBegan()
	end

	local activeModeOuter: Frame? = nil
	local closeActiveModeMenu: (() -> ())? = nil

	function keyPicker:SetVisible(visible: boolean)
		local shouldShow = Common.setRowVisible(pickOuter, visible)
		if not shouldShow then
			Shared.dismissRegisteredPopover(activeModeOuter, closeActiveModeMenu)
		end
	end

	function keyPicker:SetTextSize(size: number?): boolean
		local ok = Shared.setTargetsTextSize({ pickButton }, size, syncKeyPickerHeight)
		if ok then
			activeTextSize = size
		end
		return ok
	end

	local function enterListeningMode()
		if Input.isTouchMode() then
			return
		end
		Overlay.closeActivePopover()
		Shared.cancelActiveKeyPickerListener()
		isListening = true
		refreshBadgeText()

		Registry.listeningKeyPicker = {
			cancel = function()
				if isListening then
					isListening = false
					refreshBadgeText()
				end
			end,
			onInput = function(input: InputObject)
				if input.UserInputType == Enum.UserInputType.Touch then
					isListening = false
					Registry.listeningKeyPicker = nil
					refreshBadgeText()
					return
				end

				if input.KeyCode == Enum.KeyCode.Escape then
					isListening = false
					Registry.listeningKeyPicker = nil
					keyPicker:SetValue({ "None", keyPicker.Mode })
					return
				end

				local captured: string? = nil
				local rawEnum: (Enum.KeyCode | Enum.UserInputType)? = nil
				if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
					captured = input.KeyCode.Name
					rawEnum = input.KeyCode
				elseif
					input.UserInputType == Enum.UserInputType.MouseButton1
					or input.UserInputType == Enum.UserInputType.MouseButton2
					or input.UserInputType == Enum.UserInputType.MouseButton3
				then
					captured = input.UserInputType.Name
					rawEnum = input.UserInputType
				end

				if captured then
					isListening = false
					Registry.listeningKeyPicker = nil
					keyPicker:SetValue({ captured, keyPicker.Mode })
					if keyPicker.ChangedCallback and rawEnum then
						task.spawn(keyPicker.ChangedCallback, rawEnum)
					end
				end
			end,
		}
	end

	local function openModePopover(anchorButton: Enum.UserInputType?, includeTouchActions: boolean?)
		if activeModeOuter ~= nil then
			Shared.dismissRegisteredPopover(activeModeOuter, closeActiveModeMenu)
			return
		end

		Shared.cancelActiveKeyPickerListener()

		local overlayLayer = Registry.overlayLayer
		if not overlayLayer then
			return
		end

		local modeOuter, modeInner = Common.createLinoriaBox(
			overlayLayer,
			UDim2.fromOffset(if includeTouchActions then 92 else 76, 0),
			nil,
			"BgCanvas",
			Registry.zLayers.Popover,
			false,
			true
		)
		modeOuter.AutomaticSize = Enum.AutomaticSize.Y
		modeInner.Size = UDim2.fromScale(1, 0)
		modeInner.AutomaticSize = Enum.AutomaticSize.Y
		Common.addPadding(modeInner, 2, 2, 2, 2)
		Common.addListLayout(modeInner, 1)

		local function closePopover()
			if activeModeOuter == modeOuter then
				activeModeOuter = nil
				closeActiveModeMenu = nil
			end
			Shared.destroyPopoverFrame(modeOuter)
		end

		activeModeOuter = modeOuter
		closeActiveModeMenu = closePopover
		Overlay.registerPopover(modeOuter, closePopover, pickButton, anchorButton or Enum.UserInputType.MouseButton2)

		local modeOptionHeight = Common.computeLineHeight(
			Theme.getScaledTextSize(11),
			7,
			if includeTouchActions then Layout.getDensityMetrics().dropdownOptionMinHeight else 18
		)
		for _, modeName in allowedModes do
			local isSelected = keyPicker.Mode == modeName
			local optionButton = Theme.create("TextButton", {
				Size = UDim2.new(1, 0, 0, modeOptionHeight),
				AutoButtonColor = false,
				BackgroundTransparency = if isSelected then 0 else 1,
				Text = Common.formatText(modeName),
				TextSize = 11,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = Registry.zLayers.Popover + 2,
				Parent = modeInner,
			}, {
				BackgroundColor3 = "BgElevated",
				TextColor3 = if isSelected then "AccentPrimary" else "TextSecondary",
			}, if isSelected then "PrimaryMedium" else "Primary") :: TextButton
			Common.applyTextStroke(optionButton)
			Common.addPadding(optionButton, 0, 6, 0, 6)

			optionButton.MouseButton1Click:Connect(function()
				setMode(modeName)
				Shared.dismissRegisteredPopover(modeOuter, closePopover)
			end)
		end

		if includeTouchActions and not keyPicker.NoUI then
			Theme.create("Frame", {
				Size = UDim2.new(1, 0, 0, 1),
				BorderSizePixel = 0,
				ZIndex = Registry.zLayers.Popover + 2,
				Parent = modeInner,
			}, {
				BackgroundColor3 = "BorderSubtle",
			})

			local actionButton = Theme.create("TextButton", {
				Name = "PinAction",
				Size = UDim2.new(1, 0, 0, modeOptionHeight),
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				Text = Common.formatText(if keyPicker.Pinned then "unpin" else "pin to dock"),
				TextSize = 11,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = Registry.zLayers.Popover + 2,
				Parent = modeInner,
			}, {
				TextColor3 = "TextSecondary",
			}, "Primary") :: TextButton
			Common.applyTextStroke(actionButton)
			Common.addPadding(actionButton, 0, 6, 0, 6)
			actionButton.MouseButton1Click:Connect(function()
				Shared.dismissRegisteredPopover(modeOuter, closePopover)
				keyPicker:SetPinned(not keyPicker.Pinned)
			end)
		end

		Overlay.placeBelowAnchor(modeOuter, pickOuter, 44)
		Overlay.animatePopoverIn(modeOuter)
	end

	local unsubscribeInputMode: (() -> ())? = Input.onModeChanged(function(nextMode)
		if nextMode == "Touch" and isListening then
			Shared.cancelActiveKeyPickerListener()
		end
		Shared.dismissRegisteredPopover(activeModeOuter, closeActiveModeMenu)
		refreshBadgeText(true)
	end)

	local function cleanupInputSubscription()
		if unsubscribeInputMode ~= nil then
			unsubscribeInputMode()
			unsubscribeInputMode = nil
		end
	end

	table.insert(Registry.unloadCallbacks, cleanupInputSubscription)
	if (pickOuter :: any).Destroying ~= nil then
		Registry.trackSignal((pickOuter :: any).Destroying:Connect(cleanupInputSubscription))
	end

	pickButton.MouseButton1Click:Connect(function()
		if Input.isTouchMode() then
			openModePopover(Enum.UserInputType.MouseButton1, true)
		else
			enterListeningMode()
		end
	end)

	pickButton.MouseButton2Click:Connect(function()
		openModePopover(Enum.UserInputType.MouseButton2, false)
	end)

	Hud.registerKeybind(keyPicker)
	ActionDock.syncKeybind(keyPicker)
	widgetContext.library.Options[idx] = keyPicker
	return keyPicker
end

local function formatRgbString(color: Color3): string
	return string.format(
		"%d, %d, %d",
		math.clamp(math.round(color.R * 255), 0, 255),
		math.clamp(math.round(color.G * 255), 0, 255),
		math.clamp(math.round(color.B * 255), 0, 255)
	)
end

local function parseRgbString(text: string): Color3?
	local redText, greenText, blueText = string.match(text, "(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
	local red, green, blue = tonumber(redText), tonumber(greenText), tonumber(blueText)
	if red and green and blue then
		return Color3.fromRGB(
			math.clamp(red, 0, 255),
			math.clamp(green, 0, 255),
			math.clamp(blue, 0, 255)
		)
	end
	return nil
end

function Pickers.createColorPickerAttachment(
	widgetContext: Shared.WidgetContext,
	attachmentContainer: Frame,
	idx: string,
	config: Types.ColorPickerConfig
)
	local hue, saturation, brightness = Color3.toHSV(config.Default)
	local transparency = config.Transparency or 0

	local colorPicker: any = {
		Type = "ColorPicker",
		Idx = idx,
		Value = config.Default,
		Transparency = transparency,
		Default = config.Default,
		Ignore = config.Ignore,
		Changed = nil,
	}

	local swatchOuter = Theme.create("Frame", {
		Name = "ColorPicker_" .. idx,
		Size = UDim2.fromOffset(28, 14),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Base + 2,
		Parent = attachmentContainer,
	}) :: Frame
	Common.addPadding(swatchOuter, 1, 1, 1, 1)
	local swatchStroke = Theme.create("UIStroke", {
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = swatchOuter,
	}, {
		Color = "BorderOuter",
	}) :: UIStroke

	local swatchInner = Theme.create("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = config.Default,
		BackgroundTransparency = transparency * 0.5,
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Base + 3,
		Parent = swatchOuter,
	}) :: Frame
	local swatchInnerStroke = Theme.create("UIStroke", {
		Thickness = 1,
		Color = Theme.getDarkerColor(config.Default),
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = swatchInner,
	}) :: UIStroke

	local swatchButton = Theme.create("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		ZIndex = Registry.zLayers.Base + 4,
		Parent = swatchInner,
	}) :: TextButton

	Common.bindHoverHighlight(swatchButton, swatchStroke, "AccentPrimary")
	Overlay.bindTooltip(swatchButton, config.Tooltip)

	local function applySwatchVisuals(color: Color3, alpha: number)
		swatchInner.BackgroundColor3 = color
		swatchInnerStroke.Color = Theme.getDarkerColor(color)
		swatchInner.BackgroundTransparency = alpha * 0.5
	end

	local function fireColorCallbacks(color: Color3, alpha: number)
		if config.Callback then
			task.spawn(config.Callback, color, alpha)
		end
		if colorPicker.Changed then
			task.spawn(colorPicker.Changed, color, alpha)
		end
	end

	local function applyColorUpdate(notifyCallback: boolean)
		local newColor = Color3.fromHSV(hue, saturation, brightness)
		colorPicker.Value = newColor
		colorPicker.Transparency = transparency
		applySwatchVisuals(newColor, transparency)
		if notifyCallback then
			fireColorCallbacks(newColor, transparency)
		end
	end

	function colorPicker:SetValueRGB(color: Color3, newTransparency: number?, silent: boolean?)
		hue, saturation, brightness = Color3.toHSV(color)
		if newTransparency ~= nil then
			transparency = math.clamp(newTransparency, 0, 1)
		end
		colorPicker.Value = color
		colorPicker.Transparency = transparency
		applySwatchVisuals(color, transparency)
		if not silent then
			fireColorCallbacks(color, transparency)
		end
	end

	function colorPicker:SetValue(hsvTable: any)
		if typeof(hsvTable) == "Color3" then
			colorPicker:SetValueRGB(hsvTable, transparency)
		elseif type(hsvTable) == "table" then
			hue = hsvTable[1] or hue
			saturation = hsvTable[2] or saturation
			brightness = hsvTable[3] or brightness
			if type(hsvTable[4]) == "number" then
				transparency = math.clamp(hsvTable[4], 0, 1)
			end
			applyColorUpdate(true)
		end
	end

	function colorPicker:OnChanged(callback: (color: Color3, transparency: number) -> ())
		colorPicker.Changed = callback
	end

	local activeTextSize = config.TextSize
	local activeFontRole = config.FontRole
	local activePickerTitle: TextLabel? = nil

	local activeColorPopover: Frame? = nil
	local activeColorPopoverKind: ("picker" | "menu")? = nil
	local closeActiveColorPopover: (() -> ())? = nil

	function colorPicker:SetVisible(visible: boolean)
		local shouldShow = visible == true
		swatchOuter.Visible = shouldShow
		if not shouldShow then
			Shared.dismissRegisteredPopover(activeColorPopover, closeActiveColorPopover)
		end
	end

	function colorPicker:SetTextSize(size: number?): boolean
		activeTextSize = size
		if activePickerTitle ~= nil and activePickerTitle.Parent ~= nil then
			return Theme.setInstanceTextSize(activePickerTitle, size)
		end
		return size == nil or (type(size) == "number" and size == size)
	end

	local function beginColorPopover(kind: "picker" | "menu"): boolean
		Shared.cancelActiveKeyPickerListener()
		if activeColorPopover ~= nil then
			local isSameKind = activeColorPopoverKind == kind
			Shared.dismissRegisteredPopover(activeColorPopover, closeActiveColorPopover)
			if isSameKind then
				return false
			end
		end
		return true
	end

	local function registerColorPopover(
		outer: Frame,
		kind: "picker" | "menu",
		anchorButton: Enum.UserInputType,
		onClose: (() -> ())?
	): () -> ()
		local function closePopover()
			if activeColorPopover == outer then
				activeColorPopover = nil
				activeColorPopoverKind = nil
				closeActiveColorPopover = nil
			end
			if onClose ~= nil then
				onClose()
			end
			Shared.destroyPopoverFrame(outer)
		end

		activeColorPopover = outer
		activeColorPopoverKind = kind
		closeActiveColorPopover = closePopover
		Overlay.registerPopover(outer, closePopover, swatchButton, anchorButton)
		return closePopover
	end

	local function copyCurrentColor()
		Registry.colorClipboard = colorPicker.Value
		local hexText = "#" .. string.lower(Serializer.rgbToHex(colorPicker.Value))
		Services.copyToClipboard(hexText)
		Overlay.notify("color copied", hexText, 2, "Info")
	end

	local function pasteClipboardColor(): boolean
		if Registry.colorClipboard then
			colorPicker:SetValueRGB(Registry.colorClipboard, transparency)
			return true
		end
		Overlay.notify("paste color", "copy a color first", 2, "Info")
		return false
	end

	local function openContextMenu()
		if not beginColorPopover("menu") then
			return
		end

		local overlayLayer = Registry.overlayLayer
		if not overlayLayer then
			return
		end

		local menuOuter, menuInner = Common.createLinoriaBox(
			overlayLayer,
			UDim2.fromOffset(100, 0),
			nil,
			"BgCanvas",
			Registry.zLayers.Popover,
			false,
			true
		)
		menuOuter.AutomaticSize = Enum.AutomaticSize.Y
		menuInner.Size = UDim2.fromScale(1, 0)
		menuInner.AutomaticSize = Enum.AutomaticSize.Y
		Common.addPadding(menuInner, 2, 2, 2, 2)
		Common.addListLayout(menuInner, 1)

		local closeMenu = registerColorPopover(menuOuter, "menu", Enum.UserInputType.MouseButton2, nil)

		local function addAction(labelText: string, onClick: () -> ())
			local actionButton = Theme.create("TextButton", {
				Size = UDim2.new(1, 0, 0, 18),
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				Text = labelText,
				TextSize = 11,
				FontFace = Theme.Fonts.Primary,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = Registry.zLayers.Popover + 2,
				Parent = menuInner,
			}, {
				TextColor3 = "TextPrimary",
			}) :: TextButton
			Common.addPadding(actionButton, 0, 6, 0, 6)
			actionButton.MouseEnter:Connect(function()
				if not Input.hasHoverPointer() then
					return
				end
				Theme.register(actionButton, { TextColor3 = "AccentPrimary" })
			end)
			actionButton.MouseLeave:Connect(function()
				Theme.register(actionButton, { TextColor3 = "TextPrimary" })
			end)
			actionButton.MouseButton1Click:Connect(function()
				Shared.dismissRegisteredPopover(menuOuter, closeMenu)
				onClick()
			end)
		end

		addAction("copy color", copyCurrentColor)
		addAction("paste color", function()
			pasteClipboardColor()
		end)

		Overlay.placeBelowAnchor(menuOuter, swatchOuter, nil)
		Overlay.animatePopoverIn(menuOuter)
	end

	local function openPickerPopover()
		if not beginColorPopover("picker") then
			return
		end

		local overlayLayer = Registry.overlayLayer
		if not overlayLayer then
			return
		end

		local hasTitle = config.Title ~= nil and config.Title ~= ""
		local resolvedTitleSize = if hasTitle
			then Theme.getScaledTextSize(12, if activeFontRole then nil else "Label", activeTextSize)
			else 0
		local titleHeight = if hasTitle then Common.computeLineHeight(resolvedTitleSize, 4, 16) else 0
		local topOffset = if hasTitle then math.max(24, titleHeight + 8) else 6
		local viewportSize = Common.getViewportSize(overlayLayer) or overlayLayer.AbsoluteSize
		local topSafeMargin = math.max(8, Layout.getTopSafeInset() + 8)
		local availableHeight = if viewportSize.Y > 0 then (viewportSize.Y - topSafeMargin - 16) else 1000
		local svSize = math.clamp(availableHeight - topOffset - 74, 110, 200)
		local pickerWidth = svSize + 30
		local totalHeight = topOffset + svSize + 74
		local leftWidth = if svSize == 200 then 98 else math.floor((pickerWidth - 14) * 0.45)
		local rightWidth = (pickerWidth - 14) - leftWidth
		local rightX = 4 + leftWidth + 6

		local pickerOuter, pickerInner = Common.createLinoriaBox(
			overlayLayer,
			UDim2.fromOffset(pickerWidth, totalHeight),
			nil,
			"BgSurface",
			Registry.zLayers.Popover,
			false,
			true
		)
		pickerInner.ClipsDescendants = true

		Theme.create("Frame", {
			Name = "HighlightBar",
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.new(1, 0, 0, 2),
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 3,
			Parent = pickerInner,
		}, {
			BackgroundColor3 = "AccentPrimary",
		})

		registerColorPopover(pickerOuter, "picker", Enum.UserInputType.MouseButton1, function()
			activePickerTitle = nil
			Registry.endDrag(pickerOuter)
		end)

		if hasTitle then
			local pickerTitle = Theme.create("TextLabel", {
				Position = UDim2.fromOffset(6, 4),
				Size = UDim2.new(1, -12, 0, titleHeight),
				BackgroundTransparency = 1,
				Text = Common.formatText(config.Title :: string),
				TextSize = 12,
				ZIndex = Registry.zLayers.Popover + 2,
				Parent = pickerInner,
			}, {
				TextColor3 = "TextPrimary",
			}, "PrimaryMedium") :: TextLabel
			Common.applyTextStroke(pickerTitle)
			activePickerTitle = pickerTitle
			Shared.applyOptionalTypography({ pickerTitle }, activeTextSize, activeFontRole)
		end

		local svOuter, svInner = Common.createLinoriaBox(
			pickerInner,
			UDim2.fromOffset(svSize, svSize),
			UDim2.fromOffset(4, topOffset),
			"BgCanvas",
			Registry.zLayers.Popover + 2,
			false,
			false,
			0
		)
		local svSurface = Theme.create("TextButton", {
			Size = UDim2.fromScale(1, 1),
			AutoButtonColor = false,
			Text = "",
			BackgroundColor3 = Color3.fromHSV(hue, 1, 1),
			ClipsDescendants = true,
			ZIndex = Registry.zLayers.Popover + 3,
			Parent = svInner,
		}) :: TextButton

		local satOverlay = Theme.create("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 4,
			Parent = svSurface,
		}) :: Frame
		Theme.create("UIGradient", {
			Transparency = SATURATION_TRANSPARENCY,
			Parent = satOverlay,
		})

		local valOverlay = Theme.create("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.fromRGB(0, 0, 0),
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 5,
			Parent = svSurface,
		}) :: Frame
		Theme.create("UIGradient", {
			Rotation = 90,
			Transparency = VALUE_TRANSPARENCY,
			Parent = valOverlay,
		})

		local svCursor = Theme.create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(saturation, 1 - brightness),
			Size = UDim2.fromOffset(6, 6),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 6,
			Parent = svSurface,
		}) :: Frame
		Theme.create("Frame", {
			Position = UDim2.fromOffset(1, 1),
			Size = UDim2.fromOffset(4, 4),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 7,
			Parent = svCursor,
		})

		local hueOuter, hueInner = Common.createLinoriaBox(
			pickerInner,
			UDim2.fromOffset(16, svSize),
			UDim2.fromOffset(svSize + 10, topOffset),
			"BgCanvas",
			Registry.zLayers.Popover + 2,
			false,
			false,
			0
		)
		local hueRail = Theme.create("TextButton", {
			Size = UDim2.fromScale(1, 1),
			AutoButtonColor = false,
			Text = "",
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 3,
			Parent = hueInner,
		}) :: TextButton
		Theme.create("UIGradient", {
			Rotation = 90,
			Color = HUE_COLOR_SEQUENCE,
			Parent = hueRail,
		})

		local hueMarker = Theme.create("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, hue),
			Size = UDim2.new(1, 0, 0, 2),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BorderColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 1,
			ZIndex = Registry.zLayers.Popover + 5,
			Parent = hueRail,
		}) :: Frame

		local alphaOuter, alphaInner = Common.createLinoriaBox(
			pickerInner,
			UDim2.fromOffset(pickerWidth - 8, 14),
			UDim2.fromOffset(4, topOffset + svSize + 4),
			"BgElevated",
			Registry.zLayers.Popover + 2,
			false,
			false,
			0
		)
		local alphaRail = Theme.create("TextButton", {
			Size = UDim2.fromScale(1, 1),
			AutoButtonColor = false,
			Active = true,
			Text = "",
			BackgroundColor3 = colorPicker.Value,
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 3,
			Parent = alphaInner,
		}) :: TextButton
		Theme.create("UIGradient", {
			Transparency = ALPHA_TRANSPARENCY,
			Parent = alphaRail,
		})
		local alphaCursor = Theme.create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(1 - transparency, 0),
			Size = UDim2.new(0, 3, 1, 0),
			Active = false,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 1,
			ZIndex = Registry.zLayers.Popover + 5,
			Parent = alphaRail,
		}) :: Frame

		local _, hexInner, hexStroke = Common.createLinoriaBox(
			pickerInner,
			UDim2.fromOffset(leftWidth, 20),
			UDim2.fromOffset(4, topOffset + svSize + 24),
			"BgElevated",
			Registry.zLayers.Popover + 2,
			true,
			true
		)
		local hexInput = Theme.create("TextBox", {
			Position = UDim2.fromOffset(4, 0),
			Size = UDim2.new(1, -8, 1, 0),
			BackgroundTransparency = 1,
			ClearTextOnFocus = false,
			Text = "#" .. string.lower(Serializer.rgbToHex(colorPicker.Value)),
			TextSize = 11,
			ZIndex = Registry.zLayers.Popover + 4,
			Parent = hexInner,
		}, {
			TextColor3 = "TextPrimary",
		}, "Mono") :: TextBox
		Common.applyTextStroke(hexInput)
		Common.bindHoverHighlight(hexInput, hexStroke, "AccentPrimary")

		local _, rgbInner, rgbStroke = Common.createLinoriaBox(
			pickerInner,
			UDim2.fromOffset(rightWidth, 20),
			UDim2.fromOffset(rightX, topOffset + svSize + 24),
			"BgElevated",
			Registry.zLayers.Popover + 2,
			true,
			true
		)
		local rgbInput = Theme.create("TextBox", {
			Position = UDim2.fromOffset(4, 0),
			Size = UDim2.new(1, -8, 1, 0),
			BackgroundTransparency = 1,
			ClearTextOnFocus = false,
			Text = formatRgbString(colorPicker.Value),
			TextSize = 11,
			ZIndex = Registry.zLayers.Popover + 4,
			Parent = rgbInner,
		}, {
			TextColor3 = "TextPrimary",
		}, "Mono") :: TextBox
		Common.applyTextStroke(rgbInput)
		Common.bindHoverHighlight(rgbInput, rgbStroke, "AccentPrimary")

		local function createActionButton(name: string, labelText: string, width: number, xOffset: number): TextButton
			local _, actionInner, actionStroke = Common.createLinoriaBox(
				pickerInner,
				UDim2.fromOffset(width, 20),
				UDim2.fromOffset(xOffset, topOffset + svSize + 48),
				"BgElevated",
				Registry.zLayers.Popover + 2,
				true,
				true
			)
			local button = Theme.create("TextButton", {
				Name = name,
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				AutoButtonColor = false,
				Text = Common.formatText(labelText),
				TextSize = 11,
				ZIndex = Registry.zLayers.Popover + 4,
				Parent = actionInner,
			}, {
				TextColor3 = "TextSecondary",
			}, "Mono") :: TextButton
			Common.applyTextStroke(button)
			Common.bindHoverHighlight(button, actionStroke, "AccentPrimary")
			return button
		end

		local copyButton = createActionButton("CopyColorButton", "copy", leftWidth, 4)
		local pasteButton = createActionButton("PasteColorButton", "paste", rightWidth, rightX)

		local function syncColorTextAndAlphaRail()
			alphaRail.BackgroundColor3 = colorPicker.Value
			hexInput.Text = "#" .. string.lower(Serializer.rgbToHex(colorPicker.Value))
			rgbInput.Text = formatRgbString(colorPicker.Value)
		end

		local function syncPickerVisuals()
			svSurface.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
			svCursor.Position = UDim2.fromScale(saturation, 1 - brightness)
			hueMarker.Position = UDim2.fromScale(0, hue)
			alphaCursor.Position = UDim2.fromScale(1 - transparency, 0)
			syncColorTextAndAlphaRail()
		end

		copyButton.MouseButton1Click:Connect(copyCurrentColor)
		pasteButton.MouseButton1Click:Connect(function()
			if pasteClipboardColor() then
				syncPickerVisuals()
			end
		end)

		local function updateSvFromMouse(pointerX: number, pointerY: number)
			local nextSaturation = math.clamp((pointerX - svOuter.AbsolutePosition.X) / math.max(1, svOuter.AbsoluteSize.X), 0, 1)
			local nextBrightness = 1 - math.clamp((pointerY - svOuter.AbsolutePosition.Y) / math.max(1, svOuter.AbsoluteSize.Y), 0, 1)
			if nextSaturation == saturation and nextBrightness == brightness then
				return
			end
			saturation = nextSaturation
			brightness = nextBrightness
			applyColorUpdate(true)
			svCursor.Position = UDim2.fromScale(saturation, 1 - brightness)
			syncColorTextAndAlphaRail()
		end

		local function updateHueFromMouse(_pointerX: number, pointerY: number)
			local nextHue = math.clamp((pointerY - hueOuter.AbsolutePosition.Y) / math.max(1, hueOuter.AbsoluteSize.Y), 0, 1)
			if nextHue == hue then
				return
			end
			hue = nextHue
			applyColorUpdate(true)
			svSurface.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
			hueMarker.Position = UDim2.fromScale(0, hue)
			syncColorTextAndAlphaRail()
		end

		local function updateAlphaFromMouse(pointerX: number, _pointerY: number)
			local ratio = math.clamp((pointerX - alphaOuter.AbsolutePosition.X) / math.max(1, alphaOuter.AbsoluteSize.X), 0, 1)
			local nextTransparency = Serializer.roundToDecimals(1 - ratio, 2)
			if nextTransparency == transparency then
				return
			end
			transparency = nextTransparency
			colorPicker.Transparency = transparency
			swatchInner.BackgroundTransparency = transparency * 0.5
			alphaCursor.Position = UDim2.fromScale(1 - transparency, 0)
			fireColorCallbacks(colorPicker.Value, transparency)
		end

		svSurface.InputBegan:Connect(function(input)
			if Input.isPrimaryPointer(input.UserInputType) then
				updateSvFromMouse(input.Position.X, input.Position.Y)
				Registry.beginDrag(pickerOuter, updateSvFromMouse, nil, input)
			end
		end)

		hueRail.InputBegan:Connect(function(input)
			if Input.isPrimaryPointer(input.UserInputType) then
				updateHueFromMouse(input.Position.X, input.Position.Y)
				Registry.beginDrag(pickerOuter, updateHueFromMouse, nil, input)
			end
		end)

		alphaRail.InputBegan:Connect(function(input)
			if Input.isPrimaryPointer(input.UserInputType) then
				updateAlphaFromMouse(input.Position.X, input.Position.Y)
				Registry.beginDrag(pickerOuter, updateAlphaFromMouse, nil, input)
			end
		end)

		hexInput.FocusLost:Connect(function()
			local red, green, blue = Serializer.hexToRgb(hexInput.Text)
			if red and green and blue then
				colorPicker:SetValueRGB(Color3.new(red, green, blue), transparency)
			end
			syncPickerVisuals()
		end)

		rgbInput.FocusLost:Connect(function()
			local parsed = parseRgbString(rgbInput.Text)
			if parsed then
				colorPicker:SetValueRGB(parsed, transparency)
			end
			syncPickerVisuals()
		end)

		Overlay.placeBelowAnchor(pickerOuter, swatchOuter, nil, totalHeight)
		Overlay.animatePopoverIn(pickerOuter)
	end

	swatchButton.MouseButton1Click:Connect(openPickerPopover)
	swatchButton.MouseButton2Click:Connect(openContextMenu)

	widgetContext.library.Options[idx] = colorPicker
	return colorPicker
end

return Pickers
