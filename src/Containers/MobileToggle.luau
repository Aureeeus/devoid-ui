--!strict

local Registry = require("../Core/Registry")
local Input = require("../Core/Input")
local Layout = require("../Core/Layout")
local Theme = require("../Core/Theme")
local Overlay = require("../Core/Overlay")
local Icons = require("../Core/Icons")
local BuiltinBrand = require("../Core/BuiltinBrand")
local Common = require("../Components/Common")
local Types = require("../Types")

local DEFAULT_SIZE = Vector2.new(44, 44)
local DEFAULT_LOGO_SIZE = Vector2.new(72, 44)
local MIN_SIZE = Vector2.new(32, 32)
local MAX_SIZE = Vector2.new(180, 72)
local VIEWPORT_MARGIN = 8
local WHITE = Color3.new(1, 1, 1)

local MobileToggle = {
	_outer = nil :: Frame?,
	_inner = nil :: Frame?,
	_outerStroke = nil :: UIStroke?,
	_accentRule = nil :: Frame?,
	_statusDot = nil :: Frame?,
	_icon = nil :: ImageLabel?,
	_label = nil :: TextLabel?,
	_hitButton = nil :: TextButton?,
	_outerCorner = nil :: UICorner?,
	_innerCorner = nil :: UICorner?,
	_mode = "Auto" :: Types.MobileToggleMode,
	_rawText = "",
	_iconRequestId = 0,
	_hasExplicitIcon = false,
	_isBrandLogo = true,
	_hasExplicitSize = false,
	_size = DEFAULT_LOGO_SIZE,
	_cornerRadius = 0,
	_draggable = true,
	_snapToEdge = false,
	_hideWhenOpen = false,
	_lowercase = true,
	_showDot = true,
	_dotColor = nil :: Color3?,
	_accentColor = nil :: Color3?,
	_iconColor = nil :: Color3?,
	_isWindowOpen = false,
	_hasCustomPosition = false,
	_onPositionChanged = nil :: ((position: UDim2) -> ())?,
	_onToggle = nil :: ((isOpen: boolean) -> ())?,
	_unsubscribeInputMode = nil :: (() -> ())?,
	_lastHiddenWhileOpen = false,
	_stateListeners = {} :: { [() -> ()]: boolean },
}

local function getTopSafeMargin(): number
	return math.max(VIEWPORT_MARGIN, Layout.getTopSafeInset() + VIEWPORT_MARGIN)
end

local function getRenderedSize(): Vector2
	local width = math.clamp(math.round(MobileToggle._size.X), MIN_SIZE.X, MAX_SIZE.X)
	local height = math.clamp(math.round(MobileToggle._size.Y), MIN_SIZE.Y, MAX_SIZE.Y)
	return Vector2.new(width, height)
end

local function clampPosition(position: UDim2): UDim2
	local outer = MobileToggle._outer
	if not outer then
		return position
	end
	return Common.clampFramePosition(
		outer,
		position,
		getRenderedSize(),
		Common.getViewportSize(outer),
		VIEWPORT_MARGIN,
		getTopSafeMargin()
	)
end

local function syncOpenStateVisuals()
	local isOpen = MobileToggle._isWindowOpen
	local accentRule = MobileToggle._accentRule
	if accentRule then
		Common.applyOptionalColor(accentRule, "BackgroundColor3", MobileToggle._accentColor, "AccentPrimary")
		accentRule.BackgroundTransparency = if isOpen then 0 else 0.45
	end

	local statusDot = MobileToggle._statusDot
	if statusDot then
		statusDot.Visible = MobileToggle._showDot
		if isOpen then
			Common.applyOptionalColor(statusDot, "BackgroundColor3", MobileToggle._dotColor, "AccentPrimary")
		else
			Theme.register(statusDot, { BackgroundColor3 = "TextMuted" })
		end
	end
end

