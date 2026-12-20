--!strict

local Services = require("../Core/Services")
local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Overlay = require("../Core/Overlay")
local Icons = require("../Core/Icons")
local Common = require("../Components/Common")
local Types = require("../Types")

local HUD_VIEWPORT_MARGIN = 8

local KEYBIND_LAYOUT = {
	DefaultWidth = 210,
	MinWidth = 150,
	HorizontalPadding = 16,
	MetaGap = 8,
	RightMetaInset = 1,
	MinReservedRight = 60,
	ApproxCharWidthRatio = 0.60,
}

local Hud = {
	_watermarkLabel = nil :: TextLabel?,
	_watermarkSpecular = nil :: Frame?,
	_watermarkDot = nil :: Frame?,
	_watermarkIcon = nil :: ImageLabel?,
	_watermarkPadding = nil :: UIPadding?,
	_watermarkDraggable = true,
	_watermarkLowercase = true,
	_watermarkRawText = "devoid",
	_watermarkWidth = nil :: number?,
	_watermarkTextAlignment = Enum.TextXAlignment.Left :: Enum.TextXAlignment,
	_watermarkOnPositionChanged = nil :: ((position: UDim2) -> ())?,
	_keybindHeader = nil :: Frame?,
	_keybindHeaderRule = nil :: Frame?,
	_keybindHeaderTitle = nil :: TextLabel?,
	_keybindBody = nil :: Frame?,
	_emptyLabel = nil :: TextLabel?,
	_keybindDraggable = true,
	_keybindLowercase = true,
	_keybindRawTitle = "keybinds",
	_keybindShowMode = true,
	_keybindAutoWidth = true,
	_keybindBaseWidth = KEYBIND_LAYOUT.DefaultWidth,
	_keybindMaxWidth = nil :: number?,
	_keybindPanelWidth = KEYBIND_LAYOUT.DefaultWidth,
	_keybindNameTruncate = Enum.TextTruncate.None :: Enum.TextTruncate,
	_keybindAccentColor = nil :: Color3?,
	_keybindTextSize = nil :: number?,
	_keybindFontRole = nil :: Types.FontRole?,
	_keybindKeycapTextSize = nil :: number?,
	_keybindModeTextSize = nil :: number?,
	_keybindKeycapFontRole = nil :: Types.FontRole?,
	_keybindModeFontRole = nil :: Types.FontRole?,
	_keybindHeaderAlignment = Enum.TextXAlignment.Left :: Enum.TextXAlignment,
	_keybindOnPositionChanged = nil :: ((position: UDim2) -> ())?,
	_listedCount = 0,
	_activeCount = 0,
	_nextKeybindOrder = 0,
	_modeColumnWidth = 0,
	_keycapColumnWidth = 0,
	_cachedPrimaryFont = nil :: Font?,
	_cachedPrimaryMediumFont = nil :: Font?,
	_cachedPrimaryBoldFont = nil :: Font?,
	_cachedMonoFont = nil :: Font?,
	_textWidthCache = {} :: { [string]: number },
	_pendingWidthKeys = {} :: { [string]: boolean },
	_widthEpoch = 0,
}

local function syncWatermarkPadding()
	if not Hud._watermarkPadding then
		return
	end
	if Hud._watermarkIcon and Hud._watermarkIcon.Visible then
		Hud._watermarkPadding.PaddingLeft = UDim.new(0, 26)
	elseif Hud._watermarkDot and Hud._watermarkDot.Visible then
		Hud._watermarkPadding.PaddingLeft = UDim.new(0, 19)
	else
		Hud._watermarkPadding.PaddingLeft = UDim.new(0, 10)
	end
end

local function resolveTextXAlignment(explicitAlignment: Enum.TextXAlignment?, centerFlag: boolean?): Enum.TextXAlignment?
	if explicitAlignment ~= nil then
		if
			explicitAlignment == Enum.TextXAlignment.Left
			or explicitAlignment == Enum.TextXAlignment.Center
			or explicitAlignment == Enum.TextXAlignment.Right
		then
			return explicitAlignment
		end
		return nil
	end
	if centerFlag ~= nil then
		return if centerFlag == true then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
	end
	return nil
end

function Hud.applyWatermarkStyle()
	local watermarkOuter = Registry.watermarkFrame
	local watermarkInner = Hud._watermarkSpecular
	local watermarkLabel = Hud._watermarkLabel
	if not watermarkOuter or not watermarkInner or not watermarkLabel then
		return
	end

	local watermarkHeight = Common.computeLineHeight(watermarkLabel.TextSize, 9, 20)
	local fixedWidth = Hud._watermarkWidth
	if fixedWidth ~= nil then
		watermarkOuter.AutomaticSize = Enum.AutomaticSize.None
		watermarkOuter.Size = UDim2.fromOffset(fixedWidth, watermarkHeight)
		watermarkInner.AutomaticSize = Enum.AutomaticSize.None
		watermarkInner.Size = UDim2.fromScale(1, 1)
		watermarkLabel.AutomaticSize = Enum.AutomaticSize.None
		watermarkLabel.Size = UDim2.fromScale(1, 1)
		watermarkLabel.TextTruncate = Enum.TextTruncate.AtEnd
	else
		watermarkOuter.AutomaticSize = Enum.AutomaticSize.X
		watermarkOuter.Size = UDim2.fromOffset(0, watermarkHeight)
		watermarkInner.AutomaticSize = Enum.AutomaticSize.X
		watermarkInner.Size = UDim2.new(0, 0, 1, 0)
		watermarkLabel.AutomaticSize = Enum.AutomaticSize.X
		watermarkLabel.Size = UDim2.new(0, 0, 1, 0)
		watermarkLabel.TextTruncate = Enum.TextTruncate.None
	end
	watermarkLabel.TextXAlignment = Hud._watermarkTextAlignment
	syncWatermarkPadding()
