--!strict

local Registry = require("../../Core/Registry")
local Input = require("../../Core/Input")
local Layout = require("../../Core/Layout")
local Theme = require("../../Core/Theme")
local Overlay = require("../../Core/Overlay")
local Serializer = require("../../Core/Serializer")
local Common = require("../Common")
local Shared = require("./Shared")
local Pickers = require("./Pickers")
local Types = require("../../Types")

local Controls = {}

local RISKY_RED = Color3.fromRGB(255, 65, 65)

local BUTTON_STYLE_SPECS: { [string]: { bg: string, text: string, hoverBorder: string, isFixedRed: boolean? } } = {
	Primary = { bg = "AccentPrimary", text = "TextOnAccent", hoverBorder = "AccentPrimary" },
	Secondary = { bg = "BgElevated", text = "TextPrimary", hoverBorder = "AccentPrimary" },
	Accent = { bg = "BgElevated", text = "AccentPrimary", hoverBorder = "AccentPrimary" },
	Success = { bg = "BgElevated", text = "AccentPrimary", hoverBorder = "AccentPrimary" },
	Warning = { bg = "BgElevated", text = "StatusWarning", hoverBorder = "StatusWarning" },
	Danger = { bg = "BgElevated", text = "StatusDanger", hoverBorder = "StatusDanger", isFixedRed = true },
}

function Controls.addDivider(widgetContext: Shared.WidgetContext)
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

function Controls.addBlank(widgetContext: Shared.WidgetContext, size: number?)
	Theme.create("Frame", {
		Name = "Blank",
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, math.max(0, size or 6)),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	})
end

function Controls.addLabel(widgetContext: Shared.WidgetContext, textOrConfig: string | Types.LabelConfig)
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
	Shared.applyOptionalTypography({ textLabel }, customTextSize, customFontRole)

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

	local syncLabelLayout = Shared.bindAttachmentRowLayout(row, textLabel, attachments)

	Overlay.bindTooltip(row, tooltipText)
	local searchEntry = Shared.registerSearchEntry(widgetContext, rawText, row)

	local labelObject: any = {
		Container = row,
	}
	function labelObject:SetText(newText: string)
		textLabel.Text = Common.formatText(newText)
		Shared.updateSearchEntry(widgetContext, searchEntry, newText)
	end
	function labelObject:SetTextSize(size: number?): boolean
		return Shared.setTargetsTextSize({ textLabel }, size, syncLabelLayout)
	end
	function labelObject:SetVisible(visible: boolean)
		Common.setRowVisible(row, visible)
	end
	function labelObject:AddColorPicker(idx: string, pickerConfig: Types.ColorPickerConfig)
		Theme.register(textLabel, { TextColor3 = "TextPrimary" })
		return Pickers.createColorPickerAttachment(widgetContext, attachments, idx, pickerConfig)
	end
	function labelObject:AddKeyPicker(idx: string, keyConfig: Types.KeyPickerConfig)
		Theme.register(textLabel, { TextColor3 = "TextPrimary" })
		return Pickers.createKeyPickerAttachment(widgetContext, attachments, idx, keyConfig, nil)
	end
	return labelObject
end

function Controls.addToggle(widgetContext: Shared.WidgetContext, idx: string, config: Types.ToggleConfig)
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
	Shared.applyOptionalTypography({ label }, config.TextSize, config.FontRole)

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

	local syncToggleLayout = Shared.bindAttachmentRowLayout(row, label, attachments)
	local searchEntry = Shared.registerSearchEntry(widgetContext, config.Text, row)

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
		Shared.updateSearchEntry(widgetContext, searchEntry, newText)
	end

	function toggleObject:OnChanged(callback: (value: boolean) -> ())
		toggleObject.Changed = callback
	end

	function toggleObject:SetVisible(visible: boolean)
		Common.setRowVisible(row, visible)
	end

	function toggleObject:SetTextSize(size: number?): boolean
		return Shared.setTargetsTextSize({ label }, size, syncToggleLayout)
	end

	function toggleObject:AddKeyPicker(keyIdx: string, keyConfig: Types.KeyPickerConfig)
		return Pickers.createKeyPickerAttachment(widgetContext, attachments, keyIdx, keyConfig, toggleObject)
	end

	function toggleObject:AddColorPicker(colorIdx: string, colorConfig: Types.ColorPickerConfig)
		return Pickers.createColorPickerAttachment(widgetContext, attachments, colorIdx, colorConfig)
	end

	Common.bindHoverHighlight(row, toggleStroke, "AccentPrimary")
	Overlay.bindTooltip(row, config.Tooltip)
	row.MouseButton1Click:Connect(function()
		toggleObject:SetValue(not toggleObject.Value)
	end)

	renderState(false)
	widgetContext.library.Toggles[idx] = toggleObject
	return toggleObject
