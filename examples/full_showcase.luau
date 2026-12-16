--!strict
-- DevoidUI Complete Feature Showcase
-- Swap the loader line below with `loadfile("DevoidUI.luau")()` when testing local dist builds.
local REPO_BASE = "https://raw.githubusercontent.com/Aureeeus/devoid-ui/main/"
local Library = loadstring(game:HttpGet(REPO_BASE .. "dist/DevoidUI.luau"))()

local Players = cloneref(game:GetService("Players"))
local RunService = cloneref(game:GetService("RunService"))

local ThemeManager = Library.ThemeManager
local SaveManager = Library.SaveManager

-- 1. Optional: Register custom presets before building ThemeManager so they appear in the preset dropdown.
Library:RegisterThemePreset("Obsidian Mint", {
	BgCanvas = Color3.fromRGB(10, 12, 14),
	BgSidebar = Color3.fromRGB(14, 17, 20),
	BgSurface = Color3.fromRGB(19, 23, 28),
	BgElevated = Color3.fromRGB(27, 33, 40),
	BgHover = Color3.fromRGB(36, 44, 53),
	BorderSubtle = Color3.fromRGB(40, 48, 58),
	BorderStrong = Color3.fromRGB(62, 74, 88),
	TextPrimary = Color3.fromRGB(240, 246, 250),
	TextSecondary = Color3.fromRGB(178, 194, 206),
	TextMuted = Color3.fromRGB(118, 134, 148),
	TextOnAccent = Color3.fromRGB(10, 12, 14),
	AccentPrimary = Color3.fromRGB(52, 211, 153),
	AccentHover = Color3.fromRGB(110, 231, 183),
	StatusSuccess = Color3.fromRGB(52, 211, 153),
	StatusWarning = Color3.fromRGB(245, 158, 11),
	StatusDanger = Color3.fromRGB(244, 63, 94),
})

-- 2. Create the main window hidden (`AutoShow = false`) so the splash loader reveals it once ready.
local Window = Library:CreateWindow({
	Title = "DevoidUI",
	Subtitle = "full showcase",
	FooterText = "rightshift: toggle | ctrl+k: search",
	Center = true,
	AutoShow = false,
	AutoScale = true,
	Lowercase = false,
	FlipAnimation = true,
	BackdropDim = true,
	ToggleKey = Enum.KeyCode.RightShift,
	PresetPrefix = "config: ",
	PresetLabel = "default",
	NotificationPosition = "TopLeft",
	Search = {
		Placeholder = "search controls...",
		Width = 196,
		AutoSwitchTab = true,
	},
})

-- 3. Sections & Tabs across all 6 bundled PNG icons (main, combat, visuals, world, misc, settings)
local OverviewSection = Window:AddSection("Overview")
local MainTab = OverviewSection:AddTab("Main", "main")

local GameplaySection = Window:AddSection("Gameplay")
local CombatTab = GameplaySection:AddTab("Combat", "combat")
local VisualsTab = GameplaySection:AddTab("Visuals", "visuals")
local WorldTab = GameplaySection:AddTab("World", "world")

local SystemSection = Window:AddSection("System")
local MiscTab = SystemSection:AddTab("Misc", "misc")
local SettingsTab = SystemSection:AddTab("Settings", "settings")

-- 4. Main Tab: Overview, Live Icon Switcher, & Responsive PC Scale Controls
local OverviewBox = MainTab:AddLeftGroupbox("Session Overview")
local SessionLabel = OverviewBox:AddLabel({
	Text = "Player: " .. Players.LocalPlayer.Name,
	Tooltip = "Resolved through cloneref(Players)",
})
OverviewBox:AddLabel({
	Text = "Resize the game window or drag edges to verify viewport clamping and adaptive scale.",
	DoesWrap = true,
})
OverviewBox:AddDivider()

