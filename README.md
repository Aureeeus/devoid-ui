# DevoidUI — Complete Developer & AI Agent Playbook

A modular, SUNC-compliant Roblox Luau UI library with a Neverlose-inspired midnight sidebar shell, Linoria-compatible `Toggles` / `Options` control registry, 3-tier semantic theming, non-clipping overlay popovers, embedded PNG icons, and JSON config/theme persistence (`SaveManager` + `ThemeManager`).

This document is the single authoritative manual for both human developers and AI coding agents integrating, extending, or customizing DevoidUI.

---

## Table of Contents

1. [Entrypoints & Lifecycle (TL;DR)](#1-entrypoints--lifecycle-tldr)
2. [Full Working Quickstart](#2-full-working-quickstart)
3. [Library, Window, Tab & Container API](#3-library-window-tab--container-api)
4. [Widget & Control API Reference](#4-widget--control-api-reference)
5. [Full Customization Playbook](#5-full-customization-playbook)
6. [Persistence: SaveManager & ThemeManager](#6-persistence-savemanager--thememanager)
7. [Cross-Environment Compatibility Matrix](#7-cross-environment-compatibility-matrix)
8. [AI Agent Integration Rules & Invariants](#8-ai-agent-integration-rules--invariants)
9. [Repository Structure, Building & Testing](#9-repository-structure-building--testing)

---

## 1. Entrypoints & Lifecycle (TL;DR)

### Single-File Bundled Load (Recommended)

`dist/DevoidUI.luau` is fully self-contained. It bundles `SaveManager`, `ThemeManager`, and all 6 built-in PNG icons (`main`, `combat`, `visuals`, `world`, `misc`, `settings`), requiring **zero** external network calls after initial load.

```luau
local repo = "https://raw.githubusercontent.com/Aureeeus/devoid-ui/main/"
local Library = loadstring(game:HttpGet(repo .. "dist/DevoidUI.luau"))()

-- Built-in addons are already attached:
local ThemeManager = Library.ThemeManager
local SaveManager = Library.SaveManager
```

### Standalone Addon Loading (Linoria Parity)

```luau
local dist = "https://raw.githubusercontent.com/Aureeeus/devoid-ui/main/dist/"
local Library = loadstring(game:HttpGet(dist .. "DevoidUI.luau"))()
local ThemeManager = loadstring(game:HttpGet(dist .. "ThemeManager.luau"))()
local SaveManager = loadstring(game:HttpGet(dist .. "SaveManager.luau"))()

ThemeManager:SetLibrary(Library)
SaveManager:SetLibrary(Library)
```

### Runtime Lifecycle & Built-In Shortcuts

| Behavior | Details |
| :--- | :--- |
| **Auto-Cleanup on Re-Execute** | On load, if `getgenv().__DEVOID_UI_ACTIVE` holds a prior instance, `Library:Unload()` is called automatically before mounting the new UI. |
| **Global Registry Mirrors** | `Library.Toggles` and `Library.Options` are mirrored to `getgenv().Toggles` and `getgenv().Options` (and cleared on `Unload()`). |
| **Clean Teardown (`Library:Unload()`)** | Cancels active tweens, toast timers, and keybind capture; runs `Library:OnUnload` callbacks; disconnects all tracked `RBXScriptConnection`s; destroys `ScreenGui` and `BlurEffect`. |
| **Built-In Keyboard/Mouse UX** | `RightShift` (configurable `ToggleKey`) toggles window visibility; `Ctrl+K` focuses global fuzzy search; `Escape` closes active popovers or clears a listening `KeyPicker`; right-click a `Slider` for direct numeric entry; right-click a `KeyPicker` for mode selection; right-click a `ColorPicker` for copy/paste hex (also writes to OS clipboard). |
| **Built-In Touch & Mobile UX** | Auto-detects `"Touch"` vs `"Desktop"` live via `LastInputTypeChanged`; renders floating `MobileToggle` + TopHeader `MinimizeWindowButton`, collapses 2-column tabs into a single column (`Compact` / `Mobile`), switches sliders to tap/drag/long-press numeric entry, opens KeyPicker touch action popovers (with `Pin` to `ActionDock`), adds inline ColorPicker `Copy`/`Paste`, and suppresses `CustomCursor` / `Modal` / hover tooltips on touchscreens. |

---

## 2. Full Working Quickstart

```luau
local repo = "https://raw.githubusercontent.com/Aureeeus/devoid-ui/main/"
local Library = loadstring(game:HttpGet(repo .. "dist/DevoidUI.luau"))()

local Window = Library:CreateWindow({
	Title = "devoid",
	Subtitle = "v1.0.0",
	FooterText = "ready",
	Center = true,
	AutoShow = true,
	ToggleKey = Enum.KeyCode.RightShift,
	NotificationPosition = "TopLeft",
})

-- Tabs (embedded PNG icons resolve offline automatically)
local CombatSection = Window:AddSection("combat")
local CombatTab = CombatSection:AddTab("aimbot", "combat")
local VisualsTab = Window:AddTab("visuals", "visuals")
local SettingsTab = Window:AddTab("settings", "settings")

-- Left & Right Groupboxes
local AimGroup = CombatTab:AddLeftGroupbox("targeting")
local FovGroup = CombatTab:AddRightGroupbox("field of view")

local AimEnabled = AimGroup:AddToggle("AimEnabled", {
	Text = "enable aimbot",
	Default = false,
	Tooltip = "master toggle for targeting",
	Callback = function(enabled)
		print("AimEnabled:", enabled)
	end,
})

local AimKey = AimEnabled:AddKeyPicker("AimKey", {
	Default = "MouseButton2",
	Mode = "Hold",
	SyncToggleState = false,
})

AimGroup:AddSlider("Smoothing", {
	Text = "smoothing",
	Default = 0.25,
	Min = 0,
	Max = 1,
	Rounding = 2,
	Suffix = "s",
})

AimGroup:AddDropdown("TargetPart", {
	Text = "hitboxes",
	Values = { "Head", "UpperTorso", "HumanoidRootPart" },
	Default = { "Head" },
	Multi = true,
	Searchable = true,
})

-- Dependency Box (visible only when AimEnabled == true)
local AimAdvanced = AimGroup:AddDependencyBox()
AimAdvanced:AddToggle("VisibleOnly", { Text = "visibility check", Default = true })
AimAdvanced:SetupDependencies({ { AimEnabled, true } })

-- Tabbox with sub-tabs (created directly on a Tab)
local CircleBox = CombatTab:AddRightTabbox("fov circle")
local CircleMain = CircleBox:AddTab("general")
local CircleToggle = CircleMain:AddToggle("DrawFov", { Text = "show fov", Default = true })
CircleToggle:AddColorPicker("FovColor", {
	Title = "fov color",
	Default = Color3.fromRGB(214, 86, 109),
	Transparency = 0.2,
})

-- Visuals Tab (SpecialType = "Player" auto-syncs with Players service)
local EspGroup = VisualsTab:AddLeftGroupbox("players")
EspGroup:AddDropdown("TargetPlayer", {
	Text = "priority player",
	Values = {},
	SpecialType = "Player",
	ExcludeLocalPlayer = true,
	AllowNull = true,
})

-- HUD Overlays
Library:SetWatermark("devoid.ui | live")
Library:SetWatermarkConfig({ Icon = "home", ShowDot = false })
Library:SetWatermarkVisibility(true)
Library:SetKeybindListVisibility(true)

-- Built-in ThemeManager & SaveManager
Library.ThemeManager:SetFolder("DevoidUI")
Library.ThemeManager:BuildThemeSection(SettingsTab)

Library.SaveManager:SetFolder("DevoidUI")
Library.SaveManager:IgnoreThemeSettings()
Library.SaveManager:BuildConfigSection(SettingsTab)
Library.SaveManager:LoadAutoloadConfig()

Library:Notify("DevoidUI Loaded", "Press RightShift to toggle", 3, "Success")

-- Clean up game hooks/drawings when UI unloads or script re-executes
Library:OnUnload(function()
	print("Cleaned up user connections")
end)
```

---

## 3. Library, Window, Tab & Container API

### `Library:CreateWindow(config: WindowConfig?)`

Creates and mounts the primary `ScreenGui` (inside `WindowConfig.Parent`, `gethui()`, `CoreGui`, or `PlayerGui`) and returns `Window`.

| Field | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `Title` | `string?` | `"devoid"` | Compatibility field (no-op; `BrandHeader` displays the built-in DEVOID wordmark). |
| `Subtitle` | `string?` | `nil` | Optional subtitle shown next to breadcrumb in `TopHeader`. |
| `Size` | `(Vector2 \| UDim2)?` | `Vector2.new(760, 520)` | Initial window dimensions in pixels. |
| `MinSize` | `Vector2?` | `Vector2.new(min(540, W), min(380, H))` | Minimum resize dimensions. |
| `Position` | `UDim2?` | Centered or `(80, 80)` | Explicit window position. |
| `Parent` | `Instance?` | `nil` | Custom `ScreenGui` parent override (bypasses `gethui()`/`CoreGui`). |
| `Center` | `boolean?` | `true` | Centers the window when `Position` is omitted. |
| `AutoShow` | `boolean?` | `true` | Immediately shows window on creation (`false` keeps it hidden until toggled). |
| `SidebarWidth` | `number?` | `86` | Width of the left navigation rail in pixels. |
| `ToggleKey` | `Enum.KeyCode?` | `Enum.KeyCode.RightShift` | Key to toggle window visibility. |
| `FooterText` | `string?` | `nil` | Optional `22px` footer bar text at bottom of `ContentArea`. |
| `LogoIcon` | `string?` | `nil` | Compatibility field (no-op; `BrandHeader` displays the built-in DEVOID wordmark). |
| `ShowLogo` | `boolean?` | `true` | Compatibility field (no-op; `BrandHeader` displays the built-in DEVOID wordmark). |
| `CompactSliders` | `boolean?` | `false` | Global default for `SliderConfig.Compact`. |
| `BackdropDim` | `boolean?` | `true` | Dims the viewport behind the open window. |
| `SearchIcon` | `string?` | `nil` | Custom icon replacing the built-in vector search lens. |
| `SearchPlaceholder` | `string?` | `"search..."` | Placeholder text for the `TopHeader` search box. |
| `ShowSearch` | `boolean?` | `true` | Shows or hides the `TopHeader` search bar. |
| `Search` | `SearchConfig?` | `nil` | Full search bar config (`Visible`, `Width`, `Height`, `Placeholder`, `Icon`, `TextSize`, `FontRole`, `ShowShortcutBadge`, `ShortcutKey`, `ShortcutModifier`, `ShortcutText`, `ClearButton`, `AutoSwitchTab`, `OnSearch`). |
| `ShowPresetPill` | `boolean?` | `true` | Shows or hides the `preset: ...` status pill in `TopHeader`. |
| `PresetPrefix` | `string?` | `"preset: "` | Customizes the prefix on the status pill (e.g. `"config: "` or `""`). |
| `PresetLabel` | `string?` | `"default"` | Initial value shown on the status pill before `SaveManager` loads. |
| `Lowercase` | `boolean?` | `true` | Automatically lowercases UI text (`false` preserves exact casing). |
| `Resizable` | `boolean?` | `true` | Enables bottom-right resize grip. |
| `AutoScale` | `boolean?` | `true` | Automatically scales UI on >1080p displays and compact PC windows while keeping 720p–1080p at `1.0`. |
| `Scale` | `number?` | `nil` | Optional explicit UI scale override (`0.75`–`1.75`; bypasses `AutoScale` while set). |
| `TextScale` | `number?` | `1` | Global text multiplier (`0.75`–`1.50`). |
| `TextSizes` | `TextSizeConfig?` | `nil` | Initial base sizes (`8`–`28`) for `{ Title, Header, Label, Control, Meta, Micro }`. |
| `FlipAnimation` | `boolean?` | `true` | Enables 3D flip card open/close animation (`false` uses fast scale fade). |
| `CustomCursor` | `(boolean \| "Auto")?` | `true` | Controls custom cursor + first-person `Modal` unlock (`"Auto"` or Touch mode suppresses it automatically on touchscreens). |
| `InputMode` | `InputMode?` | `"Auto"` | Pointer/interaction mode (`"Auto" \| "Desktop" \| "Touch"`). |
| `LongPressDuration` | `number?` | `0.42` | Stationary touch hold duration (`0.18`–`1.5`s) before a Slider opens numeric text entry. |
| `TouchDragThreshold` | `number?` | `8` | Finger movement deadzone (`2`–`32`px) separating taps from drags. |
| `ShowMinimizeButton` | `(boolean \| "Auto")?` | `"Auto"` | TopHeader vector minimize button (`"Auto"` shows on Touch only when `MobileToggle` hides while open or is disabled; `true`/`false` overrides; `ShowCloseButton` kept as alias). |
| `MobileToggle` | `(boolean \| MobileToggleMode \| MobileToggleConfig)?` | `"Auto"` | Floating draggable toggle button (`"Auto"` shows on Touch, `"Always"` / `true`, `"Never"` / `false`, or full config table). |
| `ActionDock` | `(boolean \| ActionDockMode \| ActionDockConfig)?` | `"Auto"` | Floating on-screen quick-action bar for pinned `KeyPicker` binds (`"Auto"` shows on Touch when >=1 keybind is pinned). |
| `LayoutMode` | `LayoutMode?` | `"Auto"` | Responsive layout breakpoint override (`"Auto" \| "Desktop" \| "Compact" \| "Mobile"`). |
| `Density` | `DensityMode?` | `"Auto"` | Control row/hit-target density (`"Auto" \| "Compact" \| "Touch"`). |
| `Responsive` | `ResponsiveConfig?` | `nil` | Fine-tunes `{ LayoutMode, Density, SingleColumnBreakpoint, CompactSidebarWidth, HideSidebarLabelsOnMobile, SafeAreaPadding }`. |
| `MaxNotifications` | `number?` | `15` | Concurrent toast limit (minimum `1`). |
| `NotificationPosition` | `NotificationPosition?` | `"TopLeft"` | `"TopLeft" \| "TopRight" \| "BottomLeft" \| "BottomRight"`. |

### `Library:CreateLoader(config: LoaderConfig?)` (alias `Library:ShowLoader`)

Launches the 1989 Hotline Miami-inspired custom loader screen in an isolated `ScreenGui` (mounted via `gethui()`) while executing hooks, module loading, and configuration setup on a separate thread. Progress is capped at `96%` and completion is held until **both** `MinDuration` has elapsed and every attached worker thread finishes.

```luau
local Window = Library:CreateWindow({
	Title = "devoid",
	AutoShow = false, -- Automatically revealed once the loader completes
})

local Loader = Library:CreateLoader({
	MinDuration = 2.4,
	Task = function(loader)
		loader:Step(0.25, "Installing oth hooks...")
		-- installHooks()
		task.wait(0.8)

		loader:Step(0.70, "Loading modules...")
		-- loadModules()
		task.wait(0.8)
	end,
	OnError = function(err)
		warn("Initialization fault:", err)
	end,
})

local ok, err = Loader:Wait()
```

| `LoaderHandle` Method | Description |
| :--- | :--- |
| `loader:SetTitle(title)` | Dynamically updates the main uppercase loading heading text. |
| `loader:SetProgress(progress, status?)` | Sets progress (`0..1`, capped at `96%` while worker threads are active) and optional status text. |
| `loader:SetStatus(message)` | Updates the status line beneath the progress bar. |
| `loader:Step(progress, status)` | Shorthand for `SetProgress(progress, status)`. |
| `loader:AttachTask(fn)` | Spawns an additional tracked worker thread (`task.spawn` + `pcall`); failure triggers `Fail()`. |
| `loader:Finish()` | Signals completion when driving the loader manually without `Task` / `AttachTask`. |
| `loader:Fail(errorMessage)` | Transitions into fault state with `[ DISMISS ]` / `Esc` recovery and fires `OnError`. |
| `loader:Wait()` | Yields the calling coroutine until completion, fault, or destruction; returns `(ok, err?)`. |
| `loader:Destroy()` | Immediately tears down the loader `ScreenGui`, tweens, and `RenderStepped` connections. |

#### `LoaderConfig` Fields

| Field | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `Title` | `string?` | `"INITIALIZING DEVOID"` | Main uppercase loading heading (converted to uppercase). |
| `CompleteTitle` | `string?` | `"INITIALIZATION COMPLETE"` | Heading displayed once `Finish()` / worker threads complete. |
| `CompleteStatus` | `string?` | `"READY — LAUNCHING INTERFACE"` | Status line displayed on completion. |
| `InitialStatus` | `string?` | `StatusMessages[1]` | Initial status text rendered before any `Step` / `SetStatus` call. |
| `StatusMessages` | `{ string }?` | 5 built-in steps | Auto-cycled status messages when not manually overridden. |
| `StatusPrefix` | `string?` | `"// "` | Prefix prepended to the live status line. |
| `ShowCursor` | `boolean?` | `true` | Appends a blinking `_` cursor to `StatusLabel`. |
| `FaultTitle` | `string?` | `"INITIALIZATION FAULT"` | Heading shown when `Fail()` is called or a `Task` throws. |
| `DismissText` | `string?` | `"[ DISMISS ]"` | Button label shown in the fault state to dismiss the loader. |
| `Logo` | `string?` | Embedded DEVOID wordmark | Custom asset URI (`rbxassetid://`, URL, workspace path, or registered icon name). |
| `LogoSize` | `(Vector2 \| UDim2)?` | `UDim2.new(1, 0, 0, 158)` | Custom center logo stage dimensions. |
| `TextScale` | `number?` | `1` | Clamped multiplier (`0.75`–`1.50`) applied to loader typography sizes. |
| `TitleTextSize` | `number?` | `15` | Base size (`8`–`28`) for `TitleLabel` (scaled by `TextScale`). |
| `StatusTextSize` | `number?` | `12` | Base size (`8`–`28`) for `StatusLabel` and `PercentLabel` (scaled by `TextScale`). |
| `Font` | `(Enum.Font \| Font)?` | `Enum.Font.Code` | Font applied to `StatusLabel`, `PercentLabel`, and `DismissButton`. |
| `TitleFont` | `(Enum.Font \| Font)?` | `Enum.Font.GothamBlack` | Font applied to `TitleLabel`. |
| `MinDuration` | `number?` | `2.4` | Minimum display duration in seconds before completion can begin. |
| `HoldCompleteDuration` | `number?` | `0.45` | Brief hold duration on `CompleteTitle` before fading out. |
| `ExitDuration` | `number?` | `0.4` | Fade-out transition duration before revealing the main UI. |
| `AutoRevealWindow` | `boolean?` | `true` | Automatically reveals `Library.ActiveWindow` on completion. |
| `Parent` | `Instance?` | `nil` | Custom `ScreenGui` parent override (defaults to `gethui()` / `Services.mountScreenGui`). |
| `Task` | `((loader) -> ())?` | `nil` | Primary background worker function spawned via `task.spawn`. |
| `OnComplete` | `(() -> ())?` | `nil` | Callback invoked when the loader completes normally. |
| `OnError` | `((err: string) -> ())?` | `nil` | Callback invoked with error string when a `Task` fails or `Fail()` runs. |

### `Library` Methods

| Method | Description |
| :--- | :--- |
| `Library:Toggle(visible?: boolean)` | Toggles or explicitly sets `ActiveWindow` visibility. |
| `Library:SetToggleKey(keyCode: Enum.KeyCode)` | Updates the window toggle hotkey. |
| `Library:SetGuiParent(parent: Instance?)` | Overrides and reparents `ScreenGui` live. |
| `Library:SetTheme(presetOrTokens)` | Applies a preset name (`string`) or partial token map (`{ [string]: Color3 }`). |
| `Library:SetThemeToken(tokenName: string, color: Color3)` | Updates a single semantic color token live across all bound instances (`O(K)`). |
| `Library:RegisterThemePreset(name: string, tokens: ThemeTokens)` | Registers a custom preset for `SetTheme` and `ThemeManager`. |
| `Library:RegisterFontPreset(name: string, fontSpec)` | Registers a custom font preset (`Enum.Font`, `Font`, or `FontPackInput`). |
| `Library:SetFont(fontSpec)` / `Library:SetMonoFont(fontSpec)` | Sets primary UI font pack or monospace HUD/value font. |
| `Library:SetTextScale(scale: number)` | Scales all registered text sizes (`0.75`–`1.50`). |
| `Library:SetScale(scale: number?)` | Sets an explicit window `UIScale` (`0.75`–`1.75`), or `nil` to revert to `AutoScale`. |
| `Library:SetFontSizes(sizes: TextSizeConfig)` | Overrides base sizes for `{ Title, Header, Label, Control, Meta, Micro }` (`8`–`28`). |
| `Library:SetSurfaceStyle(config: SurfaceConfig)` | Sets `{ WindowTransparency, SurfaceTransparency, BlurSize }`. |
| `Library:SetCompactSliders(enabled: boolean)` | Sets default compact slider mode for subsequently created sliders. |
| `Library:SetLowercase(enabled: boolean)` | Sets lowercase text formatting for subsequently created controls/titles. |
| `Library:SetBackdropDim(enabled: boolean)` | Enables/disables backdrop dimming live. |
| `Library:SetFlipAnimation(enabled: boolean)` | Enables/disables flip animation live. |
| `Library:SetInputMode(mode: InputMode): boolean` | Sets `"Auto"`, `"Desktop"`, or `"Touch"` input behavior live. |
| `Library:GetInputMode(): ResolvedInputMode` | Returns active resolved mode (`"Desktop" \| "Touch"`). |
| `Library:GetInputModePreference(): InputMode` | Returns configured mode preference (`"Auto" \| "Desktop" \| "Touch"`). |
| `Library:IsTouchInput(): boolean` | Convenience check returning `true` when resolved input mode is `"Touch"`. |
| `Library:OnInputModeChanged(callback)` | Subscribes to live Desktop <-> Touch transitions; returns an unsubscribe function. |
| `Library:SetLongPressDuration(seconds: number): boolean` | Sets Touch slider long-press duration (`0.18`–`1.5`s). |
| `Library:SetTouchDragThreshold(pixels: number): boolean` | Sets Touch tap-vs-drag threshold (`2`–`32`px). |
| `Library:SetLayoutMode(mode: LayoutMode): boolean` | Sets `"Auto"`, `"Desktop"`, `"Compact"`, or `"Mobile"` breakpoint override. |
| `Library:GetLayoutMode(): ResolvedLayoutMode` | Returns active resolved layout (`"Desktop" \| "Compact" \| "Mobile"`). |
| `Library:SetDensity(mode: DensityMode): boolean` | Sets `"Auto"`, `"Compact"`, or `"Touch"` control spacing/height density. |
| `Library:GetDensity(): ResolvedDensityMode` | Returns active resolved density (`"Compact" \| "Touch"`). |
| `Library:SetResponsiveConfig(config: ResponsiveConfig)` | Updates breakpoint, compact sidebar width, label hiding, and safe-area inset rules live. |
| `Library:OnLayoutChanged(callback)` | Subscribes to `(layout, density)` changes; returns an unsubscribe function. |
| `Library:SetMobileToggleConfig(config: MobileToggleConfig)` | Configures `MobileToggle` sizing, text, icon, corner radius, snap-to-edge, hide-when-open, and callbacks. |
| `Library:SetMobileToggleVisibility(modeOrVisible)` | Accepts `boolean \| "Auto" \| "Always" \| "Never"`; returns `boolean`. |
| `Library:GetMobileToggleFrame(): Frame?` | Returns the `MobileToggle` outer `Frame` (also exposed as `Library.MobileToggleFrame`). |
| `Library:SetActionDockConfig(config: ActionDockConfig)` | Configures `ActionDock` orientation, spacing, button dimensions, font/colors, and position callback. |
| `Library:SetActionDockVisibility(modeOrVisible)` | Accepts `boolean \| "Auto" \| "Always" \| "Never"`; returns `boolean`. |
| `Library:GetActionDockFrame(): Frame?` | Returns the `ActionDock` outer `Frame` (also exposed as `Library.ActionDockFrame`). |
| `Library:SetActionDockLayout(layout: ActionDockLayout): boolean` | Switches between `"Dock"` (single bar, default) and `"Floating"` (independent per-button positions). |
| `Library:GetActionDockLayout(): ActionDockLayout` | Returns active ActionDock layout (`"Dock" \| "Floating"`). |
| `Library:SetActionDockLocked(locked: boolean)` | Locks/unlocks dragging individual `"Floating"` chips (defaults to `true` so `Hold` binds never conflict with drags). |
| `Library:IsActionDockLocked(): boolean` | Returns whether `"Floating"` chips are locked for gameplay interaction. |
| `Library:SetActionButtonPosition(idx: string, position: UDim2): boolean` | Sets and viewport-clamps an individual `"Floating"` chip position by `KeyPicker` index. |
| `Library:GetActionButtonPositions(): { [string]: UDim2 }` | Returns shallow copy of custom `"Floating"` chip positions. |
| `Library:ResetActionButtonPositions()` | Clears stored `"Floating"` chip positions and restores default cascade slots. |
| `Library:GetPinnedActions(): { string }` | Returns ordered `KeyPicker` indexes currently pinned to `ActionDock`. |
| `Library:RegisterIcon(name: string, source: string)` | Registers a named icon (`rbxassetid://`, URL, or file path). |
| `Library:SetIconFolder(folderPath: string)` | Sets local workspace icon cache folder (default `"DevoidUI/icons"`). |
| `Library:SetIconBaseUrl(baseUrl: string?)` | Sets remote CDN base URL for short icon names. |
| `Library:Notify(title, description?, durationSeconds?, tone?)` | Shows a toast (`Library:Notify("Msg", 3)` 2-arg form also supported). |
| `Library:SetMaxNotifications(limit: number)` | Updates concurrent toast cap and evicts excess oldest toasts immediately. |
| `Library:SetNotificationPosition(position)` | Moves toast stack to `"TopLeft"`, `"TopRight"`, `"BottomLeft"`, or `"BottomRight"`. |
| `Library:SetWatermark(text: string)` | Updates watermark text. |
| `Library:SetWatermarkConfig(config: WatermarkConfig)` | Configures watermark icon, dot, accent line, position, casing, dragging, and typography (`TextSize`, `FontRole`). |
| `Library:SetWatermarkVisibility(visible: boolean)` | Shows/hides watermark and shifts `TopLeft` toast offset automatically. |
| `Library:SetKeybindListVisibility(visible: boolean)` | Shows/hides the active keybinds HUD. |
| `Library:SetKeybindAutoHide(enabled: boolean)` | Hides keybind HUD when no binds are active and menu is closed. |
| `Library:SetKeybindListConfig(config: KeybindListConfig)` | Configures keybind HUD `{ Title, Position, AutoHide, Draggable, Lowercase, Width, AutoWidth, MaxWidth, AccentColor, ShowMode, TextSize, FontRole }` with dynamic expansion enabled by default (`AutoWidth = true`), borderless `[key]` tokens aligned to the widest active mode, and `Width` acting as the minimum width (or fixed width when `AutoWidth = false`). |
| `Library:AddToolTip(infoStr: string, hoverInstance: GuiObject)` | Binds a floating tooltip to any custom `GuiObject`. |
| `Library:UpdateDependencyBoxes()` | Manually re-evaluates all registered `DependencyBox` rules. |
| `Library:OnUnload(callback: () -> ())` | Registers a teardown callback invoked during `Library:Unload()`. |
| `Library:Unload()` | Destroys UI, disconnects all signals, cancels timers/tweens, clears globals. |

### `Window`, `Section`, `Tab`, `Groupbox` & `Tabbox` Methods

- **Window**:
  - `Window:AddSection(sectionName: string)` -> returns `Section` with `:AddTab(tabName: string, iconSource?: string)`
  - `Window:AddTab(tabName: string, iconSource?: string)` -> adds tab under `"general"` section
  - `Window:SelectTab(tabOrName: Tab | string): boolean` -> activates a visible tab by handle or name
  - `Window:SetVisible(visible: boolean)` / `Window:SetSize(newSize: Vector2)` / `Window:SetPosition(newPos: UDim2)` / `Window:SetScale(scale: number?)`
  - `Window:SetTitle(newTitle: string)` / `Window:SetWindowTitle(newTitle: string)` (compatibility no-op) / `Window:SetSubtitle(text: string?)` / `Window:SetFooterText(text: string?)`
  - `Window:SetLogoIcon(iconSource: string?)` (compatibility no-op) / `Window:SetSearchIcon(iconSource: string?)` / `Window:SetConfigLabel(presetName: string)`
  - `Window:SetSearchConfig(config: SearchConfig)` / `Window:SetSearchVisible(visible: boolean)` / `Window:SetSearchPlaceholder(text: string)`
  - `Window:SetSearchText(query: string)` / `Window:ClearSearch()` / `Window:FocusSearch()`
  - `Window:SetBackdropDim(enabled: boolean)` / `Window:SetFlipAnimation(enabled: boolean)` / `Window:PulseSpecular()`
  - `Window:SetCustomCursor(enabled: boolean | "Auto")` / `Window:SetMinimizeButtonMode(mode: boolean | "Auto")` (`SetCloseButtonMode` alias)
  - `Window:IsSingleColumn(): boolean` / `Window:GetSidebarWidth(): number`
- **Tab**:
  - `Tab:AddLeftGroupbox(title: string)` / `Tab:AddRightGroupbox(title: string)` / `Tab:AddGroupbox(title | { Name, Side = 1 | 2 })`
  - `Tab:AddLeftTabbox(title?: string)` / `Tab:AddRightTabbox(title?: string)` / `Tab:AddTabbox({ Name?, Side = 1 | 2 }?)`
  - `Tab:SetVisible(visible: boolean)` / `Tab:Show()` / `Tab:Hide()` (`ShowTab` / `HideTab` aliases)
- **Tabbox**:
  - `Tabbox:AddTab(subName: string)` -> returns sub-tab container supporting all Groupbox widget methods plus `:Show()` / `:Hide()` (`ShowTab` / `HideTab`).

---

## 4. Widget & Control API Reference

All `Groupbox`, `Tabbox` sub-tab, and `DependencyBox` containers expose the same widget methods. Every widget config also accepts optional `TextSize: number?` and `FontRole: FontRole?` (`"Primary" | "PrimaryMedium" | "PrimaryBold" | "Mono"`), and every widget handle exposes `:SetTextSize(size: number?): boolean` (passing `nil` clears the per-widget override back to the global role size):

### Toggle (`Library.Toggles[idx]`)

```luau
local MyToggle = Group:AddToggle("EspBoxes", {
	Text = "Box ESP",
	Default = false,
	Risky = false, -- Renders label in StatusDanger color
	Tooltip = "Draws 2D bounding boxes",
	Ignore = false, -- Exclude from SaveManager configs
	Callback = function(value: boolean) end,
})

MyToggle:SetValue(true)
MyToggle:SetText("2D Box ESP")
MyToggle:SetVisible(true)
MyToggle:OnChanged(function(value) end)
local key = MyToggle:AddKeyPicker("EspKey", { Default = "V", Mode = "Toggle", SyncToggleState = true })
local col = MyToggle:AddColorPicker("EspColor", { Title = "Box Color", Default = Color3.new(1, 1, 1), Transparency = 0 })
```

### Slider (`Library.Options[idx]`)

```luau
local FovSlider = Group:AddSlider("AimFov", {
	Text = "FOV Radius",
	Default = 120,
	Min = 10,
	Max = 360,
	Rounding = 0, -- Decimal places (0 = integer)
	Prefix = "",
	Suffix = "px",
	Compact = false, -- Inline label:value bar when true
	HideMax = false,
	Tooltip = "Targeting cone radius",
	Ignore = false,
	Callback = function(value: number) end,
})

FovSlider:SetValue(180)
FovSlider:SetValue(180, true) -- silent = true skips Callback/Changed/dependents
FovSlider:SetMin(20)
FovSlider:SetMax(500)
FovSlider:SetText("Field of View")
FovSlider:SetVisible(true)
FovSlider:OnChanged(function(value) end)
```

### Dropdown (`Library.Options[idx]`)

```luau
local ModeDrop = Group:AddDropdown("AimMode", {
	Text = "Targeting Mode",
	Values = { "Closest", "Lowest Health", "Crosshair" },
	Default = "Crosshair", -- string, index number, or table for Multi
	Multi = false,
	AllowNull = false,
	Compact = false,
	Searchable = false, -- Auto-enabled when #Values > 6
	FilterPlaceholder = "filter...",
	FilterTextSize = nil, -- Optional search input text size override
	MaxVisibleItems = 8,
	SpecialType = nil, -- "Player" or "Team" (auto-updates live from Players/Teams services)
	ExcludeLocalPlayer = false, -- Applies when SpecialType == "Player"
	PreserveValueCase = nil, -- Defaults to true when SpecialType == "Player", false otherwise
	Tooltip = "Select targeting priority",
	Ignore = false,
	Callback = function(value) end, -- string? for single; { [string]: boolean } for Multi
})

ModeDrop:SetValue("Closest")
ModeDrop:SetValues({ "Head", "Torso" }) -- Prunes stale selections & updates DependencyBoxes
ModeDrop:GetActiveValues() -- Returns { string }
ModeDrop:IsSelected("Head") -- Returns boolean
ModeDrop:ToggleValue("Head") -- Useful for Multi dropdowns
ModeDrop:Clear()
ModeDrop:SetText("Priority")
ModeDrop:SetVisible(true)
ModeDrop:OnChanged(function(value) end)
```

### Input (`Library.Options[idx]`)

```luau
local TagInput = Group:AddInput("CustomTag", {
	Text = "Config Tag",
	Default = "",
	Placeholder = "enter text...",
	Numeric = false, -- Rejects non-numeric values with StatusDanger border flash
	Finished = false, -- true = fire only on FocusLost; false = fire live on edit
	ClearOnFocus = false,
	Tooltip = "Optional tag",
	Ignore = false,
	Callback = function(text: string) end,
})

TagInput:SetValue("legit")
TagInput:SetText("Tag")
TagInput:SetVisible(true)
TagInput:OnChanged(function(text) end)
```

### Button & Split Button

```luau
local PrimaryBtn = Group:AddButton({
	Text = "Apply Settings",
	Style = "Primary", -- "Primary" | "Secondary" | "Accent" | "Success" | "Warning" | "Danger"
	DoubleClick = false, -- Requires 2 clicks within 2.5s when true
	Risky = false,
	TextColor = nil, -- Optional Color3 override
	Tooltip = "Applies active configuration",
	Func = function() end,
})

PrimaryBtn:AddTooltip("Updated tooltip")
PrimaryBtn:SetText("Apply Now")
PrimaryBtn:SetVisible(true)

-- Convert into a 50/50 split button row:
local SecondaryBtn = PrimaryBtn:AddButton({
	Text = "Reset",
	Style = "Danger",
	DoubleClick = true,
	Func = function() end,
})
SecondaryBtn:SetText("Wipe")
SecondaryBtn:AddTooltip("Clears settings")
```

### Label

```luau
local StatusLabel = Group:AddLabel({
	Text = "Status: idle",
	DoesWrap = false,
	Tooltip = "Current state",
})

StatusLabel:SetText("Status: active")
StatusLabel:SetVisible(true)
StatusLabel:AddColorPicker("LabelColor", { Default = Color3.fromRGB(255, 255, 255) })
StatusLabel:AddKeyPicker("LabelBind", { Default = "F", Mode = "Toggle" })
```

### KeyPicker (`Library.Options[idx]`)

Modes: `"Always"` (always active), `"Toggle"` (flips active state on press), `"Hold"` (active while held), `"Keypress"` (momentary press: active & fires on press, resets on release). Bound keybinds (`NoUI = false`) stay visible in `KeybindList` and highlight in `AccentPrimary` when active vs `TextMuted` when inactive (LinoriaLib style). On touchscreens, KeyPicker badges render `"dock"` / `"pinned"` pills (preserving the underlying desktop keybind in memory and saved configs) and tapping opens a touch-sized mode + `pin to dock` / `unpin` popover instead of entering `"..."` key capture.

```luau
local Bind = SomeToggle:AddKeyPicker("SilentKey", {
	Text = "Silent Aim",
	Default = "Q", -- KeyCode name, "MouseButton1".."3", or "None"
	Mode = "Toggle",
	Modes = { "Always", "Toggle", "Hold", "Keypress" },
	SyncToggleState = true,
	PinToMobile = false, -- true pins this action as an on-screen button in ActionDock
	NoUI = false, -- true hides this bind from KeybindList HUD & ActionDock
	Tooltip = "Bind key",
	Ignore = false,
	Callback = function(active: boolean) end,
	ChangedCallback = function(keyName: string) end,
})

local isActive = Bind:GetState() -- Always check GetState() in combat/render loops
Bind:SetValue({ "E", "Hold" })
Bind:SetPinned(true) -- Pin/unpin to ActionDock at runtime (persisted by SaveManager)
local isPinned = Bind:IsPinned()
Bind:OnClick(function(active) end)
Bind:DoClick()
Bind:OnChanged(function(keyName) end)
Bind:SetVisible(true)
```

### ColorPicker (`Library.Options[idx]`)

```luau
local EspColor = SomeToggle:AddColorPicker("EspColor", {
	Title = "ESP Color",
	Default = Color3.fromRGB(43, 149, 255),
	Transparency = 0, -- 0 = opaque, 1 = transparent
	Tooltip = "Right-click to copy/paste hex",
	Ignore = false,
	Callback = function(color: Color3, transparency: number) end,
})

EspColor:SetValueRGB(Color3.fromRGB(255, 80, 80), 0.25) -- optional 3rd arg `silent: boolean`
EspColor:SetValue({ 0.5, 1, 1, 0 }) -- HSVA table or Color3
EspColor:OnChanged(function(color, transparency) end)
EspColor:SetVisible(true)
```

### Layout Helpers & Dependency Boxes

```luau
Group:AddDivider()
Group:AddBlank(8) -- Vertical spacer in pixels (default 6)

local DepBox = Group:AddDependencyBox()
DepBox:AddSlider("MaxDistance", { Text = "Distance", Default = 250, Min = 50, Max = 1000 })
DepBox:SetupDependencies({
	{ Library.Toggles.EspBoxes, true },
	{ Library.Options.AimMode, "Crosshair" }, -- For Multi dropdowns: { MultiDrop, "Head" }; for KeyPicker: { KeyBind, true }
})
```

---

## 5. Full Customization Playbook

### Themes, Presets & Semantic Tokens

Built-in preset (`1`): `"default"` (Linoria Ars dark palette).

All 16 semantic tokens (plus auto-derived `AccentDark` and `BorderOuter`):
`BgCanvas`, `BgSidebar`, `BgSurface`, `BgElevated`, `BgHover`, `BorderSubtle`, `BorderStrong`, `TextPrimary`, `TextSecondary`, `TextMuted`, `TextOnAccent`, `AccentPrimary`, `AccentHover`, `StatusSuccess`, `StatusWarning`, `StatusDanger`.

```luau
-- Switch built-in preset
Library:SetTheme("default")

-- Override one or more tokens live
Library:SetThemeToken("AccentPrimary", Color3.fromRGB(0, 200, 150))
Library:SetTheme({
	AccentPrimary = Color3.fromRGB(0, 200, 150),
	AccentHover = Color3.fromRGB(45, 225, 175),
	TextOnAccent = Library.Theme.getContrastingTextColor(Color3.fromRGB(0, 200, 150)),
})

-- Register and activate a custom theme preset (appears in ThemeManager too)
Library:RegisterThemePreset("ObsidianMint", {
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
Library:SetTheme("ObsidianMint")
```

### Typography, Font Packs & Scale

Built-in font presets (`8`): `"code"` (default), `"buildersans"`, `"sourcesans"`, `"gotham"`, `"ubuntu"`, `"robotomono"`, `"jura"`, `"arcade"`.

```luau
-- Use a preset, Enum.Font, Font.new, or a multi-weight FontPackInput
Library:SetFont("gotham")
Library:SetMonoFont(Enum.Font.RobotoMono)

Library:RegisterFontPreset("CustomSans", {
	Primary = Enum.Font.BuilderSans,
	PrimaryMedium = Enum.Font.BuilderSansMedium,
	PrimaryBold = Enum.Font.BuilderSansBold,
})
Library:SetFont("CustomSans")

-- Scale text globally (0.75..1.50) and adjust role sizes (8..28)
Library:SetTextScale(1.1)
Library:SetFontSizes({
	Title = 17,
	Header = 14,
	Label = 12,
	Control = 11,
	Meta = 10,
	Micro = 9,
})

-- Override individual widgets at creation or runtime (nil clears override back to global role)
local BigBtn = Group:AddButton({ Text = "Launch", TextSize = 16, FontRole = "PrimaryBold" })
BigBtn:SetTextSize(18)
BigBtn:SetTextSize(nil)

-- Customize TopHeader search bar dimensions, shortcut, clear button, and dropdown filters
Window:SetSearchConfig({
	Width = 220,
	Height = 28,
	Placeholder = "find option...",
	TextSize = 13,
	ShortcutKey = Enum.KeyCode.F,
	ShortcutModifier = Enum.KeyCode.LeftShift,
	ClearButton = true,
	AutoSwitchTab = true,
	OnSearch = function(query, matchCount) end,
})
```

### Surface Glass, Blur & Animations

```luau
Library:SetSurfaceStyle({
	WindowTransparency = 0.15, -- 0..0.85
	SurfaceTransparency = 0.10, -- 0..0.85
	BlurSize = 10, -- 0..24 (manages a Lighting BlurEffect while window is open)
})
Library:SetBackdropDim(true)
Library:SetFlipAnimation(false)
```

### Icons & Custom Assets

Resolution order in `Icons.resolveAsync`:
1. Custom registered icons via `Library:RegisterIcon(name, source)`
2. Direct `rbxassetid://` or `rbxasset://` URIs
3. Local workspace PNGs (`<IconFolder>/<name>.png`, `assets/icons/<name>.png`, `icons/<name>.png`) validated by PNG magic bytes and loaded via `getcustomasset`
4. Embedded Base64 PNG icons (`main`, `combat`, `visuals`, `world`, `misc`, `settings`)
5. Remote HTTP fetch from `SetIconBaseUrl(url)` -> cached locally under `IconFolder` -> `getcustomasset` (falls back to embedded icon if an alias fails to download)

Built-in embedded icons & aliases:
- `main`: `home`, `house`, `menu`, `dashboard`
- `combat`: `aim`, `aimbot`, `sword`, `target`, `crosshair`
- `visuals`: `esp`, `eye`, `player`, `players`
- `world`: `globe`, `map`
- `settings`: `cog`, `gear`, `config`, `configs`
- `misc`: `wrench`, `tools`, `sliders`

```luau
Library:RegisterIcon("radar", "rbxassetid://1234567890")
Library:RegisterIcon("badge", "https://example.com/my_badge.png")

Window:SetSearchIcon("radar")
Window:AddTab("Combat", "badge")
```

### Startup Loader Customization (`ShowLoader` / `CreateLoader`)

Developers can swap branding, copy, typography, timings, and multi-thread initialization stages without altering the built-in Hotline Miami scene (twilight gradient, `UIGradient` sunset disc, aligned water reflection cone, skyline silhouettes, and VHS tracking glitches):

```luau
Library:RegisterIcon("my_hub_logo", "https://example.com/hub_wordmark.png")

local Loader = Library:ShowLoader({
	Logo = "my_hub_logo", -- Defaults to embedded DEVOID wordmark via getcustomasset
	LogoSize = UDim2.new(1, 0, 0, 140),
	Title = "BOOTING MY HUB",
	CompleteTitle = "HOOKS ACTIVE",
	CompleteStatus = "OPENING INTERFACE",
	StatusPrefix = ">> ",
	ShowCursor = true,
	FaultTitle = "HOOK INITIALIZATION FAILED",
	DismissText = "[ CLOSE ]",
	TextScale = 1.1,
	TitleTextSize = 16,
	StatusTextSize = 12,
	Font = Enum.Font.RobotoMono,
	TitleFont = Enum.Font.GothamBlack,
	MinDuration = 2.0,
	HoldCompleteDuration = 0.4,
	ExitDuration = 0.35,
	AutoRevealWindow = true,
	Task = function(h)
		h:Step(0.35, "Resolving target functions...")
		-- filtergc / oth.hook initialization
		h:Step(0.85, "Hydrating modules...")
		h:Step(1, "Ready")
	end,
	OnError = function(err)
		warn("[Loader Fault]:", err)
	end,
})

-- Optional: attach a second concurrent initialization thread
Loader:AttachTask(function(h)
	h:SetStatus("Syncing user configs...")
	-- Library.SaveManager:LoadAutoloadConfig()
end)

local ok, err = Loader:Wait()
```

### HUD Overlays (Watermark, Keybind List, Toasts) & Custom Mounting

```luau
Library:SetWatermarkConfig({
	Text = "devoid.ui | 60 fps",
	Icon = "home", -- or rbxassetid:// / URL / ""
	IconColor = Color3.fromRGB(52, 211, 153),
	ShowDot = false,
	ShowTopLine = true,
	Position = UDim2.fromOffset(12, 62),
	Draggable = true,
	Lowercase = false,
	TextSize = 11,
	FontRole = "Mono",
})
Library:SetWatermarkVisibility(true)

Library:SetKeybindListConfig({
	Title = "Active Binds",
	AutoHide = true,
	Draggable = true,
	Lowercase = false,
	Width = 220, -- Minimum width when AutoWidth = true (default); exact fixed width when AutoWidth = false
	AutoWidth = true, -- Expands dynamically to fit long labels without clipping or ellipsis
	MaxWidth = 0, -- Optional cap in px (> 0); 0 disables cap
	Position = UDim2.new(0, 12, 0.40, 0),
	ShowMode = true, -- Aligns borderless `[key]` + mode columns dynamically to the widest active mode
	AccentColor = Color3.fromRGB(0, 229, 240),
	TextSize = 11,
	FontRole = "Mono",
})
Library:SetKeybindListVisibility(true)

Library:SetNotificationPosition("BottomRight") -- "TopLeft" | "TopRight" | "BottomLeft" | "BottomRight"
Library:SetMaxNotifications(6)
Library:Notify("Saved", "Profile applied", 3, "Success") -- Tones: "Info" | "Success" | "Warning" | "Danger"
```

### Mobile, Touch & Responsive Customization

DevoidUI classifies pointer mode (`"Desktop"` vs `"Touch"` via `UserInputService.TouchEnabled`/`MouseEnabled` and live `LastInputTypeChanged`) independently from viewport size (`"Desktop"`, `"Compact"` when `X <= 1024 or Y < 600`, and `"Mobile"` when `X < 600` or touch phone dims `<= 460x960`). Because **ActionDock** already provides dedicated on-screen chips for mobile keybinds, scripts can cleanly hide the desktop `KeybindList` HUD when on Touch/Mobile:

```luau
-- Configure floating toggle, quick-action dock, and phone breakpoints
local Window = Library:CreateWindow({
	Title = "devoid",
	ShowMinimizeButton = "Auto", -- Shows automatically on Touch only if MobileToggle has HideWhenOpen = true or is disabled
	MobileToggle = {
		Enabled = "Auto", -- "Auto" | "Always" | "Never" | boolean
		-- Defaults to embedded full-color DEVOID logo inside a 72x44 container (Text/Icon optional)
		CornerRadius = 0, -- Concentric inner corner computes max(0, r - 1)
		SnapToEdge = false, -- Moves freely anywhere inside viewport bounds by default (set true to snap left/right)
		HideWhenOpen = false,
	},
	ActionDock = {
		Enabled = "Auto", -- Shows automatically on Touch whenever >=1 KeyPicker is pinned
		Layout = "Dock", -- "Dock" (single bar, default) | "Floating" (independent draggable chips)
		Locked = true, -- When "Floating", unlock (false) to drag individual chips without triggering Hold binds
		Orientation = "Horizontal", -- "Horizontal" | "Vertical" (applies to "Dock")
		Draggable = true,
		ShowMode = false,
		ButtonHeight = 36,
		MinButtonWidth = 56,
		Spacing = 4,
		ButtonPositions = {}, -- Optional { [keyPickerIdx] = UDim2 } map for "Floating" layout
		OnButtonPositionChanged = function(idx, pos) end, -- Fires once per finished Floating chip drag
	},
	Responsive = {
		LayoutMode = "Auto", -- "Auto" | "Desktop" | "Compact" | "Mobile"
		Density = "Auto", -- "Auto" | "Compact" | "Touch" (expands rows/inputs to touch-friendly 28px/24px)
		SingleColumnBreakpoint = 420, -- Collapses 2-column tabs without reparenting widgets (0 disables)
		CompactSidebarWidth = 58, -- Mobile sidebar rail width
		HideSidebarLabelsOnMobile = true,
		SafeAreaPadding = true, -- Respects GuiService:GetGuiInset() for notch/top-bar clearance
	},
})

-- Hide desktop KeybindList on Touch mode (ActionDock replaces it for pinned keybinds)
Library:SetKeybindListVisibility(not Library:IsTouchInput())
Library:OnInputModeChanged(function(mode)
	Library:SetKeybindListVisibility(mode ~= "Touch")
end)

-- Optional developer-pinned touch quick-action buttons (users can also Pin any KeyPicker via tap popover)
AimToggle:AddKeyPicker("AimKey", {
	Text = "Aim",
	Default = "MouseButton2",
	Mode = "Hold",
	SyncToggleState = true,
	PinToMobile = true,
})
```

> **Touch Gesture Summary:**
> - **Sliders:** Quick tap jumps to value; drag past `TouchDragThreshold` (`8px`) scrubs smoothly (isolated per finger); hold stationary for `LongPressDuration` (`0.42s`) to type an exact number without mutating the pre-hold value.
> - **KeyPickers:** Badges display `"dock"` / `"pinned"` touch pills while preserving desktop keybinds in configs; tapping opens a touch-sized mode + `pin to dock` / `unpin` popover with zero `"..."` keyboard traps (external keyboard/mouse input auto-switches to `"Desktop"` via `LastInputTypeChanged`).
> - **ColorPickers:** Drag SV/Hue/Alpha cleanly with touch and tap inline `Copy` / `Paste` buttons instead of right-clicking.
> - **Config Persistence:** `SaveManager` saves `pinned` state per `KeyPicker` and stays backwards-compatible with legacy config files (defaulting missing `pinned` fields to unpinned).

---

## 6. Persistence: SaveManager & ThemeManager

### `SaveManager`

```luau
local SaveManager = Library.SaveManager
SaveManager:Configure({
	Folder = "MyScript",
	SubFolder = "configs/default", -- Use "" to store directly in Folder
	AutoloadFile = "autoload.txt",
	IgnoreThemeSettings = true,
})
SaveManager:SetIgnoreIndexes({ "TemporaryDebugToggle" })

-- Dynamic UI layout (pass a Tab, Groupbox, or Tabbox subtab):
SaveManager:BuildConfigSection(SettingsTab, {
	Title = "profiles",
	Side = "Right",
	ShowUnload = false,
	Layout = {
		"NameInput",
		"ConfigList",
		{ "Create", "Overwrite" },
		{ "Load", "Delete" },
		"Divider",
		"AutoloadStatus",
		{ "SetAutoload", "DisableAutoload" },
	},
	Texts = { Create = "save new", ConfigList = "profiles" },
	OnLoad = function(name) print("Loaded:", name) end,
})
SaveManager:LoadAutoloadConfig()

-- Programmatic API:
SaveManager:SetFolder("MyScript")
SaveManager:SetSubFolder("settings")
SaveManager:SetAutoloadFile("autoload.txt")
SaveManager:GetSettingsFolder()         --> string
SaveManager:Save("legit")               --> (boolean, string?)
SaveManager:Load("legit")               --> (boolean, string?)
SaveManager:Delete("legit")             --> (boolean, string?)
SaveManager:SetAutoload("legit")        --> (boolean, string?)
SaveManager:ClearAutoload()             --> boolean
SaveManager:GetAutoloadName()           --> string?
SaveManager:RefreshConfigList()         --> { string }
```

### `ThemeManager`

Custom theme JSON files persist all color tokens alongside `Surface` (`WindowTransparency`, `SurfaceTransparency`, `BlurSize`), `TextScale`, `RoleSizes`, and `FontName`:

```luau
local ThemeManager = Library.ThemeManager
ThemeManager:SetFolder("MyScript")
ThemeManager:BuildThemeSection(SettingsTab)

-- Programmatic API:
ThemeManager:ApplyPreset("default")      --> boolean
ThemeManager:SaveCustomTheme("my_theme") --> (boolean, string?)
ThemeManager:LoadCustomTheme("my_theme") --> (boolean, string?)
ThemeManager:DeleteCustomTheme("my_theme") --> (boolean, string?)
ThemeManager:RefreshThemeList()          --> { string }
ThemeManager:GetPresetNames()            --> { string }
```

---

## 7. Cross-Environment Compatibility Matrix

All executor interactions are quarantined inside [src/Core/Services.luau](src/Core/Services.luau):

| Capability | Potassium | Real | Madium | Degraded / Studio Fallback |
| :--- | :--- | :--- | :--- | :--- |
| **Service Isolation** | `cloneref` | `cloneref` / `clonereference` | `cloneref` / `clonereference` | Raw `game:GetService` |
| **Hidden GUI Container** | `gethui()` | `gethui()` (`CoreGui.RobloxGui` or `nil`) | `gethui()` / `get_hidden_gui()` | `CoreGui` -> `LocalPlayer.PlayerGui` (or `WindowConfig.Parent`) |
| **Custom Asset Loading** | `getcustomasset` | `getcustomasset` / `getsynasset` | `getcustomasset` / `getsynasset` | Falls back cleanly to letter/text glyphs |
| **HTTP Binary Fetch** | `request` / `http_request` | `request` (`Success` or `StatusCode`) | `request` / `http.request` | `game:HttpGet(url)` via `pcall` |
| **Filesystem (Configs/Themes/Icons)** | `isfolder`, `makefolder`, `isfile`, `readfile`, `writefile`, `delfile`, `listfiles` | Same (+ `deletefile` alias, dir filtering in `listfiles`, `pcall`-guarded path checks) | Same (+ `deletefile` alias, dir filtering in `listfiles`, `pcall`-guarded path checks) | Graceful `(false, "Filesystem API unavailable")` without crashing UI |
| **Base64 Decode** | `crypt.base64decode` / `base64decode` | `base64_decode` / `crypt.base64.decode` | `base64decode` / `crypt.base64decode` (`pcall`-guarded) | Pure-Luau buffer decoder |
| **Clipboard** | `setclipboard` / `toclipboard` | `setclipboard` / `toclipboard` | `setclipboard` / `toclipboard` | `pcall`-guarded, returns `false` |
| **Shared Env (`Toggles`/`Options`)** | `getgenv()` | `getgenv()` | `getgenv()` | In-table `Library.Toggles` / `Library.Options` only |

---

## 8. AI Agent Integration Rules & Invariants

When generating scripts that consume DevoidUI:

1. **Always call `Library.SaveManager:IgnoreThemeSettings()`** before `LoadAutoloadConfig()` when using both `ThemeManager` and `SaveManager` so saved gameplay configs do not overwrite theme settings.
2. **Set `Lowercase = false` in `CreateWindow`** (or call `Library:SetLowercase(false)`) *before* adding tabs/widgets if mixed-case labels are desired, because label strings are formatted at widget creation time (or updated later via `:SetText(...)`).
3. **Poll `Library.Options.MyBind:GetState()`** inside render/combat loops instead of duplicating `UserInputService:IsKeyDown` checks—`GetState()` handles `"Always"`, `"Toggle"`, `"Hold"`, and `"Keypress"` modes uniformly.
4. **Register cleanup via `Library:OnUnload(fn)`** for any external `RunService` connections, hooks, or `Drawing` objects so re-executing the script leaves zero leaked state.
5. **Do not assume `gethui()` or filesystem APIs are non-nil**: DevoidUI handles `nil` containers and missing FS gracefully, and scripts using `SaveManager` / `ThemeManager` programmatically should check the `(ok, result)` return tuple.

---

## 9. Repository Structure, Building & Testing

```text
├── .gitignore                      # Isolates .agents/, .vscode/, tests/harness/, and temp artifacts
├── .luaurc                         # Luau analyzer global definitions (SUNC/UNC aliases)
├── executor.d.luau                 # Static type declarations for cross-executor SUNC APIs
├── README.md                       # Complete manual and customization playbook
├── assets/icons/*.png              # Source PNG icons bundled into src/Core/BuiltinIcons.luau
├── dist/
│   ├── DevoidUI.luau               # Self-contained bundle (UI + SaveManager + ThemeManager + Icons)
│   ├── SaveManager.luau            # Standalone SaveManager bundle
│   └── ThemeManager.luau           # Standalone ThemeManager bundle
├── examples/
│   └── full_showcase.luau          # Complete interactive showcase (Loader, Widgets, Theme & Config)
├── src/
│   ├── Init.luau                   # Library entrypoint, lifecycle, and top-level API
│   ├── Types.luau                  # Strict Luau public contract types
│   ├── Addons/                     # SaveManager.luau, ThemeManager.luau
│   ├── Components/                 # Common.luau (shared UI & fuzzy search), Widgets/
│   ├── Containers/                 # Window.luau, Tab.luau, Groupbox.luau, Tabbox.luau, Hud.luau, Loader.luau, MobileToggle.luau, ActionDock.luau
│   └── Core/                       # Services.luau, Registry.luau, Input.luau, Layout.luau, Theme.luau, Overlay.luau, Icons.luau, BuiltinIcons.luau, BuiltinBrand.luau, Serializer.luau
├── tests/
│   ├── serializer.spec.luau        # Pure-Luau serializer & hex/math unit suite
│   ├── library_contract.spec.luau  # End-to-end bundle, cross-env, and customization contract suite
│   ├── phase1_touch_input.spec.luau # Touch FSM, multi-touch isolation, KeyPicker popover & cursor gating
│   ├── phase2_mobile_toggle.spec.luau # MobileToggle, MinimizeWindowButton, snapping & resize clamp tests
│   ├── phase3_responsive_layout.spec.luau # Breakpoints, single-column collapse, density & safe-area popovers
│   └── phase4_action_dock.spec.luau # ActionDock pinning, multi-finger hold isolation & pinned persistence
└── tools/
    └── bundle.mjs                  # PNG validator, BuiltinIcons generator, and Luau bundler
```

### Build & Verify Locally

```powershell
# Validate PNG assets, regenerate BuiltinIcons.luau, and rebuild dist/*.luau
node tools/bundle.mjs

# Run pure-Luau test suites
luau.exe tests/phase1_touch_input.spec.luau
luau.exe tests/phase2_mobile_toggle.spec.luau
luau.exe tests/phase3_responsive_layout.spec.luau
luau.exe tests/phase4_action_dock.spec.luau
luau.exe tests/serializer.spec.luau
luau.exe tests/library_contract.spec.luau
```
