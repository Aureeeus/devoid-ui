--!strict

local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Common = require("../Components/Common")
local Widgets = require("../Components/Widgets")

local Groupbox = {}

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
	local boxPadding = Common.addPadding(boxOuter, 8, 0, 0, 0)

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

	local borderZ = Registry.zLayers.Base + 2
	-- 3-sided borders (Left, Right, Bottom) leave the top edge open for the notched header.
	addBorderEdge(boxInner, "OuterBorderLeft", UDim2.fromOffset(0, 0), UDim2.new(0, 1, 1, 0), nil, "BorderOuter", borderZ)
	addBorderEdge(boxInner, "OuterBorderRight", UDim2.fromScale(1, 0), UDim2.new(0, 1, 1, 0), Vector2.new(1, 0), "BorderOuter", borderZ)
	addBorderEdge(boxInner, "OuterBorderBottom", UDim2.fromScale(0, 1), UDim2.new(1, 0, 0, 1), Vector2.new(0, 1), "BorderOuter", borderZ)
	addBorderEdge(boxInner, "InnerBorderLeft", UDim2.fromOffset(1, 1), UDim2.new(0, 1, 1, -2), nil, "BorderStrong", borderZ)
	addBorderEdge(boxInner, "InnerBorderRight", UDim2.new(1, -1, 0, 1), UDim2.new(0, 1, 1, -2), Vector2.new(1, 0), "BorderStrong", borderZ)
	addBorderEdge(boxInner, "InnerBorderBottom", UDim2.new(0, 1, 1, -1), UDim2.new(1, -2, 0, 1), Vector2.new(0, 1), "BorderStrong", borderZ)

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
		boxPadding.PaddingTop = UDim.new(0, math.max(8, halfHeight - 1))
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
