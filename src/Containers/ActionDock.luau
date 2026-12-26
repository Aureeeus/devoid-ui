--!strict

local Registry = require("../Core/Registry")
local Input = require("../Core/Input")
local Layout = require("../Core/Layout")
local Theme = require("../Core/Theme")
local Common = require("../Components/Common")
local Types = require("../Types")

local VIEWPORT_MARGIN = 8

local ActionDock = {
	_outer = nil :: Frame?,
	_inner = nil :: Frame?,
	_outerStroke = nil :: UIStroke?,
	_accentRule = nil :: Frame?,
	_contentWrap = nil :: Frame?,
	_contentLayout = nil :: UIListLayout?,
	_dragHandle = nil :: Frame?,
	_dragDotsLayout = nil :: UIListLayout?,
	_chipContainer = nil :: Frame?,
	_chipLayout = nil :: UIListLayout?,
	_floatingLayer = nil :: Frame?,
	_mode = "Auto" :: Types.ActionDockMode,
	_layout = "Dock" :: Types.ActionDockLayout,
	_locked = true,
	_orientation = "Horizontal" :: Types.ActionDockOrientation,
	_draggable = true,
	_showMode = false,
	_lowercase = true,
	_buttonHeight = 36,
	_minButtonWidth = 56,
	_spacing = 4,
	_textSize = 11,
	_fontRole = "Mono" :: Types.FontRole,
	_accentColor = nil :: Color3?,
	_hasCustomPosition = false,
	_floatingPositions = {} :: { [string]: UDim2 },
	_pinnedCount = 0,
	_nextOrder = 0,
	_onPositionChanged = nil :: ((position: UDim2) -> ())?,
	_onButtonPositionChanged = nil :: ((idx: string, position: UDim2) -> ())?,
	_unsubscribeInputMode = nil :: (() -> ())?,
}

local function isUDim2Like(value: any): boolean
	return typeof(value) == "UDim2"
		or (type(value) == "table" and value.X ~= nil and value.Y ~= nil)
end

local function getTopSafeMargin(): number
	return math.max(VIEWPORT_MARGIN, Layout.getTopSafeInset() + VIEWPORT_MARGIN)
end

local function isFloatingEditMode(): boolean
	return ActionDock._layout == "Floating" and not ActionDock._locked and ActionDock._draggable
end

local function getFloatingChipSize(entry: any): Vector2
	local absSize = entry.chipOuter.AbsoluteSize
	local width = if absSize ~= nil and absSize.X > 0
		then math.max(ActionDock._minButtonWidth, absSize.X)
		else ActionDock._minButtonWidth
	return Vector2.new(width, ActionDock._buttonHeight)
end

-- Place unpositioned floating buttons in the right thumb zone above Roblox jump controls, wrapping left into columns.
local function computeDefaultFloatingPosition(slotIndex: number, viewport: Vector2?): UDim2
	local stepY = ActionDock._buttonHeight + ActionDock._spacing
	local topSafe = getTopSafeMargin()
	local usableH = if viewport ~= nil and viewport.Y > 0
		then math.max(stepY, viewport.Y - topSafe - 96 - VIEWPORT_MARGIN)
		else (stepY * 4)
	local maxRows = math.max(1, math.floor((usableH + ActionDock._spacing) / stepY))
	local col = math.floor(slotIndex / maxRows)
	local row = slotIndex % maxRows
	local colStepX = ActionDock._minButtonWidth + ActionDock._spacing + 8
	return UDim2.new(
		1,
		-(ActionDock._minButtonWidth + 16 + col * colStepX),
		1,
		-(96 + (row + 1) * ActionDock._buttonHeight + row * ActionDock._spacing)
	)
end

local function applyFloatingPosition(entry: any)
	local chipOuter = entry.chipOuter
	local viewport = Common.getViewportSize(ActionDock._floatingLayer or chipOuter)
	local idx = tostring(entry.keyPicker.Idx)
	local candidate = ActionDock._floatingPositions[idx]
		or computeDefaultFloatingPosition(entry.slotIndex, viewport)
	chipOuter.Position = Common.clampFramePosition(
		chipOuter,
		candidate,
		getFloatingChipSize(entry),
		viewport,
		VIEWPORT_MARGIN,
		getTopSafeMargin()
	)
