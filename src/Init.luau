--!strict

local Services = require("./Core/Services")
local Registry = require("./Core/Registry")
local Input = require("./Core/Input")
local Layout = require("./Core/Layout")
local Theme = require("./Core/Theme")
local FontLoader = require("./Core/FontLoader")
local Overlay = require("./Core/Overlay")
local Icons = require("./Core/Icons")
local Common = require("./Components/Common")
local Window = require("./Containers/Window")
local Hud = require("./Containers/Hud")
local MobileToggle = require("./Containers/MobileToggle")
local ActionDock = require("./Containers/ActionDock")
local Loader = require("./Containers/Loader")
local SaveManager = require("./Addons/SaveManager")
local ThemeManager = require("./Addons/ThemeManager")
local Types = require("./Types")

local Library: any = {
	Version = "1.0.0",
	Toggles = {} :: { [string]: Types.ControlObject<boolean> },
	Options = {} :: { [string]: Types.ControlObject<any> },
	Theme = Theme,
	ActiveWindow = nil :: any,
	WatermarkFrame = nil :: Frame?,
	KeybindFrame = nil :: Frame?,
	MobileToggleFrame = nil :: Frame?,
	ActionDockFrame = nil :: Frame?,
	SaveManager = SaveManager,
	ThemeManager = ThemeManager,
}

SaveManager:SetLibrary(Library)
ThemeManager:SetLibrary(Library)

-- Automatically tear down any prior UI instance on script re-execution so testing requires no rejoin.
local globalEnv = Services.getGlobalEnv()
if globalEnv then
	local previousLibrary = globalEnv.__DEVOID_UI_ACTIVE
	if type(previousLibrary) == "table" and previousLibrary ~= Library and type(previousLibrary.Unload) == "function" then
		pcall(previousLibrary.Unload, previousLibrary)
	end
	globalEnv.__DEVOID_UI_ACTIVE = Library
	globalEnv.Toggles = Library.Toggles
	globalEnv.Options = Library.Options
end

local function ensureScreenGui(): ScreenGui
	if Registry.screenGui and Registry.screenGui.Parent ~= nil then
		return Registry.screenGui
	end

	Registry.isUnloaded = false
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = Services.HttpService:GenerateGUID(false)
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	Services.mountScreenGui(screenGui)

	Registry.screenGui = screenGui
	Overlay.init(screenGui)
	if Registry.hudLayer then
		Hud.init(Registry.hudLayer)
		MobileToggle.init(Registry.hudLayer)
		ActionDock.init(Registry.hudLayer)
		Library.WatermarkFrame = Registry.watermarkFrame
		Library.KeybindFrame = Registry.keybindFrame
		Library.MobileToggleFrame = Registry.mobileToggleFrame
		Library.ActionDockFrame = Registry.actionDockFrame
	end
	return screenGui
end

function Library:CreateLoader(config: Types.LoaderConfig?): Types.LoaderHandle
	if Registry.activeLoader ~= nil and type(Registry.activeLoader.Destroy) == "function" then
		pcall(Registry.activeLoader.Destroy, Registry.activeLoader)
		Registry.activeLoader = nil
	end
	local loaderHandle = Loader.new(self, config)
	Registry.activeLoader = loaderHandle
	return loaderHandle
end

Library.ShowLoader = Library.CreateLoader

function Library:CreateWindow(config: Types.WindowConfig?)
	local windowConfig: Types.WindowConfig = config or ({} :: Types.WindowConfig)
	if windowConfig.Parent ~= nil then
		Services.setGuiParentOverride(windowConfig.Parent)
	end
	if windowConfig.CompactSliders ~= nil then
		Registry.compactSliders = windowConfig.CompactSliders == true
	end
	if windowConfig.Lowercase ~= nil then
		Registry.lowercaseText = windowConfig.Lowercase == true
	end
	if windowConfig.TextSizes ~= nil then
		Theme.setFontSizes(windowConfig.TextSizes)
	end
	if windowConfig.TextScale ~= nil then
		Theme.setTextScale(windowConfig.TextScale)
	end
	if windowConfig.MaxNotifications ~= nil then
		Overlay.setMaxNotifications(windowConfig.MaxNotifications)
	end
	if windowConfig.NotificationPosition ~= nil then
		Overlay.setNotificationPosition(windowConfig.NotificationPosition)
	end
	local screenGui = ensureScreenGui()
	if windowConfig.InputMode ~= nil then
		Input.setMode(windowConfig.InputMode)
	end
	if windowConfig.LongPressDuration ~= nil then
		Input.setLongPressDuration(windowConfig.LongPressDuration)
	end
	if windowConfig.TouchDragThreshold ~= nil then
		Input.setTouchDragThreshold(windowConfig.TouchDragThreshold)
	end
	if windowConfig.Responsive ~= nil then
		Layout.configure(windowConfig.Responsive)
	end
	if windowConfig.LayoutMode ~= nil then
		Layout.setMode(windowConfig.LayoutMode)
	end
	if windowConfig.Density ~= nil then
		Layout.setDensity(windowConfig.Density)
	end
	if windowConfig.MobileToggle ~= nil then
		if type(windowConfig.MobileToggle) == "table" then
			MobileToggle.configure(windowConfig.MobileToggle)
		else
			MobileToggle.setVisibility(windowConfig.MobileToggle)
		end
	else
		MobileToggle.syncVisibility()
	end
	if windowConfig.ActionDock ~= nil then
		if type(windowConfig.ActionDock) == "table" then
			ActionDock.configure(windowConfig.ActionDock)
		else
			ActionDock.setVisibility(windowConfig.ActionDock)
		end
	else
		ActionDock.syncVisibility()
	end
	local window = Window.new(self, screenGui, windowConfig)
	self.ActiveWindow = window
	Registry.mainWindow = window
	return window
