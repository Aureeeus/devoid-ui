--!strict

local Services = require("../Core/Services")
local Registry = require("../Core/Registry")
local Input = require("../Core/Input")
local Theme = require("../Core/Theme")

local Common = {}

Common.OUTER_BORDER_THICKNESS = 1
Common.HEADER_RULE_THICKNESS = 2

local CONTROL_DEPTH_COLOR_SEQUENCE = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(212, 212, 212)),
})

local HUD_DEPTH_COLOR_SEQUENCE = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(205, 205, 205)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255)),
})

local SPECULAR_TRANSPARENCY_SEQUENCE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.5, 0.45),
	NumberSequenceKeypoint.new(1, 1),
})

local HEADER_LEFT_RULE_TRANSPARENCY = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.30, 0.55),
	NumberSequenceKeypoint.new(0.75, 0.12),
	NumberSequenceKeypoint.new(1, 0),
})

local HEADER_RIGHT_RULE_TRANSPARENCY = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.25, 0.12),
	NumberSequenceKeypoint.new(0.70, 0.55),
	NumberSequenceKeypoint.new(1, 1),
})

function Common.tween(
	instance: Instance,
	durationSeconds: number,
	properties: { [string]: any },
	onComplete: (() -> ())?,
	easingStyle: Enum.EasingStyle?,
	easingDirection: Enum.EasingDirection?
)
	Registry.cancelTween(instance)

	if durationSeconds <= 0 then
		local target = instance :: any
		for propertyName, value in properties do
			target[propertyName] = value
		end
		if onComplete then
			onComplete()
		end
		return
	end

	local tweenInfo = TweenInfo.new(
		durationSeconds,
		easingStyle or Enum.EasingStyle.Quint,
		easingDirection or Enum.EasingDirection.Out
	)
	local tween = Services.TweenService:Create(instance, tweenInfo, properties)
	Registry.activeTweens[instance] = tween

	local completionConnection: RBXScriptConnection
	completionConnection = tween.Completed:Connect(function(playbackState: Enum.PlaybackState?)
		if completionConnection then
			completionConnection:Disconnect()
		end
		if Registry.activeTweens[instance] == tween then
			Registry.activeTweens[instance] = nil
		end
		if onComplete and not Registry.isUnloaded and playbackState ~= Enum.PlaybackState.Cancelled then
			onComplete()
		end
	end)

	tween:Play()
end

function Common.tweenTheme(instance: Instance, tokenMap: { [string]: string }, durationSeconds: number)
	local properties = Theme.bindTokensForTween(instance, tokenMap)
	Common.tween(instance, durationSeconds, properties)
end

function Common.formatText(text: string): string
	return if Registry.lowercaseText then string.lower(text) else text
end

function Common.addCorner(parent: Instance, radiusPixels: number): UICorner
	return Theme.create("UICorner", {
		CornerRadius = UDim.new(0, radiusPixels),
		Parent = parent,
	}) :: UICorner
end

function Common.addStroke(parent: Instance, colorToken: string?, thickness: number?): UIStroke
	return Theme.create("UIStroke", {
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = parent,
	}, {
		Color = colorToken or "BorderSubtle",
	}) :: UIStroke
end

local function addBorderEdge(
	parent: Frame,
	name: string,
	position: UDim2,
	size: UDim2,
	anchorPoint: Vector2?,
	colorToken: string,
	zIndex: number
)
	local edgeProperties: { [string]: any } = {
		Name = name,
		Position = position,
		Size = size,
		BorderSizePixel = 0,
		ZIndex = zIndex,
		Parent = parent,
	}
	if anchorPoint then
		edgeProperties.AnchorPoint = anchorPoint
	end
	Theme.create("Frame", edgeProperties, {
		BackgroundColor3 = colorToken,
	})
end

-- Renders crisp 1px inner Frame borders strictly inside parent bounds so containers avoid UIStroke outward bleed and scale blur.
function Common.addInnerBorders(parent: Frame, topOffset: number, edgeInset: number, zIndex: number)
	local verticalHeightOffset = -(topOffset + edgeInset)
	addBorderEdge(parent, "InnerBorderLeft", UDim2.fromOffset(edgeInset, topOffset), UDim2.new(0, 1, 1, verticalHeightOffset), nil, "BorderStrong", zIndex)
	addBorderEdge(parent, "InnerBorderRight", UDim2.new(1, -edgeInset, 0, topOffset), UDim2.new(0, 1, 1, verticalHeightOffset), Vector2.new(1, 0), "BorderStrong", zIndex)
	addBorderEdge(parent, "InnerBorderBottom", UDim2.new(0, edgeInset, 1, -edgeInset), UDim2.new(1, -(edgeInset * 2), 0, 1), Vector2.new(0, 1), "BorderStrong", zIndex)
end