OverviewBox:AddSlider("WindowUiScale", {
	Text = "UI Scale Override",
	Default = 1,
	Min = 0.75,
	Max = 1.75,
	Rounding = 2,
	Suffix = "x",
	Ignore = true,
	Callback = function(scaleValue)
		Library:SetScale(scaleValue)
	end,
})

local ScaleActions = OverviewBox:AddButton({
	Text = "Reset AutoScale",
	Style = "Primary",
	Tooltip = "Reverts to automatic PC resolution scaling",
	Func = function()
		Library:SetScale(nil)
		Library:Notify("Scale", "Reverted to automatic PC viewport scaling", 2.5, "Info")
	end,
})
ScaleActions:AddButton({
	Text = "Pulse Border",
	Style = "Secondary",
	Func = function()
		Window:PulseSpecular()
	end,
})

local IconBox = MainTab:AddRightGroupbox("Icons & HUD Preview")
IconBox:AddDropdown("SearchIconPick", {
	Text = "Search Bar Icon",
	Values = { "main", "combat", "visuals", "world", "misc", "settings" },
	Default = "main",
	Ignore = true,
	Callback = function(iconName)
		Window:SetSearchIcon(iconName)
	end,
})
IconBox:AddDropdown("WatermarkIconPick", {
	Text = "Watermark Icon",
	Values = { "home", "aimbot", "esp", "globe", "wrench", "gear" },
	Default = "home",
	Ignore = true,
	Callback = function(aliasName)
		Library:SetWatermarkConfig({ Icon = aliasName })
	end,
})
IconBox:AddDropdown("KeybindStylePick", {
	Text = "Keybind HUD Style",
	Values = { "Tactical", "Ghost", "Counter" },
	Default = "Tactical",
	Callback = function(styleName)
		Library:SetKeybindStyle(styleName)
	end,
})
IconBox:AddToggle("ShowWatermark", {
	Text = "Show Watermark",
	Default = true,
	Callback = function(visible)
		Library:SetWatermarkVisibility(visible)
	end,
})
IconBox:AddToggle("ShowKeybindList", {
	Text = "Show Keybind List",
	Default = true,
	Callback = function(visible)
		Library:SetKeybindListVisibility(visible)
	end,
})

-- 5. Combat Tab: Toggles, KeyPickers, Sliders, Dropdowns & DependencyBox
local AimGroup = CombatTab:AddLeftGroupbox("Targeting")
local AimEnabled = AimGroup:AddToggle("AimEnabled", {
	Text = "Enable Aimbot",
	Default = false,
	Tooltip = "Master toggle synced to the keybind below",
})
AimEnabled:AddKeyPicker("AimKey", {
	Text = "Aimbot",
	Default = "MouseButton2",
	Mode = "Hold",
	SyncToggleState = true,
})

-- Controls inside a DependencyBox appear only when its rule matches.
local AimDeps = AimGroup:AddDependencyBox()
AimDeps:AddSlider("AimFov", {
	Text = "Field of View",
	Default = 140,
	Min = 10,
	Max = 400,
	Rounding = 0,
	Suffix = "px",
})
AimDeps:AddSlider("AimSmooth", {
	Text = "Smoothing",
	Default = 0.25,
	Min = 0,
	Max = 1,
	Rounding = 2,
	Compact = true,
})
AimDeps:AddDropdown("Hitboxes", {
	Text = "Target Hitboxes",
	Values = { "Head", "UpperTorso", "LowerTorso", "HumanoidRootPart" },
	Default = { "Head", "UpperTorso" },
	Multi = true,
	Searchable = true,
})
AimDeps:SetupDependencies({
	{ Library.Toggles.AimEnabled, true },
})