end

local function getOrderedEntries(): { any }
	local ordered: { any } = {}
	for _, entry in Registry.actionDockEntries do
		table.insert(ordered, entry)
	end
	table.sort(ordered, function(left, right)
		return left.order < right.order
	end)
	return ordered
end

local function syncChipMounting()
	local targetParent: Frame? = if ActionDock._layout == "Floating"
		then ActionDock._floatingLayer
		else ActionDock._chipContainer
	if not targetParent then
		return
	end
	local ordered = getOrderedEntries()
	for index, entry in ordered do
		entry.slotIndex = index - 1
		entry.chipOuter.AnchorPoint = Vector2.zero
		entry.chipOuter.LayoutOrder = entry.order
		if entry.chipOuter.Parent ~= targetParent then
			entry.chipOuter.Parent = targetParent
		end
		if ActionDock._layout == "Floating" then
			applyFloatingPosition(entry)
		end
	end
end

local function formatChipText(keyPicker: any): string
	local rawName = tostring(keyPicker.Text or keyPicker.Idx)
	local baseText = if ActionDock._lowercase then string.lower(rawName) else rawName
	if not ActionDock._showMode then
		return baseText
	end
	local rawMode = tostring(keyPicker.Mode or "Toggle")
	local modeText = if ActionDock._lowercase then string.lower(rawMode) else rawMode
	return baseText .. " · " .. modeText
end

local function syncDockLayout()
	local contentLayout = ActionDock._contentLayout
	local chipLayout = ActionDock._chipLayout
	local dragHandle = ActionDock._dragHandle
	local dragDotsLayout = ActionDock._dragDotsLayout
	local isVertical = ActionDock._orientation == "Vertical"

	if contentLayout then
		contentLayout.FillDirection = if isVertical
			then Enum.FillDirection.Vertical
			else Enum.FillDirection.Horizontal
	end
	if chipLayout then
		chipLayout.FillDirection = if isVertical
			then Enum.FillDirection.Vertical
			else Enum.FillDirection.Horizontal
		chipLayout.Padding = UDim.new(0, ActionDock._spacing)
	end
	if dragHandle then
		dragHandle.Size = if isVertical
			then UDim2.new(1, 0, 0, 14)
			else UDim2.fromOffset(14, ActionDock._buttonHeight)
	end
	if dragDotsLayout then
		dragDotsLayout.FillDirection = if isVertical
			then Enum.FillDirection.Horizontal
			else Enum.FillDirection.Vertical
	end
	if ActionDock._accentRule then
		Common.applyOptionalColor(ActionDock._accentRule, "BackgroundColor3", ActionDock._accentColor, "AccentPrimary")
	end
end

local function applyChipStyle(entry: any)
	entry.chipOuter.Size = UDim2.fromOffset(ActionDock._minButtonWidth, ActionDock._buttonHeight)
	entry.sizeConstraint.MinSize = Vector2.new(math.max(0, ActionDock._minButtonWidth - 2), 0)
	entry.label.TextSize = ActionDock._textSize
	Theme.registerFont(entry.label, ActionDock._fontRole)
end

local function applyChipState(entry: any)
	local keyPicker = entry.keyPicker
	local isActive = keyPicker:GetState() == true
	entry.label.Text = formatChipText(keyPicker)

	if isFloatingEditMode() then
		Theme.register(entry.chipInner, { BackgroundColor3 = "BgElevated" })
		Theme.register(entry.chipOuterStroke, { Color = "StatusWarning" })
		Theme.register(entry.label, { TextColor3 = "TextPrimary" })
		Theme.register(entry.statusRail, { BackgroundColor3 = "StatusWarning" })
		return
	end

	if isActive then
		Theme.register(entry.chipInner, { BackgroundColor3 = "BgHover" })
		Theme.register(entry.chipOuterStroke, { Color = "AccentPrimary" })
		Theme.register(entry.label, { TextColor3 = "TextPrimary" })
		Common.applyOptionalColor(entry.statusRail, "BackgroundColor3", ActionDock._accentColor, "AccentPrimary")
	else
		Theme.register(entry.chipInner, { BackgroundColor3 = "BgElevated" })
		Theme.register(entry.chipOuterStroke, { Color = "BorderOuter" })
		Theme.register(entry.label, { TextColor3 = "TextSecondary" })
		Theme.register(entry.statusRail, { BackgroundColor3 = "BorderStrong" })
	end