local function applyCornerGeometry()
	local outer = MobileToggle._outer
	local inner = MobileToggle._inner
	if not outer or not inner then
		return
	end
	local radius = math.clamp(math.round(MobileToggle._cornerRadius), 0, 22)
	MobileToggle._cornerRadius = radius
	if radius > 0 then
		if MobileToggle._outerCorner == nil then
			MobileToggle._outerCorner = Common.addCorner(outer, radius)
		else
			MobileToggle._outerCorner.CornerRadius = UDim.new(0, radius)
		end
		local innerRadius = math.max(0, radius - 1)
		if innerRadius > 0 then
			if MobileToggle._innerCorner == nil then
				MobileToggle._innerCorner = Common.addCorner(inner, innerRadius)
			else
				MobileToggle._innerCorner.CornerRadius = UDim.new(0, innerRadius)
			end
		elseif MobileToggle._innerCorner ~= nil then
			MobileToggle._innerCorner:Destroy()
			MobileToggle._innerCorner = nil
		end
	else
		if MobileToggle._outerCorner ~= nil then
			MobileToggle._outerCorner:Destroy()
			MobileToggle._outerCorner = nil
		end
		if MobileToggle._innerCorner ~= nil then
			MobileToggle._innerCorner:Destroy()
			MobileToggle._innerCorner = nil
		end
	end
end

local function syncIconAppearance()
	local icon = MobileToggle._icon
	if not icon then
		return
	end
	local resolvedColor = MobileToggle._iconColor or (if MobileToggle._isBrandLogo then WHITE else nil)
	Common.applyOptionalColor(icon, "ImageColor3", resolvedColor, "AccentPrimary")
end

