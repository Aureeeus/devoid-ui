--!strict

local Registry = require("../Core/Registry")
local Input = require("../Core/Input")
local Theme = require("../Core/Theme")
local Overlay = require("../Core/Overlay")
local Icons = require("../Core/Icons")
local Common = require("../Components/Common")
local Groupbox = require("./Groupbox")
local Tabbox = require("./Tabbox")

local Tab = {}

local function resolveFallbackGlyph(tabName: string, iconSource: string?): string
	if type(iconSource) == "string" and #iconSource > 0 and #iconSource <= 2 then
		return Common.formatText(iconSource)
	end
	local firstChar = string.sub(tabName, 1, 1)
	if firstChar ~= "" then
		return Common.formatText(firstChar)
	end
	return "•"
end

function Tab.new(
	library: any,
	sidebarList: GuiObject,
	pagesRoot: GuiObject,
	sectionName: string,
	tabName: string,
	iconSource: string?,
	layoutOrder: number,
	onSelect: (tabObject: any) -> (),
	onVisibilityChanged: ((tabObject: any, visible: boolean) -> ())?
)
	local displayTabName = Common.formatText(tabName)

	local navButton = Theme.create("TextButton", {
		Name = "Nav_" .. tabName,
		LayoutOrder = layoutOrder,
		Size = UDim2.new(1, 0, 0, 58),
		AutoButtonColor = false,
		Text = "",
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Sidebar + 1,
		Parent = sidebarList,
	}, {
		BackgroundColor3 = "BgElevated",
	}) :: TextButton
	local navStroke = Common.addStroke(navButton, "BorderSubtle", 1)
	navStroke.Transparency = 1

	local contentStack = Theme.create("Frame", {
		Name = "ContentStack",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -8, 1, -8),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Sidebar + 2,
		Parent = navButton,
	}) :: Frame

	Theme.create("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 4),
		Parent = contentStack,
	})

	local glyphLabel = Theme.create("TextLabel", {
		LayoutOrder = 1,
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		Text = resolveFallbackGlyph(displayTabName, iconSource),
		TextSize = 16,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		ZIndex = Registry.zLayers.Sidebar + 2,
		Parent = contentStack,
	}, {
		TextColor3 = "TextSecondary",
	}) :: TextLabel

	local iconImage = Theme.create("ImageLabel", {
		Name = "Icon",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Image = "",
		Visible = false,
		ZIndex = Registry.zLayers.Sidebar + 2,
		Parent = contentStack,
	}, {
		ImageColor3 = "TextSecondary",
	}) :: ImageLabel

	local navTitle = Theme.create("TextLabel", {
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = displayTabName,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Visible = displayTabName ~= "",
		ZIndex = Registry.zLayers.Sidebar + 2,
		Parent = contentStack,
	}, {
		TextColor3 = "TextSecondary",
	}, "PrimaryMedium") :: TextLabel

	local lastNavTitleHeight = -1
	local function syncNavTitleHeight()
		local nextHeight = Common.computeLineHeight(navTitle.TextSize, 3, 14)
		if nextHeight == lastNavTitleHeight then
			return
		end
		lastNavTitleHeight = nextHeight
		navTitle.Size = UDim2.new(1, 0, 0, nextHeight)
	end
	syncNavTitleHeight()
	Theme.registerTextLayoutCallback(navTitle, syncNavTitleHeight)

	local page = Theme.create("ScrollingFrame", {
		Name = "Page_" .. tabName,
		Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = Registry.zLayers.Base,
		Parent = pagesRoot,
	}, {
		ScrollBarImageColor3 = "BorderStrong",
	}) :: ScrollingFrame

	-- Wrapping frame prevents ScrollingFrame UIPadding from clipping right-side borders.
	local pageContent = Theme.create("Frame", {
		Name = "PageContent",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base,
		Parent = page,
	}) :: Frame
	Common.addPadding(pageContent, 12, 12, 14, 12)

	local columns = Theme.create("Frame", {
		Name = "Columns",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base,
		Parent = pageContent,
	}) :: Frame

	local leftColumn = Theme.create("Frame", {
		Name = "LeftColumn",
		Position = UDim2.fromOffset(1, 0),
		Size = UDim2.new(0.5, -7, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = Registry.zLayers.Base,
		Parent = columns,
	}) :: Frame
	local leftColumnLayout = Common.addListLayout(leftColumn, 10)

	local rightColumn = Theme.create("Frame", {
		Name = "RightColumn",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -1, 0, 0),
		Size = UDim2.new(0.5, -7, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = Registry.zLayers.Base,
		Parent = columns,
	}) :: Frame
	local rightColumnLayout = Common.addListLayout(rightColumn, 10)

	local leftOrder = 0
	local rightOrder = 0
	local isSingleColumn = false
	local isCompactNav = false
	local columnGap = 10
	local stackLayout: UIListLayout? = nil

	local function updateColumnLayout()
		local shouldStack = isSingleColumn and leftOrder > 0 and rightOrder > 0
		if shouldStack then
			if stackLayout == nil then
				stackLayout = Theme.create("UIListLayout", {
					SortOrder = Enum.SortOrder.LayoutOrder,
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, columnGap),
				}) :: UIListLayout
			end
			;(stackLayout :: UIListLayout).Parent = columns

			leftColumn.Visible = true
			leftColumn.LayoutOrder = 1
			leftColumn.AnchorPoint = Vector2.new(0, 0)
			leftColumn.Position = UDim2.fromOffset(1, 0)
			leftColumn.Size = UDim2.new(1, -2, 0, 0)

			rightColumn.Visible = true
			rightColumn.LayoutOrder = 2
			rightColumn.AnchorPoint = Vector2.new(0, 0)
			rightColumn.Position = UDim2.fromOffset(1, 0)
			rightColumn.Size = UDim2.new(1, -2, 0, 0)
			return
		end

		if stackLayout ~= nil and stackLayout.Parent ~= nil then
			stackLayout.Parent = nil
		end

		if leftOrder > 0 and rightOrder == 0 then
			leftColumn.Visible = true
			leftColumn.AnchorPoint = Vector2.new(0, 0)
			leftColumn.Position = UDim2.fromOffset(1, 0)
			leftColumn.Size = UDim2.new(1, -2, 0, 0)
			rightColumn.Visible = false
		elseif rightOrder > 0 and leftOrder == 0 then
			rightColumn.Visible = true
			rightColumn.AnchorPoint = Vector2.new(0, 0)
			rightColumn.Position = UDim2.fromOffset(1, 0)
			rightColumn.Size = UDim2.new(1, -2, 0, 0)
			leftColumn.Visible = false
		elseif leftOrder > 0 and rightOrder > 0 then
			leftColumn.Visible = true
			leftColumn.AnchorPoint = Vector2.new(0, 0)
			leftColumn.Position = UDim2.fromOffset(1, 0)
			leftColumn.Size = UDim2.new(0.5, -7, 0, 0)
			rightColumn.Visible = true
			rightColumn.AnchorPoint = Vector2.new(1, 0)
			rightColumn.Position = UDim2.new(1, -1, 0, 0)
			rightColumn.Size = UDim2.new(0.5, -7, 0, 0)
		end
	end

	local tabObject: any = {
		Name = displayTabName,
		SectionName = Common.formatText(sectionName),
		NavButton = navButton,
		NavTitle = navTitle,
		GlyphLabel = glyphLabel,
		IconImage = iconImage,
		Page = page,
		LeftColumn = leftColumn,
		RightColumn = rightColumn,
		IsActive = false,
		IsHidden = false,
	}

	local resolvedIconSource = if iconSource ~= nil and iconSource ~= "" then iconSource else string.lower(tabName)
	Icons.resolveAsync(resolvedIconSource, function(assetId: string)
		if iconImage.Parent == nil then
			return
		end
		iconImage.Image = assetId
		iconImage.Visible = true
		glyphLabel.Visible = false
	end, iconImage)

	function tabObject:SetTileMetrics(tileHeight: number, iconSize: number)
		navButton.Size = UDim2.new(1, 0, 0, tileHeight)
		local effectiveIconSize = if isCompactNav or displayTabName == "" then (iconSize + 2) else iconSize
		iconImage.Size = UDim2.fromOffset(effectiveIconSize, effectiveIconSize)
		glyphLabel.Size = UDim2.fromOffset(effectiveIconSize, effectiveIconSize)
	end

	function tabObject:SetSingleColumn(enabled: boolean)
		local nextSingle = enabled == true
		if isSingleColumn == nextSingle then
			return
		end
		isSingleColumn = nextSingle
		updateColumnLayout()
	end

	function tabObject:IsSingleColumn(): boolean
		return isSingleColumn
	end

	function tabObject:SetCompactNav(compact: boolean)
		local nextCompact = compact == true
		if isCompactNav == nextCompact then
			return
		end
		isCompactNav = nextCompact
		navTitle.Visible = (not isCompactNav) and (displayTabName ~= "")
	end

	function tabObject:SetScrollBarThickness(thickness: number)
		page.ScrollBarThickness = thickness
	end

	function tabObject:SetColumnGap(gapPixels: number)
		if columnGap == gapPixels then
			return
		end
		columnGap = gapPixels
		local pad = UDim.new(0, gapPixels)
		leftColumnLayout.Padding = pad
		rightColumnLayout.Padding = pad
		if stackLayout ~= nil then
			stackLayout.Padding = pad
		end
	end

	table.insert(Registry.unloadCallbacks, function()
		if stackLayout ~= nil then
			stackLayout:Destroy()
			stackLayout = nil
		end
	end)

	function tabObject:SetActive(active: boolean)
		tabObject.IsActive = active
		page.Visible = active
		if active then
			Theme.register(navButton, { BackgroundColor3 = "BgElevated" })
			Overlay.tween(navButton, 0.12, { BackgroundTransparency = 0.25 })
			Overlay.tween(navStroke, 0.12, { Transparency = 0 })
			Overlay.tweenTheme(navTitle, { TextColor3 = "TextPrimary" }, 0.11)
			Overlay.tweenTheme(glyphLabel, { TextColor3 = "AccentHover" }, 0.11)
			Overlay.tweenTheme(iconImage, { ImageColor3 = "AccentHover" }, 0.11)
		else
			Overlay.tween(navButton, 0.12, { BackgroundTransparency = 1 })
			Overlay.tween(navStroke, 0.12, { Transparency = 1 })
			Overlay.tweenTheme(navTitle, { TextColor3 = "TextSecondary" }, 0.11)
			Overlay.tweenTheme(glyphLabel, { TextColor3 = "TextSecondary" }, 0.11)
			Overlay.tweenTheme(iconImage, { ImageColor3 = "TextSecondary" }, 0.11)
		end
	end

	function tabObject:SetVisible(visible: boolean)
		local shouldBeVisible = visible == true
		if tabObject.IsHidden == not shouldBeVisible then
			return
		end
		tabObject.IsHidden = not shouldBeVisible
		navButton.Visible = shouldBeVisible
		if not shouldBeVisible then
			page.Visible = false
		end
		if onVisibilityChanged then
			onVisibilityChanged(tabObject, shouldBeVisible)
		end
	end

	function tabObject:Hide()
		tabObject:SetVisible(false)
	end

	function tabObject:Show()
		tabObject:SetVisible(true)
	end

	tabObject.ShowTab = tabObject.Show
	tabObject.HideTab = tabObject.Hide

	function tabObject:AddLeftGroupbox(title: string)
		leftOrder += 1
		updateColumnLayout()
		return Groupbox.new(library, tabObject, leftColumn, title, leftOrder)
	end

	function tabObject:AddRightGroupbox(title: string)
		rightOrder += 1
		updateColumnLayout()
		return Groupbox.new(library, tabObject, rightColumn, title, rightOrder)
	end

	function tabObject:AddGroupbox(infoOrName: string | { Name: string?, Side: number? })
		if type(infoOrName) == "table" then
			local groupTitle = infoOrName.Name or ""
			if infoOrName.Side == 2 then
				return tabObject:AddRightGroupbox(groupTitle)
			end
			return tabObject:AddLeftGroupbox(groupTitle)
		end
		return tabObject:AddLeftGroupbox(infoOrName)
	end

	function tabObject:AddLeftTabbox(title: string?)
		leftOrder += 1
		updateColumnLayout()
		return Tabbox.new(library, tabObject, leftColumn, title, leftOrder)
	end

	function tabObject:AddRightTabbox(title: string?)
		rightOrder += 1
		updateColumnLayout()
		return Tabbox.new(library, tabObject, rightColumn, title, rightOrder)
	end

	function tabObject:AddTabbox(info: { Name: string?, Side: number? }?)
		local tabboxConfig: { Name: string?, Side: number? } = info or ({} :: { Name: string?, Side: number? })
		if tabboxConfig.Side == 2 then
			return tabObject:AddRightTabbox(tabboxConfig.Name)
		end
		return tabObject:AddLeftTabbox(tabboxConfig.Name)
	end

	navButton.MouseEnter:Connect(function()
		if not Input.hasHoverPointer() then
			return
		end
		if not tabObject.IsActive then
			navButton.BackgroundTransparency = 0.35
			Theme.register(navButton, { BackgroundColor3 = "BgHover" })
			Theme.register(navTitle, { TextColor3 = "TextPrimary" })
			Theme.register(glyphLabel, { TextColor3 = "TextPrimary" })
			Theme.register(iconImage, { ImageColor3 = "TextPrimary" })
		end
	end)

	navButton.MouseLeave:Connect(function()
		if not tabObject.IsActive then
			navButton.BackgroundTransparency = 1
			Theme.register(navTitle, { TextColor3 = "TextSecondary" })
			Theme.register(glyphLabel, { TextColor3 = "TextSecondary" })
			Theme.register(iconImage, { ImageColor3 = "TextSecondary" })
		end
	end)

	navButton.MouseButton1Click:Connect(function()
		Overlay.closeActivePopover()
		onSelect(tabObject)
	end)

	return tabObject
end

return Tab
