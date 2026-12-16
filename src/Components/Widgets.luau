--!strict

local Services = require("../Core/Services")
local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Overlay = require("../Core/Overlay")
local Serializer = require("../Core/Serializer")
local Hud = require("../Containers/Hud")
local Common = require("./Common")
local Types = require("../Types")

local Widgets = {}

local function destroyPopoverFrame(frame: Frame?)
	if frame ~= nil then
		Theme.unbindSubtree(frame)
		if frame.Parent ~= nil then
			frame:Destroy()
		end
	end
end

local function dismissRegisteredPopover(popover: Frame?, closeFn: (() -> ())?)
	if popover ~= nil and closeFn ~= nil then
		Overlay.unregisterPopover(popover)
		closeFn()
	end
end

local function cancelActiveKeyPickerListener()
	if Registry.listeningKeyPicker ~= nil and Registry.listeningKeyPicker.cancel then
		Registry.listeningKeyPicker.cancel()
		Registry.listeningKeyPicker = nil
	end
end

export type WidgetContext = {
	library: any,
	tab: any,
	groupbox: GuiObject,
	groupboxTitle: string,
	container: GuiObject,
	nextOrder: () -> number,
}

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

local function registerSearchEntry(widgetContext: WidgetContext, labelText: string, rowInstance: GuiObject)
	if not widgetContext.tab then
		return
	end
	local keywords = string.lower(labelText .. " " .. widgetContext.groupboxTitle .. " " .. (widgetContext.tab.Name or ""))
	table.insert(Registry.searchEntries, {
		tab = widgetContext.tab,
		groupbox = widgetContext.groupbox,
		rowInstance = rowInstance,
		keywords = keywords,
		tokens = Common.tokenizeWords(keywords),
	})
end

local function applyOptionalTypography(
	targets: { GuiObject },
	textSize: number?,
	fontRole: string?
)
	for _, target in targets do
		if fontRole ~= nil then
			Theme.registerFont(target, fontRole)
		end
		if textSize ~= nil then
			-- Suppress global layout broadcast during construction; each widget runs its own initial sync.
			Theme.setInstanceTextSize(target, textSize, true)
		end
	end
end

local function setTargetsTextSize(targets: { GuiObject }, textSize: number?, syncLayout: (() -> ())?): boolean
	local allSucceeded = true
	for _, target in targets do
		if not Theme.setInstanceTextSize(target, textSize, syncLayout ~= nil) then
			allSucceeded = false
		end
	end
	if syncLayout ~= nil then
		syncLayout()
	end
	return allSucceeded
end

local function bindAttachmentRowLayout(row: GuiObject, primaryLabel: TextLabel, attachments: Frame): () -> ()
	local lastRowHeight = -1
	local function syncLayout()
		local rowHeight = Common.computeLineHeight(primaryLabel.TextSize, 6, 18)
		if rowHeight == lastRowHeight then
			return
		end
		lastRowHeight = rowHeight
		row.Size = UDim2.new(1, 0, 0, rowHeight)
		attachments.Size = UDim2.fromOffset(0, Common.computeLineHeight(primaryLabel.TextSize, 4, 16))
	end
	syncLayout()
	Theme.registerTextLayoutCallback(row, syncLayout)
	return syncLayout
end

local function bindTitledBoxLayout(
	row: Frame,
	titleLabel: TextLabel?,
	boxOuter: GuiObject,
	resolveBoxTextSize: () -> number,
	onPostSync: (() -> ())?
): () -> ()
	local lastRowHeight = -1
	local lastBoxHeight = -1
	local lastTitleHeight = -1
	local function syncLayout()
		local titleHeight = if titleLabel then Common.computeLineHeight(titleLabel.TextSize, 3, 15) else 0
		local boxHeight = Common.computeLineHeight(resolveBoxTextSize(), 8, 20)
		local boxY = if titleLabel then titleHeight + 3 else 0
		local rowHeight = boxY + boxHeight

		local titleChanged = titleHeight ~= lastTitleHeight
		if titleChanged and titleLabel then
			lastTitleHeight = titleHeight
			titleLabel.Size = UDim2.new(1, 0, 0, titleHeight)
		end
		if boxHeight ~= lastBoxHeight or titleChanged then
			lastBoxHeight = boxHeight
			boxOuter.Size = UDim2.new(1, 0, 0, boxHeight)
			boxOuter.Position = UDim2.fromOffset(0, boxY)
		end
		if rowHeight ~= lastRowHeight then
			lastRowHeight = rowHeight
			row.Size = UDim2.new(1, 0, 0, rowHeight)
		end
		if onPostSync ~= nil then
			onPostSync()
		end
	end
	syncLayout()
	Theme.registerTextLayoutCallback(row, syncLayout)
	return syncLayout
end

local function createKeyPickerAttachment(
	widgetContext: WidgetContext,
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
		Text = Common.formatKeyName(defaultKey),
		TextSize = 11,
		FontFace = Theme.Fonts.Mono,
		ZIndex = Registry.zLayers.Base + 4,
		Parent = pickInner,
	}, {
		TextColor3 = "TextPrimary",
	}) :: TextButton
	Common.applyTextStroke(pickButton)
	Theme.registerFont(pickButton, "Mono")
	local activeTextSize = config.TextSize
	local activeFontRole = config.FontRole
	applyOptionalTypography({ pickButton }, activeTextSize, activeFontRole)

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
		return not isListening
	end)
	Overlay.bindTooltip(pickButton, config.Tooltip)

	local function refreshBadgeText()
		if isListening then
			pickButton.Text = "..."
			Theme.register(pickButton, { TextColor3 = "AccentPrimary" })
			Common.tweenBorderToken(pickStroke, "Color", "AccentPrimary")
			Overlay.tweenTheme(pickInner, { BackgroundColor3 = "BgHover" }, 0.10)
		else
			pickButton.Text = Common.formatKeyName(keyPicker.Value)
			Theme.register(pickButton, { TextColor3 = "TextPrimary" })
			Common.tweenBorderToken(pickStroke, "Color", "BorderOuter")
			Overlay.tweenTheme(pickInner, { BackgroundColor3 = "BgSurface" }, 0.10)
		end
	end

	keyPicker._setActiveFromToggle = function(active: boolean)
		if keyPicker.Mode == "Always" then
			return
		end
		currentActive = active == true
		Hud.updateKeybind(keyPicker)
		Registry.notifyDependents(keyPicker)
	end

	if keyPicker.SyncToggleState and syncToggleObject then
		local list = (syncToggleObject :: any)._syncedKeyPickers
		if list then
			table.insert(list, keyPicker)
		end
	end

	local function setMode(newMode: string)
		keyPicker.Mode = newMode
		if newMode == "Always" then
			currentActive = true
		elseif newMode == "Hold" or newMode == "Keypress" then
			currentActive = false
		end
		if keyPicker.SyncToggleState and syncToggleObject then
			syncToggleObject:SetValue(currentActive)
		end
		Hud.updateKeybind(keyPicker)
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
			Registry.notifyDependents(keyPicker)
			if config.Callback then
				task.spawn(config.Callback, false)
			end
		end,
	}

	Registry.bindKeyEntry(keyEntry, defaultKey)

	function keyPicker:GetState(): boolean
		if keyPicker.Mode == "Always" then
			return true
		end
		return currentActive
	end

	function keyPicker:SetValue(data: any)
		if type(data) == "table" then
			keyPicker.Value = tostring(data[1] or "None")
			if type(data[2]) == "string" then
				setMode(data[2])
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
		Registry.notifyDependents(keyPicker)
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
			dismissRegisteredPopover(activeModeOuter, closeActiveModeMenu)
		end
	end

	function keyPicker:SetTextSize(size: number?): boolean
		local ok = setTargetsTextSize({ pickButton }, size, syncKeyPickerHeight)
		if ok then
			activeTextSize = size
		end
		return ok
	end

	local function openModePopover()
		if activeModeOuter ~= nil then
			dismissRegisteredPopover(activeModeOuter, closeActiveModeMenu)
			return
		end

		cancelActiveKeyPickerListener()

		local overlayLayer = Registry.overlayLayer
		if not overlayLayer then
			return
		end

		local modeOuter, modeInner = Common.createLinoriaBox(
			overlayLayer,
			UDim2.fromOffset(76, 0),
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
			destroyPopoverFrame(modeOuter)
		end

		activeModeOuter = modeOuter
		closeActiveModeMenu = closePopover
		Overlay.registerPopover(modeOuter, closePopover, pickButton, Enum.UserInputType.MouseButton2)

		local modeOptionHeight = Common.computeLineHeight(Theme.getScaledTextSize(11), 7, 18)
		for _, modeName in allowedModes do
			local isSelected = keyPicker.Mode == modeName
			local optionButton = Theme.create("TextButton", {
				Size = UDim2.new(1, 0, 0, modeOptionHeight),
				AutoButtonColor = false,
				BackgroundTransparency = if isSelected then 0 else 1,
				Text = string.lower(modeName),
				TextSize = 11,
				FontFace = if isSelected then Theme.Fonts.PrimaryMedium else Theme.Fonts.Primary,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = Registry.zLayers.Popover + 2,
				Parent = modeInner,
			}, {
				BackgroundColor3 = "BgElevated",
				TextColor3 = if isSelected then "AccentPrimary" else "TextSecondary",
			}) :: TextButton
			Common.applyTextStroke(optionButton)
			Common.addPadding(optionButton, 0, 6, 0, 6)

			optionButton.MouseButton1Click:Connect(function()
				setMode(modeName)
				dismissRegisteredPopover(modeOuter, closePopover)
			end)
		end

		Overlay.placeBelowAnchor(modeOuter, pickOuter, 44)
		Overlay.animatePopoverIn(modeOuter)
	end

	pickButton.MouseButton1Click:Connect(function()
		Overlay.closeActivePopover()
		cancelActiveKeyPickerListener()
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
	end)

	pickButton.MouseButton2Click:Connect(openModePopover)

	Hud.registerKeybind(keyPicker)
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

local function createColorPickerAttachment(
	widgetContext: WidgetContext,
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

	local function applySwatchColor(color: Color3)
		swatchInner.BackgroundColor3 = color
		swatchInnerStroke.Color = Theme.getDarkerColor(color)
	end

	local function applySwatchVisuals(color: Color3, alpha: number)
		applySwatchColor(color)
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
			dismissRegisteredPopover(activeColorPopover, closeActiveColorPopover)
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
		cancelActiveKeyPickerListener()
		if activeColorPopover ~= nil then
			local isSameKind = activeColorPopoverKind == kind
			dismissRegisteredPopover(activeColorPopover, closeActiveColorPopover)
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
			destroyPopoverFrame(outer)
		end

		activeColorPopover = outer
		activeColorPopoverKind = kind
		closeActiveColorPopover = closePopover
		Overlay.registerPopover(outer, closePopover, swatchButton, anchorButton)
		return closePopover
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
				Theme.register(actionButton, { TextColor3 = "AccentPrimary" })
			end)
			actionButton.MouseLeave:Connect(function()
				Theme.register(actionButton, { TextColor3 = "TextPrimary" })
			end)
			actionButton.MouseButton1Click:Connect(function()
				dismissRegisteredPopover(menuOuter, closeMenu)
				onClick()
			end)
		end

		addAction("copy color", function()
			Registry.colorClipboard = colorPicker.Value
			local hexText = "#" .. string.lower(Serializer.rgbToHex(colorPicker.Value))
			Services.copyToClipboard(hexText)
			Overlay.notify("color copied", hexText, 2, "Info")
		end)

		addAction("paste color", function()
			if Registry.colorClipboard then
				colorPicker:SetValueRGB(Registry.colorClipboard, transparency)
			end
		end)

		Overlay.placeBelowAnchor(menuOuter, swatchOuter, 0)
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
		local totalHeight = topOffset + 250

		local pickerOuter, pickerInner = Common.createLinoriaBox(
			overlayLayer,
			UDim2.fromOffset(230, totalHeight),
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
			Registry.activeDrag = nil
		end)

		if hasTitle then
			local pickerTitle = Theme.create("TextLabel", {
				Position = UDim2.fromOffset(6, 4),
				Size = UDim2.new(1, -12, 0, titleHeight),
				BackgroundTransparency = 1,
				Text = Common.formatText(config.Title :: string),
				TextSize = 12,
				FontFace = Theme.Fonts.PrimaryMedium,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = Registry.zLayers.Popover + 2,
				Parent = pickerInner,
			}, {
				TextColor3 = "TextPrimary",
			}) :: TextLabel
			Common.applyTextStroke(pickerTitle)
			activePickerTitle = pickerTitle
			applyOptionalTypography({ pickerTitle }, activeTextSize, activeFontRole)
		end

		local svOuter, svInner = Common.createLinoriaBox(
			pickerInner,
			UDim2.fromOffset(200, 200),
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
			UDim2.fromOffset(16, 200),
			UDim2.fromOffset(210, topOffset),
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
			UDim2.fromOffset(222, 14),
			UDim2.fromOffset(4, topOffset + 204),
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
			UDim2.fromOffset(98, 20),
			UDim2.fromOffset(4, topOffset + 224),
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
			FontFace = Theme.Fonts.Mono,
			ZIndex = Registry.zLayers.Popover + 4,
			Parent = hexInner,
		}, {
			TextColor3 = "TextPrimary",
		}) :: TextBox
		Common.applyTextStroke(hexInput)
		Theme.registerFont(hexInput, "Mono")
		Common.bindHoverHighlight(hexInput, hexStroke, "AccentPrimary")

		local _, rgbInner, rgbStroke = Common.createLinoriaBox(
			pickerInner,
			UDim2.fromOffset(118, 20),
			UDim2.fromOffset(108, topOffset + 224),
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
			FontFace = Theme.Fonts.Mono,
			ZIndex = Registry.zLayers.Popover + 4,
			Parent = rgbInner,
		}, {
			TextColor3 = "TextPrimary",
		}) :: TextBox
		Common.applyTextStroke(rgbInput)
		Theme.registerFont(rgbInput, "Mono")
		Common.bindHoverHighlight(rgbInput, rgbStroke, "AccentPrimary")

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
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				updateSvFromMouse(input.Position.X, input.Position.Y)
				Registry.activeDrag = updateSvFromMouse
			end
		end)

		hueRail.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				updateHueFromMouse(input.Position.X, input.Position.Y)
				Registry.activeDrag = updateHueFromMouse
			end
		end)

		alphaRail.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				updateAlphaFromMouse(input.Position.X, input.Position.Y)
				Registry.activeDrag = updateAlphaFromMouse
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

		Overlay.placeBelowAnchor(pickerOuter, swatchOuter, 0, totalHeight)
		Overlay.animatePopoverIn(pickerOuter)
	end

	swatchButton.MouseButton1Click:Connect(openPickerPopover)
	swatchButton.MouseButton2Click:Connect(openContextMenu)

	widgetContext.library.Options[idx] = colorPicker
	return colorPicker