local function syncDimensionsAndText()
	local outer = MobileToggle._outer
	local label = MobileToggle._label
	local icon = MobileToggle._icon
	if not outer or not label then
		return
	end

	local hasIcon = icon ~= nil and icon.Visible == true
	local rawText = MobileToggle._rawText
	-- Fall back to compact text glyph only if icon asset could not resolve (e.g., degraded environment without getcustomasset).
	if rawText == "" and not hasIcon then
		rawText = "D"
	end
	local displayText = if MobileToggle._lowercase then string.lower(rawText) else rawText
	label.Text = displayText
	label.Visible = displayText ~= ""

	if icon then
		icon.Size = if displayText == ""
			then UDim2.fromScale(1, 1)
			else UDim2.fromOffset(16, 16)
	end

	local targetWidth: number
	local targetHeight: number
	if MobileToggle._hasExplicitSize then
		targetWidth = math.clamp(math.round(MobileToggle._size.X), MIN_SIZE.X, MAX_SIZE.X)
		targetHeight = math.clamp(math.round(MobileToggle._size.Y), MIN_SIZE.Y, MAX_SIZE.Y)
	elseif hasIcon and displayText == "" then
		local baseSize = if MobileToggle._isBrandLogo then DEFAULT_LOGO_SIZE else DEFAULT_SIZE
		targetWidth = baseSize.X
		targetHeight = baseSize.Y
	else
		local estimatedTextWidth = if displayText ~= ""
			then math.ceil(#displayText * (label.TextSize * 0.62))
			else 0
		local contentWidth = estimatedTextWidth + (if hasIcon then 16 else 0) + (if hasIcon and displayText ~= "" then 5 else 0)
		local neededWidth = if #displayText <= 2 and not hasIcon then DEFAULT_SIZE.X else (contentWidth + 18)
		targetWidth = math.clamp(math.max(DEFAULT_SIZE.X, neededWidth), DEFAULT_SIZE.X, MAX_SIZE.X)
		targetHeight = math.max(DEFAULT_SIZE.Y, Common.computeLineHeight(label.TextSize, 14, DEFAULT_SIZE.Y))
	end

	MobileToggle._size = Vector2.new(targetWidth, targetHeight)
	outer.Size = UDim2.fromOffset(targetWidth, targetHeight)
end

local function applyIconSource(source: string?, isBrandLogo: boolean)
	local icon = MobileToggle._icon
	MobileToggle._iconRequestId += 1
	local requestId = MobileToggle._iconRequestId
	if not icon then
		MobileToggle._isBrandLogo = isBrandLogo
		return
	end
	if source == nil or source == "" then
		MobileToggle._isBrandLogo = false
		icon.Image = ""
		icon.Visible = false
		syncIconAppearance()
		syncDimensionsAndText()
		MobileToggle.clampToViewport()
		return
	end
	Icons.resolveAsync(source, function(assetId: string)
		local targetIcon = MobileToggle._icon
		if not targetIcon or targetIcon.Parent == nil or MobileToggle._iconRequestId ~= requestId then
			return
		end
		MobileToggle._isBrandLogo = isBrandLogo
		targetIcon.Image = assetId
		targetIcon.Visible = true
		syncIconAppearance()
		syncDimensionsAndText()
		MobileToggle.clampToViewport()
	end, icon)
end

local function snapPositionToNearestEdge(currentPosition: UDim2): UDim2
	local outer = MobileToggle._outer
	if not outer then
		return currentPosition
	end
	local viewport = Common.getViewportSize(outer)
	if viewport == nil or viewport.X <= 0 then
		return currentPosition
	end
	local size = getRenderedSize()
	local currentX = currentPosition.X.Scale * viewport.X + currentPosition.X.Offset
	local currentY = currentPosition.Y.Scale * viewport.Y + currentPosition.Y.Offset
	local centerX = currentX + size.X * 0.5
	local targetX = if centerX <= viewport.X * 0.5
		then VIEWPORT_MARGIN
		else math.max(VIEWPORT_MARGIN, viewport.X - size.X - VIEWPORT_MARGIN)
	return clampPosition(UDim2.fromOffset(math.round(targetX), math.round(currentY)))
end

function MobileToggle.syncVisibility()
	local outer = MobileToggle._outer
	if not outer then
		return
	end
	local mode = MobileToggle._mode
	local allowedByMode = (mode == "Always") or (mode == "Auto" and Input.isTouchMode())
	local hiddenWhileOpen = MobileToggle._hideWhenOpen and MobileToggle._isWindowOpen
	outer.Visible = allowedByMode and not hiddenWhileOpen
end

function MobileToggle.syncWindowState(isOpen: boolean)
	MobileToggle._isWindowOpen = isOpen == true
	syncOpenStateVisuals()
	MobileToggle.syncVisibility()
end

function MobileToggle.isHiddenWhileOpen(): boolean
	return MobileToggle._hideWhenOpen == true or MobileToggle._mode == "Never"
end

function MobileToggle.onStateChanged(callback: () -> ()): () -> ()
	MobileToggle._stateListeners[callback] = true
	return function()
		MobileToggle._stateListeners[callback] = nil
	end
end

local function notifyHiddenWhileOpenIfChanged()
	local nextHidden = MobileToggle.isHiddenWhileOpen()
	if nextHidden == MobileToggle._lastHiddenWhileOpen then
		return
	end
	MobileToggle._lastHiddenWhileOpen = nextHidden
	if Registry.isUnloaded then
		return
	end
	for listener in table.clone(MobileToggle._stateListeners) do
		if Registry.isUnloaded then
			break
		end
		if MobileToggle._stateListeners[listener] then
			listener()
		end
	end
end

function MobileToggle.setVisibility(modeOrVisible: boolean | Types.MobileToggleMode): boolean
	local normalized = Common.normalizeVisibilityMode(modeOrVisible)
	if normalized == nil then
		return false
	end
	MobileToggle._mode = normalized
	MobileToggle.syncVisibility()
	notifyHiddenWhileOpenIfChanged()
	return true
end

function MobileToggle.clampToViewport()
	local outer = MobileToggle._outer
	if not outer then
		return
	end
	if not MobileToggle._hasCustomPosition then
		local size = getRenderedSize()
		outer.Position = clampPosition(UDim2.new(1, -(size.X + 12), 0, getTopSafeMargin() + 4))
		return
	end
	outer.Position = clampPosition(outer.Position)
end

function MobileToggle.configure(config: Types.MobileToggleConfig)
	if type(config) ~= "table" then
		return
	end

	local sizeOrTextDirty = false

	if config.Enabled ~= nil then
		local normalized = Common.normalizeVisibilityMode(config.Enabled)
		if normalized ~= nil then
			MobileToggle._mode = normalized
		end
	end
	if config.Lowercase ~= nil then
		MobileToggle._lowercase = config.Lowercase == true
		sizeOrTextDirty = true
	end
	if config.Text ~= nil then
		MobileToggle._rawText = tostring(config.Text)
		if config.Icon == nil and not MobileToggle._hasExplicitIcon then
			if MobileToggle._rawText == "" then
				applyIconSource(BuiltinBrand.LogoName, true)
			else
				applyIconSource(nil, false)
			end
		end
		sizeOrTextDirty = true
	end
	if config.FontRole ~= nil and MobileToggle._label then
		Theme.registerFont(MobileToggle._label, config.FontRole)
		sizeOrTextDirty = true
	end
	if config.TextSize ~= nil and MobileToggle._label then
		if Theme.setInstanceTextSize(MobileToggle._label, config.TextSize, true) then
			sizeOrTextDirty = true
		end
	end
	if config.Size ~= nil then
		local rawSize: any = config.Size
		if type(rawSize) == "table" or typeof(rawSize) == "Vector2" then
			if Common.isFiniteNumber(rawSize.X) and Common.isFiniteNumber(rawSize.Y) then
				MobileToggle._hasExplicitSize = true
				MobileToggle._size = Vector2.new(
					math.clamp(math.round(rawSize.X), MIN_SIZE.X, MAX_SIZE.X),
					math.clamp(math.round(rawSize.Y), MIN_SIZE.Y, MAX_SIZE.Y)
				)
				sizeOrTextDirty = true
			end
		end
	end
	if config.CornerRadius ~= nil and Common.isFiniteNumber(config.CornerRadius) then
		MobileToggle._cornerRadius = config.CornerRadius
		applyCornerGeometry()
	end
	if config.Draggable ~= nil then
		MobileToggle._draggable = config.Draggable == true
	end
	if config.SnapToEdge ~= nil then
		MobileToggle._snapToEdge = config.SnapToEdge == true
	end
	if config.HideWhenOpen ~= nil then
		MobileToggle._hideWhenOpen = config.HideWhenOpen == true
	end
	if config.ShowDot ~= nil then
		MobileToggle._showDot = config.ShowDot == true
	end
	if config.DotColor ~= nil then
		MobileToggle._dotColor = config.DotColor
	end
	if config.AccentColor ~= nil then
		MobileToggle._accentColor = config.AccentColor
	end
	if config.IconColor ~= nil then
		MobileToggle._iconColor = config.IconColor
		syncIconAppearance()
	end
	if config.Icon ~= nil then
		MobileToggle._hasExplicitIcon = true
		if config.Icon == "" then
			applyIconSource(nil, false)
		else
			applyIconSource(config.Icon, config.Icon == BuiltinBrand.LogoName)
		end
	end
	if config.OnPositionChanged ~= nil then
		MobileToggle._onPositionChanged = config.OnPositionChanged
	end
	if config.OnToggle ~= nil then
		MobileToggle._onToggle = config.OnToggle
	end

	if sizeOrTextDirty then
		syncDimensionsAndText()
	end

	syncOpenStateVisuals()

	if config.Position ~= nil and MobileToggle._outer then
		MobileToggle._hasCustomPosition = true
		MobileToggle._outer.Position = clampPosition(config.Position)
	else
		MobileToggle.clampToViewport()
	end

	MobileToggle.syncVisibility()
	notifyHiddenWhileOpenIfChanged()
end

function MobileToggle.init(hudLayer: Frame)
	if MobileToggle._outer ~= nil and MobileToggle._outer.Parent ~= nil then
		return
	end

	local initialTop = getTopSafeMargin() + 4
	local outer, inner, outerStroke = Common.createLinoriaBox(
		hudLayer,
		UDim2.fromOffset(DEFAULT_LOGO_SIZE.X, DEFAULT_LOGO_SIZE.Y),
		UDim2.new(1, -(DEFAULT_LOGO_SIZE.X + 12), 0, initialTop),
		"BgSidebar",
		Registry.zLayers.Hud + 6,
		false,
		true,
		0
	)
	outer.Name = "MobileToggle"
	outer.Visible = false
	inner.Name = "MobileToggleInner"
	inner.ClipsDescendants = true
	Common.addHudDepth(inner)

	local accentRule = Common.addAccentRule(
		inner,
		"AccentRule",
		UDim2.fromOffset(0, 0),
		UDim2.new(1, 0, 0, Common.HEADER_RULE_THICKNESS),
		Registry.zLayers.Hud + 8
	)

	local statusDot = Theme.create("Frame", {
		Name = "StatusDot",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -5, 0, 5),
		Size = UDim2.fromOffset(5, 5),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Hud + 8,
		Parent = inner,
	}, {
		BackgroundColor3 = "TextMuted",
	}) :: Frame
	Common.addCorner(statusDot, 3)

	local contentRow = Theme.create("Frame", {
		Name = "ContentRow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 1),
		Size = UDim2.new(1, -12, 1, -10),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Hud + 8,
		Parent = inner,
	}) :: Frame
	local rowLayout = Common.addListLayout(contentRow, 5, Enum.FillDirection.Horizontal)
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center

	local icon = Theme.create("ImageLabel", {
		Name = "ToggleIcon",
		LayoutOrder = 1,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		ImageColor3 = WHITE,
		Image = "",
		Visible = false,
		ZIndex = Registry.zLayers.Hud + 8,
		Parent = contentRow,
	}) :: ImageLabel

	local label = Theme.create("TextLabel", {
		Name = "ToggleLabel",
		LayoutOrder = 2,
		Size = UDim2.fromOffset(0, 18),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "",
		Visible = false,
		TextSize = 13,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = Registry.zLayers.Hud + 8,
		Parent = contentRow,
	}, {
		TextColor3 = "TextPrimary",
	}, "Mono") :: TextLabel
	Common.applyTextStroke(label)

	local hitButton = Theme.create("TextButton", {
		Name = "HitButton",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Active = true,
		Text = "",
		ZIndex = Registry.zLayers.Hud + 10,
		Parent = inner,
	}) :: TextButton

	MobileToggle._outer = outer
	MobileToggle._inner = inner
	MobileToggle._outerStroke = outerStroke
	MobileToggle._accentRule = accentRule
	MobileToggle._statusDot = statusDot
	MobileToggle._icon = icon
	MobileToggle._label = label
	MobileToggle._hitButton = hitButton

	Registry.mobileToggleFrame = outer

	Common.bindHoverHighlight(hitButton, outerStroke, "AccentPrimary")

	hitButton.InputBegan:Connect(function(input)
		if not Input.isPrimaryPointer(input.UserInputType) then
			return
		end
		local startX = input.Position.X
		local startY = input.Position.Y
		local startPosition = outer.Position
		local thresholdSq = Registry.touchDragThreshold * Registry.touchDragThreshold
		local hasDragged = false

		Common.tweenBorderToken(outerStroke, "Color", "AccentPrimary")
		Overlay.tweenTheme(inner, { BackgroundColor3 = "BgHover" }, 0.08)

		Registry.beginDrag(outer, function(pointerX: number, pointerY: number)
			if not MobileToggle._draggable then
				return
			end
			local dx = pointerX - startX
			local dy = pointerY - startY
			if not hasDragged then
				if dx * dx + dy * dy < thresholdSq then
					return
				end
				hasDragged = true
			end
			local candidate = UDim2.new(
				startPosition.X.Scale,
				startPosition.X.Offset + dx,
				startPosition.Y.Scale,
				startPosition.Y.Offset + dy
			)
			outer.Position = clampPosition(candidate)
		end, function()
			if outerStroke.Parent ~= nil then
				Common.tweenBorderToken(outerStroke, "Color", "BorderOuter")
			end
			if inner.Parent ~= nil then
				Overlay.tweenTheme(inner, { BackgroundColor3 = "BgSidebar" }, 0.12)
			end
			if Registry.isUnloaded then
				return
			end
			if hasDragged then
				MobileToggle._hasCustomPosition = true
				if MobileToggle._snapToEdge then
					outer.Position = snapPositionToNearestEdge(outer.Position)
				end
				if not Common.positionsEqual(outer.Position, startPosition) and MobileToggle._onPositionChanged ~= nil then
					MobileToggle._onPositionChanged(outer.Position)
				end
				return
			end
			local mainWindow = Registry.mainWindow
			if mainWindow ~= nil then
				local nextOpen = not (mainWindow.IsOpen == true)
				mainWindow:SetVisible(nextOpen)
				if MobileToggle._onToggle ~= nil then
					task.spawn(MobileToggle._onToggle, nextOpen)
				end
			end
		end, input)
	end)

	Theme.registerTextLayoutCallback(outer, function()
		if not MobileToggle._hasExplicitSize then
			syncDimensionsAndText()
			MobileToggle.clampToViewport()
		end
	end)

	MobileToggle._unsubscribeInputMode = Input.onModeChanged(function()
		MobileToggle.syncVisibility()
	end)

	syncOpenStateVisuals()
	applyIconSource(BuiltinBrand.LogoName, true)
	if not icon.Visible then
		syncDimensionsAndText()
		MobileToggle.clampToViewport()
	end
	MobileToggle.syncVisibility()
	notifyHiddenWhileOpenIfChanged()