function Common.addContainerBorders(parent: Frame, zIndex: number, includeTopOuter: boolean?)
	local borderThickness = Common.OUTER_BORDER_THICKNESS
	addBorderEdge(parent, "OuterBorderLeft", UDim2.fromOffset(0, 0), UDim2.new(0, borderThickness, 1, 0), nil, "BorderOuter", zIndex)
	addBorderEdge(parent, "OuterBorderRight", UDim2.fromScale(1, 0), UDim2.new(0, borderThickness, 1, 0), Vector2.new(1, 0), "BorderOuter", zIndex)
	addBorderEdge(parent, "OuterBorderBottom", UDim2.fromScale(0, 1), UDim2.new(1, 0, 0, borderThickness), Vector2.new(0, 1), "BorderOuter", zIndex)
	if includeTopOuter then
		addBorderEdge(parent, "OuterBorderTop", UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, borderThickness), nil, "BorderOuter", zIndex)
	end
	local innerTopOffset = if includeTopOuter then borderThickness + Common.HEADER_RULE_THICKNESS else borderThickness
	Common.addInnerBorders(parent, innerTopOffset, borderThickness, zIndex)
end

function Common.addAccentRule(
	parent: Instance,
	name: string,
	position: UDim2?,
	size: UDim2,
	zIndex: number,
	layoutOrder: number?
): Frame
	local properties: { [string]: any } = {
		Name = name,
		Size = size,
		BorderSizePixel = 0,
		ZIndex = zIndex,
		Parent = parent,
	}
	if position then
		properties.Position = position
	end
	if layoutOrder then
		properties.LayoutOrder = layoutOrder
	end
	return Theme.create("Frame", properties, {
		BackgroundColor3 = "AccentPrimary",
	}) :: Frame
end

function Common.createBoxContainer(
	parent: GuiObject,
	name: string,
	layoutOrder: number,
	clipsDescendants: boolean,
	includeTopOuter: boolean,
	borderZIndex: number
): (Frame, UIPadding, Frame)
	local boxOuter = Theme.create("Frame", {
		Name = name,
		LayoutOrder = layoutOrder,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = parent,
	}) :: Frame
	local boxPadding = Common.addPadding(boxOuter, 0, 0, 0, 0)

	local boxInner = Theme.create("Frame", {
		Name = "BoxInner",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BorderSizePixel = 0,
		ClipsDescendants = clipsDescendants,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = boxOuter,
	}, {
		BackgroundColor3 = "BgSurface",
	}) :: Frame
	Theme.registerSurface(boxInner, { BackgroundTransparency = "SurfaceTransparency" })
	Common.addContainerBorders(boxInner, borderZIndex, includeTopOuter)

	return boxOuter, boxPadding, boxInner
end

function Common.addPadding(parent: Instance, top: number, right: number, bottom: number, left: number): UIPadding
	return Theme.create("UIPadding", {
		PaddingTop = UDim.new(0, top),
		PaddingRight = UDim.new(0, right),
		PaddingBottom = UDim.new(0, bottom),
		PaddingLeft = UDim.new(0, left),
		Parent = parent,
	}) :: UIPadding
end

function Common.addListLayout(parent: Instance, gapPixels: number, direction: Enum.FillDirection?): UIListLayout
	return Theme.create("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = direction or Enum.FillDirection.Vertical,
		Padding = UDim.new(0, gapPixels),
		Parent = parent,
	}) :: UIListLayout
end

function Common.addControlDepth(parent: Instance): UIGradient
	return Theme.create("UIGradient", {
		Rotation = 90,
		Color = CONTROL_DEPTH_COLOR_SEQUENCE,
		Parent = parent,
	}) :: UIGradient
end

-- Multiplies the surface color at Rotation = -90 so Linoria HUD cards darken subtly at the bottom across all themes.
function Common.addHudDepth(parent: Instance): UIGradient
	return Theme.create("UIGradient", {
		Rotation = -90,
		Color = HUD_DEPTH_COLOR_SEQUENCE,
		Parent = parent,
	}) :: UIGradient
end

-- Linoria's crisp 1px black pixel outline for Enum.Font.Code readability.
function Common.applyTextStroke(textObject: Instance): UIStroke
	(textObject :: any).TextStrokeTransparency = 1
	return Theme.create("UIStroke", {
		Name = "TextOutline",
		Color = Color3.new(0, 0, 0),
		Thickness = 1,
		LineJoinMode = Enum.LineJoinMode.Miter,
		Parent = textObject,
	}) :: UIStroke
end