local TargetGroup = CombatTab:AddRightTabbox("Filters")
local PriorityTab = TargetGroup:AddTab("Priority")
PriorityTab:AddDropdown("TargetMode", {
	Text = "Sort Mode",
	Values = { "Crosshair", "Closest", "Lowest Health" },
	Default = "Crosshair",
})
PriorityTab:AddDropdown("TargetPlayer", {
	Text = "Focus Player",
	SpecialType = "Player",
	ExcludeLocalPlayer = true,
	AllowNull = true,
	Searchable = true,
	Ignore = true,
})

local SafetyTab = TargetGroup:AddTab("Safety")
SafetyTab:AddToggle("SilentMode", {
	Text = "Silent Execution",
	Default = true,
})
SafetyTab:AddToggle("IgnoreChecks", {
	Text = "Bypass Visibility Check",
	Default = false,
	Risky = true,
	Tooltip = "Highlights risky options in StatusDanger color",
})

-- 6. Visuals Tab: ColorPickers, Multi-Dropdowns, & Tabbox
local EspGroup = VisualsTab:AddLeftGroupbox("Player ESP")
local BoxEsp = EspGroup:AddToggle("BoxEsp", {
	Text = "2D Bounding Box",
	Default = true,
})
BoxEsp:AddColorPicker("BoxEspColor", {
	Title = "Box Color",
	Default = Color3.fromRGB(214, 86, 109),
	Transparency = 0.1,
})
BoxEsp:AddKeyPicker("EspToggleKey", {
	Text = "ESP Toggle",
	Default = "V",
	Mode = "Toggle",
	SyncToggleState = true,
})

EspGroup:AddDropdown("EspFlags", {
	Text = "Info Flags",
	Values = { "Name", "Distance", "Health", "Weapon", "Team" },
	Default = { "Name", "Distance" },
	Multi = true,
})

local ChamsGroup = VisualsTab:AddRightGroupbox("Chams & Overlay")
ChamsGroup:AddToggle("ChamsEnabled", { Text = "Highlight Chams", Default = false })
	:AddColorPicker("ChamsFill", { Title = "Fill", Default = Color3.fromRGB(80, 170, 255), Transparency = 0.45 })
ChamsGroup:AddSlider("MaxEspDistance", {
	Text = "Max Render Distance",
	Default = 500,
	Min = 50,
	Max = 2000,
	Rounding = 0,
	Suffix = "m",
	HideMax = true,
	Compact = true,
})

-- 7. World Tab: Inputs, Numeric Validation, & Window Behavior Toggles
local WorldGroup = WorldTab:AddLeftGroupbox("Environment")
WorldGroup:AddToggle("Fullbright", { Text = "Fullbright", Default = false })
WorldGroup:AddSlider("ClockTime", {
	Text = "Clock Time",
	Default = 14,
	Min = 0,
	Max = 24,
	Rounding = 1,
	Suffix = "h",
})

local WindowPrefs = WorldTab:AddRightGroupbox("Window Behavior")
WindowPrefs:AddToggle("BackdropDimToggle", {
	Text = "Backdrop Dim",
	Default = true,
	Callback = function(enabled)
		Library:SetBackdropDim(enabled)
	end,
})
WindowPrefs:AddToggle("FlipAnimToggle", {
	Text = "3D Flip Animation",
	Default = true,
	Callback = function(enabled)
		Library:SetFlipAnimation(enabled)
	end,
})
WindowPrefs:AddInput("CustomWatermarkInput", {
	Text = "Watermark Text",
	Default = "devoid.ui | showcase",
	Placeholder = "enter watermark...",
	Finished = true,
	Callback = function(text)
		Library:SetWatermark(text)
	end,
})
WindowPrefs:AddInput("NumericCheckInput", {
	Text = "Max Target Ping",
	Default = "150",
	Numeric = true,
	Tooltip = "Rejects non-numeric input with a danger border flash",
})

