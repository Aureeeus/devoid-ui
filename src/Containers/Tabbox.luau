--!strict

local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Common = require("../Components/Common")
local Widgets = require("../Components/Widgets")

local Tabbox = {}

function Tabbox.new(library: any, tab: any, parentColumn: GuiObject, title: string?, layoutOrder: number)
	-- Render borders above TabStrip buttons so opaque tab headers never overwrite the 2px frame outline.
	local includeTopOuter = true
	local boxOuter, boxPadding, boxInner = Common.createBoxContainer(
		parentColumn,
		"Tabbox_" .. tostring(title or layoutOrder),
		layoutOrder,
		true,
		includeTopOuter,
		Registry.zLayers.Base + 5
	)

	local borderInset = Common.OUTER_BORDER_THICKNESS
	local sideFrameThickness = borderInset * 2
	local headerTopOffset = borderInset + Common.HEADER_RULE_THICKNESS
	Common.addAccentRule(
		boxInner,
		"HighlightBar",
		UDim2.fromOffset(borderInset, borderInset),
		UDim2.new(1, -sideFrameThickness, 0, Common.HEADER_RULE_THICKNESS),
		Registry.zLayers.Base + 4
	)

	local tabStrip = Theme.create("Frame", {
		Name = "TabStrip",
		Position = UDim2.fromOffset(sideFrameThickness, headerTopOffset),
		Size = UDim2.new(1, -(sideFrameThickness * 2), 0, 0),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base + 2,
		Parent = boxInner,
	}) :: Frame
	Common.addListLayout(tabStrip, 0, Enum.FillDirection.Horizontal)

	local tabboxObject: any = {
		Container = boxOuter,
		Tabs = {} :: { [string]: any },
	}
	local subtabOrder: { any } = {}
	local activeSubtab: any = nil
	local lastTopPadding = -1
	local lastStripHeight = -1

	local function syncTabboxLayout()
		local headerTextSize = Theme.getScaledTextSize(Theme.DefaultRoleSizes.Header, "Header")
		local _, nextTopPadding = Common.computeGroupHeaderMetrics(headerTextSize, includeTopOuter)
		if nextTopPadding ~= lastTopPadding then
			lastTopPadding = nextTopPadding
			boxPadding.PaddingTop = UDim.new(0, nextTopPadding)
		end

		local stripHeight = Common.computeLineHeight(headerTextSize, 8, 20)
		if stripHeight == lastStripHeight then
			return
		end
		lastStripHeight = stripHeight
		tabStrip.Size = UDim2.new(1, -(sideFrameThickness * 2), 0, stripHeight)
		for _, subtab in subtabOrder do
			subtab.Body.Position = UDim2.fromOffset(0, stripHeight + headerTopOffset)
		end
	end
	syncTabboxLayout()
	Theme.registerTextLayoutCallback(boxInner, syncTabboxLayout)

	local function reflowHeaders()
		local widthScale = 1 / #subtabOrder
		for _, subtab in subtabOrder do
			subtab.HeaderButton.Size = UDim2.new(widthScale, 0, 1, 0)
		end
	end

	function tabboxObject:AddTab(subName: string)
		local displayName = Common.formatText(subName)
		local index = #subtabOrder + 1

		local headerButton = Theme.create("TextButton", {
			Name = "Tab_" .. displayName,
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 1, 0),
			AutoButtonColor = false,
			BorderSizePixel = 0,
			Text = displayName,
			TextSize = Theme.DefaultRoleSizes.Header,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = Registry.zLayers.Base + 3,
			Parent = tabStrip,
		}, {
			BackgroundColor3 = "BgElevated",
			TextColor3 = "TextSecondary",
		}, "Primary") :: TextButton
		Common.applyTextStroke(headerButton)
		Theme.create("UIFlexItem", {
			FlexMode = Enum.UIFlexMode.Fill,
			Parent = headerButton,
		})

		local bottomSeam = Theme.create("Frame", {
			Name = "Seam",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 1),
			BorderSizePixel = 0,
			ZIndex = Registry.zLayers.Base + 4,
			Parent = headerButton,
		}, {
			BackgroundColor3 = "BorderStrong",
		}) :: Frame

		local body = Theme.create("Frame", {
			Name = "Body_" .. displayName,
			Position = UDim2.fromOffset(0, lastStripHeight + headerTopOffset),
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = Registry.zLayers.Base + 1,
			Parent = boxInner,
		}) :: Frame
		Common.addPadding(body, 6, 8, 8, 8)
		Common.addListLayout(body, 5)

		local orderCounter = 0
		local widgetContext: Widgets.WidgetContext = {
			library = library,
			tab = tab,
			groupbox = boxOuter,
			groupboxTitle = string.lower(subName),
			container = body,
			nextOrder = function()
				orderCounter += 1
				return orderCounter
			end,
		}

		local subtabObject: any = {
			Name = subName,
			Container = body,
			Body = body,
			HeaderButton = headerButton,
		}

		function subtabObject:Hide()
			if activeSubtab == subtabObject then
				activeSubtab = nil
			end
			body.Visible = false
			bottomSeam.Visible = true
			Theme.register(headerButton, {
				BackgroundColor3 = "BgElevated",
				TextColor3 = "TextSecondary",
			})
		end

		function subtabObject:Show()
			if activeSubtab == subtabObject then
				return
			end
			if activeSubtab ~= nil then
				activeSubtab:Hide()
			end
			activeSubtab = subtabObject
			body.Visible = true
			bottomSeam.Visible = false
			Theme.register(headerButton, {
				BackgroundColor3 = "BgSurface",
				TextColor3 = "TextPrimary",
			})
		end

		subtabObject.ShowTab = subtabObject.Show
		subtabObject.HideTab = subtabObject.Hide

		Widgets.attachContainerMethods(subtabObject, widgetContext)

		headerButton.MouseButton1Click:Connect(function()
			subtabObject:Show()
		end)

		table.insert(subtabOrder, subtabObject)
		tabboxObject.Tabs[subName] = subtabObject
		reflowHeaders()

		if #subtabOrder == 1 then
			subtabObject:Show()
		end

		return subtabObject
	end

	return tabboxObject
end

return Tabbox