function Common.createLinoriaBox(
	parent: Instance,
	size: UDim2,
	position: UDim2?,
	bgToken: string?,
	zIndex: number?,
	withGradient: boolean?,
	useSurfaceTransparency: boolean?,
	cornerRadius: number?
): (Frame, Frame, UIStroke, UIStroke)
	local baseZ = zIndex or (Registry.zLayers.Base + 2)
	local radius = if cornerRadius ~= nil then cornerRadius else 0
	local outer = Theme.create("Frame", {
		Position = position or UDim2.fromOffset(0, 0),
		Size = size,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = baseZ,
		Parent = parent,
	}) :: Frame

	Common.addPadding(outer, 1, 1, 1, 1)
	if radius > 0 then
		Common.addCorner(outer, radius)
	end

	local outerStroke = Theme.create("UIStroke", {
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = outer,
	}, {
		Color = "BorderOuter",
	}) :: UIStroke

	local inner = Theme.create("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ZIndex = baseZ + 1,
		Parent = outer,
	}, {
		BackgroundColor3 = bgToken or "BgElevated",
	}) :: Frame

	if radius > 1 then
		Common.addCorner(inner, radius - 1)
	end

	local innerStroke = Theme.create("UIStroke", {
		Name = "InnerStroke",
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = inner,
	}, {
		Color = "BorderStrong",
	}) :: UIStroke

	if useSurfaceTransparency then
		Theme.registerSurface(inner, { BackgroundTransparency = "SurfaceTransparency" })
	end

	if withGradient ~= false then
		Common.addControlDepth(inner)
	end

	return outer, inner, outerStroke, innerStroke
end

function Common.createSurfaceBox(
	parent: Instance,
	size: UDim2,
	position: UDim2?,
	bgToken: string?,
	zIndex: number?
): (Frame, Frame, UIStroke)
	local baseZ = zIndex or (Registry.zLayers.Base + 2)
	local outer = Theme.create("Frame", {
		Position = position or UDim2.fromOffset(0, 0),
		Size = size,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = baseZ,
		Parent = parent,
	}) :: Frame

	local outerStroke = Theme.create("UIStroke", {
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = outer,
	}, {
		Color = "BorderOuter",
	}) :: UIStroke

	local inner = Theme.create("Frame", {
		Size = UDim2.fromScale(1, 1),
		BorderSizePixel = 1,
		BorderMode = Enum.BorderMode.Inset,
		ZIndex = baseZ + 1,
		Parent = outer,
	}, {
		BackgroundColor3 = bgToken or "BgSurface",
		BorderColor3 = "BorderStrong",
	}) :: Frame
	Theme.registerSurface(inner, { BackgroundTransparency = "SurfaceTransparency" })

	return outer, inner, outerStroke
end

function Common.tweenBorderToken(targetBorder: Instance, propertyName: string, tokenName: string)
	Common.tweenTheme(targetBorder, { [propertyName] = tokenName }, 0.10)
end

function Common.bindHoverHighlight(trigger: GuiObject, targetBorder: Instance, hoverToken: string?, canRestore: (() -> boolean)?)
	local token = hoverToken or "AccentPrimary"
	local propertyName = if targetBorder.ClassName == "UIStroke" then "Color" else "BorderColor3"
	trigger.MouseEnter:Connect(function()
		if not Input.hasHoverPointer() then
			return
		end
		Common.tweenBorderToken(targetBorder, propertyName, token)
	end)
	trigger.MouseLeave:Connect(function()
		if canRestore and not canRestore() then
			return
		end
		Common.tweenBorderToken(targetBorder, propertyName, "BorderOuter")
	end)
end

function Common.addSpecularTopLine(parent: Instance, colorToken: string?, zIndex: number?): (Frame, UIGradient)
	local line = Theme.create("Frame", {
		Name = "SpecularTopLine",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 1),
		BorderSizePixel = 0,
		BackgroundTransparency = 0.25,
		ZIndex = zIndex or (Registry.zLayers.Base + 2),
		Parent = parent,
	}, {
		BackgroundColor3 = colorToken or "TextPrimary",
	}) :: Frame

	local gradient = Theme.create("UIGradient", {
		Transparency = SPECULAR_TRANSPARENCY_SEQUENCE,
		Parent = line,
	}) :: UIGradient

	return line, gradient
end

function Common.computeLineHeight(textSize: number, padding: number, minHeight: number): number
	return math.max(minHeight, textSize + padding)
end

-- Single source of truth for Groupbox and Tabbox top clearance so their 2px accent bars align on the same Y baseline.
function Common.computeGroupHeaderMetrics(headerTextSize: number, hasTopOuterBorder: boolean?): (number, number)
	local headerHeight = Common.computeLineHeight(headerTextSize, 4, 18)
	local accentBaselineY = math.max(8, math.floor(headerHeight / 2) - 1)
	local topPadding = if hasTopOuterBorder then accentBaselineY - Common.OUTER_BORDER_THICKNESS else accentBaselineY
	return headerHeight, topPadding
end