end

function Widgets.addDivider(widgetContext: WidgetContext)
	Theme.create("Frame", {
		Name = "Divider",
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}, {
		BackgroundColor3 = "BorderSubtle",
	})
end

function Widgets.addLabel(widgetContext: WidgetContext, textOrConfig: string | Types.LabelConfig)
	local rawText = if type(textOrConfig) == "string" then textOrConfig else textOrConfig.Text
	local labelText = Common.formatText(rawText)
	local wraps = if type(textOrConfig) == "table" and textOrConfig.DoesWrap == true then true else false
	local tooltipText = if type(textOrConfig) == "table" then textOrConfig.Tooltip else nil
	local customTextSize = if type(textOrConfig) == "table" then textOrConfig.TextSize else nil
	local customFontRole = if type(textOrConfig) == "table" then textOrConfig.FontRole else nil

	local row = Theme.create("Frame", {
		Name = "LabelRow",
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, 18),
		AutomaticSize = if wraps then Enum.AutomaticSize.Y else Enum.AutomaticSize.None,
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}) :: Frame

	local textLabel = Theme.create("TextLabel", {
		Size = UDim2.new(1, -80, 1, 0),
		AutomaticSize = if wraps then Enum.AutomaticSize.Y else Enum.AutomaticSize.None,
		BackgroundTransparency = 1,
		Text = labelText,
		TextSize = 12,
		FontFace = Theme.Fonts.Primary,
		TextWrapped = wraps,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = if wraps then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
		ZIndex = Registry.zLayers.Base + 2,
		Parent = row,
	}, {
		TextColor3 = "TextSecondary",
	}) :: TextLabel
	Common.applyTextStroke(textLabel)
	applyOptionalTypography({ textLabel }, customTextSize, customFontRole)

	local attachments = Theme.create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(0, 16),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 2,
		Parent = row,
	}) :: Frame
	Theme.create("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 4),
		Parent = attachments,
	})

	local syncLabelLayout = bindAttachmentRowLayout(row, textLabel, attachments)

	Overlay.bindTooltip(row, tooltipText)
	registerSearchEntry(widgetContext, rawText, row)

	local labelObject: any = {
		Container = row,
	}
	function labelObject:SetText(newText: string)
		textLabel.Text = Common.formatText(newText)
	end
	function labelObject:SetTextSize(size: number?): boolean
		return setTargetsTextSize({ textLabel }, size, syncLabelLayout)
	end
	function labelObject:SetVisible(visible: boolean)
		Common.setRowVisible(row, visible)
	end
	function labelObject:AddColorPicker(idx: string, pickerConfig: Types.ColorPickerConfig)
		Theme.register(textLabel, { TextColor3 = "TextPrimary" })
		return createColorPickerAttachment(widgetContext, attachments, idx, pickerConfig)
	end
	function labelObject:AddKeyPicker(idx: string, keyConfig: Types.KeyPickerConfig)
		Theme.register(textLabel, { TextColor3 = "TextPrimary" })
		return createKeyPickerAttachment(widgetContext, attachments, idx, keyConfig, nil)
	end
	return labelObject
end

