--!strict

local Services = require("../Core/Services")
local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Overlay = require("../Core/Overlay")
local Icons = require("../Core/Icons")
local Common = require("../Components/Common")
local Types = require("../Types")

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
	_keybindOuterStroke = nil :: UIStroke?,
	_keybindInner = nil :: Frame?,
	_ghostRail = nil :: Frame?,
	_tacticalHeader = nil :: Frame?,
	_keybindHeaderRule = nil :: Frame?,
	_tacticalHeaderTitle = nil :: TextLabel?,
	_ghostHeader = nil :: Frame?,
	_ghostHeaderLabel = nil :: TextLabel?,
	_keybindBody = nil :: Frame?,
	_emptyLabel = nil :: TextLabel?,
	_keybindDraggable = true,
	_keybindLowercase = true,
	_keybindRawTitle = "keybinds",
	_keybindShowTopLine = true,
	_keybindShowMode = true,
	_keybindAccentColor = nil :: Color3?,
	_keybindTextSize = nil :: number?,
	_keybindFontRole = nil :: Types.FontRole?,
	_keybindKeycapTextSize = nil :: number?,
	_keybindModeTextSize = nil :: number?,
	_keybindKeycapFontRole = nil :: Types.FontRole?,
	_keybindModeFontRole = nil :: Types.FontRole?,
	_keybindHeaderAlignment = Enum.TextXAlignment.Left :: Enum.TextXAlignment,
	_listedCount = 0,
	_activeCount = 0,
	_modeColumnWidth = 0,
	_keycapColumnWidth = 0,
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
	local formatted = formatKeybindTitle(Hud._keybindRawTitle)
	if Hud._ghostHeaderLabel then
		Hud._ghostHeaderLabel.Text = formatted
	end
	if not Hud._tacticalHeaderTitle then
		return
	end
	if Registry.keybindStyle == "Counter" and Hud._activeCount > 0 then
		Hud._tacticalHeaderTitle.Text = string.format("%s · %d", formatted, Hud._activeCount)
	else
		Hud._tacticalHeaderTitle.Text = formatted
	end
end

local function formatGhostBindText(keyName: string, modeName: string): string
	if Hud._keybindShowMode then
		return string.format("[%s] %s", keyName, modeName)
	end
	return "[" .. keyName .. "]"
end

local syncKeybindColumnWidths: (forceRefresh: boolean?) -> ()

local function resolveGhostBindTextSize(): number?
	if Hud._keybindKeycapTextSize ~= nil and Hud._keybindModeTextSize ~= nil then
		return math.max(Hud._keybindKeycapTextSize, Hud._keybindModeTextSize)
	end
	return Hud._keybindKeycapTextSize or Hud._keybindModeTextSize
end

