--!strict

local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Common = require("../Components/Common")
local Widgets = require("../Components/Widgets")

local Groupbox = {}

function Groupbox.new(library: any, tab: any, parentColumn: GuiObject, title: string, layoutOrder: number)
	local displayTitle = Common.formatText(title)
	local searchTitle = string.lower(title)

	local boxOuter, boxPadding, boxInner = Common.createBoxContainer(
		parentColumn,
		"Groupbox_" .. displayTitle,
		layoutOrder,
		false,
		false,
		Registry.zLayers.Base + 2
	)

	local _, headerTitle = Common.createHeaderRule(boxInner, displayTitle, "BgSurface", Registry.zLayers.Base + 3, {
		TextSize = Theme.DefaultRoleSizes.Header,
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