end

local function refreshAllChips()
	syncDockLayout()
	for _, entry in Registry.actionDockEntries do
		applyChipStyle(entry)
		applyChipState(entry)
		if ActionDock._layout == "Floating" then
			applyFloatingPosition(entry)
		end
	end
end

local function releaseActiveChipTouch(entry: any)
	local activeInput = entry.activeInput
	if activeInput == nil then
		return
	end
	entry.activeInput = nil
	if Registry.activeTouchReleases[activeInput] ~= nil then
		Registry.activeTouchReleases[activeInput] = nil
	end
	if entry.keyPicker.Mode == "Hold" or entry.keyPicker.Mode == "Keypress" then
		entry.keyPicker:_triggerEnded()
	end
end

local function releaseAllActiveTouches()
	for _, entry in Registry.actionDockEntries do
		releaseActiveChipTouch(entry)
	end
end

local function releaseFloatingDrag()
	local owner = Registry.activeDragOwner
	if owner == nil then
		return
	end
	for _, entry in Registry.actionDockEntries do
		if entry.chipOuter == owner then
			Registry.endDrag(owner)
			return
		end
	end
end

local function startFloatingDrag(entry: any, input: InputObject)
	local chipOuter = entry.chipOuter
	local dragStartX = input.Position.X
	local dragStartY = input.Position.Y
	local startPosition = chipOuter.Position
	local idx = tostring(entry.keyPicker.Idx)
	local dragEnded = false

	Registry.beginDrag(chipOuter, function(pointerX: number, pointerY: number)
		local candidate = UDim2.new(
			startPosition.X.Scale,
			startPosition.X.Offset + (pointerX - dragStartX),
			startPosition.Y.Scale,
			startPosition.Y.Offset + (pointerY - dragStartY)
		)
		chipOuter.Position = Common.clampFramePosition(
			chipOuter,
			candidate,
			getFloatingChipSize(entry),
			Common.getViewportSize(ActionDock._floatingLayer or chipOuter),
			VIEWPORT_MARGIN,
			getTopSafeMargin()
		)
	end, function()
		if dragEnded or Registry.isUnloaded then
			return
		end
		dragEnded = true
		local endPosition = chipOuter.Position
		if not Common.positionsEqual(endPosition, startPosition) then
			ActionDock._floatingPositions[idx] = endPosition
			if ActionDock._onButtonPositionChanged ~= nil then
				ActionDock._onButtonPositionChanged(idx, endPosition)
			end
		end
	end, input)
end

local function destroyChipEntry(keyPicker: any)
	local entry = Registry.actionDockEntries[keyPicker]
	if entry == nil then
		return
	end
	Registry.endDrag(entry.chipOuter)
	Registry.actionDockEntries[keyPicker] = nil
	ActionDock._pinnedCount = math.max(0, ActionDock._pinnedCount - 1)
	releaseActiveChipTouch(entry)
	Theme.unbindSubtree(entry.chipOuter)
	if entry.chipOuter.Parent ~= nil then
		entry.chipOuter:Destroy()
	end
	if ActionDock._layout == "Floating" then
		syncChipMounting()
	end
end