function Common.setRowVisible(target: GuiObject, visible: boolean): boolean
	local shouldShow = visible == true
	if shouldShow then
		Registry.userHiddenRows[target] = nil
	else
		Registry.userHiddenRows[target] = true
	end
	target.Visible = shouldShow
	return shouldShow
end

export type HeaderRuleOptions = {
	TextSize: number?,
	Height: number?,
	TitleHeight: number?,
	Bold: boolean?,
	Align: ("Left" | "Center")?,
	LeftStubWidth: number?,
}

local function createHeaderTitleLabel(
	parent: Frame,
	titleText: string,
	textSize: number,
	titleHeight: number,
	bold: boolean?,
	zIndex: number,
	extraProps: { [string]: any }
): TextLabel
	local fontRole = if bold then "PrimaryBold" else "PrimaryMedium"
	local props: { [string]: any } = {
		Name = "HeaderTitle",
		Size = UDim2.fromOffset(0, titleHeight),
		AutomaticSize = Enum.AutomaticSize.X,
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Text = Common.formatText(titleText),
		TextSize = textSize,
		FontFace = if bold then Theme.Fonts.PrimaryBold else Theme.Fonts.PrimaryMedium,
		ZIndex = zIndex,
		Parent = parent,
	}
	for key, value in extraProps do
		props[key] = value
	end
	local titleLabel = Theme.create("TextLabel", props, {
		TextColor3 = "TextPrimary",
	}, fontRole) :: TextLabel
	Common.applyTextStroke(titleLabel)
	return titleLabel
end