end

local function createButtonHalf(
	parent: GuiObject,
	config: Types.ButtonConfig,
	size: UDim2,
	position: UDim2,
	anchorPoint: Vector2?,
	onTextChanged: ((newText: string) -> ())?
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
		ZIndex = Registry.zLayers.Base + 4,
		Parent = buttonInner,
	}, if useFixedTextColor then nil else {
		TextColor3 = textToken,
	}, if isPrimary then "PrimaryBold" else "PrimaryMedium") :: TextButton
	if useFixedTextColor then
		button.TextColor3 = fixedTextColor
	end
	if not isPrimary then
		Common.applyTextStroke(button)
	end
	Shared.applyOptionalTypography({ button }, config.TextSize, config.FontRole)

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
			if not Input.hasHoverPointer() then
				return
			end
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
			if not Input.hasHoverPointer() then
				return
			end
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
			if onTextChanged ~= nil then
				onTextChanged(newText)
			end
		end,
		SetTextSize = function(size: number?, syncRowLayout: (() -> ())?): boolean
			return Shared.setTargetsTextSize({ button }, size, syncRowLayout)
		end,
		AddTooltip = function(tooltipText: string)
			Overlay.bindTooltip(button, tooltipText)
		end,
	}
end

function Controls.addButton(widgetContext: Shared.WidgetContext, config: Types.ButtonConfig)
	local rowFrame = Theme.create("Frame", {
		Name = "ButtonRow_" .. string.lower(config.Text),
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}) :: Frame

	local primarySearchEntry = Shared.registerSearchEntry(widgetContext, config.Text, rowFrame)
	local primaryOuter, primaryHalf = createButtonHalf(
		rowFrame,
		config,
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		nil,
		function(newText: string)
			Shared.updateSearchEntry(widgetContext, primarySearchEntry, newText)
		end
	)

	local buttonRefs: { TextButton } = { primaryHalf.Instance }
	local lastButtonRowHeight = -1
	local function syncButtonRowHeight()
		local maxTextSize = 12
		for _, buttonRef in buttonRefs do
			if buttonRef.TextSize > maxTextSize then
				maxTextSize = buttonRef.TextSize
			end
		end
		local nextHeight = Common.computeLineHeight(maxTextSize, 8, Layout.getDensityMetrics().boxMinHeight)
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
		local subSearchEntry = Shared.registerSearchEntry(widgetContext, subConfig.Text, rowFrame)
		local _, subHalf = createButtonHalf(
			rowFrame,
			subConfig,
			UDim2.new(0.5, -2, 1, 0),
			UDim2.fromScale(1, 0),
			Vector2.new(1, 0),
			function(newText: string)
				Shared.updateSearchEntry(widgetContext, subSearchEntry, newText)
			end
		)
		table.insert(buttonRefs, subHalf.Instance)
		syncButtonRowHeight()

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

	return buttonObject
end