local function createChipEntry(keyPicker: any): any?
	local targetParent: Frame? = if ActionDock._layout == "Floating"
		then ActionDock._floatingLayer
		else ActionDock._chipContainer
	if not targetParent then
		return nil
	end

	ActionDock._nextOrder += 1
	local chipOuter, chipInner, chipOuterStroke = Common.createLinoriaBox(
		targetParent,
		UDim2.fromOffset(ActionDock._minButtonWidth, ActionDock._buttonHeight),
		nil,
		"BgElevated",
		Registry.zLayers.Hud + 6,
		true,
		true,
		0
	)
	chipOuter.Name = "ActionChip_" .. tostring(keyPicker.Idx)
	chipOuter.LayoutOrder = ActionDock._nextOrder
	chipOuter.AutomaticSize = Enum.AutomaticSize.X

	chipInner.Size = UDim2.new(0, 0, 1, 0)
	chipInner.AutomaticSize = Enum.AutomaticSize.X
	chipInner.ClipsDescendants = true

	local statusRail = Theme.create("Frame", {
		Name = "StatusRail",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(0, 2, 1, 0),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Hud + 8,
		Parent = chipInner,
	}, {
		BackgroundColor3 = "BorderStrong",
	}) :: Frame

	local label = Theme.create("TextLabel", {
		Name = "ChipLabel",
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "",
		TextSize = ActionDock._textSize,
		FontFace = Theme.Fonts[ActionDock._fontRole] or Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = Registry.zLayers.Hud + 8,
		Parent = chipInner,
	}, {
		TextColor3 = "TextSecondary",
	}, ActionDock._fontRole) :: TextLabel
	Common.applyTextStroke(label)
	Common.addPadding(label, 0, 10, 0, 10)

	-- Keep MinButtonWidth on ChipLabel so ChipInner (AutomaticSize.X) stretches edge-to-edge inside ChipOuter's border.
	local sizeConstraint = Theme.create("UISizeConstraint", {
		MinSize = Vector2.new(math.max(0, ActionDock._minButtonWidth - 2), 0),
		Parent = label,
	}) :: UISizeConstraint

	local hitButton = Theme.create("TextButton", {
		Name = "ChipButton",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Active = true,
		Text = "",
		ZIndex = Registry.zLayers.Hud + 9,
		Parent = chipInner,
	}) :: TextButton

	local entry: any = {
		keyPicker = keyPicker,
		order = ActionDock._nextOrder,
		slotIndex = 0,
		chipOuter = chipOuter,
		chipInner = chipInner,
		chipOuterStroke = chipOuterStroke,
		sizeConstraint = sizeConstraint,
		statusRail = statusRail,
		label = label,
		hitButton = hitButton,
		activeInput = nil :: InputObject?,
	}

	hitButton.InputBegan:Connect(function(input)
		if not Input.isPrimaryPointer(input.UserInputType) then
			return
		end
		if isFloatingEditMode() then
			startFloatingDrag(entry, input)
			return
		end
		if keyPicker.Mode == "Always" then
			return
		end
		if keyPicker.Mode == "Toggle" then
			keyPicker:_triggerBegan()
			return
		end
		if entry.activeInput ~= nil and entry.activeInput ~= input then
			releaseActiveChipTouch(entry)
		end
		entry.activeInput = input
		Registry.activeTouchReleases[input] = function()
			if entry.activeInput == input then
				entry.activeInput = nil
			end
			keyPicker:_triggerEnded()
		end
		keyPicker:_triggerBegan()
	end)

	Registry.actionDockEntries[keyPicker] = entry
	ActionDock._pinnedCount += 1
	applyChipStyle(entry)
	syncChipMounting()
	applyChipState(entry)
	return entry
end

function ActionDock.syncVisibility()
	local outer = ActionDock._outer
	if not outer then
		return
	end
	local mode = ActionDock._mode
	local allowedByMode = (mode == "Always") or (mode == "Auto" and Input.isTouchMode())
	local hasPinned = ActionDock._pinnedCount > 0
	outer.Visible = allowedByMode and hasPinned and ActionDock._layout == "Dock"
	if ActionDock._floatingLayer then
		ActionDock._floatingLayer.Visible = allowedByMode and hasPinned and ActionDock._layout == "Floating"
	end
end

function ActionDock.syncKeybind(keyPicker: any)
	if keyPicker.NoUI or ActionDock._outer == nil or Registry.isUnloaded then
		return
	end
	if keyPicker.Pinned == true then
		local entry = Registry.actionDockEntries[keyPicker]
		if entry == nil then
			createChipEntry(keyPicker)
		else
			applyChipState(entry)
		end
	else
		destroyChipEntry(keyPicker)
	end
	ActionDock.syncVisibility()
end