end

function Library:Toggle(visible: boolean?)
	if not self.ActiveWindow then
		return
	end
	local currentOpen = self.ActiveWindow.IsOpen == true
	local nextVisible = if visible ~= nil then visible else not currentOpen
	self.ActiveWindow:SetVisible(nextVisible)
end

function Library:SetFont(fontSpec: string | Enum.Font | Font | Types.FontPackInput): boolean
	return Theme.setFont(fontSpec)
end

function Library:SetTextScale(scale: number): boolean
	return Theme.setTextScale(scale)
end

function Library:SetScale(scale: number?)
	if self.ActiveWindow then
		self.ActiveWindow:SetScale(scale)
	end
end

function Library:SetFontSizes(sizes: Types.TextSizeConfig): boolean
	return Theme.setFontSizes(sizes)
end

function Library:SetMonoFont(fontSpec: string | Enum.Font | Font): boolean
	return Theme.setMonoFont(fontSpec)
end

function Library:SetSurfaceStyle(config: Types.SurfaceConfig)
	Theme.setSurfaceStyle(config)
end

function Library:SetCompactSliders(enabled: boolean)
	Registry.compactSliders = enabled == true
end

function Library:SetLowercase(enabled: boolean)
	Registry.lowercaseText = enabled == true
end

function Library:SetBackdropDim(enabled: boolean)
	Registry.backdropDim = enabled == true
	if self.ActiveWindow then
		self.ActiveWindow:SetBackdropDim(Registry.backdropDim)
	end
end

function Library:SetFlipAnimation(enabled: boolean)
	if self.ActiveWindow then
		self.ActiveWindow:SetFlipAnimation(enabled == true)
	end
end

function Library:SetToggleKey(keyCode: Enum.KeyCode)
	Registry.toggleKey = keyCode
end

function Library:SetInputMode(mode: Types.InputMode): boolean
	return Input.setMode(mode)
end

function Library:GetInputMode(): Types.ResolvedInputMode
	return Input.getMode()
end

function Library:GetInputModePreference(): Types.InputMode
	return Input.getModePreference()
end

function Library:IsTouchInput(): boolean
	return Input.isTouchMode()
end

function Library:OnInputModeChanged(callback: (mode: Types.ResolvedInputMode) -> ()): () -> ()
	return Input.onModeChanged(callback)
end

function Library:SetLongPressDuration(seconds: number): boolean
	return Input.setLongPressDuration(seconds)
end

function Library:SetTouchDragThreshold(pixels: number): boolean
	return Input.setTouchDragThreshold(pixels)
end

function Library:SetLayoutMode(mode: Types.LayoutMode): boolean
	return Layout.setMode(mode)
end

function Library:GetLayoutMode(): Types.ResolvedLayoutMode
	return Layout.getMode()
end

function Library:SetDensity(mode: Types.DensityMode): boolean
	return Layout.setDensity(mode)
end

function Library:GetDensity(): Types.ResolvedDensityMode
	return Layout.getDensity()
end

function Library:SetResponsiveConfig(config: Types.ResponsiveConfig)
	Layout.configure(config)
end

function Library:OnLayoutChanged(
	callback: (layout: Types.ResolvedLayoutMode, density: Types.ResolvedDensityMode) -> ()
): () -> ()
	return Layout.onChanged(callback)
end

function Library:SetIconFolder(folderPath: string)
	Icons.setFolder(folderPath)
end

function Library:SetIconBaseUrl(baseUrl: string?)
	Icons.setBaseUrl(baseUrl)
end

function Library:RegisterIcon(name: string, source: string)
	Icons.register(name, source)
end