function Controls.addSlider(widgetContext: Shared.WidgetContext, idx: string, config: Types.SliderConfig)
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
	}, if isCompact then "Mono" else nil) :: TextLabel
	Common.applyTextStroke(displayLabel)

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
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = Registry.zLayers.Base + 6,
		Parent = sliderInner,
	}, {
		BackgroundColor3 = "BgCanvas",
		TextColor3 = "TextPrimary",
	}, "Mono") :: TextBox
	Common.applyTextStroke(editBox)

	local sliderTextTargets: { GuiObject } = if sliderTitle
		then { sliderTitle, displayLabel, editBox }
		else { displayLabel, editBox }
	Shared.applyOptionalTypography(sliderTextTargets, config.TextSize, config.FontRole)

	local lastSliderRowHeight = -1
	local lastSliderBarHeight = -1
	local lastSliderTitleHeight = -1
	local function syncSliderLayout()
		local valueTextSize = math.max(displayLabel.TextSize, editBox.TextSize)
		local densityMetrics = Layout.getDensityMetrics()
		if isCompact then
			local barHeight = Common.computeLineHeight(valueTextSize, 4, densityMetrics.sliderCompactHeight)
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
		local barHeight = Common.computeLineHeight(valueTextSize, 1, densityMetrics.sliderFullHeight)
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

	local searchEntry = Shared.registerSearchEntry(widgetContext, config.Text, row)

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
		Shared.updateSearchEntry(widgetContext, searchEntry, newText)
	end

	function sliderObject:OnChanged(callback: (value: number) -> ())
		sliderObject.Changed = callback
	end

	function sliderObject:SetVisible(visible: boolean)
		Common.setRowVisible(row, visible)
	end

	function sliderObject:SetTextSize(size: number?): boolean
		return Shared.setTargetsTextSize(sliderTextTargets, size, syncSliderLayout)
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

	local function openExactEdit()
		if isEditing then
			return
		end
		isEditing = true
		Common.tweenBorderToken(sliderStroke, "Color", "AccentPrimary")
		editBox.Text = tostring(sliderObject.Value)
		editBox.Visible = true
		editBox:CaptureFocus()
	end

	local function restoreSliderVisuals()
		isDragging = false
		if sliderStroke.Parent ~= nil and not isEditing then
			Common.tweenBorderToken(sliderStroke, "Color", "BorderOuter")
		end
		if fill.Parent ~= nil then
			Overlay.tweenTheme(fill, { BackgroundColor3 = "AccentPrimary" }, 0.12)
		end
	end

	hitButton.InputBegan:Connect(function(input)
		if not Input.isPrimaryPointer(input.UserInputType) then
			return
		end
		isDragging = true
		Common.tweenBorderToken(sliderStroke, "Color", "AccentPrimary")
		Overlay.tweenTheme(fill, { BackgroundColor3 = "AccentHover" }, 0.08)

		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			Registry.beginDrag(sliderOuter, updateFromPointer, restoreSliderVisuals, input)
			updateFromPointer(input.Position.X, input.Position.Y)
			return
		end

		-- Touch 3-state FSM: hold stationary for exact TextBox input, drag past threshold to scrub, quick tap to jump.
		local startX = input.Position.X
		local startY = input.Position.Y
		local thresholdSq = Registry.touchDragThreshold * Registry.touchDragThreshold
		local hasDragged = false
		local longPressTriggered = false
		local isGestureActive = true
		local longPressThread: thread? = nil

		local function cancelLongPress()
			if longPressThread ~= nil then
				local threadToCancel = longPressThread
				longPressThread = nil
				if threadToCancel ~= coroutine.running() then
					task.cancel(threadToCancel)
				end
			end
		end

		longPressThread = task.delay(Registry.longPressDuration, function()
			longPressThread = nil
			if not isGestureActive or hasDragged or Registry.isUnloaded or sliderOuter.Parent == nil then
				return
			end
			longPressTriggered = true
			isGestureActive = false
			Registry.endDrag(sliderOuter, input)
			openExactEdit()
		end)

		Registry.beginDrag(sliderOuter, function(pointerX: number, pointerY: number)
			if not hasDragged then
				local dx = pointerX - startX
				local dy = pointerY - startY
				if dx * dx + dy * dy < thresholdSq then
					return
				end
				hasDragged = true
				cancelLongPress()
			end
			updateFromPointer(pointerX, pointerY)
		end, function()
			isGestureActive = false
			cancelLongPress()
			if not hasDragged and not longPressTriggered and not isEditing and not Registry.isUnloaded then
				updateFromPointer(startX, startY)
			end
			restoreSliderVisuals()
		end, input)
	end)

	hitButton.MouseButton2Click:Connect(openExactEdit)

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
	widgetContext.library.Options[idx] = sliderObject
	return sliderObject
end

function Controls.addInput(widgetContext: Shared.WidgetContext, idx: string, config: Types.InputConfig)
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
	Shared.applyOptionalTypography(inputTextTargets, config.TextSize, config.FontRole)

	local syncInputLayout = Shared.bindTitledBoxLayout(row, inputTitle, inputOuter, function()
		return box.TextSize
	end)
	local searchEntry = Shared.registerSearchEntry(widgetContext, config.Text or idx, row)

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
		Shared.updateSearchEntry(widgetContext, searchEntry, newText)
	end

	function inputObject:OnChanged(callback: (value: string) -> ())
		inputObject.Changed = callback
	end

	function inputObject:SetVisible(visible: boolean)
		Common.setRowVisible(row, visible)
	end

	function inputObject:SetTextSize(size: number?): boolean
		return Shared.setTargetsTextSize(inputTextTargets, size, syncInputLayout)
	end

	Overlay.bindTooltip(box, config.Tooltip)
	box.MouseEnter:Connect(function()
		if not Input.hasHoverPointer() then
			return
		end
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
			if box.Text == inputObject.Value then
				return
			end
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

	widgetContext.library.Options[idx] = inputObject
	return inputObject
end

return Controls
