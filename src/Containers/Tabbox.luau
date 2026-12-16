--!strict

local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Common = require("../Components/Common")
local Widgets = require("../Components/Widgets")

local Tabbox = {}

function Tabbox.new(library: any, tab: any, parentColumn: GuiObject, title: string?, layoutOrder: number)
	local boxOuter = Theme.create("Frame", {
		Name = "Tabbox_" .. tostring(title or layoutOrder),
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
		ClipsDescendants = true,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = boxOuter,
	}, {
		BackgroundColor3 = "BgSurface",
	}) :: Frame
	Theme.registerSurface(boxInner, { BackgroundTransparency = "SurfaceTransparency" })

	-- Render borders above TabStrip buttons so opaque tab headers never overwrite the 2px frame outline.
	Common.addContainerBorders(boxInner, Registry.zLayers.Base + 5, true)

	Theme.create("Frame", {
		Name = "HighlightBar",
		Position = UDim2.fromOffset(1, 1),
		Size = UDim2.new(1, -2, 0, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Base + 4,
		Parent = boxInner,
	}, {
		BackgroundColor3 = "AccentPrimary",
	})

	local tabStrip = Theme.create("Frame", {
		Name = "TabStrip",
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 0, 20),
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
		local nextTopPadding = Common.computeGroupTopPadding()
		if nextTopPadding ~= lastTopPadding then
			lastTopPadding = nextTopPadding
			boxPadding.PaddingTop = UDim.new(0, nextTopPadding)
		end

		local maxTextSize = 12
		for _, subtab in subtabOrder do
			if subtab.HeaderButton.TextSize > maxTextSize then
				maxTextSize = subtab.HeaderButton.TextSize
			end
		end
		local stripHeight = Common.computeLineHeight(maxTextSize, 8, 20)
		if stripHeight == lastStripHeight then
			return
		end
		lastStripHeight = stripHeight
		tabStrip.Size = UDim2.new(1, -4, 0, stripHeight)
		for _, subtab in subtabOrder do
			subtab.Body.Position = UDim2.fromOffset(0, stripHeight + 2)
		end
	end
	syncTabboxLayout()
	Theme.registerTextLayoutCallback(boxInner, syncTabboxLayout)

	local function reflowHeaders()
		local count = math.max(1, #subtabOrder)
		local widthScale = 1 / count
		for _, subtab in subtabOrder do
			subtab.HeaderButton.Size = UDim2.new(widthScale, 0, 1, 0)
		end
		syncTabboxLayout()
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
			TextSize = 12,
			FontFace = Theme.Fonts.Primary,
			ZIndex = Registry.zLayers.Base + 3,
			Parent = tabStrip,
		}, {
			BackgroundColor3 = "BgElevated",
			TextColor3 = "TextSecondary",
		}) :: TextButton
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
			Position = UDim2.fromOffset(0, 22),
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