function Library:SetGuiParent(parent: Instance?)
	Services.setGuiParentOverride(parent)
	if Registry.screenGui and parent ~= nil then
		Registry.screenGui.Parent = parent
	end
end

function Library:SetTheme(presetOrTokens: string | { [string]: Color3 }): boolean
	if type(presetOrTokens) == "string" then
		return Theme.applyPreset(presetOrTokens)
	end
	if type(presetOrTokens) == "table" then
		Theme.setTokens(presetOrTokens)
		return true
	end
	return false
end

function Library:SetThemeToken(tokenName: string, color: Color3)
	Theme.setToken(tokenName, color)
end

function Library:RegisterThemePreset(name: string, tokens: Types.ThemeTokens): boolean
	return Theme.registerPreset(name, tokens)
end

function Library:RegisterFontPreset(name: string, fontSpec: Enum.Font | Font | Types.FontPackInput): boolean
	return Theme.registerFontPreset(name, fontSpec)
end

function Library:SetNotificationPosition(position: Types.NotificationPosition)
	ensureScreenGui()
	Overlay.setNotificationPosition(position)
end

function Library:SetMaxNotifications(limit: number)
	Overlay.setMaxNotifications(limit)
end

function Library:Notify(
	title: string,
	description: (string | number)?,
	durationSeconds: number?,
	tone: Types.NotificationTone?
)
	ensureScreenGui()
	Overlay.notify(title, description, durationSeconds, tone)
end

function Library:SetWatermark(text: string)
	ensureScreenGui()
	Hud.setWatermark(text)
end

function Library:SetWatermarkConfig(config: Types.WatermarkConfig)
	ensureScreenGui()
	Hud.configureWatermark(config)
end

function Library:SetWatermarkVisibility(visible: boolean)
	ensureScreenGui()
	Hud.setWatermarkVisibility(visible)
end

function Library:SetKeybindListVisibility(visible: boolean)
	ensureScreenGui()
	Hud.setKeybindListVisibility(visible)
end

function Library:SetKeybindAutoHide(enabled: boolean)
	ensureScreenGui()
	Hud.setKeybindAutoHide(enabled)
end

function Library:SetKeybindListConfig(config: Types.KeybindListConfig)
	ensureScreenGui()
	Hud.configureKeybindList(config)
end

function Library:SetMobileToggleConfig(config: Types.MobileToggleConfig)
	ensureScreenGui()
	MobileToggle.configure(config)
end

function Library:SetMobileToggleVisibility(modeOrVisible: boolean | Types.MobileToggleMode): boolean
	ensureScreenGui()
	return MobileToggle.setVisibility(modeOrVisible)
end

function Library:GetMobileToggleFrame(): Frame?
	return Registry.mobileToggleFrame
end

function Library:SetActionDockConfig(config: Types.ActionDockConfig)
	ensureScreenGui()
	ActionDock.configure(config)
end

function Library:SetActionDockVisibility(modeOrVisible: boolean | Types.ActionDockMode): boolean
	ensureScreenGui()
	return ActionDock.setVisibility(modeOrVisible)
end

function Library:GetActionDockFrame(): Frame?
	return Registry.actionDockFrame
end

function Library:GetPinnedActions(): { string }
	return ActionDock.getPinnedIndexes()
end

function Library:SetActionDockLayout(layout: Types.ActionDockLayout): boolean
	ensureScreenGui()
	return ActionDock.setLayout(layout)
end

function Library:GetActionDockLayout(): Types.ActionDockLayout
	return ActionDock.getLayout()
end

function Library:SetActionDockLocked(locked: boolean)
	ensureScreenGui()
	ActionDock.setLocked(locked)
end

function Library:IsActionDockLocked(): boolean
	return ActionDock.isLocked()
end

function Library:SetActionButtonPosition(idx: string, position: UDim2): boolean
	ensureScreenGui()
	return ActionDock.setButtonPosition(idx, position)
end

function Library:GetActionButtonPositions(): { [string]: UDim2 }
	return ActionDock.getButtonPositions()
end

function Library:ResetActionButtonPositions()
	ensureScreenGui()
	ActionDock.resetButtonPositions()
end

function Library:ClampFramePosition(
	targetFrame: GuiObject,
	position: UDim2,
	margin: number?,
	renderedSize: Vector2?
): UDim2
	return Common.clampFramePosition(
		targetFrame,
		position,
		renderedSize,
		Common.getViewportSize(Registry.screenGui or targetFrame),
		margin
	)
end

function Library:AddToolTip(infoStr: string, hoverInstance: GuiObject)
	Overlay.bindTooltip(hoverInstance, infoStr)
end

function Library:UpdateDependencyBoxes()
	for _, boxEntry in Registry.dependencyBoxes do
		boxEntry:Update()
	end
end