end

local function syncEmptyLabelHeight()
	if Hud._emptyLabel then
		local emptyHeight = Common.computeLineHeight(Hud._emptyLabel.TextSize, 4, 15)
		if Hud._emptyLabel.Size.Y.Offset ~= emptyHeight then
			Hud._emptyLabel.Size = UDim2.new(1, 0, 0, emptyHeight)
		end
	end
end

local function applyOptionalColor(instance: Instance, propertyName: string, customColor: Color3?, defaultToken: string)
	if customColor ~= nil then
		Theme.unbindProperty(instance, propertyName)
		;(instance :: any)[propertyName] = customColor
	else
		Theme.register(instance, { [propertyName] = defaultToken })
	end
end

local function formatKeybindTitle(rawTitle: string): string
	return if Hud._keybindLowercase then string.lower(rawTitle) else rawTitle
end

local function refreshKeybindHeaderTitle()
	if not Hud._keybindHeaderTitle then
		return
	end
	Hud._keybindHeaderTitle.Text = formatKeybindTitle(Hud._keybindRawTitle)
end

local syncKeybindColumnWidths: (forceRefresh: boolean?, skipClamp: boolean?) -> ()

local function computeRightMetaWidth(showMode: boolean, keycapWidth: number, modeWidth: number): number
	local activeModeWidth = if showMode then modeWidth else 0
	local columnGap = if showMode and activeModeWidth > 0 and keycapWidth > 0 then KEYBIND_LAYOUT.MetaGap else 0
	return keycapWidth + columnGap + activeModeWidth
end

local function computeReservedRight(rightMetaWidth: number): number
	return math.max(
		KEYBIND_LAYOUT.MinReservedRight,
		rightMetaWidth + KEYBIND_LAYOUT.MetaGap + KEYBIND_LAYOUT.RightMetaInset
	)
end

local function syncCachedFonts()
	local fonts = Theme.Fonts
	if
		Hud._cachedPrimaryFont == fonts.Primary
		and Hud._cachedPrimaryMediumFont == fonts.PrimaryMedium
		and Hud._cachedPrimaryBoldFont == fonts.PrimaryBold
		and Hud._cachedMonoFont == fonts.Mono
	then
		return
	end
	Hud._cachedPrimaryFont = fonts.Primary
	Hud._cachedPrimaryMediumFont = fonts.PrimaryMedium
	Hud._cachedPrimaryBoldFont = fonts.PrimaryBold
	Hud._cachedMonoFont = fonts.Mono
	Hud._widthEpoch += 1
	table.clear(Hud._textWidthCache)
	table.clear(Hud._pendingWidthKeys)
end

local function clampHudFrame(frame: Frame, position: UDim2, renderedSize: Vector2?): UDim2
	return Common.clampFramePosition(
		frame,
		position,
		renderedSize,
		Common.getViewportSize(Registry.screenGui or frame),
		HUD_VIEWPORT_MARGIN
	)
end

local function getWatermarkRenderedSize(watermarkFrame: Frame): Vector2?
	if Hud._watermarkWidth == nil then
		return nil
	end
	return Vector2.new(Hud._watermarkWidth, watermarkFrame.AbsoluteSize.Y)
end

local function clampKeybindToViewport(panelWidth: number)
	local keybindFrame = Registry.keybindFrame
	if keybindFrame == nil then
		return
	end
	local renderedSize = Vector2.new(panelWidth, keybindFrame.AbsoluteSize.Y)
	keybindFrame.Position = clampHudFrame(keybindFrame, keybindFrame.Position, renderedSize)
end

local function normalizeKeybindWidth(rawWidth: number): number?
	return if rawWidth > 0 then math.max(KEYBIND_LAYOUT.MinWidth, math.round(rawWidth)) else nil
end