function ActionDock.getPinnedIndexes(): { string }
	local ordered = getOrderedEntries()
	local indexes: { string } = table.create(#ordered)
	for index, entry in ordered do
		indexes[index] = tostring(entry.keyPicker.Idx)
	end
	return indexes
end

function ActionDock.setLayout(layout: Types.ActionDockLayout): boolean
	if layout ~= "Dock" and layout ~= "Floating" then
		return false
	end
	if ActionDock._layout == layout then
		return true
	end
	releaseFloatingDrag()
	releaseAllActiveTouches()
	ActionDock._layout = layout
	syncChipMounting()
	refreshAllChips()
	ActionDock.syncVisibility()
	return true
end

function ActionDock.getLayout(): Types.ActionDockLayout
	return ActionDock._layout
end

function ActionDock.setLocked(locked: boolean)
	local nextLocked = locked == true
	if ActionDock._locked == nextLocked then
		return
	end
	if nextLocked then
		releaseFloatingDrag()
	else
		releaseAllActiveTouches()
	end
	ActionDock._locked = nextLocked
	refreshAllChips()
end

function ActionDock.isLocked(): boolean
	return ActionDock._locked
end

function ActionDock.setButtonPosition(idx: string, position: UDim2): boolean
	if type(idx) ~= "string" or idx == "" or not isUDim2Like(position) then
		return false
	end
	ActionDock._floatingPositions[idx] = position
	if ActionDock._layout == "Floating" then
		for _, entry in Registry.actionDockEntries do
			if tostring(entry.keyPicker.Idx) == idx then
				applyFloatingPosition(entry)
				ActionDock._floatingPositions[idx] = entry.chipOuter.Position
				break
			end
		end
	end
	return true
end

function ActionDock.getButtonPositions(): { [string]: UDim2 }
	return table.clone(ActionDock._floatingPositions)
end

function ActionDock.resetButtonPositions()
	releaseFloatingDrag()
	table.clear(ActionDock._floatingPositions)
	if ActionDock._layout == "Floating" then
		syncChipMounting()
	end
end

function ActionDock.setVisibility(modeOrVisible: boolean | Types.ActionDockMode): boolean
	local normalized = Common.normalizeVisibilityMode(modeOrVisible)
	if normalized == nil then
		return false
	end
	ActionDock._mode = normalized
	ActionDock.syncVisibility()
	return true
end

function ActionDock.clampToViewport()
	if ActionDock._layout == "Floating" then
		for _, entry in Registry.actionDockEntries do
			applyFloatingPosition(entry)
		end
		return
	end
	local outer = ActionDock._outer
	if not outer then
		return
	end
	local candidatePosition = if not ActionDock._hasCustomPosition
		then UDim2.new(0.5, 0, 1, -68)
		else outer.Position
	outer.Position = Common.clampFramePosition(
		outer,
		candidatePosition,
		nil,
		Common.getViewportSize(outer),
		VIEWPORT_MARGIN,
		getTopSafeMargin()
	)
end

function ActionDock.configure(config: Types.ActionDockConfig)
	if type(config) ~= "table" then
		return
	end

	local chipsDirty = false

	if config.Enabled ~= nil then
		local normalized = Common.normalizeVisibilityMode(config.Enabled)
		if normalized ~= nil then
			ActionDock._mode = normalized
		end
	end
	if config.Layout == "Dock" or config.Layout == "Floating" then
		if ActionDock._layout ~= config.Layout then
			releaseFloatingDrag()
			releaseAllActiveTouches()
			ActionDock._layout = config.Layout
			syncChipMounting()
			chipsDirty = true
		end
	end
	if config.Locked ~= nil then
		local nextLocked = config.Locked == true
		if ActionDock._locked ~= nextLocked then
			if nextLocked then
				releaseFloatingDrag()
			else
				releaseAllActiveTouches()
			end
			ActionDock._locked = nextLocked
			chipsDirty = true
		end
	end
	if config.Orientation == "Horizontal" or config.Orientation == "Vertical" then
		if ActionDock._orientation ~= config.Orientation then
			ActionDock._orientation = config.Orientation
			chipsDirty = true
		end
	end
	if config.Draggable ~= nil then
		local nextDraggable = config.Draggable == true
		if ActionDock._draggable ~= nextDraggable then
			if not nextDraggable then
				releaseFloatingDrag()
			end
			ActionDock._draggable = nextDraggable
			if ActionDock._layout == "Floating" then
				chipsDirty = true
			end
		end
	end
	if config.ShowMode ~= nil then
		local nextShowMode = config.ShowMode == true
		if ActionDock._showMode ~= nextShowMode then
			ActionDock._showMode = nextShowMode
			chipsDirty = true
		end
	end
	if config.Lowercase ~= nil then
		local nextLowercase = config.Lowercase == true
		if ActionDock._lowercase ~= nextLowercase then
			ActionDock._lowercase = nextLowercase
			chipsDirty = true
		end
	end
	if Common.isFiniteNumber(config.ButtonHeight) then
		local clamped = math.clamp(math.round(config.ButtonHeight :: number), 28, 56)
		if ActionDock._buttonHeight ~= clamped then
			ActionDock._buttonHeight = clamped
			chipsDirty = true
		end
	end
	if Common.isFiniteNumber(config.MinButtonWidth) then
		local clamped = math.clamp(math.round(config.MinButtonWidth :: number), 40, 140)
		if ActionDock._minButtonWidth ~= clamped then
			ActionDock._minButtonWidth = clamped
			chipsDirty = true
		end
	end
	if Common.isFiniteNumber(config.Spacing) then
		local clamped = math.clamp(math.round(config.Spacing :: number), 2, 12)
		if ActionDock._spacing ~= clamped then
			ActionDock._spacing = clamped
			chipsDirty = true
		end
	end
	if Common.isFiniteNumber(config.TextSize) then
		local clamped = math.clamp(math.round(config.TextSize :: number), 9, 18)
		if ActionDock._textSize ~= clamped then
			ActionDock._textSize = clamped
			chipsDirty = true
		end
	end
	if config.FontRole ~= nil and Theme.Fonts[config.FontRole] ~= nil then
		if ActionDock._fontRole ~= config.FontRole then
			ActionDock._fontRole = config.FontRole
			chipsDirty = true
		end
	end
	if config.AccentColor ~= nil then
		ActionDock._accentColor = config.AccentColor
		chipsDirty = true
	end
	if config.OnPositionChanged ~= nil then
		ActionDock._onPositionChanged = config.OnPositionChanged
	end
	if config.OnButtonPositionChanged ~= nil then
		ActionDock._onButtonPositionChanged = config.OnButtonPositionChanged
	end
	if type(config.ButtonPositions) == "table" then
		for idx, pos in config.ButtonPositions do
			if type(idx) == "string" and idx ~= "" and isUDim2Like(pos) then
				ActionDock._floatingPositions[idx] = pos
			end
		end
		if ActionDock._layout == "Floating" then
			chipsDirty = true
		end
	end

	if chipsDirty then
		refreshAllChips()
	end

	if config.Position ~= nil and ActionDock._outer then
		ActionDock._hasCustomPosition = true
		ActionDock._outer.Position = config.Position
		ActionDock.clampToViewport()
	end

	ActionDock.syncVisibility()
end

function ActionDock.init(hudLayer: Frame)
	if ActionDock._outer ~= nil and ActionDock._outer.Parent ~= nil then
		return
	end

	local outer, inner, outerStroke = Common.createLinoriaBox(
		hudLayer,
		UDim2.fromOffset(0, 0),
		UDim2.new(0.5, 0, 1, -68),
		"BgSidebar",
		Registry.zLayers.Hud + 5,
		false,
		true,
		0
	)
	outer.Name = "ActionDock"
	outer.AnchorPoint = Vector2.new(0.5, 1)
	outer.AutomaticSize = Enum.AutomaticSize.XY
	outer.Visible = false
	inner.Name = "ActionDockInner"
	inner.Size = UDim2.fromOffset(0, 0)
	inner.AutomaticSize = Enum.AutomaticSize.XY
	inner.ClipsDescendants = true
	Common.addHudDepth(inner)

	local accentRule = Common.addAccentRule(
		inner,
		"AccentRule",
		UDim2.fromOffset(0, 0),
		UDim2.new(1, 0, 0, Common.HEADER_RULE_THICKNESS),
		Registry.zLayers.Hud + 8
	)

	local contentWrap = Theme.create("Frame", {
		Name = "DockContent",
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Hud + 6,
		Parent = inner,
	}) :: Frame
	Common.addPadding(contentWrap, 6, 6, 6, 6)
	local contentLayout = Common.addListLayout(contentWrap, 6, Enum.FillDirection.Horizontal)
	contentLayout.VerticalAlignment = Enum.VerticalAlignment.Center

	local dragHandle = Theme.create("Frame", {
		Name = "DragHandle",
		LayoutOrder = 0,
		Size = UDim2.fromOffset(14, ActionDock._buttonHeight),
		BackgroundTransparency = 1,
		Active = true,
		ZIndex = Registry.zLayers.Hud + 7,
		Parent = contentWrap,
	}) :: Frame
	local dragDotsLayout = Common.addListLayout(dragHandle, 3, Enum.FillDirection.Vertical)
	dragDotsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	dragDotsLayout.VerticalAlignment = Enum.VerticalAlignment.Center

	for dotIndex = 1, 3 do
		Theme.create("Frame", {
			Name = "GripDot_" .. tostring(dotIndex),
			LayoutOrder = dotIndex,
			Size = UDim2.fromOffset(2, 2),
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Hud + 8,
			Parent = dragHandle,
		}, {
			BackgroundColor3 = "TextMuted",
		})
	end

	local chipContainer = Theme.create("Frame", {
		Name = "ChipContainer",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Hud + 6,
		Parent = contentWrap,
	}) :: Frame
	local chipLayout = Common.addListLayout(chipContainer, ActionDock._spacing, Enum.FillDirection.Horizontal)
	chipLayout.VerticalAlignment = Enum.VerticalAlignment.Center

	ActionDock._outer = outer
	ActionDock._inner = inner
	ActionDock._outerStroke = outerStroke
	ActionDock._accentRule = accentRule
	ActionDock._contentWrap = contentWrap
	ActionDock._contentLayout = contentLayout
	ActionDock._dragHandle = dragHandle
	ActionDock._dragDotsLayout = dragDotsLayout
	ActionDock._chipContainer = chipContainer
	ActionDock._chipLayout = chipLayout

	local floatingLayer = Theme.create("Frame", {
		Name = "ActionDockFloating",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = Registry.zLayers.Hud + 5,
		Parent = hudLayer,
	}) :: Frame
	ActionDock._floatingLayer = floatingLayer

	Registry.actionDockFrame = outer

	Common.bindHoverHighlight(dragHandle, outerStroke, "AccentPrimary")
	Common.makeDraggable(dragHandle, outer, function()
		return ActionDock._draggable
	end, nil, function()
		ActionDock._hasCustomPosition = true
	end, function(position: UDim2)
		if ActionDock._onPositionChanged ~= nil then
			ActionDock._onPositionChanged(position)
		end
	end)

	ActionDock._unsubscribeInputMode = Input.onModeChanged(function()
		ActionDock.syncVisibility()
	end)

	syncDockLayout()
	ActionDock.syncVisibility()
end

function ActionDock.reset()
	if ActionDock._unsubscribeInputMode ~= nil then
		ActionDock._unsubscribeInputMode()
		ActionDock._unsubscribeInputMode = nil
	end
	for keyPicker in table.clone(Registry.actionDockEntries) do
		destroyChipEntry(keyPicker)
	end
	table.clear(Registry.actionDockEntries)
	table.clear(Registry.activeTouchReleases)

	ActionDock._outer = nil
	ActionDock._inner = nil
	ActionDock._outerStroke = nil
	ActionDock._accentRule = nil
	ActionDock._contentWrap = nil
	ActionDock._contentLayout = nil
	ActionDock._dragHandle = nil
	ActionDock._dragDotsLayout = nil
	ActionDock._chipContainer = nil
	ActionDock._chipLayout = nil
	ActionDock._floatingLayer = nil
	ActionDock._mode = "Auto"
	ActionDock._layout = "Dock"
	ActionDock._locked = true
	ActionDock._orientation = "Horizontal"
	ActionDock._draggable = true
	ActionDock._showMode = false
	ActionDock._lowercase = true
	ActionDock._buttonHeight = 36
	ActionDock._minButtonWidth = 56
	ActionDock._spacing = 4
	ActionDock._textSize = 11
	ActionDock._fontRole = "Mono"
	ActionDock._accentColor = nil
	ActionDock._hasCustomPosition = false
	table.clear(ActionDock._floatingPositions)
	ActionDock._pinnedCount = 0
	ActionDock._nextOrder = 0
	ActionDock._onPositionChanged = nil
	ActionDock._onButtonPositionChanged = nil
	Registry.actionDockFrame = nil
end

return ActionDock