function Common.createHeaderRule(
	parent: GuiObject,
	titleText: string,
	_surfaceToken: string,
	zBase: number,
	options: HeaderRuleOptions?
): (Frame, TextLabel)
	local headerOptions: HeaderRuleOptions = options or ({} :: HeaderRuleOptions)
	local headerHeight = headerOptions.Height or 20
	local titleHeight = headerOptions.TitleHeight or 16
	local textSize = headerOptions.TextSize or 11
	local ruleThickness = Common.HEADER_RULE_THICKNESS
	local isLeft = headerOptions.Align == "Left"

	if isLeft then
		local leftStubWidth = headerOptions.LeftStubWidth or 22
		local gap = 5
		local titleX = leftStubWidth + gap
		local initialRuleY = math.floor(headerHeight / 2)

		local header = Theme.create("Frame", {
			Name = "Header",
			Position = UDim2.fromOffset(0, -initialRuleY),
			Size = UDim2.new(1, 0, 0, headerHeight),
			BackgroundTransparency = 1,
			ClipsDescendants = false,
			ZIndex = zBase,
			Parent = parent,
		}) :: Frame

		local leftRule = Common.addAccentRule(
			header,
			"HeaderRule",
			UDim2.fromOffset(0, initialRuleY),
			UDim2.fromOffset(leftStubWidth, ruleThickness),
			zBase
		)

		local titleLabel = createHeaderTitleLabel(header, titleText, textSize, titleHeight, headerOptions.Bold, zBase + 1, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, titleX, 0.5, 0),
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local rightRule = Common.addAccentRule(header, "HeaderRuleRight", nil, UDim2.new(0, 0, 0, ruleThickness), zBase)

		-- Prefer tight TextBounds.X when rendered so left and right rule gaps stay symmetric at 5px.
		local lastRightStart = -1
		local currentRuleY = initialRuleY
		local function applyRightStart(titleWidth: number, forcePosition: boolean?)
			local rightStart = titleX + math.ceil(titleWidth) + gap
			if not forcePosition and rightStart == lastRightStart then
				return
			end
			lastRightStart = rightStart
			rightRule.Position = UDim2.fromOffset(rightStart, currentRuleY)
			rightRule.Size = UDim2.new(1, -rightStart, 0, ruleThickness)
		end

		local function resolveRenderedTitleWidth(): number
			local textBoundsWidth = if titleLabel.TextBounds then titleLabel.TextBounds.X else 0
			if textBoundsWidth > 0 then
				return textBoundsWidth
			end
			if titleLabel.AbsoluteSize.X > 0 then
				return titleLabel.AbsoluteSize.X
			end
			return math.ceil(#titleLabel.Text * titleLabel.TextSize * 0.55)
		end

		local function syncRightRuleBounds()
			applyRightStart(resolveRenderedTitleWidth(), false)
		end

		local lastLeftHeaderHeight = -1
		local function syncLeftHeaderLayout()
			local nextTitleHeight = Common.computeLineHeight(titleLabel.TextSize, 4, titleHeight)
			local nextHeaderHeight = math.max(headerHeight, nextTitleHeight)
			local headerChanged = nextHeaderHeight ~= lastLeftHeaderHeight
			if headerChanged then
				lastLeftHeaderHeight = nextHeaderHeight
				currentRuleY = math.floor(nextHeaderHeight / 2)
				header.Position = UDim2.fromOffset(0, -currentRuleY)
				header.Size = UDim2.new(1, 0, 0, nextHeaderHeight)
				leftRule.Position = UDim2.fromOffset(0, currentRuleY)
				titleLabel.Size = UDim2.fromOffset(0, nextTitleHeight)
			end
			applyRightStart(resolveRenderedTitleWidth(), headerChanged)
		end

		syncLeftHeaderLayout()
		Registry.trackSignal(titleLabel:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncRightRuleBounds))
		Registry.trackSignal(titleLabel:GetPropertyChangedSignal("TextBounds"):Connect(syncRightRuleBounds))
		Theme.registerTextLayoutCallback(titleLabel, syncLeftHeaderLayout)

		return header, titleLabel
	end

	local header = Theme.create("Frame", {
		Name = "Header",
		Position = UDim2.fromOffset(0, 2),
		Size = UDim2.new(1, 0, 0, headerHeight),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = zBase,
		Parent = parent,
	}) :: Frame
	Common.addPadding(header, 0, 6, 0, 6)

	local rowLayout = Common.addListLayout(header, 8, Enum.FillDirection.Horizontal)
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center

	-- Split the accent rule into flanking flex wings so transparent surfaces never show double-alpha boxes or line bleed.
	local function addWingRule(name: string, layoutOrder: number, transparency: NumberSequence)
		local wing = Common.addAccentRule(header, name, nil, UDim2.new(0, 0, 0, ruleThickness), zBase, layoutOrder)
		Theme.create("UIFlexItem", {
			FlexMode = Enum.UIFlexMode.Fill,
			Parent = wing,
		})
		Theme.create("UIGradient", {
			Transparency = transparency,
			Parent = wing,
		})
	end

	addWingRule("HeaderRule", 1, HEADER_LEFT_RULE_TRANSPARENCY)
	local titleLabel = createHeaderTitleLabel(header, titleText, textSize, titleHeight, headerOptions.Bold, zBase + 1, {
		LayoutOrder = 2,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	addWingRule("HeaderRuleRight", 3, HEADER_RIGHT_RULE_TRANSPARENCY)

	local lastCenterHeaderHeight = -1
	local function syncCenterHeaderLayout()
		local nextTitleHeight = Common.computeLineHeight(titleLabel.TextSize, 4, titleHeight)
		local nextHeaderHeight = math.max(headerHeight, nextTitleHeight)
		if nextHeaderHeight == lastCenterHeaderHeight then
			return
		end
		lastCenterHeaderHeight = nextHeaderHeight
		header.Size = UDim2.new(1, 0, 0, nextHeaderHeight)
		titleLabel.Size = UDim2.fromOffset(0, nextTitleHeight)
	end

	syncCenterHeaderLayout()
	Theme.registerTextLayoutCallback(titleLabel, syncCenterHeaderLayout)

	return header, titleLabel
end

local KEY_DISPLAY_NAMES = {
	MouseButton1 = "mb1",
	MouseButton2 = "mb2",
	MouseButton3 = "mb3",
	LeftShift = "lshift",
	RightShift = "rshift",
	LeftControl = "lctrl",
	RightControl = "rctrl",
}

function Common.formatKeyName(input: Enum.KeyCode | Enum.UserInputType | string): string
	local rawName = if typeof(input) == "EnumItem" then input.Name else tostring(input)
	return KEY_DISPLAY_NAMES[rawName] or string.lower(rawName)
end

export type PreparedQueryTerm = {
	text: string,
	length: number,
	maxEdits: number,
	bytes: { number },
}

export type PreparedSearchQuery = {
	normalized: string,
	isMultiWord: boolean,
	terms: { PreparedQueryTerm },
}

local fuzzyBuffers = {
	prevPrevRow = {} :: { number },
	prevRow = {} :: { number },
	currRow = {} :: { number },
}

local preparedTermPool: { PreparedQueryTerm } = {}
local preparedQueryBuffer: PreparedSearchQuery = {
	normalized = "",
	isMultiWord = false,
	terms = {},
}

local FUZZY_INF_COST = 999999

local function resolveMaxFuzzyEdits(queryLength: number): number
	if queryLength < 3 then
		return 0
	elseif queryLength <= 5 then
		return 1
	end
	return 2
end

local function populatePreparedTerm(termIndex: number, termText: string): PreparedQueryTerm
	local slot = preparedTermPool[termIndex]
	if slot == nil then
		slot = {
			text = "",
			length = 0,
			maxEdits = 0,
			bytes = {},
		}
		preparedTermPool[termIndex] = slot
	end
	local termLength = #termText
	slot.text = termText
	slot.length = termLength
	slot.maxEdits = resolveMaxFuzzyEdits(termLength)
	local byteBuffer = slot.bytes
	for index = 1, termLength do
		byteBuffer[index] = string.byte(termText, index)
	end
	return slot
end

local function scoreDirectMatch(fullLowerText: string, matchStart: number): number
	if matchStart == 1 then
		return 0
	end
	local prevByte = string.byte(fullLowerText, matchStart - 1)
	local isWordBoundary = prevByte == 32 or prevByte == 95 or prevByte == 45 or prevByte == 47
	return if isWordBoundary then 0.2 else 0.5
end

local function computeBoundedDamerauScore(
	queryBytes: { number },
	queryLength: number,
	targetToken: string,
	maxEdits: number
): number?
	local targetLength = #targetToken
	if targetLength < queryLength - maxEdits then
		return nil
	end

	local prevPrevRow = fuzzyBuffers.prevPrevRow
	local prevRow = fuzzyBuffers.prevRow
	local currRow = fuzzyBuffers.currRow

	local initLimit = math.min(targetLength, maxEdits)
	for colIndex = 0, initLimit do
		prevRow[colIndex] = colIndex
	end
	prevRow[initLimit + 1] = FUZZY_INF_COST

	for rowIndex = 1, queryLength do
		local colStart = math.max(1, rowIndex - maxEdits)
		local colEnd = math.min(targetLength, rowIndex + maxEdits)
		currRow[colStart - 1] = if colStart == 1 then rowIndex else FUZZY_INF_COST
		currRow[colEnd + 1] = FUZZY_INF_COST

		local queryByte = queryBytes[rowIndex]
		local prevQueryByte = if rowIndex > 1 then queryBytes[rowIndex - 1] else 0
		local rowMinCost = FUZZY_INF_COST

		for colIndex = colStart, colEnd do
			local targetByte = string.byte(targetToken, colIndex)
			local substitutionCost = prevRow[colIndex - 1] + (if queryByte == targetByte then 0 else 1)
			local deletionCost = prevRow[colIndex] + 1
			local insertionCost = currRow[colIndex - 1] + 1
			local bestCost = math.min(substitutionCost, deletionCost, insertionCost)

			if rowIndex > 1 and colIndex > 1 then
				local prevTargetByte = string.byte(targetToken, colIndex - 1)
				if queryByte == prevTargetByte and prevQueryByte == targetByte then
					bestCost = math.min(bestCost, prevPrevRow[colIndex - 2] + 1)
				end
			end

			currRow[colIndex] = bestCost
			if bestCost < rowMinCost then
				rowMinCost = bestCost
			end
		end

		if rowMinCost > maxEdits then
			return nil
		end

		prevPrevRow, prevRow, currRow = prevRow, currRow, prevPrevRow
	end

	-- Persist swapped buffer references so repeated calls reuse zero-allocation arrays cleanly.
	fuzzyBuffers.prevPrevRow = prevPrevRow
	fuzzyBuffers.prevRow = prevRow
	fuzzyBuffers.currRow = currRow

	if targetLength <= queryLength + maxEdits then
		local fullTokenDistance = prevRow[targetLength]
		if fullTokenDistance <= maxEdits then
			return fullTokenDistance
		end
	end

	-- Check leading-prefix distance when target word is longer than typed partial query (e.g. "wlak" -> "walkspeed").
	if targetLength > queryLength then
		local minCol = math.max(1, queryLength - maxEdits)
		local maxCol = math.min(targetLength, queryLength + maxEdits)
		local bestPrefixDistance = FUZZY_INF_COST
		for colIndex = minCol, maxCol do
			local candidateCost = prevRow[colIndex]
			if candidateCost < bestPrefixDistance then
				bestPrefixDistance = candidateCost
			end
		end
		if bestPrefixDistance <= maxEdits then
			return bestPrefixDistance + 0.25
		end
	end

	return nil
end

local function fuzzyScorePreparedTerm(term: PreparedQueryTerm, wordTokens: { string }): number?
	if term.maxEdits == 0 then
		return nil
	end
	local bestFuzzyScore: number? = nil
	for _, token in wordTokens do
		local tokenDistance = computeBoundedDamerauScore(term.bytes, term.length, token, term.maxEdits)
		if tokenDistance ~= nil then
			local score = 1 + tokenDistance
			if bestFuzzyScore == nil or score < bestFuzzyScore then
				bestFuzzyScore = score
			end
		end
	end
	return bestFuzzyScore
end

local function matchesPreparedTerm(
	term: PreparedQueryTerm,
	fullLowerText: string,
	wordTokens: { string }
): boolean
	if string.find(fullLowerText, term.text, 1, true) ~= nil then
		return true
	end
	if term.maxEdits == 0 then
		return false
	end
	for _, token in wordTokens do
		if computeBoundedDamerauScore(term.bytes, term.length, token, term.maxEdits) ~= nil then
			return true
		end
	end
	return false
end

-- Reuses a shared synchronous query buffer so filtering N entries incurs zero O(N*M) allocations.
function Common.prepareSearchQuery(rawQuery: string): PreparedSearchQuery
	local normalized = string.lower((string.gsub(rawQuery, "^%s*(.-)%s*$", "%1")))
	local terms = preparedQueryBuffer.terms
	table.clear(terms)
	preparedQueryBuffer.normalized = normalized

	if normalized == "" then
		preparedQueryBuffer.isMultiWord = false
		return preparedQueryBuffer
	end

	if string.find(normalized, " ", 1, true) == nil then
		preparedQueryBuffer.isMultiWord = false
		terms[1] = populatePreparedTerm(1, normalized)
		return preparedQueryBuffer
	end

	preparedQueryBuffer.isMultiWord = true
	local count = 0
	for termText in string.gmatch(normalized, "%S+") do
		count += 1
		terms[count] = populatePreparedTerm(count, termText)
	end
	return preparedQueryBuffer
end

function Common.matchesPreparedSearch(
	prepared: PreparedSearchQuery,
	fullLowerText: string,
	wordTokens: { string }
): boolean
	if prepared.normalized == "" then
		return true
	end
	local terms = prepared.terms
	if not prepared.isMultiWord then
		return matchesPreparedTerm(terms[1], fullLowerText, wordTokens)
	end
	if string.find(fullLowerText, prepared.normalized, 1, true) ~= nil then
		return true
	end
	for _, term in terms do
		if not matchesPreparedTerm(term, fullLowerText, wordTokens) then
			return false
		end
	end
	return true
end

function Common.scorePreparedSearch(
	prepared: PreparedSearchQuery,
	fullLowerText: string,
	wordTokens: { string }
): number?
	if prepared.normalized == "" then
		return 0
	end

	local directStart = string.find(fullLowerText, prepared.normalized, 1, true)
	if directStart ~= nil then
		return scoreDirectMatch(fullLowerText, directStart)
	end

	local terms = prepared.terms
	if not prepared.isMultiWord then
		return fuzzyScorePreparedTerm(terms[1], wordTokens)
	end
	if #terms == 0 then
		return nil
	end

	local totalScore = 0
	for _, term in terms do
		local matchStart = string.find(fullLowerText, term.text, 1, true)
		local termScore: number?
		if matchStart ~= nil then
			termScore = scoreDirectMatch(fullLowerText, matchStart)
		else
			termScore = fuzzyScorePreparedTerm(term, wordTokens)
		end
		if termScore == nil then
			return nil
		end
		totalScore += termScore
	end
	return totalScore / #terms
end

function Common.tokenizeWords(text: string): { string }
	local tokens: { string } = {}
	for word in string.gmatch(string.lower(text), "[%w]+") do
		table.insert(tokens, word)
	end
	return tokens
end

function Common.scoreSearchMatch(
	normalizedQuery: string,
	fullLowerText: string,
	wordTokens: { string }
): number?
	return Common.scorePreparedSearch(Common.prepareSearchQuery(normalizedQuery), fullLowerText, wordTokens)
end

function Common.getViewportSize(guiObject: Instance?): Vector2?
	if Registry.viewportSize ~= nil and Registry.viewportSize.X > 0 and Registry.viewportSize.Y > 0 then
		return Registry.viewportSize
	end

	local current: Instance? = guiObject
	while current ~= nil do
		if current.ClassName == "ScreenGui" then
			local absSize = (current :: ScreenGui).AbsoluteSize
			if absSize ~= nil and absSize.X > 0 and absSize.Y > 0 then
				return Vector2.new(absSize.X, absSize.Y)
			end
			break
		end
		current = current.Parent
	end

	local rootGui = Registry.screenGui
	if rootGui ~= nil then
		local rootSize = rootGui.AbsoluteSize
		if rootSize ~= nil and rootSize.X > 0 and rootSize.Y > 0 then
			return Vector2.new(rootSize.X, rootSize.Y)
		end
	end

	local okCam, camera = pcall(function()
		return if workspace ~= nil then workspace.CurrentCamera else nil
	end)
	if okCam and camera ~= nil then
		local camSize = camera.ViewportSize
		if camSize ~= nil and camSize.X > 0 and camSize.Y > 0 then
			return Vector2.new(camSize.X, camSize.Y)
		end
	end

	return nil
end

function Common.computeResponsiveScale(viewportSize: Vector2): number
	if viewportSize.X < 620 or viewportSize.Y < 440 then
		local downScale = math.clamp(math.min(viewportSize.X / 620, viewportSize.Y / 440), 0.75, 1)
		return math.round(downScale * 20) / 20
	end
	if viewportSize.Y <= 1152 then
		return 1
	end
	local rawScale = math.clamp(1 + ((viewportSize.Y - 1080) / 1080) * 0.55, 1, 1.55)
	local widthBound = math.max(1, viewportSize.X / 1280)
	local bounded = math.min(rawScale, widthBound)
	return math.round(bounded * 20) / 20
end

function Common.clampFramePosition(
	targetFrame: GuiObject,
	position: UDim2,
	renderedSize: Vector2?,
	viewportSize: Vector2?,
	margin: number?,
	topMargin: number?
): UDim2
	if viewportSize == nil or viewportSize.X <= 0 or viewportSize.Y <= 0 then
		return position
	end

	local pad = margin or 8
	local topPad = if topMargin ~= nil then math.max(pad, topMargin) else pad
	local size = renderedSize or targetFrame.AbsoluteSize
	local anchor = targetFrame.AnchorPoint or Vector2.zero
	local anchorX = position.X.Scale * viewportSize.X + position.X.Offset
	local anchorY = position.Y.Scale * viewportSize.Y + position.Y.Offset
	local left = anchorX - (size.X * anchor.X)
	local top = anchorY - (size.Y * anchor.Y)

	if size.X + pad * 2 <= viewportSize.X then
		left = math.clamp(left, pad, viewportSize.X - size.X - pad)
	else
		local minVisibleX = math.min(64, size.X)
		left = math.clamp(left, -size.X + minVisibleX, viewportSize.X - minVisibleX)
	end

	if size.Y + topPad + pad <= viewportSize.Y then
		top = math.clamp(top, topPad, viewportSize.Y - size.Y - pad)
	else
		top = math.clamp(top, topPad, math.max(topPad, viewportSize.Y - math.min(44, size.Y)))
	end

	local clampedAnchorX = left + (size.X * anchor.X)
	local clampedAnchorY = top + (size.Y * anchor.Y)
	return UDim2.new(
		position.X.Scale,
		math.round(clampedAnchorX - position.X.Scale * viewportSize.X),
		position.Y.Scale,
		math.round(clampedAnchorY - position.Y.Scale * viewportSize.Y)
	)
end

-- Compare scalar components directly so plain mock UDim2 tables match real Roblox userdata semantics.
function Common.positionsEqual(left: UDim2, right: UDim2): boolean
	return left.X.Scale == right.X.Scale
		and left.X.Offset == right.X.Offset
		and left.Y.Scale == right.Y.Scale
		and left.Y.Offset == right.Y.Offset
end

function Common.isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function Common.normalizeVisibilityMode(value: any): ("Auto" | "Always" | "Never")?
	if value == true then
		return "Always"
	elseif value == false then
		return "Never"
	elseif value == "Auto" or value == "Always" or value == "Never" then
		return value
	end
	return nil
end

function Common.applyOptionalColor(
	instance: Instance,
	propertyName: string,
	customColor: Color3?,
	defaultToken: string
)
	if customColor ~= nil then
		Theme.unbindProperty(instance, propertyName)
		;(instance :: any)[propertyName] = customColor
	else
		Theme.register(instance, { [propertyName] = defaultToken })
	end
end

function Common.makeDraggable(
	dragHandle: GuiObject,
	targetFrame: GuiObject,
	canDrag: (() -> boolean)?,
	getRenderedSize: (() -> Vector2)?,
	onDragged: (() -> ())?,
	onDragEnd: ((position: UDim2) -> ())?
)
	dragHandle.InputBegan:Connect(function(input)
		if not Input.isPrimaryPointer(input.UserInputType) then
			return
		end
		if canDrag and not canDrag() then
			return
		end
		local dragStartX = input.Position.X
		local dragStartY = input.Position.Y
		local startPosition = targetFrame.Position
		local handleDragEnd: (() -> ())? = nil
		if onDragEnd ~= nil then
			local dragEnded = false
			handleDragEnd = function()
				if dragEnded or Registry.isUnloaded then
					return
				end
				dragEnded = true
				local endPosition = targetFrame.Position
				if not Common.positionsEqual(endPosition, startPosition) then
					onDragEnd(endPosition)
				end
			end
		end
		Registry.beginDrag(targetFrame, function(pointerX: number, pointerY: number)
			local candidate = UDim2.new(
				startPosition.X.Scale,
				startPosition.X.Offset + (pointerX - dragStartX),
				startPosition.Y.Scale,
				startPosition.Y.Offset + (pointerY - dragStartY)
			)
			targetFrame.Position = Common.clampFramePosition(
				targetFrame,
				candidate,
				if getRenderedSize then getRenderedSize() else nil,
				Common.getViewportSize(targetFrame),
				8
			)
			if onDragged then
				onDragged()
			end
		end, handleDragEnd, input)
	end)
end

return Common