local function measureLabelWidth(label: TextLabel, text: string, fontRole: string): number
	if text == "" then
		return 0
	end

	local fontFace = label.FontFace
	local textSize = label.TextSize
	local cacheKey = fontRole .. "\0" .. tostring(textSize) .. "\0" .. text
	local cached = Hud._textWidthCache[cacheKey]
	if cached ~= nil then
		return cached
	end

	if not Hud._pendingWidthKeys[cacheKey] then
		Hud._pendingWidthKeys[cacheKey] = true
		local measureEpoch = Hud._widthEpoch
		task.spawn(function()
			local measured = Services.measureTextWidth(text, fontFace, textSize)
			-- Check epoch before clearing in-flight state so obsolete requests never clear newer epoch entries.
			if measureEpoch ~= Hud._widthEpoch then
				return
			end
			Hud._pendingWidthKeys[cacheKey] = nil
			if measured == nil then
				return
			end
			Hud._textWidthCache[cacheKey] = math.ceil(measured)
			syncKeybindColumnWidths(false)
		end)
	end

	return math.ceil(#text * (textSize * KEYBIND_LAYOUT.ApproxCharWidthRatio))
end

local function applyRowStyle(entry: any)
	local showMode = Hud._keybindShowMode
	local rowTextSize = math.max(
		entry.nameLabel.TextSize,
		entry.keycapLabel.TextSize,
		entry.modeLabel.TextSize
	)
	local rowHeight = Common.computeLineHeight(rowTextSize, 6, 18)

	local modeWidth = if showMode then Hud._modeColumnWidth else 0
	local keycapWidth = Hud._keycapColumnWidth
	local rightMetaWidth = computeRightMetaWidth(showMode, keycapWidth, modeWidth)
	local reservedRight = computeReservedRight(rightMetaWidth)

	entry.row.Size = UDim2.new(1, 0, 0, rowHeight)
	entry.row.BackgroundTransparency = 1
	entry.rightMeta.Size = UDim2.fromOffset(rightMetaWidth, math.max(16, rowHeight - 2))

	local keycapHeight = Common.computeLineHeight(entry.keycapLabel.TextSize, 4, 14)
	entry.keycapLabel.Position = UDim2.new(
		1,
		if showMode and modeWidth > 0 then -(modeWidth + KEYBIND_LAYOUT.MetaGap) else 0,
		0.5,
		0
	)
	entry.keycapLabel.Size = UDim2.fromOffset(keycapWidth, keycapHeight)

	local modeHeight = Common.computeLineHeight(entry.modeLabel.TextSize, 4, 14)
	entry.modeLabel.Position = UDim2.new(1, 0, 0.5, 0)
	entry.modeLabel.Size = UDim2.fromOffset(modeWidth, modeHeight)
	entry.modeLabel.Visible = showMode

	entry.nameLabel.Position = UDim2.fromOffset(0, 0)
	entry.nameLabel.Size = UDim2.new(1, -reservedRight, 1, 0)
	entry.nameLabel.TextTruncate = Hud._keybindNameTruncate
end

local function refreshAllRowStyles()
	for _, entry in Registry.keybindHudEntries do
		applyRowStyle(entry)
	end
end

syncKeybindColumnWidths = function(forceRefresh: boolean?, skipClamp: boolean?)
	syncCachedFonts()

	local showMode = Hud._keybindShowMode
	local nameFontRole = Hud._keybindFontRole or "Primary"
	local keycapFontRole = Hud._keybindKeycapFontRole or "Mono"
	local modeFontRole = Hud._keybindModeFontRole or "Mono"

	local maxNameWidth = 0
	local maxKeycapWidth = 0
	local maxModeWidth = 0
	for _, entry in Registry.keybindHudEntries do
		if not entry.listed then
			continue
		end
		if Hud._keybindAutoWidth then
			local nameWidth = measureLabelWidth(entry.nameLabel, entry.nameLabel.Text, nameFontRole)
			if nameWidth > maxNameWidth then
				maxNameWidth = nameWidth
			end
		end
		local keycapWidth = measureLabelWidth(entry.keycapLabel, "[" .. entry.lastKeyName .. "]", keycapFontRole)
		if keycapWidth > maxKeycapWidth then
			maxKeycapWidth = keycapWidth
		end
		if showMode then
			local modeWidth = measureLabelWidth(entry.modeLabel, entry.lastModeName, modeFontRole)
			if modeWidth > maxModeWidth then
				maxModeWidth = modeWidth
			end
		end
	end

	local panelWidth = Hud._keybindBaseWidth
	local nameTruncate = Enum.TextTruncate.AtEnd
	local headerTruncate = Enum.TextTruncate.AtEnd
	local emptyTruncate = Enum.TextTruncate.AtEnd

	if Hud._keybindAutoWidth then
		local rightMetaWidth = computeRightMetaWidth(showMode, maxKeycapWidth, maxModeWidth)
		local reservedRight = computeReservedRight(rightMetaWidth)
		local headerWidth = if Hud._keybindHeaderTitle
			then measureLabelWidth(Hud._keybindHeaderTitle, Hud._keybindHeaderTitle.Text, "Mono")
			else 0
		local requiredHeaderWidth = KEYBIND_LAYOUT.HorizontalPadding + headerWidth
		local requiredRowWidth = if Hud._listedCount > 0
			then (KEYBIND_LAYOUT.HorizontalPadding + maxNameWidth + reservedRight)
			else 0
		local requiredEmptyWidth = if Hud._listedCount <= 0 and Hud._emptyLabel
			then (KEYBIND_LAYOUT.HorizontalPadding + measureLabelWidth(Hud._emptyLabel, Hud._emptyLabel.Text, Hud._keybindFontRole or "Mono"))
			else 0
		local requiredBodyWidth = if Hud._listedCount > 0 then requiredRowWidth else requiredEmptyWidth
		local rawRequiredWidth = math.max(Hud._keybindBaseWidth, requiredHeaderWidth, requiredBodyWidth)
		panelWidth = if Hud._keybindMaxWidth ~= nil
			then math.min(rawRequiredWidth, Hud._keybindMaxWidth)
			else rawRequiredWidth

		nameTruncate = if requiredRowWidth > panelWidth then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None
		headerTruncate = if requiredHeaderWidth > panelWidth then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None
		emptyTruncate = if requiredEmptyWidth > panelWidth then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None
	end

	local widthChanged = panelWidth ~= Hud._keybindPanelWidth
	if widthChanged or forceRefresh then
		Hud._keybindPanelWidth = panelWidth
		if Registry.keybindFrame then
			Registry.keybindFrame.Size = UDim2.fromOffset(panelWidth, 0)
			if widthChanged and not skipClamp then
				clampKeybindToViewport(panelWidth)
			end
		end
	end
	if Hud._keybindHeaderTitle and Hud._keybindHeaderTitle.TextTruncate ~= headerTruncate then
		Hud._keybindHeaderTitle.TextTruncate = headerTruncate
	end
	if Hud._emptyLabel and Hud._emptyLabel.TextTruncate ~= emptyTruncate then
		Hud._emptyLabel.TextTruncate = emptyTruncate
	end

	if
		forceRefresh
		or maxModeWidth ~= Hud._modeColumnWidth
		or maxKeycapWidth ~= Hud._keycapColumnWidth
		or nameTruncate ~= Hud._keybindNameTruncate
	then
		Hud._modeColumnWidth = maxModeWidth
		Hud._keycapColumnWidth = maxKeycapWidth
		Hud._keybindNameTruncate = nameTruncate
		refreshAllRowStyles()
	end
end

local function applyRowActiveColors(entry: any)
	local isActive = entry.active == true
	local customColor = Hud._keybindAccentColor
	if isActive then
		applyOptionalColor(entry.nameLabel, "TextColor3", customColor, "AccentPrimary")
		applyOptionalColor(entry.keycapLabel, "TextColor3", customColor, "AccentPrimary")
		Theme.register(entry.modeLabel, { TextColor3 = "TextSecondary" })
	else
		Theme.register(entry.nameLabel, { TextColor3 = "TextMuted" })
		Theme.register(entry.keycapLabel, { TextColor3 = "TextMuted" })
		Theme.register(entry.modeLabel, { TextColor3 = "TextMuted" })
	end
end

local function applyKeybindAccentColor()
	local customColor = Hud._keybindAccentColor
	if Hud._keybindHeaderRule then
		applyOptionalColor(Hud._keybindHeaderRule, "BackgroundColor3", customColor, "AccentPrimary")
	end
	for _, entry in Registry.keybindHudEntries do
		applyRowActiveColors(entry)
	end
end

function Hud.applyKeybindHeaderLayout()
	if not Registry.keybindFrame then
		return
	end

	local ruleThickness = Common.HEADER_RULE_THICKNESS
	local titleSize = if Hud._keybindHeaderTitle then Hud._keybindHeaderTitle.TextSize else 10
	local headerHeight = Common.computeLineHeight(titleSize, 10, 20)
	if Hud._keybindHeader then
		Hud._keybindHeader.Size = UDim2.new(1, 0, 0, headerHeight)
	end
	if Hud._keybindHeaderTitle then
		Hud._keybindHeaderTitle.TextXAlignment = Hud._keybindHeaderAlignment
		Hud._keybindHeaderTitle.Position = UDim2.fromOffset(8, ruleThickness)
		Hud._keybindHeaderTitle.Size = UDim2.new(1, -KEYBIND_LAYOUT.HorizontalPadding, 0, headerHeight - (ruleThickness + 1))
	end
	if Hud._keybindBody then
		Hud._keybindBody.Position = UDim2.fromOffset(0, headerHeight + 1)
	end

	refreshKeybindHeaderTitle()
end

function Hud.syncKeybindVisibility()
	local keybindOuter = Registry.keybindFrame
	if not keybindOuter then
		return
	end
	local shouldShow = Registry.keybindListEnabled
	if shouldShow and Registry.keybindAutoHideEmpty then
		local menuOpen = Registry.mainWindow ~= nil and Registry.mainWindow.IsOpen == true
		shouldShow = (Hud._activeCount > 0) or menuOpen
	end
	keybindOuter.Visible = shouldShow
end

function Hud.reset()
	Hud._watermarkLabel = nil
	Hud._watermarkSpecular = nil
	Hud._watermarkDot = nil
	Hud._watermarkIcon = nil
	Hud._watermarkPadding = nil
	Hud._watermarkDraggable = true
	Hud._watermarkLowercase = Registry.lowercaseText
	Hud._watermarkRawText = "devoid"
	Hud._watermarkWidth = nil
	Hud._watermarkTextAlignment = Enum.TextXAlignment.Left
	Hud._watermarkOnPositionChanged = nil
	Hud._keybindHeader = nil
	Hud._keybindHeaderRule = nil
	Hud._keybindHeaderTitle = nil
	Hud._keybindBody = nil
	Hud._emptyLabel = nil
	Hud._keybindDraggable = true
	Hud._keybindLowercase = Registry.lowercaseText
	Hud._keybindRawTitle = "keybinds"
	Hud._keybindShowMode = true
	Hud._keybindAutoWidth = true
	Hud._keybindBaseWidth = KEYBIND_LAYOUT.DefaultWidth
	Hud._keybindMaxWidth = nil
	Hud._keybindPanelWidth = KEYBIND_LAYOUT.DefaultWidth
	Hud._keybindNameTruncate = Enum.TextTruncate.None
	Hud._keybindAccentColor = nil
	Hud._keybindTextSize = nil
	Hud._keybindFontRole = nil
	Hud._keybindKeycapTextSize = nil
	Hud._keybindModeTextSize = nil
	Hud._keybindKeycapFontRole = nil
	Hud._keybindModeFontRole = nil
	Hud._keybindHeaderAlignment = Enum.TextXAlignment.Left
	Hud._keybindOnPositionChanged = nil
	Hud._listedCount = 0
	Hud._activeCount = 0
	Hud._nextKeybindOrder = 0
	Hud._modeColumnWidth = 0
	Hud._keycapColumnWidth = 0
	Hud._cachedPrimaryFont = Theme.Fonts.Primary
	Hud._cachedPrimaryMediumFont = Theme.Fonts.PrimaryMedium
	Hud._cachedPrimaryBoldFont = Theme.Fonts.PrimaryBold
	Hud._cachedMonoFont = Theme.Fonts.Mono
	Hud._widthEpoch += 1
	table.clear(Hud._textWidthCache)
	table.clear(Hud._pendingWidthKeys)
end

function Hud.init(hudLayer: Frame)
	Hud.reset()

	-- Watermark: passive ambient strip (BgSidebar + 11px Mono TextSecondary) distinct from active KeybindList panel.
	local watermarkOuter, watermarkInner, watermarkOuterStroke = Common.createSurfaceBox(
		hudLayer,
		UDim2.fromOffset(0, 20),
		UDim2.fromOffset(12, 62),
		"BgSidebar",
		Registry.zLayers.Hud
	)
	watermarkOuter.Name = "Watermark"
	watermarkOuter.AutomaticSize = Enum.AutomaticSize.X
	watermarkOuter.Visible = false
	watermarkInner.Name = "WatermarkInner"
	watermarkInner.Size = UDim2.new(0, 0, 1, 0)
	watermarkInner.AutomaticSize = Enum.AutomaticSize.X
	watermarkInner.ClipsDescendants = true
	Theme.register(watermarkInner, { BorderColor3 = "AccentPrimary" })
	Common.addHudDepth(watermarkInner)

	local watermarkDot = Theme.create("Frame", {
		Name = "WatermarkDot",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0),
		Size = UDim2.fromOffset(5, 5),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = watermarkInner,
	}, {
		BackgroundColor3 = "AccentPrimary",
	}) :: Frame
	Common.addCorner(watermarkDot, 3)

	local watermarkIcon = Theme.create("ImageLabel", {
		Name = "WatermarkIcon",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0),
		Size = UDim2.fromOffset(13, 13),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Image = "",
		Visible = false,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = watermarkInner,
	}, {
		ImageColor3 = "AccentPrimary",
	}) :: ImageLabel

	local watermarkLabel = Theme.create("TextLabel", {
		Name = "WatermarkLabel",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "devoid",
		TextSize = 11,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = watermarkInner,
	}, {
		TextColor3 = "TextSecondary",
	}) :: TextLabel
	Common.applyTextStroke(watermarkLabel)
	Theme.registerFont(watermarkLabel, "Mono")
	local watermarkPadding = Common.addPadding(watermarkLabel, 0, 10, 0, 10)

	Common.bindHoverHighlight(watermarkOuter, watermarkOuterStroke, "AccentPrimary")
	Common.makeDraggable(watermarkOuter, watermarkOuter, function()
		return Hud._watermarkDraggable
	end, nil, nil, function(position: UDim2)
		if Hud._watermarkOnPositionChanged ~= nil then
			Hud._watermarkOnPositionChanged(position)
		end
	end)

	-- KeybindList: borderless inner frame with explicit 3-sided BorderStrong edges starting at Y = 2
	-- so BorderMode.Inset never clips or covers the top 2px HeaderRule.
	local keybindOuter = Theme.create("Frame", {
		Name = "KeybindList",
		Position = UDim2.new(0, 12, 0.40, 0),
		Size = UDim2.fromOffset(KEYBIND_LAYOUT.DefaultWidth, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = Registry.zLayers.Hud,
		Parent = hudLayer,
	}) :: Frame

	local keybindOuterStroke = Theme.create("UIStroke", {
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = keybindOuter,
	}, {
		Color = "BorderOuter",
	}) :: UIStroke

	local keybindInner = Theme.create("Frame", {
		Name = "KeybindInner",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = Registry.zLayers.Hud + 1,
		Parent = keybindOuter,
	}, {
		BackgroundColor3 = "BgSurface",
	}) :: Frame
	Theme.registerSurface(keybindInner, { BackgroundTransparency = "SurfaceTransparency" })

	local ruleThickness = Common.HEADER_RULE_THICKNESS
	Common.addInnerBorders(keybindInner, ruleThickness, 0, Registry.zLayers.Hud + 4)

	local keybindHeader = Theme.create("Frame", {
		Name = "Header",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = keybindInner,
	}, {
		BackgroundColor3 = "BgCanvas",
	}) :: Frame
	Theme.registerSurface(keybindHeader, { BackgroundTransparency = "SurfaceTransparency" })

	local keybindHeaderRule = Common.addAccentRule(
		keybindHeader,
		"HeaderRule",
		UDim2.fromOffset(0, 0),
		UDim2.new(1, 0, 0, ruleThickness),
		Registry.zLayers.Hud + 3
	)

	local keybindHeaderTitle = Theme.create("TextLabel", {
		Name = "HeaderTitle",
		BackgroundTransparency = 1,
		Text = "keybinds",
		TextSize = 10,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.None,
		ZIndex = Registry.zLayers.Hud + 3,
		Parent = keybindHeader,
	}, {
		TextColor3 = "TextSecondary",
	}) :: TextLabel
	Common.applyTextStroke(keybindHeaderTitle)
	Theme.registerFont(keybindHeaderTitle, "Mono")

	Theme.create("Frame", {
		Name = "HeaderDivider",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Hud + 3,
		Parent = keybindHeader,
	}, {
		BackgroundColor3 = "BorderSubtle",
	})

	local keybindBody = Theme.create("Frame", {
		Name = "Body",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Hud + 1,
		Parent = keybindInner,
	}) :: Frame
	Common.addPadding(keybindBody, 5, 8, 6, 8)
	Common.addListLayout(keybindBody, 3)

	local emptyLabel = Theme.create("TextLabel", {
		Name = "EmptyState",
		LayoutOrder = 0,
		Size = UDim2.new(1, 0, 0, 15),
		BackgroundTransparency = 1,
		Text = "none",
		TextSize = 11,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.None,
		Visible = true,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = keybindBody,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Common.applyTextStroke(emptyLabel)
	Theme.registerFont(emptyLabel, "Mono")

	Common.bindHoverHighlight(keybindHeader, keybindOuterStroke, "AccentPrimary")
	Common.makeDraggable(keybindHeader, keybindOuter, function()
		return Hud._keybindDraggable
	end, nil, nil, function(position: UDim2)
		if Hud._keybindOnPositionChanged ~= nil then
			Hud._keybindOnPositionChanged(position)
		end
	end)

	Registry.watermarkFrame = watermarkOuter
	Registry.keybindFrame = keybindOuter
	Hud._watermarkLabel = watermarkLabel
	Hud._watermarkSpecular = watermarkInner
	Hud._watermarkDot = watermarkDot
	Hud._watermarkIcon = watermarkIcon
	Hud._watermarkPadding = watermarkPadding
	Hud._keybindHeader = keybindHeader
	Hud._keybindHeaderRule = keybindHeaderRule
	Hud._keybindHeaderTitle = keybindHeaderTitle
	Hud._keybindBody = keybindBody
	Hud._emptyLabel = emptyLabel

	local function syncHudLayout()
		Hud.applyWatermarkStyle()
		syncEmptyLabelHeight()
		Hud.applyKeybindHeaderLayout()
		syncKeybindColumnWidths(true)
	end

	syncHudLayout()
	Theme.registerTextLayoutCallback(Hud, syncHudLayout)
end

function Hud.setWatermark(text: string)
	Hud._watermarkRawText = text
	if Hud._watermarkLabel then
		Hud._watermarkLabel.Text = if Hud._watermarkLowercase then string.lower(text) else text
	end
end

function Hud.configureWatermark(config: Types.WatermarkConfig)
	local styleChanged = false

	if config.Lowercase ~= nil then
		Hud._watermarkLowercase = config.Lowercase == true
		Hud.setWatermark(Hud._watermarkRawText)
	end
	if config.Text ~= nil then
		Hud.setWatermark(config.Text)
	end
	if config.Draggable ~= nil then
		Hud._watermarkDraggable = config.Draggable == true
	end
	if config.OnPositionChanged ~= nil then
		Hud._watermarkOnPositionChanged = config.OnPositionChanged
	end
	if type(config.Width) == "number" and config.Width == config.Width then
		local nextWidth: number? = if config.Width > 0 then math.max(80, math.round(config.Width)) else nil
		if Hud._watermarkWidth ~= nextWidth then
			Hud._watermarkWidth = nextWidth
			styleChanged = true
		end
	end
	if Hud._watermarkSpecular then
		if config.ShowTopLine ~= nil then
			Theme.register(Hud._watermarkSpecular, {
				BorderColor3 = if config.ShowTopLine == true then "AccentPrimary" else "BorderStrong",
			})
		end
		if config.AccentColor ~= nil then
			applyOptionalColor(Hud._watermarkSpecular, "BorderColor3", config.AccentColor, "AccentPrimary")
		end
	end
	if Hud._watermarkDot then
		if config.ShowDot ~= nil then
			Hud._watermarkDot.Visible = config.ShowDot == true
		end
		if config.DotColor ~= nil then
			applyOptionalColor(Hud._watermarkDot, "BackgroundColor3", config.DotColor, "AccentPrimary")
		end
	end
	if Hud._watermarkIcon then
		if config.IconColor ~= nil then
			applyOptionalColor(Hud._watermarkIcon, "ImageColor3", config.IconColor, "AccentPrimary")
		end
		if config.Icon ~= nil then
			if config.Icon == "" then
				Hud._watermarkIcon.Image = ""
				Hud._watermarkIcon.Visible = false
			else
				if Hud._watermarkDot then
					Hud._watermarkDot.Visible = false
				end
				Icons.resolveAsync(config.Icon, function(assetId: string)
					if Hud._watermarkIcon and Hud._watermarkIcon.Parent ~= nil then
						Hud._watermarkIcon.Image = assetId
						Hud._watermarkIcon.Visible = true
						syncWatermarkPadding()
					end
				end, Hud._watermarkIcon)
			end
		end
	end
	if Hud._watermarkLabel then
		if config.FontRole ~= nil then
			Theme.registerFont(Hud._watermarkLabel, config.FontRole)
		end
		if config.TextSize ~= nil and Theme.setInstanceTextSize(Hud._watermarkLabel, config.TextSize, true) then
			styleChanged = true
		end
	end
	if config.TextAlignment ~= nil or config.CenterText ~= nil then
		local nextAlignment = resolveTextXAlignment(config.TextAlignment, config.CenterText)
		if nextAlignment ~= nil and nextAlignment ~= Hud._watermarkTextAlignment then
			Hud._watermarkTextAlignment = nextAlignment
			styleChanged = true
		end
	end
	if styleChanged then
		Hud.applyWatermarkStyle()
	else
		syncWatermarkPadding()
	end
	-- Apply Position after style/width updates so clamping uses the final fixed width instead of stale dimensions.
	if config.Position ~= nil and Registry.watermarkFrame then
		local watermarkFrame = Registry.watermarkFrame
		watermarkFrame.Position = clampHudFrame(watermarkFrame, config.Position, getWatermarkRenderedSize(watermarkFrame))
	end
end

function Hud.setWatermarkVisibility(visible: boolean)
	local isVisible = visible == true
	if Registry.watermarkFrame then
		Registry.watermarkFrame.Visible = isVisible
	end
	Overlay.syncToastOffset(isVisible)
end

function Hud.setKeybindListVisibility(visible: boolean)
	Registry.keybindListEnabled = visible == true
	Hud.syncKeybindVisibility()
end

function Hud.setKeybindAutoHide(enabled: boolean)
	Registry.keybindAutoHideEmpty = enabled == true
	Hud.syncKeybindVisibility()
end

local function applyEntryTypography(entry: any)
	if Hud._keybindFontRole ~= nil then
		Theme.registerFont(entry.nameLabel, Hud._keybindFontRole)
	end
	if Hud._keybindTextSize ~= nil then
		Theme.setInstanceTextSize(entry.nameLabel, Hud._keybindTextSize, true)
	end
	if Hud._keybindKeycapFontRole ~= nil then
		Theme.registerFont(entry.keycapLabel, Hud._keybindKeycapFontRole)
	end
	if Hud._keybindModeFontRole ~= nil then
		Theme.registerFont(entry.modeLabel, Hud._keybindModeFontRole)
	end
	if Hud._keybindKeycapTextSize ~= nil then
		Theme.setInstanceTextSize(entry.keycapLabel, Hud._keybindKeycapTextSize, true)
	end
	if Hud._keybindModeTextSize ~= nil then
		Theme.setInstanceTextSize(entry.modeLabel, Hud._keybindModeTextSize, true)
	end
end

function Hud.configureKeybindList(config: Types.KeybindListConfig)
	local styleChanged = false
	local rowsChanged = false

	if config.Lowercase ~= nil then
		Hud._keybindLowercase = config.Lowercase == true
		rowsChanged = true
	end
	if config.Title ~= nil then
		Hud._keybindRawTitle = config.Title
		rowsChanged = true
	end
	if config.Draggable ~= nil then
		Hud._keybindDraggable = config.Draggable == true
	end
	if config.OnPositionChanged ~= nil then
		Hud._keybindOnPositionChanged = config.OnPositionChanged
	end
	if type(config.Width) == "number" and config.Width == config.Width then
		local nextBaseWidth = normalizeKeybindWidth(config.Width) or KEYBIND_LAYOUT.DefaultWidth
		if nextBaseWidth ~= Hud._keybindBaseWidth then
			Hud._keybindBaseWidth = nextBaseWidth
			rowsChanged = true
		end
	end
	if config.AutoWidth ~= nil then
		local nextAutoWidth = config.AutoWidth == true
		if nextAutoWidth ~= Hud._keybindAutoWidth then
			Hud._keybindAutoWidth = nextAutoWidth
			rowsChanged = true
		end
	end
	if type(config.MaxWidth) == "number" and config.MaxWidth == config.MaxWidth then
		local nextMaxWidth = normalizeKeybindWidth(config.MaxWidth)
		if nextMaxWidth ~= Hud._keybindMaxWidth then
			Hud._keybindMaxWidth = nextMaxWidth
			rowsChanged = true
		end
	end
	if config.ShowMode ~= nil then
		local nextShowMode = config.ShowMode == true
		if nextShowMode ~= Hud._keybindShowMode then
			Hud._keybindShowMode = nextShowMode
			rowsChanged = true
		end
	end
	if config.AccentColor ~= nil then
		Hud._keybindAccentColor = config.AccentColor
		applyKeybindAccentColor()
	end
	local entryTypographyDirty = false
	if config.FontRole ~= nil then
		Hud._keybindFontRole = config.FontRole
		if Hud._emptyLabel then
			Theme.registerFont(Hud._emptyLabel, config.FontRole)
		end
		entryTypographyDirty = true
		rowsChanged = true
	end
	if type(config.TextSize) == "number" and config.TextSize == config.TextSize then
		Hud._keybindTextSize = config.TextSize
		if Hud._emptyLabel then
			Theme.setInstanceTextSize(Hud._emptyLabel, config.TextSize, true)
			syncEmptyLabelHeight()
		end
		entryTypographyDirty = true
		rowsChanged = true
	end
	if config.KeycapFontRole ~= nil then
		Hud._keybindKeycapFontRole = config.KeycapFontRole
		entryTypographyDirty = true
		rowsChanged = true
	end
	if config.ModeFontRole ~= nil then
		Hud._keybindModeFontRole = config.ModeFontRole
		entryTypographyDirty = true
		rowsChanged = true
	end
	if type(config.KeycapTextSize) == "number" and config.KeycapTextSize == config.KeycapTextSize then
		Hud._keybindKeycapTextSize = config.KeycapTextSize
		entryTypographyDirty = true
		rowsChanged = true
	end
	if type(config.ModeTextSize) == "number" and config.ModeTextSize == config.ModeTextSize then
		Hud._keybindModeTextSize = config.ModeTextSize
		entryTypographyDirty = true
		rowsChanged = true
	end
	if entryTypographyDirty then
		for _, entry in Registry.keybindHudEntries do
			applyEntryTypography(entry)
		end
	end
	if config.HeaderTextSize ~= nil then
		if Hud._keybindHeaderTitle and Theme.setInstanceTextSize(Hud._keybindHeaderTitle, config.HeaderTextSize, true) then
			styleChanged = true
			rowsChanged = true
		end
	end
	if config.HeaderAlignment ~= nil or config.CenterHeader ~= nil then
		local nextAlignment = resolveTextXAlignment(config.HeaderAlignment, config.CenterHeader)
		if nextAlignment ~= nil and nextAlignment ~= Hud._keybindHeaderAlignment then
			Hud._keybindHeaderAlignment = nextAlignment
			styleChanged = true
		end
	end
	if styleChanged then
		Hud.applyKeybindHeaderLayout()
	else
		refreshKeybindHeaderTitle()
	end
	if rowsChanged then
		syncKeybindColumnWidths(true, config.Position ~= nil)
	end
	-- Apply Position after width sync so clamping uses the updated panel width.
	if config.Position ~= nil and Registry.keybindFrame then
		local keybindFrame = Registry.keybindFrame
		local renderedSize = Vector2.new(Hud._keybindPanelWidth, keybindFrame.AbsoluteSize.Y)
		keybindFrame.Position = clampHudFrame(keybindFrame, config.Position, renderedSize)
	end
	if config.AutoHide ~= nil then
		Hud.setKeybindAutoHide(config.AutoHide)
	end
end

function Hud.updateKeybind(keyPicker: any)
	local entry = Registry.keybindHudEntries[keyPicker]
	if not entry then
		return
	end

	local isStateActive = keyPicker:GetState() == true
	local hasKey = keyPicker.Value ~= "" and keyPicker.Value ~= "None"
	local isListed = hasKey or keyPicker.Mode == "Always"
	local nextActive = isListed and isStateActive

	local signatureChanged = false
	if isListed then
		local displayName = Common.formatText(tostring(keyPicker.Text or keyPicker.Idx))
		local modeName = string.lower(tostring(keyPicker.Mode))
		local keyName = Common.formatKeyName(keyPicker.Value)
		local signature = displayName .. "\0" .. keyName .. "\0" .. modeName
		if entry.lastRenderSignature ~= signature then
			entry.lastRenderSignature = signature
			entry.lastKeyName = keyName
			entry.lastModeName = modeName
			entry.nameLabel.Text = displayName
			entry.keycapLabel.Text = "[" .. keyName .. "]"
			entry.modeLabel.Text = modeName
			signatureChanged = true
		end
	end

	local listedChanged = entry.listed ~= isListed
	if listedChanged then
		entry.listed = isListed
		entry.row.Visible = isListed
		Hud._listedCount += if isListed then 1 else -1
		if Hud._emptyLabel then
			Hud._emptyLabel.Visible = Hud._listedCount <= 0
		end
	end

	if listedChanged or signatureChanged then
		syncKeybindColumnWidths(false)
	end

	if entry.active ~= nextActive then
		entry.active = nextActive
		Hud._activeCount += if nextActive then 1 else -1
		applyRowActiveColors(entry)
		Hud.syncKeybindVisibility()
	end
end

function Hud.registerKeybind(keyPicker: any)
	if keyPicker.NoUI or not Hud._keybindBody then
		return
	end

	Hud._nextKeybindOrder += 1
	local rowFrame = Theme.create("Frame", {
		Name = "KeyRow_" .. tostring(keyPicker.Idx),
		LayoutOrder = Hud._nextKeybindOrder,
		Size = UDim2.new(1, 0, 0, 18),
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = Hud._keybindBody,
	}) :: Frame

	local nameLabel = Theme.create("TextLabel", {
		Name = "NameLabel",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, -104, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
		TextSize = 12,
		FontFace = Theme.Fonts.Primary,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Hud._keybindNameTruncate,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = rowFrame,
	}, {
		TextColor3 = "TextPrimary",
	}) :: TextLabel
	Common.applyTextStroke(nameLabel)

	local rightMeta = Theme.create("Frame", {
		Name = "RightMeta",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -1, 0.5, 0),
		Size = UDim2.fromOffset(0, 16),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = rowFrame,
	}) :: Frame

	local keycapLabel = Theme.create("TextLabel", {
		Name = "KeycapLabel",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(0, 14),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = "",
		TextSize = 10,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = rightMeta,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Common.applyTextStroke(keycapLabel)
	Theme.registerFont(keycapLabel, "Mono")

	local modeLabel = Theme.create("TextLabel", {
		Name = "ModeLabel",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(0, 14),
		BackgroundTransparency = 1,
		Text = "",
		TextSize = 10,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = rightMeta,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Common.applyTextStroke(modeLabel)
	Theme.registerFont(modeLabel, "Mono")

	local entry = {
		row = rowFrame,
		nameLabel = nameLabel,
		rightMeta = rightMeta,
		keycapLabel = keycapLabel,
		modeLabel = modeLabel,
		listed = false,
		active = false,
		lastRenderSignature = "",
		lastKeyName = "",
		lastModeName = "",
	}
	Registry.keybindHudEntries[keyPicker] = entry
	applyEntryTypography(entry)

	applyRowActiveColors(entry)
	applyRowStyle(entry)
	Hud.updateKeybind(keyPicker)
end

function Hud.clampToViewport()
	if Registry.watermarkFrame ~= nil then
		local watermarkFrame = Registry.watermarkFrame
		watermarkFrame.Position = clampHudFrame(watermarkFrame, watermarkFrame.Position, getWatermarkRenderedSize(watermarkFrame))
	end
	if Registry.keybindFrame ~= nil then
		clampKeybindToViewport(Hud._keybindPanelWidth)
	end
end

return Hud