end

function MobileToggle.reset()
	if MobileToggle._unsubscribeInputMode ~= nil then
		MobileToggle._unsubscribeInputMode()
		MobileToggle._unsubscribeInputMode = nil
	end
	MobileToggle._outer = nil
	MobileToggle._inner = nil
	MobileToggle._outerStroke = nil
	MobileToggle._accentRule = nil
	MobileToggle._statusDot = nil
	MobileToggle._icon = nil
	MobileToggle._label = nil
	MobileToggle._hitButton = nil
	MobileToggle._outerCorner = nil
	MobileToggle._innerCorner = nil
	MobileToggle._mode = "Auto"
	MobileToggle._rawText = ""
	MobileToggle._iconRequestId = 0
	MobileToggle._hasExplicitIcon = false
	MobileToggle._isBrandLogo = true
	MobileToggle._hasExplicitSize = false
	MobileToggle._size = DEFAULT_LOGO_SIZE
	MobileToggle._cornerRadius = 0
	MobileToggle._draggable = true
	MobileToggle._snapToEdge = false
	MobileToggle._hideWhenOpen = false
	MobileToggle._lowercase = true
	MobileToggle._showDot = true
	MobileToggle._dotColor = nil
	MobileToggle._accentColor = nil
	MobileToggle._iconColor = nil
	MobileToggle._isWindowOpen = false
	MobileToggle._hasCustomPosition = false
	MobileToggle._onPositionChanged = nil
	MobileToggle._onToggle = nil
	MobileToggle._lastHiddenWhileOpen = false
	table.clear(MobileToggle._stateListeners)
	Registry.mobileToggleFrame = nil
end

return MobileToggle