-- 8. Misc Tab: Notifications, Button Styles & Split Actions
local ActionsGroup = MiscTab:AddLeftGroupbox("Actions & Notifications")
local ToastSplit = ActionsGroup:AddButton({
	Text = "Success Toast",
	Style = "Success",
	Func = function()
		Library:Notify("Operation Ready", "Triggered a Success notification", 3, "Success")
	end,
})
ToastSplit:AddButton({
	Text = "Danger Toast",
	Style = "Danger",
	Func = function()
		Library:Notify("Warning Alert", "Triggered a Danger notification", 3, "Danger")
	end,
})

ActionsGroup:AddButton({
	Text = "Confirm Action (DoubleClick)",
	Style = "Warning",
	DoubleClick = true,
	Tooltip = "Requires two clicks within 2.5s",
	Func = function()
		Library:Notify("Confirmed", "Double-click action executed", 2.5, "Warning")
	end,
})

local InfoGroup = MiscTab:AddRightGroupbox("Shortcuts")
InfoGroup:AddLabel("RightShift — Toggle Window")
InfoGroup:AddLabel("Ctrl+K — Global Fuzzy Search")
InfoGroup:AddLabel("Right-Click Slider — Type Value")
InfoGroup:AddLabel("Right-Click ColorPicker — Copy/Paste Hex")
InfoGroup:AddLabel("Right-Click KeyPicker — Switch Mode")

-- 9. Settings Tab: ThemeManager (Left) & Customizable SaveManager (Right)
ThemeManager:SetFolder("DevoidShowcase")
ThemeManager:BuildThemeSection(SettingsTab)

SaveManager:Configure({
	Folder = "DevoidShowcase",
	SubFolder = "profiles/active",
	AutoloadFile = "autoload.txt",
	IgnoreThemeSettings = true,
})
SaveManager:BuildConfigSection(SettingsTab, {
	Title = "Profiles",
	Side = "Right",
	ShowUnload = true,
	Layout = {
		"NameInput",
		"ConfigList",
		{ "Create", "Overwrite" },
		{ "Load", "Delete" },
		"Refresh",
		"Divider",
		"AutoloadStatus",
		{ "SetAutoload", "DisableAutoload" },
		"Divider",
		"Unload",
	},
	OnSave = function(name)
		SessionLabel:SetText("Saved profile: " .. name)
	end,
	OnLoad = function(name)
		SessionLabel:SetText("Active profile: " .. name)
	end,
})

-- 10. HUD Initialization & Runtime Heartbeat (cleaned up on Unload)
Library:SetWatermark("devoid.ui | showcase")
Library:SetWatermarkConfig({ Icon = "home" })
Library:SetWatermarkVisibility(true)
Library:SetKeybindListVisibility(true)

local statusAccumulator = 0
local heartbeatConn = RunService.Heartbeat:Connect(function(dt)
	statusAccumulator += dt
	if statusAccumulator < 0.5 then
		return
	end
	statusAccumulator = 0
	local aimActive = Library.Options.AimKey and Library.Options.AimKey:GetState()
	if aimActive then
		Library:SetWatermark("devoid.ui | aim active")
	end
end)

Library:OnUnload(function()
	if heartbeatConn.Connected then
		heartbeatConn:Disconnect()
	end
end)

-- 11. Launch the 1989 Synthwave Loader Screen, load autoload config, then reveal Window
local Loader = Library:CreateLoader({
	MinDuration = 2.2,
	Task = function(loader)
		loader:Step(0.25, "Initializing services...")
		task.wait(0.55)

		loader:Step(0.60, "Mounting interface & controls...")
		task.wait(0.65)

		loader:Step(0.90, "Loading autoload profile...")
		SaveManager:LoadAutoloadConfig()
		task.wait(0.55)
	end,
	OnComplete = function()
		Library:Notify("DevoidUI", "Showcase ready (RightShift to toggle)", 3.5, "Success")
	end,
	OnError = function(err)
		warn("[DevoidUI Showcase] Loader error:", err)
	end,
})

local ok, err = Loader:Wait()
if not ok then
	warn("[DevoidUI Showcase] Initialization aborted:", err)
end
