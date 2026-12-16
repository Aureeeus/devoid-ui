--!strict

local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Common = require("../Components/Common")
local Widgets = require("../Components/Widgets")

local Groupbox = {}

function Groupbox.new(library: any, tab: any, parentColumn: GuiObject, title: string, layoutOrder: number)
	local displayTitle = Common.formatText(title)
	local searchTitle = string.lower(title)

	local boxOuter = Theme.create("Frame", {
		Name = "Groupbox_" .. displayTitle,
		LayoutOrder = layoutOrder,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = parentColumn,
	}) :: Frame
	local boxPadding = Common.addPadding(boxOuter, 0, 0, 0, 0)

	local boxInner = Theme.create("Frame", {
		Name = "BoxInner",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BorderSizePixel = 0,
		ClipsDescendants = false,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = boxOuter,
	}, {
		BackgroundColor3 = "BgSurface",
	}) :: Frame
	Theme.registerSurface(boxInner, { BackgroundTransparency = "SurfaceTransparency" })

	-- 3-sided borders (Left, Right, Bottom) leave the top edge open for the notched header.
	Common.addContainerBorders(boxInner, Registry.zLayers.Base + 2, false)

	local _, headerTitle = Common.createHeaderRule(boxInner, displayTitle, "BgSurface", Registry.zLayers.Base + 3, {
		TextSize = 14,
		Height = 18,
		TitleHeight = 18,
		Bold = true,
		Align = "Left",
		LeftStubWidth = 22,
	})

	local body = Theme.create("Frame", {
		Name = "Body",
		Position = UDim2.fromOffset(0, 11),
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = boxInner,
	}) :: Frame
	Common.addPadding(body, 4, 8, 8, 8)
	Common.addListLayout(body, 5)

	local lastHeaderHeight = -1
	local function syncGroupboxHeaderSpacing()
		local headerHeight = Common.computeLineHeight(headerTitle.TextSize, 4, 18)
		if headerHeight == lastHeaderHeight then
			return
		end
		lastHeaderHeight = headerHeight
		local halfHeight = math.floor(headerHeight / 2)
		boxPadding.PaddingTop = UDim.new(0, Common.computeGroupTopPadding(headerTitle.TextSize))
		body.Position = UDim2.fromOffset(0, halfHeight + 2)
	end
	syncGroupboxHeaderSpacing()
	Theme.registerTextLayoutCallback(boxInner, syncGroupboxHeaderSpacing)

	local orderCounter = 0
	local widgetContext: Widgets.WidgetContext = {
		library = library,
		tab = tab,
		groupbox = boxOuter,
		groupboxTitle = searchTitle,
		container = body,
		nextOrder = function()
			orderCounter += 1
			return orderCounter
		end,
	}

	local groupObject: any = {
		Container = boxOuter,
		Body = body,
		Title = displayTitle,
	}

	Widgets.attachContainerMethods(groupObject, widgetContext)

	return groupObject
end

return Groupbox