function Widgets.addToggle(widgetContext: WidgetContext, idx: string, config: Types.ToggleConfig)
	local currentValue = config.Default == true

	local toggleObject: any = {
		Type = "Toggle",
		Idx = idx,
		Text = config.Text,
		Value = currentValue,
		Default = currentValue,
		Ignore = config.Ignore,
		Changed = nil,
		Container = nil :: Frame?,
		_syncedKeyPickers = {} :: { any },
	}

	local row = Theme.create("TextButton", {
		Name = "Toggle_" .. idx,
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, 18),
		AutoButtonColor = false,
		Text = "",
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}) :: TextButton
	toggleObject.Container = row

	local toggleOuter, toggleInner, toggleStroke, toggleInnerStroke = Common.createLinoriaBox(
		row,
		UDim2.fromOffset(13, 13),
		UDim2.new(0, 0, 0.5, -6),
		if currentValue then "AccentPrimary" else "BgElevated",
		Registry.zLayers.Base + 2,
		false,
		false
	)
	toggleOuter.Name = "ToggleOuter"

	local label = Theme.create("TextLabel", {
		Position = UDim2.fromOffset(19, 0),
		Size = UDim2.new(1, -92, 1, 0),
		BackgroundTransparency = 1,
		Text = Common.formatText(config.Text),
		TextSize = 12,
		FontFace = Theme.Fonts.Primary,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = Registry.zLayers.Base + 2,
		Parent = row,
	}, {
		TextColor3 = if config.Risky then "StatusDanger" else "TextPrimary",
	}) :: TextLabel
	Common.applyTextStroke(label)
	applyOptionalTypography({ label }, config.TextSize, config.FontRole)

	local attachments = Theme.create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(0, 16),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 2,
		Parent = row,
	}) :: Frame
	Theme.create("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 4),
		Parent = attachments,
	})

	local syncToggleLayout = bindAttachmentRowLayout(row, label, attachments)

	local function renderState(animate: boolean)
		local active = toggleObject.Value
		local bgToken = if active then "AccentPrimary" else "BgElevated"
		local borderToken = if active then "AccentDark" else "BorderStrong"
		if animate then
			Overlay.tweenTheme(toggleInner, { BackgroundColor3 = bgToken }, 0.11)
			Overlay.tweenTheme(toggleInnerStroke, { Color = borderToken }, 0.11)
		else
			Theme.register(toggleInner, { BackgroundColor3 = bgToken })
			Theme.register(toggleInnerStroke, { Color = borderToken })
		end
	end

	function toggleObject:SetValue(newValue: boolean)
		local normalized = newValue == true
		if toggleObject.Value == normalized then
			return
		end
		toggleObject.Value = normalized
		renderState(true)
		for _, syncedPicker in toggleObject._syncedKeyPickers do
			syncedPicker._setActiveFromToggle(normalized)
		end
		Registry.notifyDependents(toggleObject)
		if config.Callback then
			task.spawn(config.Callback, normalized)
		end
		if toggleObject.Changed then
			task.spawn(toggleObject.Changed, normalized)
		end
	end

	function toggleObject:SetText(newText: string)
		toggleObject.Text = newText
		label.Text = Common.formatText(newText)
	end

	function toggleObject:OnChanged(callback: (value: boolean) -> ())
		toggleObject.Changed = callback
	end

	function toggleObject:SetVisible(visible: boolean)
		Common.setRowVisible(row, visible)
	end

	function toggleObject:SetTextSize(size: number?): boolean
		return setTargetsTextSize({ label }, size, syncToggleLayout)
	end

	function toggleObject:AddKeyPicker(keyIdx: string, keyConfig: Types.KeyPickerConfig)
		return createKeyPickerAttachment(widgetContext, attachments, keyIdx, keyConfig, toggleObject)
	end

	function toggleObject:AddColorPicker(colorIdx: string, colorConfig: Types.ColorPickerConfig)
		return createColorPickerAttachment(widgetContext, attachments, colorIdx, colorConfig)
	end

	Common.bindHoverHighlight(row, toggleStroke, "AccentPrimary")
	Overlay.bindTooltip(row, config.Tooltip)
	row.MouseButton1Click:Connect(function()
		toggleObject:SetValue(not toggleObject.Value)
	end)

	renderState(false)
	registerSearchEntry(widgetContext, config.Text, row)
	widgetContext.library.Toggles[idx] = toggleObject
	return toggleObject
end

local RISKY_RED = Color3.fromRGB(255, 65, 65)

local BUTTON_STYLE_SPECS: { [string]: { bg: string, text: string, hoverBorder: string, isFixedRed: boolean? } } = {
	Primary = { bg = "AccentPrimary", text = "TextOnAccent", hoverBorder = "AccentPrimary" },
	Secondary = { bg = "BgElevated", text = "TextPrimary", hoverBorder = "AccentPrimary" },
	Accent = { bg = "BgElevated", text = "AccentPrimary", hoverBorder = "AccentPrimary" },
	Success = { bg = "BgElevated", text = "AccentPrimary", hoverBorder = "AccentPrimary" },
	Warning = { bg = "BgElevated", text = "StatusWarning", hoverBorder = "StatusWarning" },
	Danger = { bg = "BgElevated", text = "StatusDanger", hoverBorder = "StatusDanger", isFixedRed = true },
}

local function createButtonHalf(
	parent: GuiObject,
	config: Types.ButtonConfig,
	size: UDim2,
	position: UDim2,
	anchorPoint: Vector2?
)
	local style = if config.Style ~= nil
		then config.Style
		elseif config.Risky then "Danger"
		else "Secondary"
	local spec = BUTTON_STYLE_SPECS[style] or BUTTON_STYLE_SPECS.Secondary
	local isPrimary = style == "Primary"
	local isFixedRed = spec.isFixedRed == true
	local waitingConfirm = false
	local confirmNonce = 0

	local bgToken = spec.bg
	local textToken = spec.text
	local hoverBorderToken = spec.hoverBorder

	local displayButtonText = Common.formatText(config.Text)
	local buttonOuter, buttonInner, buttonStroke, buttonInnerStroke = Common.createLinoriaBox(
		parent,
		size,
		position,
		bgToken,
		Registry.zLayers.Base + 2,
		not isPrimary,
		not isPrimary
	)
	buttonOuter.Name = "Button_" .. displayButtonText
	if anchorPoint then
		buttonOuter.AnchorPoint = anchorPoint
	end

	if isPrimary then
		Theme.register(buttonInner, {
			BackgroundColor3 = "AccentPrimary",
		})
		Theme.register(buttonInnerStroke, {
			Color = "AccentDark",
		})
		Theme.create("Frame", {
			Name = "TopHighlight",
			Size = UDim2.new(1, 0, 0, 1),
			BorderSizePixel = 0,
			BackgroundTransparency = 0.45,
			ZIndex = Registry.zLayers.Base + 3,
			Parent = buttonInner,
		}, {
			BackgroundColor3 = "AccentHover",
		})
	end

	local useFixedTextColor = config.TextColor ~= nil or isFixedRed
	local fixedTextColor = config.TextColor or RISKY_RED
	local button = Theme.create("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = displayButtonText,
		TextSize = 12,
		FontFace = if isPrimary then Theme.Fonts.PrimaryBold else Theme.Fonts.PrimaryMedium,
		ZIndex = Registry.zLayers.Base + 4,
		Parent = buttonInner,
	}, if useFixedTextColor then nil else {
		TextColor3 = textToken,
	}) :: TextButton
	if useFixedTextColor then
		button.TextColor3 = fixedTextColor
	end
	if not isPrimary then
		Common.applyTextStroke(button)
	end
	Theme.registerFont(button, if isPrimary then "PrimaryBold" else "PrimaryMedium")
	applyOptionalTypography({ button }, config.TextSize, config.FontRole)

	local function restoreButtonTextColor()
		if useFixedTextColor then
			Theme.unbindProperty(button, "TextColor3")
			button.TextColor3 = fixedTextColor
		else
			Theme.register(button, { TextColor3 = textToken })
		end
	end

	if isPrimary then
		button.MouseEnter:Connect(function()
			Overlay.tweenTheme(buttonInner, { BackgroundColor3 = "AccentHover" }, 0.09)
			Overlay.tweenTheme(buttonInnerStroke, { Color = "AccentDark" }, 0.09)
		end)
		button.MouseLeave:Connect(function()
			Overlay.tweenTheme(buttonInner, { BackgroundColor3 = "AccentPrimary" }, 0.10)
			Overlay.tweenTheme(buttonInnerStroke, { Color = "AccentDark" }, 0.10)
		end)
		button.MouseButton1Down:Connect(function()
			Overlay.tweenTheme(buttonInner, { BackgroundColor3 = "AccentDark" }, 0.06)
		end)
		button.MouseButton1Up:Connect(function()
			Overlay.tweenTheme(buttonInner, { BackgroundColor3 = "AccentHover" }, 0.10)
		end)
	else
		button.MouseEnter:Connect(function()
			if isFixedRed then
				Theme.unbindProperty(buttonStroke, "Color")
				Overlay.tween(buttonStroke, 0.10, { Color = RISKY_RED })
			else
				Common.tweenBorderToken(buttonStroke, "Color", hoverBorderToken)
			end
		end)
		button.MouseLeave:Connect(function()
			if not waitingConfirm then
				Common.tweenBorderToken(buttonStroke, "Color", "BorderOuter")
			end
			Overlay.tweenTheme(buttonInner, { BackgroundColor3 = "BgElevated" }, 0.10)
			Overlay.tweenTheme(buttonInnerStroke, { Color = "BorderStrong" }, 0.10)
		end)
		button.MouseButton1Down:Connect(function()
			Overlay.tweenTheme(buttonInner, { BackgroundColor3 = "BgHover" }, 0.06)
		end)
		button.MouseButton1Up:Connect(function()
			Overlay.tweenTheme(buttonInner, { BackgroundColor3 = "BgElevated" }, 0.10)
		end)
	end

	Overlay.bindTooltip(button, config.Tooltip)

	button.MouseButton1Click:Connect(function()
		if config.DoubleClick and not waitingConfirm then
			waitingConfirm = true
			confirmNonce += 1
			local activeNonce = confirmNonce
			button.Text = "click again to confirm"
			if isFixedRed then
				Theme.unbindProperty(button, "TextColor3")
				button.TextColor3 = RISKY_RED
				Theme.unbindProperty(buttonStroke, "Color")
				Overlay.tween(buttonStroke, 0.10, { Color = RISKY_RED })
			else
				local confirmToken = if style == "Warning" then "StatusWarning" else "AccentPrimary"
				Theme.register(button, { TextColor3 = confirmToken })
				Common.tweenBorderToken(buttonStroke, "Color", confirmToken)
			end

			task.delay(2.5, function()
				if waitingConfirm and confirmNonce == activeNonce and button.Parent ~= nil then
					waitingConfirm = false
					button.Text = displayButtonText
					restoreButtonTextColor()
					Common.tweenBorderToken(buttonStroke, "Color", "BorderOuter")
				end
			end)
			return
		end

		waitingConfirm = false
		button.Text = displayButtonText
		restoreButtonTextColor()
		Common.tweenBorderToken(buttonStroke, "Color", "BorderOuter")
		if config.Func then
			task.spawn(config.Func)
		end
	end)

	return buttonOuter, {
		Instance = button,
		SetText = function(newText: string)
			displayButtonText = Common.formatText(newText)
			if not waitingConfirm then
				button.Text = displayButtonText
			end
		end,
		SetTextSize = function(size: number?, syncRowLayout: (() -> ())?): boolean
			return setTargetsTextSize({ button }, size, syncRowLayout)
		end,
		AddTooltip = function(tooltipText: string)
			Overlay.bindTooltip(button, tooltipText)
		end,
	}
end

