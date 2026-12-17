--!strict

local Shared = require("./Widgets/Shared")
local Controls = require("./Widgets/Controls")
local Dropdown = require("./Widgets/Dropdown")
local DependencyBox = require("./Widgets/DependencyBox")
local Types = require("../Types")

local Widgets = {}

export type WidgetContext = Shared.WidgetContext

Widgets.addDivider = Controls.addDivider
Widgets.addBlank = Controls.addBlank
Widgets.addLabel = Controls.addLabel
Widgets.addToggle = Controls.addToggle
Widgets.addButton = Controls.addButton
Widgets.addSlider = Controls.addSlider
Widgets.addInput = Controls.addInput
Widgets.addDropdown = Dropdown.addDropdown

function Widgets.addDependencyBox(widgetContext: WidgetContext)
	return DependencyBox.addDependencyBox(widgetContext, Widgets.attachContainerMethods)
end

function Widgets.attachContainerMethods(target: any, widgetContext: WidgetContext)
	function target:AddToggle(idx: string, config: Types.ToggleConfig)
		return Widgets.addToggle(widgetContext, idx, config)
	end

	function target:AddSlider(idx: string, config: Types.SliderConfig)
		return Widgets.addSlider(widgetContext, idx, config)
	end

	function target:AddDropdown(idx: string, config: Types.DropdownConfig)
		return Widgets.addDropdown(widgetContext, idx, config)
	end

	function target:AddInput(idx: string, config: Types.InputConfig)
		return Widgets.addInput(widgetContext, idx, config)
	end

	function target:AddButton(textOrConfig: string | Types.ButtonConfig, func: (() -> ())?)
		local buttonConfig: Types.ButtonConfig
		if type(textOrConfig) == "string" then
			buttonConfig = { Text = textOrConfig, Func = func }
		else
			buttonConfig = textOrConfig
		end
		return Widgets.addButton(widgetContext, buttonConfig)
	end

	function target:AddLabel(textOrConfig: string | Types.LabelConfig)
		return Widgets.addLabel(widgetContext, textOrConfig)
	end

	function target:AddDivider()
		Widgets.addDivider(widgetContext)
	end

	function target:AddBlank(size: number?)
		Widgets.addBlank(widgetContext, size)
	end

	function target:AddDependencyBox()
		return Widgets.addDependencyBox(widgetContext)
	end
end

return Widgets
