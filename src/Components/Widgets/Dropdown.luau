--!strict

local Services = require("../../Core/Services")
local Registry = require("../../Core/Registry")
local Input = require("../../Core/Input")
local Layout = require("../../Core/Layout")
local Theme = require("../../Core/Theme")
local Overlay = require("../../Core/Overlay")
local Common = require("../Common")
local Shared = require("./Shared")
local Types = require("../../Types")

local Dropdown = {}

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

function Dropdown.addDropdown(widgetContext: Shared.WidgetContext, idx: string, config: Types.DropdownConfig)
	local isMulti = config.Multi == true
	local isCompact = config.Compact == true
	local maxVisibleItems = config.MaxVisibleItems or 8
	local preserveValueCase = if config.PreserveValueCase ~= nil
		then config.PreserveValueCase == true
		else config.SpecialType == "Player"
	local function formatValueText(rawValue: string): string
		return if preserveValueCase then rawValue else Common.formatText(rawValue)
	end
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
		Default = if isMulti then table.clone(initialValue) else initialValue,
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
		ZIndex = Registry.zLayers.Base + 4,
		Parent = dropdownInner,
	}, {
		TextColor3 = "TextSecondary",
	}, "Mono") :: TextLabel
	Common.applyTextStroke(chevron)

	local activeTextSize = config.TextSize
	local activeFontRole = config.FontRole
	local dropdownTextTargets: { GuiObject } = if dropTitle
		then { dropTitle, valueLabel }
		else { valueLabel }
	Shared.applyOptionalTypography(dropdownTextTargets, activeTextSize, activeFontRole)

	local lastSummaryTextSize = valueLabel.TextSize
	local lastSummaryFont = valueLabel.FontFace
	local syncDropdownLayout = Shared.bindTitledBoxLayout(row, dropTitle, dropdownOuter, function()
		return math.max(valueLabel.TextSize, chevron.TextSize)
	end, function()
		if valueLabel.TextSize ~= lastSummaryTextSize or valueLabel.FontFace ~= lastSummaryFont then
			lastSummaryTextSize = valueLabel.TextSize
			lastSummaryFont = valueLabel.FontFace
			if isMulti and next(dropdownObject.Value) ~= nil then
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
				else formatValueText(tostring(dropdownObject.Value))
			local isPlaceholder = valueLabel.Text == "--"
			Theme.register(valueLabel, {
				TextColor3 = if isPlaceholder then "TextMuted" else "TextPrimary",
			})
			return
		end

		local selected: { string } = {}
		for _, itemName in dropdownObject.Values do
			if dropdownObject.Value[itemName] then
				table.insert(selected, formatValueText(itemName))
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
		else
			local nextValue: any
			if newValue == nil then
				nextValue = if config.AllowNull then nil else dropdownObject.Values[1]
			elseif table.find(dropdownObject.Values, newValue) ~= nil then
				nextValue = newValue
			else
				return
			end
			if dropdownObject.Value == nextValue then
				return
			end
			dropdownObject.Value = nextValue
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
		Shared.destroyPopoverFrame(menuToClose)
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

	local searchEntry = Shared.registerSearchEntry(widgetContext, config.Text or idx, row)

	function dropdownObject:SetText(newText: string)
		if dropTitle ~= nil then
			dropTitle.Text = Common.formatText(newText)
		end
		Shared.updateSearchEntry(widgetContext, searchEntry, newText)
	end

	function dropdownObject:OnChanged(callback: (value: any) -> ())
		dropdownObject.Changed = callback
	end

	function dropdownObject:SetVisible(visible: boolean)
		local shouldShow = Common.setRowVisible(row, visible)
		if not shouldShow then
			Shared.dismissRegisteredPopover(activeListOuter, closeMenu)
		end
	end

	function dropdownObject:SetTextSize(size: number?): boolean
		local ok = Shared.setTargetsTextSize(dropdownTextTargets, size, syncDropdownLayout)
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
			Shared.dismissRegisteredPopover(activeListOuter, closeMenu)
			return
		end

		local overlayLayer = Registry.overlayLayer
		if not overlayLayer then
			return
		end

		local viewportSize = Common.getViewportSize(overlayLayer) or overlayLayer.AbsoluteSize
		local customMenuWidth: number? = if type(config.MenuWidth) == "number" and config.MenuWidth == config.MenuWidth
			then math.clamp(math.round(config.MenuWidth), 96, 600)
			else nil
		local resolvedMenuWidth = customMenuWidth or math.max(150, dropdownOuter.AbsoluteSize.X)
		if viewportSize.X > 0 then
			resolvedMenuWidth = math.min(resolvedMenuWidth, math.max(120, viewportSize.X - 16))
		end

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

		local densityMetrics = Layout.getDensityMetrics()
		activeListOuter = listOuter
		Overlay.tween(chevron, 0.12, { Rotation = 180 })
		Common.tweenBorderToken(dropdownStroke, "Color", "AccentPrimary")
		Overlay.registerPopover(
			listOuter,
			closeMenu,
			trigger,
			Input.getPrimaryPointerType()
		)

		local searchBox: TextBox? = nil
		local filterHeight = 0
		local showFilter = config.Searchable == true or (config.Searchable ~= false and #dropdownObject.Values > 6)
		if showFilter then
			local filterTextSize = Theme.getScaledTextSize(11, nil, config.FilterTextSize)
			if type(config.FilterHeight) == "number" and config.FilterHeight == config.FilterHeight then
				filterHeight = math.clamp(math.round(config.FilterHeight), 16, 48)
			else
				filterHeight = Common.computeLineHeight(filterTextSize, 9, densityMetrics.boxMinHeight)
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
				Active = true,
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
			Overlay.bindPopoverTextBox(listOuter, searchBox :: TextBox)
		end

		local optionTextSize = Theme.getScaledTextSize(12, if activeFontRole then nil else "Label", activeTextSize)
		local optionHeight = Common.computeLineHeight(optionTextSize, 8, densityMetrics.dropdownOptionMinHeight)
		local function computeScrollHeight(): number
			local rawHeight = math.min(maxVisibleItems * optionHeight, math.max(optionHeight, #dropdownObject.Values * optionHeight))
			local layerHeight = viewportSize.Y
			if layerHeight > 0 then
				local topSafeMargin = math.max(8, Layout.getTopSafeInset() + 8)
				local maxAvailable = math.max(optionHeight, layerHeight - filterHeight - topSafeMargin - 24)
				return math.min(rawHeight, maxAvailable)
			end
			return rawHeight
		end

		-- Host owns list height so the overflow cue can pin to the viewport edge instead of scrolling with the canvas.
		local scrollHost = Theme.create("Frame", {
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, computeScrollHeight()),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 2,
			Parent = listInner,
		}) :: Frame
		-- TextMuted at 0.35 transparency keeps the thumb at ~3:1 against BgElevated (WCAG 1.4.11).
		local scroll = Theme.create("ScrollingFrame", {
			Size = UDim2.fromScale(1, 1),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ElasticBehavior = Enum.ElasticBehavior.Never,
			ScrollBarThickness = math.max(4, densityMetrics.scrollBarThickness),
			ScrollBarImageTransparency = 0.35,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Popover + 2,
			Parent = scrollHost,
		}, {
			ScrollBarImageColor3 = "TextMuted",
		}) :: ScrollingFrame
		Common.addListLayout(scroll, 0)

		local overflowCue = Theme.create("Frame", {
			Name = "OverflowCue",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundTransparency = 0.6,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = Registry.zLayers.Popover + 4,
			Parent = scrollHost,
		}, {
			BackgroundColor3 = "TextMuted",
		}) :: Frame

		-- 1px tolerance absorbs fractional canvas sizes so the cue never lingers at the true bottom.
		local function syncOverflowCue()
			overflowCue.Visible = scroll.CanvasPosition.Y + scroll.AbsoluteWindowSize.Y < scroll.AbsoluteCanvasSize.Y - 1
		end
		scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(syncOverflowCue)
		scroll:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(syncOverflowCue)
		scroll:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(syncOverflowCue)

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

			local preparedQuery = Common.prepareSearchQuery(query)
			local visibleCount = 0
			for _, item in itemRows do
				local matchScore = Common.scorePreparedSearch(preparedQuery, item.lowerName, item.tokens)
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
					Text = formatValueText(itemName),
					TextSize = 12,
					FontFace = Theme.Fonts.Primary,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = Registry.zLayers.Popover + 3,
					Parent = scroll,
				}) :: TextButton
				Common.applyTextStroke(optionButton)
				Common.addPadding(optionButton, 0, 6, 0, if isMulti then 20 else 8)
				Shared.applyOptionalTypography({ optionButton }, activeTextSize, activeFontRole)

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
					if not Input.hasHoverPointer() then
						return
					end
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
						Shared.dismissRegisteredPopover(listOuter, closeMenu)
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
			local scrollHeight = computeScrollHeight()
			scrollHost.Size = UDim2.new(1, 0, 0, scrollHeight)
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
	widgetContext.library.Options[idx] = dropdownObject
	return dropdownObject
end

return Dropdown
