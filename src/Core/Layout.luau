--!strict

local Services = require("./Services")
local Registry = require("./Registry")
local Input = require("./Input")
local Theme = require("./Theme")
local Types = require("../Types")

local DENSITY_METRICS: { [string]: Types.DensityMetrics } = {
	Compact = {
		rowMinHeight = 18,
		boxMinHeight = 20,
		sliderCompactHeight = 15,
		sliderFullHeight = 13,
		dropdownOptionMinHeight = 20,
		scrollBarThickness = 3,
		columnGap = 10,
	},
	Touch = {
		rowMinHeight = 28,
		boxMinHeight = 28,
		sliderCompactHeight = 24,
		sliderFullHeight = 22,
		dropdownOptionMinHeight = 28,
		scrollBarThickness = 5,
		columnGap = 8,
	},
}

local Layout = {
	_unsubscribeInputMode = nil :: (() -> ())?,
}

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function Layout.classifyViewport(viewport: Vector2?, isTouch: boolean): Types.ResolvedLayoutMode
	if viewport == nil or viewport.X <= 0 or viewport.Y <= 0 then
		return "Desktop"
	end
	local minDim = math.min(viewport.X, viewport.Y)
	local maxDim = math.max(viewport.X, viewport.Y)
	if viewport.X < 600 or (isTouch and minDim <= 460 and maxDim <= 960) then
		return "Mobile"
	end
	if viewport.X <= 1024 or viewport.Y < 600 then
		return "Compact"
	end
	return "Desktop"
end

function Layout.getTopSafeInset(): number
	if not Registry.safeAreaPadding then
		return 0
	end
	local ok, inset = pcall(Services.GuiService.GetGuiInset, Services.GuiService)
	if ok and inset ~= nil and type(inset.Y) == "number" and inset.Y > 0 then
		return math.max(0, math.round(inset.Y))
	end
	return 0
end

local function syncResolvedState(forceNotify: boolean?)
	local nextLayout: Types.ResolvedLayoutMode = if Registry.layoutModePreference == "Auto"
		then (Registry.detectedLayoutMode :: Types.ResolvedLayoutMode)
		else (Registry.layoutModePreference :: Types.ResolvedLayoutMode)
	local nextDensity: Types.ResolvedDensityMode = if Registry.densityModePreference == "Auto"
		then (if Input.isTouchMode() then "Touch" else "Compact")
		else (Registry.densityModePreference :: Types.ResolvedDensityMode)

	local layoutChanged = nextLayout ~= Registry.resolvedLayoutMode
	local densityChanged = nextDensity ~= Registry.resolvedDensityMode
	if not layoutChanged and not densityChanged and not forceNotify then
		return
	end

	Registry.resolvedLayoutMode = nextLayout
	Registry.resolvedDensityMode = nextDensity

	if densityChanged then
		Theme.notifyTextLayoutCallbacks()
	end

	if Registry.isUnloaded then
		return
	end
	for listener in table.clone(Registry.layoutListeners) do
		if Registry.isUnloaded then
			break
		end
		if Registry.layoutListeners[listener] then
			listener(nextLayout, nextDensity)
		end
	end
end

function Layout.updateViewport(viewport: Vector2?)
	Registry.detectedLayoutMode = Layout.classifyViewport(viewport, Input.isTouchMode())
	syncResolvedState(false)
end

function Layout.getMode(): Types.ResolvedLayoutMode
	return Registry.resolvedLayoutMode :: Types.ResolvedLayoutMode
end

function Layout.getDensity(): Types.ResolvedDensityMode
	return Registry.resolvedDensityMode :: Types.ResolvedDensityMode
end

function Layout.getDensityMetrics(): Types.DensityMetrics
	return DENSITY_METRICS[Registry.resolvedDensityMode] or DENSITY_METRICS.Compact
end

function Layout.setMode(mode: Types.LayoutMode): boolean
	if mode ~= "Auto" and mode ~= "Desktop" and mode ~= "Compact" and mode ~= "Mobile" then
		return false
	end
	Registry.layoutModePreference = mode
	syncResolvedState(false)
	return true
end

function Layout.setDensity(mode: Types.DensityMode): boolean
	if mode ~= "Auto" and mode ~= "Compact" and mode ~= "Touch" then
		return false
	end
	Registry.densityModePreference = mode
	syncResolvedState(false)
	return true
end

function Layout.configure(config: Types.ResponsiveConfig)
	if type(config) ~= "table" then
		return
	end
	local structuralChanged = false

	if config.LayoutMode ~= nil then
		if config.LayoutMode == "Auto" or config.LayoutMode == "Desktop" or config.LayoutMode == "Compact" or config.LayoutMode == "Mobile" then
			Registry.layoutModePreference = config.LayoutMode
		end
	end
	if config.Density ~= nil then
		if config.Density == "Auto" or config.Density == "Compact" or config.Density == "Touch" then
			Registry.densityModePreference = config.Density
		end
	end
	if isFiniteNumber(config.SingleColumnBreakpoint) then
		local clamped = math.clamp(math.round(config.SingleColumnBreakpoint :: number), 0, 1200)
		if Registry.singleColumnBreakpoint ~= clamped then
			Registry.singleColumnBreakpoint = clamped
			structuralChanged = true
		end
	end
	if isFiniteNumber(config.CompactSidebarWidth) then
		local clamped = math.clamp(math.round(config.CompactSidebarWidth :: number), 44, 86)
		if Registry.compactSidebarWidth ~= clamped then
			Registry.compactSidebarWidth = clamped
			structuralChanged = true
		end
	end
	if config.HideSidebarLabelsOnMobile ~= nil then
		local nextHide = config.HideSidebarLabelsOnMobile == true
		if Registry.hideSidebarLabelsOnMobile ~= nextHide then
			Registry.hideSidebarLabelsOnMobile = nextHide
			structuralChanged = true
		end
	end
	if config.SafeAreaPadding ~= nil then
		local nextSafe = config.SafeAreaPadding == true
		if Registry.safeAreaPadding ~= nextSafe then
			Registry.safeAreaPadding = nextSafe
			structuralChanged = true
		end
	end

	syncResolvedState(structuralChanged)
end

function Layout.onChanged(callback: (layout: Types.ResolvedLayoutMode, density: Types.ResolvedDensityMode) -> ()): () -> ()
	Registry.layoutListeners[callback] = true
	return function()
		Registry.layoutListeners[callback] = nil
	end
end

function Layout.init()
	if Layout._unsubscribeInputMode == nil then
		Layout._unsubscribeInputMode = Input.onModeChanged(function()
			Layout.updateViewport(Registry.viewportSize)
		end)
	end
	Layout.updateViewport(Registry.viewportSize)
end

function Layout.reset()
	if Layout._unsubscribeInputMode ~= nil then
		Layout._unsubscribeInputMode()
		Layout._unsubscribeInputMode = nil
	end
	Registry.layoutModePreference = "Auto"
	Registry.detectedLayoutMode = "Desktop"
	Registry.resolvedLayoutMode = "Desktop"
	Registry.densityModePreference = "Auto"
	Registry.resolvedDensityMode = "Compact"
	Registry.singleColumnBreakpoint = 420
	Registry.compactSidebarWidth = 58
	Registry.hideSidebarLabelsOnMobile = true
	Registry.safeAreaPadding = true
	table.clear(Registry.layoutListeners)
end

return Layout