function Widgets.addButton(widgetContext: WidgetContext, config: Types.ButtonConfig)
	local rowFrame = Theme.create("Frame", {
		Name = "ButtonRow_" .. string.lower(config.Text),
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}) :: Frame

	local primaryOuter, primaryHalf = createButtonHalf(
		rowFrame,
		config,
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		nil
	)

	local buttonRefs: { TextButton } = { primaryHalf.Instance }
	local lastButtonRowHeight = -1
	local function syncButtonRowHeight()
		local maxTextSize = 12
		for _, btn in buttonRefs do
			if btn.TextSize > maxTextSize then
				maxTextSize = btn.TextSize
			end
		end
		local nextHeight = Common.computeLineHeight(maxTextSize, 8, 20)
		if nextHeight == lastButtonRowHeight then
			return
		end
		lastButtonRowHeight = nextHeight
		rowFrame.Size = UDim2.new(1, 0, 0, nextHeight)
	end
	syncButtonRowHeight()
	Theme.registerTextLayoutCallback(rowFrame, syncButtonRowHeight)

	local buttonObject: any = {
		Instance = primaryHalf.Instance,
		Container = rowFrame,
	}

	function buttonObject:SetText(newText: string)
		primaryHalf.SetText(newText)
	end

	function buttonObject:SetTextSize(size: number?): boolean
		return primaryHalf.SetTextSize(size, syncButtonRowHeight)
	end

	function buttonObject:SetVisible(visible: boolean)
		Common.setRowVisible(rowFrame, visible)
	end

	function buttonObject:AddTooltip(tooltipText: string)
		primaryHalf.AddTooltip(tooltipText)
		return buttonObject
	end

	function buttonObject:AddButton(textOrConfig: string | Types.ButtonConfig, func: (() -> ())?)
		local subConfig: Types.ButtonConfig
		if type(textOrConfig) == "string" then
			subConfig = { Text = textOrConfig, Func = func }
		else
			subConfig = textOrConfig
		end

		primaryOuter.Size = UDim2.new(0.5, -2, 1, 0)
		local _, subHalf = createButtonHalf(
			rowFrame,
			subConfig,
			UDim2.new(0.5, -2, 1, 0),
			UDim2.fromScale(1, 0),
			Vector2.new(1, 0)
		)
		table.insert(buttonRefs, subHalf.Instance)
		syncButtonRowHeight()
		registerSearchEntry(widgetContext, subConfig.Text, rowFrame)

		local subButtonObject: any = {
			Instance = subHalf.Instance,
			Container = rowFrame,
		}
		function subButtonObject:SetText(newText: string)
			subHalf.SetText(newText)
		end
		function subButtonObject:SetTextSize(size: number?): boolean
			return subHalf.SetTextSize(size, syncButtonRowHeight)
		end
		function subButtonObject:AddTooltip(tooltipText: string)
			subHalf.AddTooltip(tooltipText)
			return subButtonObject
		end
		return subButtonObject
	end

	registerSearchEntry(widgetContext, config.Text, rowFrame)
	return buttonObject
end

function Widgets.addSlider(widgetContext: WidgetContext, idx: string, config: Types.SliderConfig)
	local rounding = config.Rounding or 0
	local prefix = Common.formatText(config.Prefix or "")
	local suffix = Common.formatText(config.Suffix or "")
	local isCompact = if config.Compact ~= nil then config.Compact == true else Registry.compactSliders
	local hideMax = config.HideMax == true
	local minValue = config.Min
	local maxValue = config.Max
	local valueSpan = math.max(0.0001, maxValue - minValue)
	local formattedMax = string.format("%s%s%s", prefix, tostring(maxValue), suffix)
	local labelText = Common.formatText(config.Text)
	local initialValue = Serializer.roundToDecimals(
		math.clamp(config.Default, minValue, maxValue),
		rounding
	)

	local row = Theme.create("Frame", {
		Name = "Slider_" .. idx,
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, if isCompact then 17 else 32),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}) :: Frame

	local sliderTitle: TextLabel? = nil
	if not isCompact then
		sliderTitle = Theme.create("TextLabel", {
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.new(1, 0, 0, 14),
			BackgroundTransparency = 1,
			Text = labelText,
			TextSize = 12,
			FontFace = Theme.Fonts.Primary,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = Registry.zLayers.Base + 2,
			Parent = row,
		}, {
			TextColor3 = "TextPrimary",
		}) :: TextLabel
		Common.applyTextStroke(sliderTitle :: TextLabel)
	end

	local sliderOuter, sliderInner, sliderStroke = Common.createLinoriaBox(
		row,
		UDim2.new(1, 0, 0, if isCompact then 15 else 13),
		UDim2.fromOffset(0, if isCompact then 1 else 17),
		"BgElevated",
		Registry.zLayers.Base + 2,
		false,
		true
	)
	sliderInner.ClipsDescendants = true

	local fill = Theme.create("Frame", {
		Size = UDim2.fromScale(0, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Base + 3,
		Parent = sliderInner,
	}, {
		BackgroundColor3 = "AccentPrimary",
	}) :: Frame

	local displayLabel = Theme.create("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		TextSize = if isCompact then 11 else 12,
		FontFace = if isCompact then Theme.Fonts.Mono else Theme.Fonts.Primary,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = Registry.zLayers.Base + 4,
		Parent = sliderInner,
	}, {
		TextColor3 = "TextPrimary",
	}) :: TextLabel
	Common.applyTextStroke(displayLabel)
	if isCompact then
		Theme.registerFont(displayLabel, "Mono")
	end

	local hitButton = Theme.create("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		ZIndex = Registry.zLayers.Base + 5,
		Parent = sliderInner,
	}) :: TextButton

	local editBox = Theme.create("TextBox", {
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ClearTextOnFocus = false,
		Text = tostring(initialValue),
		TextSize = 11,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = Registry.zLayers.Base + 6,
		Parent = sliderInner,
	}, {
		BackgroundColor3 = "BgCanvas",
		TextColor3 = "TextPrimary",
	}) :: TextBox
	Common.applyTextStroke(editBox)
	Theme.registerFont(editBox, "Mono")

	local sliderTextTargets: { GuiObject } = if sliderTitle
		then { sliderTitle, displayLabel, editBox }
		else { displayLabel, editBox }
	applyOptionalTypography(sliderTextTargets, config.TextSize, config.FontRole)

	local lastSliderRowHeight = -1
	local lastSliderBarHeight = -1
	local lastSliderTitleHeight = -1
	local function syncSliderLayout()
		local valueTextSize = math.max(displayLabel.TextSize, editBox.TextSize)
		if isCompact then
			local barHeight = Common.computeLineHeight(valueTextSize, 4, 15)
			local rowHeight = barHeight + 2
			if barHeight ~= lastSliderBarHeight then
				lastSliderBarHeight = barHeight
				sliderOuter.Size = UDim2.new(1, 0, 0, barHeight)
			end
			if rowHeight ~= lastSliderRowHeight then
				lastSliderRowHeight = rowHeight
				row.Size = UDim2.new(1, 0, 0, rowHeight)
			end
			return
		end

		local titleHeight = Common.computeLineHeight((sliderTitle :: TextLabel).TextSize, 2, 14)
		local barHeight = Common.computeLineHeight(valueTextSize, 1, 13)
		local barY = titleHeight + 3
		local rowHeight = barY + barHeight + 2

		local titleChanged = titleHeight ~= lastSliderTitleHeight
		if titleChanged then
			lastSliderTitleHeight = titleHeight
			;(sliderTitle :: TextLabel).Size = UDim2.new(1, 0, 0, titleHeight)
		end
		if barHeight ~= lastSliderBarHeight or titleChanged then
			lastSliderBarHeight = barHeight
			sliderOuter.Size = UDim2.new(1, 0, 0, barHeight)
			sliderOuter.Position = UDim2.fromOffset(0, barY)
		end
		if rowHeight ~= lastSliderRowHeight then
			lastSliderRowHeight = rowHeight
			row.Size = UDim2.new(1, 0, 0, rowHeight)
		end
	end
	syncSliderLayout()
	Theme.registerTextLayoutCallback(row, syncSliderLayout)

	local sliderObject: any = {
		Type = "Slider",
		Idx = idx,
		Value = initialValue,
		Min = minValue,
		Max = maxValue,
		Default = initialValue,
		DisplayLabel = displayLabel,
		Container = row,
		Ignore = config.Ignore,
		Changed = nil,
	}

	local function formatSliderText(value: number): string
		local formattedValue = string.format("%s%s%s", prefix, tostring(value), suffix)
		if isCompact and hideMax then
			return string.format("%s: %s", labelText, formattedValue)
		elseif isCompact then
			return string.format("%s: %s/%s", labelText, formattedValue, formattedMax)
		elseif hideMax then
			return formattedValue
		end
		return string.format("%s/%s", formattedValue, formattedMax)
	end

	local function renderSlider()
		local ratio = math.clamp((sliderObject.Value - minValue) / valueSpan, 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)
		fill.Visible = ratio > 0
		displayLabel.Text = formatSliderText(sliderObject.Value)
	end

	function sliderObject:SetValue(newValue: number, silent: boolean?)
		local clamped = Serializer.roundToDecimals(
			math.clamp(newValue, minValue, maxValue),
			rounding
		)
		if sliderObject.Value == clamped then
			return
		end
		sliderObject.Value = clamped
		renderSlider()
		if not silent then
			Registry.notifyDependents(sliderObject)
			if config.Callback then
				task.spawn(config.Callback, clamped)
			end
			if sliderObject.Changed then
				task.spawn(sliderObject.Changed, clamped)
			end
		end
	end

	function sliderObject:SetMin(newMin: number)
		minValue = newMin
		sliderObject.Min = newMin
		valueSpan = math.max(0.0001, maxValue - minValue)
		local clamped = Serializer.roundToDecimals(math.clamp(sliderObject.Value, minValue, maxValue), rounding)
		if clamped ~= sliderObject.Value then
			sliderObject:SetValue(clamped)
		else
			renderSlider()
		end
	end

	function sliderObject:SetMax(newMax: number)
		maxValue = newMax
		sliderObject.Max = newMax
		valueSpan = math.max(0.0001, maxValue - minValue)
		formattedMax = string.format("%s%s%s", prefix, tostring(maxValue), suffix)
		local clamped = Serializer.roundToDecimals(math.clamp(sliderObject.Value, minValue, maxValue), rounding)
		if clamped ~= sliderObject.Value then
			sliderObject:SetValue(clamped)
		else
			renderSlider()
		end
	end

	function sliderObject:SetText(newText: string)
		labelText = Common.formatText(newText)
		if sliderTitle ~= nil then
			sliderTitle.Text = labelText
		end
		renderSlider()
	end

	function sliderObject:OnChanged(callback: (value: number) -> ())
		sliderObject.Changed = callback
	end

	function sliderObject:SetVisible(visible: boolean)
		Common.setRowVisible(row, visible)
	end

	function sliderObject:SetTextSize(size: number?): boolean
		return setTargetsTextSize(sliderTextTargets, size, syncSliderLayout)
	end

	local function updateFromPointer(pointerX: number, _pointerY: number)
		local width = math.max(1, sliderOuter.AbsoluteSize.X)
		local ratio = math.clamp((pointerX - sliderOuter.AbsolutePosition.X) / width, 0, 1)
		sliderObject:SetValue(minValue + (maxValue - minValue) * ratio)
	end

	local isDragging = false
	local isEditing = false
	Common.bindHoverHighlight(hitButton, sliderStroke, "AccentPrimary", function()
		return not isDragging and not isEditing
	end)
	Overlay.bindTooltip(hitButton, config.Tooltip)

	hitButton.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			isDragging = true
			Common.tweenBorderToken(sliderStroke, "Color", "AccentPrimary")
			Overlay.tweenTheme(fill, { BackgroundColor3 = "AccentHover" }, 0.08)
			Registry.onDragEnd = function()
				isDragging = false
				if sliderStroke.Parent ~= nil and not isEditing then
					Common.tweenBorderToken(sliderStroke, "Color", "BorderOuter")
				end
				if fill.Parent ~= nil then
					Overlay.tweenTheme(fill, { BackgroundColor3 = "AccentPrimary" }, 0.12)
				end
			end
			updateFromPointer(input.Position.X, input.Position.Y)
			Registry.activeDrag = updateFromPointer
		end
	end)

	hitButton.MouseButton2Click:Connect(function()
		isEditing = true
		Common.tweenBorderToken(sliderStroke, "Color", "AccentPrimary")
		editBox.Text = tostring(sliderObject.Value)
		editBox.Visible = true
		editBox:CaptureFocus()
	end)

	editBox.FocusLost:Connect(function()
		isEditing = false
		editBox.Visible = false
		Common.tweenBorderToken(sliderStroke, "Color", "BorderOuter")
		local numericPart = tonumber(string.match(editBox.Text, "%-?%d*%.?%d+"))
		if numericPart ~= nil then
			sliderObject:SetValue(numericPart)
		else
			renderSlider()
		end
	end)

	renderSlider()
	registerSearchEntry(widgetContext, config.Text, row)
	widgetContext.library.Options[idx] = sliderObject
	return sliderObject
