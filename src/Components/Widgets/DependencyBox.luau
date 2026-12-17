--!strict

local Registry = require("../../Core/Registry")
local Theme = require("../../Core/Theme")
local Overlay = require("../../Core/Overlay")
local Common = require("../Common")
local Shared = require("./Shared")
local Types = require("../../Types")

local DependencyBox = {}

local function evaluateDependencyRule(control: any, expected: any): boolean
	if control == nil then
		return false
	end
	if control.Type == "Dropdown" and control.Multi and type(expected) == "string" then
		return control.Value[expected] == true
	end
	if control.Type == "KeyPicker" and type(expected) == "boolean" then
		return control:GetState() == expected
	end
	return control.Value == expected
end

function DependencyBox.addDependencyBox(
	widgetContext: Shared.WidgetContext,
	attachContainerMethods: (target: any, context: Shared.WidgetContext) -> ()
)
	local dependencyFrame = Theme.create("Frame", {
		Name = "DependencyBox",
		LayoutOrder = widgetContext.nextOrder(),
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Visible = true,
		ZIndex = Registry.zLayers.Base + 1,
		Parent = widgetContext.container,
	}) :: Frame
	local dependencyLayout = Common.addListLayout(dependencyFrame, 6)

	local orderCounter = 0
	local isShown = true
	local animNonce = 0
	local childContext: Shared.WidgetContext = {
		library = widgetContext.library,
		tab = widgetContext.tab,
		groupbox = widgetContext.groupbox,
		groupboxTitle = widgetContext.groupboxTitle,
		container = dependencyFrame,
		nextOrder = function()
			orderCounter += 1
			return orderCounter
		end,
	}

	local dependencyBox: any = {
		Container = dependencyFrame,
		_dependencies = {} :: { Types.DependencyRule },
		_watchedControls = nil :: { [any]: boolean }?,
	}

	function dependencyBox:Update()
		local dependencies = dependencyBox._dependencies
		local allPassed = true
		for _, rule in dependencies do
			if not evaluateDependencyRule(rule[1], rule[2]) then
				allPassed = false
				break
			end
		end
		if allPassed == isShown then
			return
		end
		isShown = allPassed
		animNonce += 1
		local activeNonce = animNonce

		if allPassed then
			local targetHeight = dependencyLayout.AbsoluteContentSize.Y
			if targetHeight <= 0 then
				dependencyFrame.AutomaticSize = Enum.AutomaticSize.Y
				dependencyFrame.Size = UDim2.new(1, 0, 0, 0)
				dependencyFrame.Visible = true
				return
			end
			dependencyFrame.AutomaticSize = Enum.AutomaticSize.None
			dependencyFrame.Size = UDim2.new(1, 0, 0, 0)
			dependencyFrame.Visible = true
			Overlay.tween(dependencyFrame, 0.13, { Size = UDim2.new(1, 0, 0, targetHeight) }, function()
				if animNonce == activeNonce and isShown then
					dependencyFrame.AutomaticSize = Enum.AutomaticSize.Y
					dependencyFrame.Size = UDim2.new(1, 0, 0, 0)
				end
			end)
		else
			local currentHeight = dependencyFrame.AbsoluteSize.Y
			if currentHeight <= 0 then
				dependencyFrame.Visible = false
				dependencyFrame.AutomaticSize = Enum.AutomaticSize.Y
				dependencyFrame.Size = UDim2.new(1, 0, 0, 0)
				return
			end
			dependencyFrame.AutomaticSize = Enum.AutomaticSize.None
			dependencyFrame.Size = UDim2.new(1, 0, 0, currentHeight)
			Overlay.tween(dependencyFrame, 0.11, { Size = UDim2.new(1, 0, 0, 0) }, function()
				if animNonce == activeNonce and not isShown then
					dependencyFrame.Visible = false
					dependencyFrame.AutomaticSize = Enum.AutomaticSize.Y
				end
			end)
		end
	end

	function dependencyBox:SetupDependencies(dependencies: { Types.DependencyRule })
		dependencyBox._dependencies = dependencies or {}
		Registry.bindDependencyWatchers(dependencyBox, dependencyBox._dependencies)
		dependencyBox:Update()
	end

	attachContainerMethods(dependencyBox, childContext)
	Registry.registerDependencyBox(dependencyBox)
	return dependencyBox
end

return DependencyBox