local function measureMonoTokenWidth(label: TextLabel, text: string, fontRole: string?): number
	if text == "" then
		return 0
	end
	if label.TextBounds and label.TextBounds.X > 0 and label.Text == text then
		return math.ceil(label.TextBounds.X)
	end

	local fontFace = label.FontFace
	local textSize = label.TextSize
	local cacheKey = (fontRole or "Mono") .. "\0" .. tostring(textSize) .. "\0" .. text
	local cached = Hud._textWidthCache[cacheKey]
	if cached ~= nil then
		return cached
	end

	if not Hud._pendingWidthKeys[cacheKey] then
		Hud._pendingWidthKeys[cacheKey] = true
		local measureEpoch = Hud._widthEpoch
		task.spawn(function()
			local measured = Services.measureTextWidth(text, fontFace, textSize)
			Hud._pendingWidthKeys[cacheKey] = nil
			if measureEpoch ~= Hud._widthEpoch or measured == nil then
				return
			end
			Hud._textWidthCache[cacheKey] = math.ceil(measured)
			syncKeybindColumnWidths(false)
		end)
	end

	return math.ceil(#text * (textSize * 0.60))
end

local function applyRowStyle(entry: any)
	local isGhost = Registry.keybindStyle == "Ghost"
	local showMode = Hud._keybindShowMode
	local rowTextSize = math.max(
		entry.nameLabel.TextSize,
		entry.keycapLabel.TextSize,
		entry.modeLabel.TextSize,
		entry.ghostBindLabel.TextSize
	)
	local rowHeight = if isGhost
		then Common.computeLineHeight(rowTextSize, 3, 15)
		else Common.computeLineHeight(rowTextSize, 6, 18)

	local modeWidth = if showMode then Hud._modeColumnWidth else 0
	local keycapWidth = Hud._keycapColumnWidth
	local columnGap = if showMode and modeWidth > 0 and keycapWidth > 0 then 8 else 0
	local rightMetaWidth = keycapWidth + columnGap + modeWidth

	entry.row.Size = UDim2.new(1, 0, 0, rowHeight)
	entry.row.BackgroundTransparency = 1
	entry.rightMeta.Size = UDim2.fromOffset(rightMetaWidth, math.max(16, rowHeight - 2))
	entry.rightMeta.Visible = not isGhost

	local keycapHeight = Common.computeLineHeight(entry.keycapLabel.TextSize, 4, 14)
	entry.keycapLabel.Position = UDim2.new(1, if showMode and modeWidth > 0 then -(modeWidth + 8) else 0, 0.5, 0)
	entry.keycapLabel.Size = UDim2.fromOffset(keycapWidth, keycapHeight)

	local modeHeight = Common.computeLineHeight(entry.modeLabel.TextSize, 4, 14)
	entry.modeLabel.Position = UDim2.new(1, 0, 0.5, 0)
	entry.modeLabel.Size = UDim2.fromOffset(modeWidth, modeHeight)
	entry.modeLabel.Visible = (not isGhost) and showMode

	entry.ghostBindLabel.Visible = isGhost
	if entry.lastKeyName ~= "" then
		entry.ghostBindLabel.Text = formatGhostBindText(entry.lastKeyName, entry.lastModeName)
	end

	local ghostWidth = if showMode then 82 else 42
	if isGhost and (entry.ghostBindLabel.TextSize > 10 or Hud._keybindKeycapFontRole ~= nil) then
		local measuredGhost = measureMonoTokenWidth(entry.ghostBindLabel, entry.ghostBindLabel.Text, Hud._keybindKeycapFontRole)
		ghostWidth = math.max(ghostWidth, measuredGhost + 4)
	end
	entry.ghostBindLabel.Size = UDim2.new(0, ghostWidth, 1, 0)

	entry.nameLabel.Position = UDim2.fromOffset(0, 0)
	entry.nameLabel.Size = if isGhost
		then UDim2.new(1, -(ghostWidth + 4), 1, 0)
		else UDim2.new(1, -math.max(60, rightMetaWidth + 8), 1, 0)
end

local function refreshAllRowStyles()
	for _, entry in Registry.keybindHudEntries do
		applyRowStyle(entry)
	end
end

syncKeybindColumnWidths = function(forceRefresh: boolean?)
	if Hud._cachedMonoFont ~= Theme.Fonts.Mono then
		Hud._cachedMonoFont = Theme.Fonts.Mono
		Hud._widthEpoch += 1
		table.clear(Hud._textWidthCache)
		table.clear(Hud._pendingWidthKeys)
	end

	local showMode = Hud._keybindShowMode
	local maxKeycapWidth = 0
	local maxModeWidth = 0
	for _, entry in Registry.keybindHudEntries do
		if not entry.listed then
			continue
		end
		local keycapWidth = measureMonoTokenWidth(entry.keycapLabel, "[" .. entry.lastKeyName .. "]", Hud._keybindKeycapFontRole)
		if keycapWidth > maxKeycapWidth then
			maxKeycapWidth = keycapWidth
		end
		if showMode then
			local modeWidth = measureMonoTokenWidth(entry.modeLabel, entry.lastModeName, Hud._keybindModeFontRole)
			if modeWidth > maxModeWidth then
				maxModeWidth = modeWidth
			end
		end
	end

	if forceRefresh or maxModeWidth ~= Hud._modeColumnWidth or maxKeycapWidth ~= Hud._keycapColumnWidth then
		Hud._modeColumnWidth = maxModeWidth
		Hud._keycapColumnWidth = maxKeycapWidth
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
		applyOptionalColor(entry.ghostBindLabel, "TextColor3", customColor, "AccentHover")
	else
		Theme.register(entry.nameLabel, { TextColor3 = "TextMuted" })
		Theme.register(entry.keycapLabel, { TextColor3 = "TextMuted" })
		Theme.register(entry.modeLabel, { TextColor3 = "TextMuted" })
		Theme.register(entry.ghostBindLabel, { TextColor3 = "TextMuted" })
	end
end

local function applyKeybindAccentColor()
	local customColor = Hud._keybindAccentColor
	if Hud._keybindHeaderRule then
		applyOptionalColor(Hud._keybindHeaderRule, "BackgroundColor3", customColor, "AccentPrimary")
	end
	if Hud._ghostRail then
		applyOptionalColor(Hud._ghostRail, "BackgroundColor3", customColor, "AccentPrimary")
	end
	for _, entry in Registry.keybindHudEntries do
		applyRowActiveColors(entry)
	end
end

function Hud.applyKeybindStyle()
	local keybindOuter = Registry.keybindFrame
	local keybindInner = Hud._keybindInner
	if not keybindOuter or not keybindInner then
		return
	end

	local isGhost = Registry.keybindStyle == "Ghost"
	if Hud._keybindOuterStroke then
		Hud._keybindOuterStroke.Enabled = not isGhost
	end
	if isGhost then
		Theme.unbindSurface(keybindInner)
		keybindInner.BorderSizePixel = 0
		keybindInner.BackgroundTransparency = 0.28
		Theme.register(keybindInner, {
			BackgroundColor3 = "BgCanvas",
			BorderColor3 = "BorderStrong",
		})
	else
		keybindInner.BorderSizePixel = 1
		Theme.register(keybindInner, {
			BackgroundColor3 = "BgSurface",
			BorderColor3 = "BorderStrong",
		})
		Theme.registerSurface(keybindInner, { BackgroundTransparency = "SurfaceTransparency" })
	end

	if Hud._ghostRail then
		Hud._ghostRail.Visible = isGhost
	end
	local showTopLine = Hud._keybindShowTopLine
	local tacticalTitleSize = if Hud._tacticalHeaderTitle then Hud._tacticalHeaderTitle.TextSize else 10
	local tacticalHeaderHeight = Common.computeLineHeight(
		tacticalTitleSize,
		if showTopLine then 10 else 8,
		if showTopLine then 20 else 18
	)
	local ghostTitleSize = if Hud._ghostHeaderLabel then Hud._ghostHeaderLabel.TextSize else 9
	local ghostHeaderHeight = Common.computeLineHeight(ghostTitleSize, 7, 16)
	if Hud._tacticalHeader then
		Hud._tacticalHeader.Visible = not isGhost
		Hud._tacticalHeader.Size = UDim2.new(1, 0, 0, tacticalHeaderHeight)
	end
	if Hud._keybindHeaderRule then
		Hud._keybindHeaderRule.Visible = showTopLine
	end
	local headerAlignment = Hud._keybindHeaderAlignment
	if Hud._tacticalHeaderTitle then
		Hud._tacticalHeaderTitle.TextXAlignment = headerAlignment
		Hud._tacticalHeaderTitle.Position = UDim2.fromOffset(8, if showTopLine then 2 else 0)
		Hud._tacticalHeaderTitle.Size = UDim2.new(1, -16, 0, tacticalHeaderHeight - (if showTopLine then 3 else 1))
	end
	if Hud._ghostHeader then
		Hud._ghostHeader.Visible = isGhost
		Hud._ghostHeader.Size = UDim2.new(1, 0, 0, ghostHeaderHeight)
	end
	if Hud._ghostHeaderLabel then
		Hud._ghostHeaderLabel.TextXAlignment = headerAlignment
	end
	if Hud._keybindBody then
		Hud._keybindBody.Position = UDim2.fromOffset(0, if isGhost then ghostHeaderHeight else (tacticalHeaderHeight + 1))
	end

	refreshKeybindHeaderTitle()
	refreshAllRowStyles()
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
	Hud._keybindOuterStroke = nil
	Hud._keybindInner = nil
	Hud._ghostRail = nil
	Hud._tacticalHeader = nil
	Hud._keybindHeaderRule = nil
	Hud._tacticalHeaderTitle = nil
	Hud._ghostHeader = nil
	Hud._ghostHeaderLabel = nil
	Hud._keybindBody = nil
	Hud._emptyLabel = nil
	Hud._keybindDraggable = true
	Hud._keybindLowercase = Registry.lowercaseText
	Hud._keybindRawTitle = "keybinds"
	Hud._keybindShowTopLine = true
	Hud._keybindShowMode = true
	Hud._keybindAccentColor = nil
	Hud._keybindTextSize = nil
	Hud._keybindFontRole = nil
	Hud._keybindKeycapTextSize = nil
	Hud._keybindModeTextSize = nil
	Hud._keybindKeycapFontRole = nil
	Hud._keybindModeFontRole = nil
	Hud._keybindHeaderAlignment = Enum.TextXAlignment.Left
	Hud._listedCount = 0
	Hud._activeCount = 0
	Hud._modeColumnWidth = 0
	Hud._keycapColumnWidth = 0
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
	end)

	-- KeybindList: darker BgCanvas header chrome (10px Mono TextMuted) over BgSurface body (12px Primary active rows).
	local keybindOuter, keybindInner, keybindOuterStroke = Common.createSurfaceBox(
		hudLayer,
		UDim2.fromOffset(210, 0),
		UDim2.new(0, 12, 0.40, 0),
		"BgSurface",
		Registry.zLayers.Hud
	)
	keybindOuter.Name = "KeybindList"
	keybindOuter.AutomaticSize = Enum.AutomaticSize.Y
	keybindOuter.Visible = false
	keybindInner.Size = UDim2.fromScale(1, 0)
	keybindInner.AutomaticSize = Enum.AutomaticSize.Y
	keybindInner.ClipsDescendants = true

	local ghostRail = Theme.create("Frame", {
		Name = "GhostRail",
		Size = UDim2.new(0, 1, 1, 0),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = Registry.zLayers.Hud + 3,
		Parent = keybindInner,
	}, {
		BackgroundColor3 = "AccentPrimary",
	}) :: Frame

	local tacticalHeader = Theme.create("Frame", {
		Name = "Header",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 20),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = keybindInner,
	}, {
		BackgroundColor3 = "BgCanvas",
	}) :: Frame
	Theme.registerSurface(tacticalHeader, { BackgroundTransparency = "SurfaceTransparency" })

	local keybindHeaderRule = Theme.create("Frame", {
		Name = "HeaderRule",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 2),
		BorderSizePixel = 0,
		BackgroundTransparency = 0,
		ZIndex = Registry.zLayers.Hud + 3,
		Parent = tacticalHeader,
	}, {
		BackgroundColor3 = "AccentPrimary",
	}) :: Frame

	local tacticalTitle = Theme.create("TextLabel", {
		Name = "HeaderTitle",
		Position = UDim2.fromOffset(8, 2),
		Size = UDim2.new(1, -16, 0, 17),
		BackgroundTransparency = 1,
		Text = "keybinds",
		TextSize = 10,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = Registry.zLayers.Hud + 3,
		Parent = tacticalHeader,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Common.applyTextStroke(tacticalTitle)
	Theme.registerFont(tacticalTitle, "Mono")

	Theme.create("Frame", {
		Name = "HeaderDivider",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Hud + 3,
		Parent = tacticalHeader,
	}, {
		BackgroundColor3 = "BorderSubtle",
	})

	local ghostHeader = Theme.create("Frame", {
		Name = "GhostHeader",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = keybindInner,
	}) :: Frame
	local ghostHeaderLabel = Theme.create("TextLabel", {
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(1, -16, 1, 0),
		BackgroundTransparency = 1,
		Text = "keybinds",
		TextSize = 9,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = ghostHeader,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Theme.registerFont(ghostHeaderLabel, "Mono")

	local keybindBody = Theme.create("Frame", {
		Name = "Body",
		Position = UDim2.fromOffset(0, 21),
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
		Visible = true,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = keybindBody,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Common.applyTextStroke(emptyLabel)
	Theme.registerFont(emptyLabel, "Mono")

	Common.bindHoverHighlight(tacticalHeader, keybindOuterStroke, "AccentPrimary")
	Common.makeDraggable(tacticalHeader, keybindOuter, function()
		return Hud._keybindDraggable
	end)
	Common.makeDraggable(ghostHeader, keybindOuter, function()
		return Hud._keybindDraggable
	end)

	Registry.watermarkFrame = watermarkOuter
	Registry.keybindFrame = keybindOuter
	Hud._watermarkLabel = watermarkLabel
	Hud._watermarkSpecular = watermarkInner
	Hud._watermarkDot = watermarkDot
	Hud._watermarkIcon = watermarkIcon
	Hud._watermarkPadding = watermarkPadding
	Hud._keybindOuterStroke = keybindOuterStroke
	Hud._keybindInner = keybindInner
	Hud._ghostRail = ghostRail
	Hud._tacticalHeader = tacticalHeader
	Hud._keybindHeaderRule = keybindHeaderRule
	Hud._tacticalHeaderTitle = tacticalTitle
	Hud._ghostHeader = ghostHeader
	Hud._ghostHeaderLabel = ghostHeaderLabel
	Hud._keybindBody = keybindBody
	Hud._emptyLabel = emptyLabel

	local function syncHudLayout()
		Hud.applyWatermarkStyle()
		syncEmptyLabelHeight()
		Hud.applyKeybindStyle()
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
	if config.Position ~= nil and Registry.watermarkFrame then
		Registry.watermarkFrame.Position = config.Position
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

function Hud.setKeybindStyle(style: Types.KeybindStyle)
	if style == "Tactical" or style == "Ghost" or style == "Counter" then
		Registry.keybindStyle = style
		Hud.applyKeybindStyle()
	end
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
		Theme.registerFont(entry.ghostBindLabel, Hud._keybindKeycapFontRole)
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
	local ghostSize = resolveGhostBindTextSize()
	if ghostSize ~= nil then
		Theme.setInstanceTextSize(entry.ghostBindLabel, ghostSize, true)
	end
end

function Hud.configureKeybindList(config: Types.KeybindListConfig)
	local styleChanged = false
	local rowsChanged = false

	if config.Lowercase ~= nil then
		Hud._keybindLowercase = config.Lowercase == true
	end
	if config.Title ~= nil then
		Hud._keybindRawTitle = config.Title
	end
	if config.Draggable ~= nil then
		Hud._keybindDraggable = config.Draggable == true
	end
	if config.Position ~= nil and Registry.keybindFrame then
		Registry.keybindFrame.Position = config.Position
	end
	if type(config.Width) == "number" and Registry.keybindFrame then
		local clampedWidth = math.max(150, math.round(config.Width))
		Registry.keybindFrame.Size = UDim2.fromOffset(clampedWidth, 0)
	end
	if config.ShowTopLine ~= nil then
		local nextShowTopLine = config.ShowTopLine == true
		if nextShowTopLine ~= Hud._keybindShowTopLine then
			Hud._keybindShowTopLine = nextShowTopLine
			styleChanged = true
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
		if Hud._tacticalHeaderTitle and Theme.setInstanceTextSize(Hud._tacticalHeaderTitle, config.HeaderTextSize, true) then
			styleChanged = true
		end
		if Hud._ghostHeaderLabel and Theme.setInstanceTextSize(Hud._ghostHeaderLabel, config.HeaderTextSize, true) then
			styleChanged = true
		end
	end
	if config.HeaderAlignment ~= nil or config.CenterHeader ~= nil then
		local nextAlignment = resolveTextXAlignment(config.HeaderAlignment, config.CenterHeader)
		if nextAlignment ~= nil and nextAlignment ~= Hud._keybindHeaderAlignment then
			Hud._keybindHeaderAlignment = nextAlignment
			styleChanged = true
		end
	end
	if config.Style ~= nil then
		Hud.setKeybindStyle(config.Style)
	elseif styleChanged then
		Hud.applyKeybindStyle()
	end
	if rowsChanged then
		syncKeybindColumnWidths(true)
	end
	if config.AutoHide ~= nil then
		Hud.setKeybindAutoHide(config.AutoHide)
	end
	refreshKeybindHeaderTitle()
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
			entry.ghostBindLabel.Text = formatGhostBindText(keyName, modeName)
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
		refreshKeybindHeaderTitle()
		Hud.syncKeybindVisibility()
	end
end

function Hud.registerKeybind(keyPicker: any)
	if keyPicker.NoUI or not Hud._keybindBody then
		return
	end

	local rowFrame = Theme.create("Frame", {
		Name = "KeyRow_" .. tostring(keyPicker.Idx),
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 18),
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = Hud._keybindBody,
	}, {
		BackgroundColor3 = "BgElevated",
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
		TextTruncate = Enum.TextTruncate.AtEnd,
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

	local ghostBindLabel = Theme.create("TextLabel", {
		Name = "GhostBindLabel",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 82, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
		TextSize = 10,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Visible = false,
		ZIndex = Registry.zLayers.Hud + 2,
		Parent = rowFrame,
	}, {
		TextColor3 = "AccentHover",
	}) :: TextLabel
	Common.applyTextStroke(ghostBindLabel)
	Theme.registerFont(ghostBindLabel, "Mono")

	local entry = {
		row = rowFrame,
		nameLabel = nameLabel,
		rightMeta = rightMeta,
		keycapLabel = keycapLabel,
		modeLabel = modeLabel,
		ghostBindLabel = ghostBindLabel,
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
	local viewport = Common.getViewportSize(Registry.screenGui)
	if viewport == nil then
		return
	end
	if Registry.watermarkFrame ~= nil then
		Registry.watermarkFrame.Position = Common.clampFramePosition(
			Registry.watermarkFrame,
			Registry.watermarkFrame.Position,
			nil,
			viewport,
			8
		)
	end
	if Registry.keybindFrame ~= nil then
		Registry.keybindFrame.Position = Common.clampFramePosition(
			Registry.keybindFrame,
			Registry.keybindFrame.Position,
			nil,
			viewport,
			8
		)
	end
end

return Hud