end

local function normalizeMultiValue(raw: any, values: { string }): { [string]: boolean }
	local map: { [string]: boolean } = {}
	if type(raw) == "string" then
		map[raw] = true
	elseif type(raw) == "number" then
		local item = values[raw]
		if item then
			map[item] = true
		end
	elseif type(raw) == "table" then
		for entryKey, entryValue in raw do
			if type(entryKey) == "string" and entryValue == true then
				map[entryKey] = true
			elseif type(entryValue) == "string" then
				map[entryValue] = true
			elseif type(entryValue) == "number" and values[entryValue] then
				map[values[entryValue]] = true
			end
		end
	end
	return map
end

local function sortNamesCaseInsensitive(names: { string })
	-- Schwartzian transform: lower-case each string O(N) once instead of O(N log N) inside the comparator.
	local lowerByName: { [string]: string } = {}
	for _, name in names do
		lowerByName[name] = string.lower(name)
	end
	table.sort(names, function(left: string, right: string)
		return lowerByName[left] < lowerByName[right]
	end)
end

local function collectPlayerNames(excludeLocal: boolean, leavingPlayer: any?): { string }
	local localPlayer = Services.Players.LocalPlayer
	local leavingName = if leavingPlayer then leavingPlayer.Name else nil
	local localName = if localPlayer then localPlayer.Name else nil
	local names: { string } = {}

	for _, player in Services.Players:GetPlayers() do
		local playerName = player.Name
		if leavingName and playerName == leavingName then
			continue
		end
		if excludeLocal and localName and playerName == localName then
			continue
		end
		table.insert(names, playerName)
	end
	sortNamesCaseInsensitive(names)
	return names
end

local function collectTeamNames(leavingTeam: Instance?): { string }
	local leavingName = if leavingTeam then leavingTeam.Name else nil
	local names: { string } = {}

	for _, team in Services.Teams:GetTeams() do
		if leavingName and team.Name == leavingName then
			continue
		end
		table.insert(names, team.Name)
	end
	sortNamesCaseInsensitive(names)
	return names
end

local function ensurePlayerWatcher()
	if Registry.isPlayerWatcherBound then
		return
	end
	Registry.isPlayerWatcherBound = true

	local function syncAll(leavingPlayer: any?)
		local namesWithLocal: { string }? = nil
		local namesWithoutLocal: { string }? = nil
		for _, subscription in Registry.playerDropdowns do
			if subscription.excludeLocal then
				if namesWithoutLocal == nil then
					namesWithoutLocal = collectPlayerNames(true, leavingPlayer)
				end
				subscription.dropdown:SetValues(namesWithoutLocal)
			else
				if namesWithLocal == nil then
					namesWithLocal = collectPlayerNames(false, leavingPlayer)
				end
				subscription.dropdown:SetValues(namesWithLocal)
			end
		end
	end

	Registry.trackSignal(Services.Players.PlayerAdded:Connect(function()
		syncAll(nil)
	end))
	Registry.trackSignal(Services.Players.PlayerRemoving:Connect(function(player)
		syncAll(player)
	end))
end

local function ensureTeamWatcher()
	if Registry.isTeamWatcherBound then
		return
	end
	Registry.isTeamWatcherBound = true

	local function syncAll(leavingTeam: Instance?)
		local names = collectTeamNames(leavingTeam)
		for _, dropdownObject in Registry.teamDropdowns do
			dropdownObject:SetValues(names)
		end
	end

	Registry.trackSignal(Services.Teams.ChildAdded:Connect(function()
		syncAll(nil)
	end))
	Registry.trackSignal(Services.Teams.ChildRemoved:Connect(function(child)
		syncAll(child)
	end))
end