function Library:OnUnload(callback: () -> ())
	table.insert(Registry.unloadCallbacks, callback)
end

function Library:Unload()
	if Registry.isUnloaded then
		return
	end
	Registry.isUnloaded = true

	local activeGlobalEnv = Services.getGlobalEnv()
	if activeGlobalEnv then
		if activeGlobalEnv.__DEVOID_UI_ACTIVE == self then
			activeGlobalEnv.__DEVOID_UI_ACTIVE = nil
		end
		if activeGlobalEnv.Toggles == self.Toggles then
			activeGlobalEnv.Toggles = nil
		end
		if activeGlobalEnv.Options == self.Options then
			activeGlobalEnv.Options = nil
		end
	end

	Registry.cancelAllTweens()
	for _, entry in Registry.activeToastQueue do
		local pendingThread = entry.timerThread
		if pendingThread ~= nil then
			entry.timerThread = nil
			if pendingThread ~= coroutine.running() then
				task.cancel(pendingThread)
			end
		end
	end

	Overlay.closeActivePopover()
	Overlay.hideTooltip()
	Icons.clearPending()

	if Registry.activeLoader ~= nil and type(Registry.activeLoader.Destroy) == "function" then
		pcall(Registry.activeLoader.Destroy, Registry.activeLoader)
		Registry.activeLoader = nil
	end

	for _, callback in table.clone(Registry.unloadCallbacks) do
		pcall(callback)
	end

	if Registry.listeningKeyPicker ~= nil and Registry.listeningKeyPicker.cancel then
		Registry.listeningKeyPicker.cancel()
	end
	Registry.endDrag(nil)
	for inputObj, releaseFn in table.clone(Registry.activeTouchReleases) do
		Registry.activeTouchReleases[inputObj] = nil
		pcall(releaseFn)
	end
	Registry.onSearchShortcut = nil
	Registry.searchShortcutKey = Enum.KeyCode.K
	Registry.searchShortcutModifier = Enum.KeyCode.LeftControl
	Registry.listeningKeyPicker = nil
	Registry.activeTooltipTarget = nil
	Registry.colorClipboard = nil
	Registry.viewportSize = nil
	Services.reset()
	Input.reset()
	Layout.reset()
	Hud.reset()
	MobileToggle.reset()
	ActionDock.reset()
	Registry.disconnectAllSignals()

	if Registry.screenGui then
		Registry.screenGui:Destroy()
		Registry.screenGui = nil
	end

	if Registry.blurEffect then
		Registry.blurEffect:Destroy()
		Registry.blurEffect = nil
	end

	Registry.hudLayer = nil
	Registry.overlayLayer = nil
	Registry.tooltipFrame = nil
	Registry.tooltipLabel = nil
	Registry.toastLayer = nil
	Registry.watermarkFrame = nil
	Registry.keybindFrame = nil
	Registry.mobileToggleFrame = nil
	Registry.actionDockFrame = nil
	Registry.mainWindow = nil
	self.ActiveWindow = nil
	self.WatermarkFrame = nil
	self.KeybindFrame = nil
	self.MobileToggleFrame = nil
	self.ActionDockFrame = nil
	Registry.isPlayerWatcherBound = false
	Registry.isTeamWatcherBound = false
	Registry.activeToastHead = 1
	Registry.activeToastTail = 0
	Registry.activeToastCount = 0
	Registry.toastOrderCounter = 0
	Registry.keybindListEnabled = false
	Registry.notificationPosition = "TopLeft"
	Registry.lowercaseText = true
	Registry.compactSliders = false
	Registry.backdropDim = true
	Theme.resetTextSizes()
	table.clear(Registry.activeToastQueue)
	table.clear(Registry.userHiddenRows)
	table.clear(Registry.themeBindings)
	table.clear(Registry.themeTokenIndex)
	table.clear(Registry.surfaceBindings)
	table.clear(Registry.surfaceTokenIndex)
	table.clear(Registry.fontBindings)
	table.clear(Registry.fontRoleIndex)
	table.clear(Registry.textSizeBindings)
	table.clear(Registry.textSizeRoleIndex)
	table.clear(Registry.textLayoutCallbacks)
	table.clear(Registry.searchEntries)
	table.clear(Registry.keybindBuckets)
	table.clear(Registry.keybindHudEntries)
	table.clear(Registry.dependencyBoxes)
	table.clear(Registry.dependencyWatchers)
	table.clear(Registry.playerDropdowns)
	table.clear(Registry.teamDropdowns)
	table.clear(Registry.unloadCallbacks)
end

local defaultFont = FontLoader.loadCozetteVector()
if defaultFont ~= nil then
	Library:RegisterFontPreset("cozettevector", defaultFont)
	Library:SetFont("cozettevector")
	Library:SetMonoFont("cozettevector")
end

return Library