function Widgets.addDropdown(widgetContext: WidgetContext, idx: string, config: Types.DropdownConfig)
	local isMulti = config.Multi == true
	local isCompact = config.Compact == true
	local maxVisibleItems = config.MaxVisibleItems or 8
	local valuesList: { string }
	if config.SpecialType == "Player" then
		valuesList = collectPlayerNames(config.ExcludeLocalPlayer == true, nil)
	elseif config.SpecialType == "Team" then
		valuesList = collectTeamNames(nil)
	else
		valuesList = table.clone(config.Values or {})
	end

	local initialValue: any
	if isMulti then
		initialValue = normalizeMultiValue(config.Default, valuesList)
	else
		if type(config.Default) == "number" then
			initialValue = valuesList[config.Default]
		elseif type(config.Default) == "string" then
			initialValue = config.Default
		end
		if initialValue == nil and not config.AllowNull then
			initialValue = valuesList[1]
		end
	end

	local dropdownObject: any = {
		Type = "Dropdown",
		Idx = idx,
		Values = valuesList,
		Value = initialValue,
		Multi = isMulti,
		Default = initialValue,
		Ignore = config.Ignore,
		Changed = nil,
	}

	local hasLabel = (not isCompact) and config.Text ~= nil and config.Text ~= ""
	local row = Theme.create("Frame", {
		Name = "Dropdown_" .. idx,
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, if hasLabel then 38 else 20),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}) :: Frame
	dropdownObject.Container = row

	local dropTitle: TextLabel? = nil
	if hasLabel then
		dropTitle = Theme.create("TextLabel", {
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.new(1, 0, 0, 15),
			BackgroundTransparency = 1,
			Text = Common.formatText(config.Text :: string),
			TextSize = 12,
			FontFace = Theme.Fonts.Primary,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = Registry.zLayers.Base + 2,
			Parent = row,
		}, {
			TextColor3 = "TextPrimary",
		}) :: TextLabel
		Common.applyTextStroke(dropTitle :: TextLabel)
	end

	local dropdownOuter, dropdownInner, dropdownStroke = Common.createLinoriaBox(
		row,
		UDim2.new(1, 0, 0, 20),
		UDim2.fromOffset(0, if hasLabel then 18 else 0),
		"BgElevated",
		Registry.zLayers.Base + 2,
		true,
		true
	)

	local trigger = Theme.create("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		ZIndex = Registry.zLayers.Base + 4,
		Parent = dropdownInner,
	}) :: TextButton

	local valueLabel = Theme.create("TextLabel", {
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -24, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
		TextSize = 12,
		FontFace = Theme.Fonts.Primary,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = Registry.zLayers.Base + 4,
		Parent = dropdownInner,
	}, {
		TextColor3 = "TextPrimary",
	}) :: TextLabel
	Common.applyTextStroke(valueLabel)

	local chevron = Theme.create("TextLabel", {
		Name = "DropdownChevron",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		Size = UDim2.fromOffset(12, 12),
		BackgroundTransparency = 1,
		Text = "v",
		TextSize = 11,
		Rotation = 0,
		FontFace = Theme.Fonts.Mono,
		ZIndex = Registry.zLayers.Base + 4,
		Parent = dropdownInner,
	}, {
		TextColor3 = "TextSecondary",
	}) :: TextLabel
	Common.applyTextStroke(chevron)
	Theme.registerFont(chevron, "Mono")

	local activeTextSize = config.TextSize
	local activeFontRole = config.FontRole
	local dropdownTextTargets: { GuiObject } = if dropTitle
		then { dropTitle, valueLabel }
		else { valueLabel }
	applyOptionalTypography(dropdownTextTargets, activeTextSize, activeFontRole)

	local lastSummaryTextSize = valueLabel.TextSize
	local lastSummaryFont = valueLabel.FontFace
	local syncDropdownLayout = bindTitledBoxLayout(row, dropTitle, dropdownOuter, function()
		return math.max(valueLabel.TextSize, chevron.TextSize)
	end, function()
		if valueLabel.TextSize ~= lastSummaryTextSize or valueLabel.FontFace ~= lastSummaryFont then
			lastSummaryTextSize = valueLabel.TextSize
			lastSummaryFont = valueLabel.FontFace
			if isMulti and next(dropdownObject.Value) ~= nil then
				-- Defined below after summary helpers initialize.
				dropdownObject._refreshSummary()
			end
		end
	end)

	local summaryNonce = 0
	local lastSummaryWidth = -1
	local function getAvailableSummaryWidth(): number
		if valueLabel.AbsoluteSize.X > 0 then
			return valueLabel.AbsoluteSize.X
		end
		if dropdownInner.AbsoluteSize.X > 24 then
			return dropdownInner.AbsoluteSize.X - 24
		end
		return 220
	end

	local function refreshSummary()
		summaryNonce += 1
		local activeNonce = summaryNonce

		if not isMulti then
			valueLabel.Text = if dropdownObject.Value == nil
				then "--"
				else Common.formatText(tostring(dropdownObject.Value))
			local isPlaceholder = valueLabel.Text == "--"
			Theme.register(valueLabel, {
				TextColor3 = if isPlaceholder then "TextMuted" else "TextPrimary",
			})
			return
		end

		local selected: { string } = {}
		for _, itemName in dropdownObject.Values do
			if dropdownObject.Value[itemName] then
				table.insert(selected, Common.formatText(itemName))
			end
		end

		if #selected == 0 then
			valueLabel.Text = "--"
			Theme.register(valueLabel, { TextColor3 = "TextMuted" })
			return
		end

		Theme.register(valueLabel, { TextColor3 = "TextPrimary" })
		local joined = table.concat(selected, ", ")
		local fallbackSummary = string.format("%d selected", #selected)
		local availableWidth = getAvailableSummaryWidth() - 2
		local estimatedWidth = #joined * (valueLabel.TextSize * 0.56)

		valueLabel.Text = joined
		local textBoundsX = if valueLabel.TextBounds then valueLabel.TextBounds.X else 0
		if
			(valueLabel.AbsoluteSize.X > 0 and (valueLabel :: any).TextFits == false)
			or (textBoundsX > 0 and textBoundsX > availableWidth)
			or estimatedWidth > availableWidth
		then
			valueLabel.Text = fallbackSummary
			return
		end

		if textBoundsX == 0 and valueLabel.AbsoluteSize.X > 0 then
			task.spawn(function()
				local measuredWidth = Services.measureTextWidth(joined, valueLabel.FontFace, valueLabel.TextSize)
				if activeNonce ~= summaryNonce or valueLabel.Parent == nil then
					return
				end
				local liveWidth = getAvailableSummaryWidth() - 2
				if (valueLabel.AbsoluteSize.X > 0 and (valueLabel :: any).TextFits == false)
					or (measuredWidth ~= nil and measuredWidth > liveWidth)
				then
					valueLabel.Text = fallbackSummary
				end
			end)
		end
	end

	dropdownObject._refreshSummary = refreshSummary

	valueLabel:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if not isMulti or next(dropdownObject.Value) == nil then
			return
		end
		local currentWidth = valueLabel.AbsoluteSize.X
		if currentWidth == lastSummaryWidth then
			return
		end
		lastSummaryWidth = currentWidth
		refreshSummary()
	end)

	function dropdownObject:SetValue(newValue: any, silent: boolean?)
		if isMulti then
			dropdownObject.Value = normalizeMultiValue(newValue, dropdownObject.Values)
		elseif newValue == nil then
			dropdownObject.Value = if config.AllowNull then nil else dropdownObject.Values[1]
		elseif table.find(dropdownObject.Values, newValue) ~= nil then
			dropdownObject.Value = newValue
		else
			return
		end
		refreshSummary()
		Registry.notifyDependents(dropdownObject)
		if not silent then
			if config.Callback then
				task.spawn(config.Callback, dropdownObject.Value)
			end
			if dropdownObject.Changed then
				task.spawn(dropdownObject.Changed, dropdownObject.Value)
			end
		end
	end

	local activeListOuter: Frame? = nil
	local refreshOpenMenu: (() -> ())? = nil
	local function closeMenu()
		local menuToClose = activeListOuter
		activeListOuter = nil
		refreshOpenMenu = nil
		destroyPopoverFrame(menuToClose)
		Overlay.tween(chevron, 0.12, { Rotation = 0 })
		Common.tweenBorderToken(dropdownStroke, "Color", "BorderOuter")
	end

	function dropdownObject:SetValues(newValues: { string })
		dropdownObject.Values = table.clone(newValues)
		local valueChanged = false
		if isMulti then
			local validLookup: { [string]: boolean } = {}
			for _, name in dropdownObject.Values do
				validLookup[name] = true
			end
			for key in dropdownObject.Value do
				if not validLookup[key] then
					dropdownObject.Value[key] = nil
					valueChanged = true
				end
			end
		elseif dropdownObject.Value ~= nil and not table.find(dropdownObject.Values, dropdownObject.Value) then
			local nextValue = if config.AllowNull then nil else dropdownObject.Values[1]
			if dropdownObject.Value ~= nextValue then
				dropdownObject.Value = nextValue
				valueChanged = true
			end
		end
		refreshSummary()
		if valueChanged then
			Registry.notifyDependents(dropdownObject)
		end
		-- Refresh open popovers in-place so PlayerAdded/PlayerRemoving events never yank the menu shut mid-interaction.
		if activeListOuter ~= nil and refreshOpenMenu ~= nil then
			refreshOpenMenu()
		end
	end

	function dropdownObject:GetActiveValues(): { string }
		if isMulti then
			local active: { string } = {}
			for _, itemName in dropdownObject.Values do
				if dropdownObject.Value[itemName] == true then
					table.insert(active, itemName)
				end
			end
			return active
		end
		if dropdownObject.Value ~= nil then
			return { tostring(dropdownObject.Value) }
		end
		return {}
	end

	function dropdownObject:IsSelected(itemName: string): boolean
		if isMulti then
			return dropdownObject.Value[itemName] == true
		end
		return dropdownObject.Value == itemName
	end

	function dropdownObject:ToggleValue(itemName: string)
		if not isMulti then
			dropdownObject:SetValue(itemName)
			return
		end
		local nextMap = table.clone(dropdownObject.Value)
		nextMap[itemName] = if nextMap[itemName] then nil else true
		dropdownObject:SetValue(nextMap)
	end

	function dropdownObject:Clear()
		if isMulti then
			dropdownObject:SetValue({})
		else
			dropdownObject:SetValue(if config.AllowNull then nil else dropdownObject.Values[1])
		end
	end

	function dropdownObject:SetText(newText: string)
		if dropTitle ~= nil then
			dropTitle.Text = Common.formatText(newText)
		end
	end

	function dropdownObject:OnChanged(callback: (value: any) -> ())
		dropdownObject.Changed = callback
	end

	function dropdownObject:SetVisible(visible: boolean)
		local shouldShow = Common.setRowVisible(row, visible)
		if not shouldShow then
			dismissRegisteredPopover(activeListOuter, closeMenu)
		end
	end

	function dropdownObject:SetTextSize(size: number?): boolean
		local ok = setTargetsTextSize(dropdownTextTargets, size, syncDropdownLayout)
		if ok then
			activeTextSize = size
		end
		return ok
	end

	Common.bindHoverHighlight(trigger, dropdownStroke, "AccentPrimary", function()
		return activeListOuter == nil
	end)
	Overlay.bindTooltip(trigger, config.Tooltip)

	trigger.MouseButton1Click:Connect(function()
		if activeListOuter ~= nil then
			dismissRegisteredPopover(activeListOuter, closeMenu)
			return
		end

		local overlayLayer = Registry.overlayLayer
		if not overlayLayer then
			return
		end

		local customMenuWidth: number? = if type(config.MenuWidth) == "number" and config.MenuWidth == config.MenuWidth
			then math.clamp(math.round(config.MenuWidth), 96, 600)
			else nil
		local resolvedMenuWidth = customMenuWidth or math.max(150, dropdownOuter.AbsoluteSize.X)

		local listOuter, listInner = Common.createLinoriaBox(
			overlayLayer,
			UDim2.fromOffset(resolvedMenuWidth, 0),
			nil,
			"BgElevated",
			Registry.zLayers.Popover,
			false,
			true
		)
		listOuter.AutomaticSize = Enum.AutomaticSize.Y
		listInner.Size = UDim2.fromScale(1, 0)
		listInner.AutomaticSize = Enum.AutomaticSize.Y
		listInner.ClipsDescendants = true
		Common.addListLayout(listInner, 1)

		activeListOuter = listOuter
		Overlay.tween(chevron, 0.12, { Rotation = 180 })
		Common.tweenBorderToken(dropdownStroke, "Color", "AccentPrimary")
		Overlay.registerPopover(listOuter, closeMenu, trigger, Enum.UserInputType.MouseButton1)

		local searchBox: TextBox? = nil
		local filterHeight = 0
		local showFilter = config.Searchable == true or (config.Searchable ~= false and #dropdownObject.Values > 6)
		if showFilter then
			local filterTextSize = Theme.getScaledTextSize(11, nil, config.FilterTextSize)
			if type(config.FilterHeight) == "number" and config.FilterHeight == config.FilterHeight then
				filterHeight = math.clamp(math.round(config.FilterHeight), 16, 48)
			else
				filterHeight = Common.computeLineHeight(filterTextSize, 9, 20)
			end
			local filterOuter, filterInner = Common.createLinoriaBox(
				listInner,
				UDim2.new(1, 0, 0, filterHeight),
				nil,
				"BgCanvas",
				Registry.zLayers.Popover + 2,
				false,
				true
			)
			filterOuter.LayoutOrder = 0
			searchBox = Theme.create("TextBox", {
				Position = UDim2.fromOffset(6, 0),
				Size = UDim2.new(1, -12, 1, 0),
				BackgroundTransparency = 1,
				ClearTextOnFocus = false,
				PlaceholderText = Common.formatText(config.FilterPlaceholder or "filter..."),
				Text = "",
				TextSize = 11,
				FontFace = Theme.Fonts.Primary,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = Registry.zLayers.Popover + 4,
				Parent = filterInner,
			}, {
				TextColor3 = "TextPrimary",
				PlaceholderColor3 = "TextMuted",
			}) :: TextBox
			if config.FilterTextSize ~= nil then
				Theme.setInstanceTextSize(searchBox :: TextBox, config.FilterTextSize, true)
			end
		end

		local optionTextSize = Theme.getScaledTextSize(12, if activeFontRole then nil else "Label", activeTextSize)
		local optionHeight = Common.computeLineHeight(optionTextSize, 8, 20)
		local scroll = Theme.create("ScrollingFrame", {
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, math.min(maxVisibleItems * optionHeight, math.max(optionHeight, #dropdownObject.Values * optionHeight))),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = 2,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 2,
			Parent = listInner,
		}, {
			ScrollBarImageColor3 = "BorderStrong",
		}) :: ScrollingFrame
		Common.addListLayout(scroll, 0)

		type DropdownOptionRow = {
			name: string,
			lowerName: string,
			tokens: { string },
			baseOrder: number,
			button: TextButton,
			checkInner: Frame?,
			checkStroke: UIStroke?,
		}
		local itemRows: { DropdownOptionRow } = {}

		local function renderOptionRow(item: DropdownOptionRow)
			local selected = if isMulti
				then dropdownObject.Value[item.name] == true
				else dropdownObject.Value == item.name
			Theme.registerFont(item.button, if selected then "PrimaryMedium" else "Primary")
			item.button.BackgroundTransparency = if selected then 0 else 1
			Theme.register(item.button, {
				BackgroundColor3 = "BgElevated",
				TextColor3 = if selected then "AccentPrimary" else "TextPrimary",
			})
			if item.checkInner then
				Theme.register(item.checkInner, {
					BackgroundColor3 = if selected then "AccentPrimary" else "BgCanvas",
				})
			end
			if item.checkStroke then
				Theme.register(item.checkStroke, {
					Color = if selected then "AccentDark" else "BorderStrong",
				})
			end
		end

		local noMatchesLabel = Theme.create("TextLabel", {
			Name = "EmptySearchState",
			LayoutOrder = 100000000,
			Size = UDim2.new(1, 0, 0, optionHeight),
			BackgroundTransparency = 1,
			Text = "no matches",
			TextSize = 11,
			FontFace = Theme.Fonts.Primary,
			TextXAlignment = Enum.TextXAlignment.Center,
			Visible = #dropdownObject.Values == 0,
			ZIndex = Registry.zLayers.Popover + 3,
			Parent = scroll,
		}, {
			TextColor3 = "TextMuted",
		}) :: TextLabel

		local lastFilterQuery = ""
		local function applyFilterQuery(query: string)
			if query == "" then
				for _, item in itemRows do
					if not item.button.Visible then
						item.button.Visible = true
					end
					if item.button.LayoutOrder ~= item.baseOrder then
						item.button.LayoutOrder = item.baseOrder
					end
				end
				noMatchesLabel.Visible = #itemRows == 0
				return
			end

			local visibleCount = 0
			for _, item in itemRows do
				local matchScore = Common.scoreSearchMatch(query, item.lowerName, item.tokens)
				local isMatched = matchScore ~= nil
				if item.button.Visible ~= isMatched then
					item.button.Visible = isMatched
				end
				if isMatched and matchScore ~= nil then
					local rankedOrder = math.round(matchScore * 1000) * 10000 + item.baseOrder
					if item.button.LayoutOrder ~= rankedOrder then
						item.button.LayoutOrder = rankedOrder
					end
					visibleCount += 1
				end
			end
			noMatchesLabel.Visible = visibleCount == 0
		end

		local function syncOptionRows()
			-- Diff by option name so PlayerAdded/PlayerRemoving only allocates or destroys changed rows.
			local reusableByName: { [string]: DropdownOptionRow } = {}
			for _, oldItem in itemRows do
				if reusableByName[oldItem.name] == nil then
					reusableByName[oldItem.name] = oldItem
				else
					Theme.unbindSubtree(oldItem.button)
					oldItem.button:Destroy()
				end
			end
			table.clear(itemRows)

			for orderIndex, itemName in dropdownObject.Values do
				local existingEntry = reusableByName[itemName]
				if existingEntry ~= nil then
					reusableByName[itemName] = nil
					existingEntry.baseOrder = orderIndex
					existingEntry.button.LayoutOrder = orderIndex
					renderOptionRow(existingEntry)
					table.insert(itemRows, existingEntry)
					continue
				end

				local lowerName = string.lower(itemName)
				local optionButton = Theme.create("TextButton", {
					LayoutOrder = orderIndex,
					Size = UDim2.new(1, 0, 0, optionHeight),
					AutoButtonColor = false,
					Text = Common.formatText(itemName),
					TextSize = 12,
					FontFace = Theme.Fonts.Primary,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = Registry.zLayers.Popover + 3,
					Parent = scroll,
				}) :: TextButton
				Common.applyTextStroke(optionButton)
				Common.addPadding(optionButton, 0, 6, 0, if isMulti then 20 else 8)
				applyOptionalTypography({ optionButton }, activeTextSize, activeFontRole)

				local checkInner: Frame? = nil
				local checkStroke: UIStroke? = nil
				if isMulti then
					local _, innerBox, _, innerStroke = Common.createLinoriaBox(
						optionButton,
						UDim2.fromOffset(10, 10),
						UDim2.new(0, -15, 0.5, -5),
						"BgElevated",
						Registry.zLayers.Popover + 4,
						false,
						false,
						0
					)
					checkInner = innerBox
					checkStroke = innerStroke
				end

				local itemEntry: DropdownOptionRow = {
					name = itemName,
					lowerName = lowerName,
					tokens = Common.tokenizeWords(lowerName),
					baseOrder = orderIndex,
					button = optionButton,
					checkInner = checkInner,
					checkStroke = checkStroke,
				}

				optionButton.MouseEnter:Connect(function()
					optionButton.BackgroundTransparency = 0.25
					Theme.register(optionButton, { BackgroundColor3 = "BgHover" })
				end)
				optionButton.MouseLeave:Connect(function()
					renderOptionRow(itemEntry)
				end)

				optionButton.MouseButton1Click:Connect(function()
					if isMulti then
						dropdownObject:ToggleValue(itemName)
						renderOptionRow(itemEntry)
					else
						if config.AllowNull and dropdownObject.Value == itemName then
							dropdownObject:SetValue(nil)
						else
							dropdownObject:SetValue(itemName)
						end
						dismissRegisteredPopover(listOuter, closeMenu)
					end
				end)

				renderOptionRow(itemEntry)
				table.insert(itemRows, itemEntry)
			end

			for _, staleItem in reusableByName do
				Theme.unbindSubtree(staleItem.button)
				staleItem.button:Destroy()
			end
		end

		local function syncMenuGeometry()
			local scrollHeight = math.min(maxVisibleItems * optionHeight, math.max(optionHeight, #dropdownObject.Values * optionHeight))
			scroll.Size = UDim2.new(1, 0, 0, scrollHeight)
			local estimatedListHeight = scrollHeight + (if searchBox then (filterHeight + 2) else 2)
			Overlay.placeBelowAnchor(listOuter, dropdownOuter, if customMenuWidth ~= nil then nil else 0, estimatedListHeight)
		end

		if searchBox then
			searchBox:GetPropertyChangedSignal("Text"):Connect(function()
				local query = string.lower((string.gsub(searchBox.Text, "^%s*(.-)%s*$", "%1")))
				if query == lastFilterQuery then
					return
				end
				lastFilterQuery = query
				applyFilterQuery(query)
			end)
		end

		refreshOpenMenu = function()
			syncOptionRows()
			applyFilterQuery(lastFilterQuery)
			syncMenuGeometry()
		end

		syncOptionRows()
		syncMenuGeometry()
		Overlay.animatePopoverIn(listOuter)
	end)

	refreshSummary()
	if config.SpecialType == "Player" then
		table.insert(Registry.playerDropdowns, {
			dropdown = dropdownObject,
			excludeLocal = config.ExcludeLocalPlayer == true,
		})
		ensurePlayerWatcher()
	elseif config.SpecialType == "Team" then
		table.insert(Registry.teamDropdowns, dropdownObject)
		ensureTeamWatcher()
	end
	registerSearchEntry(widgetContext, config.Text or idx, row)
	widgetContext.library.Options[idx] = dropdownObject
	return dropdownObject
end

function Widgets.addInput(widgetContext: WidgetContext, idx: string, config: Types.InputConfig)
	local currentText = config.Default or ""

	local inputObject: any = {
		Type = "Input",
		Idx = idx,
		Value = currentText,
		Default = currentText,
		Ignore = config.Ignore,
		Changed = nil,
		Container = nil :: Frame?,
	}

	local hasLabel = config.Text ~= nil and config.Text ~= ""
	local row = Theme.create("Frame", {
		Name = "Input_" .. idx,
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, if hasLabel then 38 else 20),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}) :: Frame
	inputObject.Container = row

	local inputTitle: TextLabel? = nil
	if hasLabel then
		inputTitle = Theme.create("TextLabel", {
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.new(1, 0, 0, 15),
			BackgroundTransparency = 1,
			Text = Common.formatText(config.Text :: string),
			TextSize = 12,
			FontFace = Theme.Fonts.Primary,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = Registry.zLayers.Base + 2,
			Parent = row,
		}, {
			TextColor3 = "TextPrimary",
		}) :: TextLabel
		Common.applyTextStroke(inputTitle :: TextLabel)
	end

	local inputOuter, inputInner, inputStroke = Common.createLinoriaBox(
		row,
		UDim2.new(1, 0, 0, 20),
		UDim2.fromOffset(0, if hasLabel then 18 else 0),
		"BgElevated",
		Registry.zLayers.Base + 2,
		true,
		true
	)

	local box = Theme.create("TextBox", {
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 1, 0),
		BackgroundTransparency = 1,
		ClearTextOnFocus = config.ClearOnFocus == true,
		PlaceholderText = Common.formatText(config.Placeholder or "enter text..."),
		Text = currentText,
		TextSize = 12,
		FontFace = Theme.Fonts.Primary,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = Registry.zLayers.Base + 4,
		Parent = inputInner,
	}, {
		TextColor3 = "TextPrimary",
		PlaceholderColor3 = "TextMuted",
	}) :: TextBox
	Common.applyTextStroke(box)

	local inputTextTargets: { GuiObject } = if inputTitle
		then { inputTitle, box }
		else { box }
	applyOptionalTypography(inputTextTargets, config.TextSize, config.FontRole)

	local syncInputLayout = bindTitledBoxLayout(row, inputTitle, inputOuter, function()
		return box.TextSize
	end)

	local isFocused = false
	local rejectedNumeric = false
	function inputObject:SetValue(newText: string)
		local nextText = tostring(newText or "")
		if config.Numeric and nextText ~= "" and tonumber(nextText) == nil then
			rejectedNumeric = true
			box.Text = inputObject.Value
			return
		end
		rejectedNumeric = false
		local changed = inputObject.Value ~= nextText
		inputObject.Value = nextText
		if box.Text ~= nextText then
			box.Text = nextText
		end
		if not changed then
			return
		end
		Registry.notifyDependents(inputObject)
		if config.Callback then
			task.spawn(config.Callback, nextText)
		end
		if inputObject.Changed then
			task.spawn(inputObject.Changed, nextText)
		end
	end

	function inputObject:SetText(newText: string)
		if inputTitle ~= nil then
			inputTitle.Text = Common.formatText(newText)
		end
	end

	function inputObject:OnChanged(callback: (value: string) -> ())
		inputObject.Changed = callback
	end

	function inputObject:SetVisible(visible: boolean)
		Common.setRowVisible(row, visible)
	end

	function inputObject:SetTextSize(size: number?): boolean
		return setTargetsTextSize(inputTextTargets, size, syncInputLayout)
	end

	Overlay.bindTooltip(box, config.Tooltip)
	box.MouseEnter:Connect(function()
		Common.tweenBorderToken(inputStroke, "Color", "AccentPrimary")
	end)
	box.MouseLeave:Connect(function()
		if not isFocused then
			Common.tweenBorderToken(inputStroke, "Color", "BorderOuter")
		end
	end)
	box.Focused:Connect(function()
		isFocused = true
		Common.tweenBorderToken(inputStroke, "Color", "AccentPrimary")
		Overlay.tweenTheme(inputInner, { BackgroundColor3 = "BgCanvas" }, 0.10)
	end)
	box.FocusLost:Connect(function()
		isFocused = false
		Overlay.tweenTheme(inputInner, { BackgroundColor3 = "BgElevated" }, 0.10)
		inputObject:SetValue(box.Text)
		if rejectedNumeric then
			Common.tweenBorderToken(inputStroke, "Color", "StatusDanger")
			task.delay(0.25, function()
				if not isFocused and inputStroke.Parent ~= nil then
					Common.tweenBorderToken(inputStroke, "Color", "BorderOuter")
				end
			end)
		else
			Common.tweenBorderToken(inputStroke, "Color", "BorderOuter")
		end
	end)

	if not config.Finished then
		box:GetPropertyChangedSignal("Text"):Connect(function()
			if config.Numeric and box.Text ~= "" and tonumber(box.Text) == nil then
				return
			end
			inputObject.Value = box.Text
			Registry.notifyDependents(inputObject)
			if config.Callback then
				task.spawn(config.Callback, box.Text)
			end
			if inputObject.Changed then
				task.spawn(inputObject.Changed, box.Text)
			end
		end)
	end

	registerSearchEntry(widgetContext, config.Text or idx, row)
	widgetContext.library.Options[idx] = inputObject
	return inputObject
end

function Widgets.addBlank(widgetContext: WidgetContext, size: number?)
	Theme.create("Frame", {
		Name = "Blank",
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, math.max(0, size or 6)),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	})
end

local function evaluateDependencyRule(control: any, expected: any): boolean
	if control == nil then
		return false
	end
	if control.Type == "Dropdown" and control.Multi and type(expected) == "string" then
		return control.Value[expected] == true
	end
	if control.Type == "KeyPicker" and type(expected) == "boolean" then
		return control:GetState() == expected
	end
	return control.Value == expected
end

function Widgets.addDependencyBox(widgetContext: WidgetContext)
	local dependencyFrame = Theme.create("Frame", {
		Name = "DependencyBox",
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Visible = true,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}) :: Frame
	local dependencyLayout = Common.addListLayout(dependencyFrame, 6)

	local orderCounter = 0
	local isShown = true
	local animNonce = 0
	local childContext: WidgetContext = {
		library = widgetContext.library,
		tab = widgetContext.tab,
		groupbox = widgetContext.groupbox,
		groupboxTitle = widgetContext.groupboxTitle,
		container = dependencyFrame,
		nextOrder = function()
			orderCounter += 1
			return orderCounter
		end,
	}

	local dependencyBox: any = {
		Container = dependencyFrame,
		_dependencies = {} :: { Types.DependencyRule },
		_watchedControls = nil :: { [any]: boolean }?,
	}

	function dependencyBox:Update()
		local dependencies = dependencyBox._dependencies
		local allPassed = true
		for _, rule in dependencies do
			if not evaluateDependencyRule(rule[1], rule[2]) then
				allPassed = false
				break
			end
		end
		if allPassed == isShown then
			return
		end
		isShown = allPassed
		animNonce += 1
		local activeNonce = animNonce

		if allPassed then
			local targetHeight = dependencyLayout.AbsoluteContentSize.Y
			if targetHeight <= 0 then
				dependencyFrame.AutomaticSize = Enum.AutomaticSize.Y
				dependencyFrame.Size = UDim2.new(1, 0, 0, 0)
				dependencyFrame.Visible = true
				return
			end
			dependencyFrame.AutomaticSize = Enum.AutomaticSize.None
			dependencyFrame.Size = UDim2.new(1, 0, 0, 0)
			dependencyFrame.Visible = true
			Overlay.tween(dependencyFrame, 0.13, { Size = UDim2.new(1, 0, 0, targetHeight) }, function()
				if animNonce == activeNonce and isShown then
					dependencyFrame.AutomaticSize = Enum.AutomaticSize.Y
					dependencyFrame.Size = UDim2.new(1, 0, 0, 0)
				end
			end)
		else
			local currentHeight = dependencyFrame.AbsoluteSize.Y
			if currentHeight <= 0 then
				dependencyFrame.Visible = false
				dependencyFrame.AutomaticSize = Enum.AutomaticSize.Y
				dependencyFrame.Size = UDim2.new(1, 0, 0, 0)
				return
			end
			dependencyFrame.AutomaticSize = Enum.AutomaticSize.None
			dependencyFrame.Size = UDim2.new(1, 0, 0, currentHeight)
			Overlay.tween(dependencyFrame, 0.11, { Size = UDim2.new(1, 0, 0, 0) }, function()
				if animNonce == activeNonce and not isShown then
					dependencyFrame.Visible = false
					dependencyFrame.AutomaticSize = Enum.AutomaticSize.Y
				end
			end)
		end
	end

	function dependencyBox:SetupDependencies(dependencies: { Types.DependencyRule })
		dependencyBox._dependencies = dependencies or {}
		Registry.bindDependencyWatchers(dependencyBox, dependencyBox._dependencies)
		dependencyBox:Update()
	end

	Widgets.attachContainerMethods(dependencyBox, childContext)
	Registry.registerDependencyBox(dependencyBox)
	return dependencyBox
end

function Widgets.attachContainerMethods(target: any, widgetContext: WidgetContext)
	function target:AddToggle(idx: string, config: Types.ToggleConfig)
		return Widgets.addToggle(widgetContext, idx, config)
	end

	function target:AddSlider(idx: string, config: Types.SliderConfig)
		return Widgets.addSlider(widgetContext, idx, config)
	end

	function target:AddDropdown(idx: string, config: Types.DropdownConfig)
		return Widgets.addDropdown(widgetContext, idx, config)
	end

	function target:AddInput(idx: string, config: Types.InputConfig)
		return Widgets.addInput(widgetContext, idx, config)
	end

	function target:AddButton(textOrConfig: string | Types.ButtonConfig, func: (() -> ())?)
		local buttonConfig: Types.ButtonConfig
		if type(textOrConfig) == "string" then
			buttonConfig = { Text = textOrConfig, Func = func }
		else
			buttonConfig = textOrConfig
		end
		return Widgets.addButton(widgetContext, buttonConfig)
	end

	function target:AddLabel(textOrConfig: string | Types.LabelConfig)
		return Widgets.addLabel(widgetContext, textOrConfig)
	end

	function target:AddDivider()
		Widgets.addDivider(widgetContext)
	end

	function target:AddBlank(size: number?)
		Widgets.addBlank(widgetContext, size)
	end

	function target:AddDependencyBox()
		return Widgets.addDependencyBox(widgetContext)
	end
end

return Widgets
