--!strict

local Services = require("../Core/Services")
local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Overlay = require("../Core/Overlay")
local Icons = require("../Core/Icons")
local BuiltinBrand = require("../Core/BuiltinBrand")
local Common = require("../Components/Common")
local Hud = require("./Hud")
local Tab = require("./Tab")
local Types = require("../Types")

local Window = {}

local function buildSidebar(
	mainFrame: Frame,
	sidebarWidth: number
)
	local sidebar = Theme.create("Frame", {
		Name = "Sidebar",
		Size = UDim2.new(0, sidebarWidth, 1, 0),
		ZIndex = Registry.zLayers.Sidebar,
		Parent = mainFrame,
	}, {
		BackgroundColor3 = "BgSidebar",
	}) :: Frame
	Theme.registerSurface(sidebar, { BackgroundTransparency = "WindowTransparency" })

	Theme.create("Frame", {
		Name = "SidebarDivider",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 1, 1, 0),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Sidebar + 1,
		Parent = sidebar,
	}, {
		BackgroundColor3 = "BorderSubtle",
	})

	local brandHeader = Theme.create("Frame", {
		Name = "BrandHeader",
		Size = UDim2.new(1, -1, 0, 44),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Sidebar + 1,
		Parent = sidebar,
	}) :: Frame

	-- Hardcode the DEVOID wordmark directly in the top-left header (aligning 44px flush with TopHeader).
	local watermarkImage = Theme.create("ImageLabel", {
		Name = "DevoidWatermark",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -10, 1, -10),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Image = "",
		ZIndex = Registry.zLayers.Sidebar + 2,
		Parent = brandHeader,
	}) :: ImageLabel

	Theme.create("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Sidebar + 1,
		Parent = brandHeader,
	}, {
		BackgroundColor3 = "BorderSubtle",
	})

	local sidebarScroll = Theme.create("ScrollingFrame", {
		Name = "NavScroll",
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, -1, 1, -46),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 2,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Sidebar + 1,
		Parent = sidebar,
	}, {
		ScrollBarImageColor3 = "BorderStrong",
	}) :: ScrollingFrame
	Common.addPadding(sidebarScroll, 6, 8, 8, 8)
	Common.addListLayout(sidebarScroll, 4)

	local slidingRailTrack = Theme.create("Frame", {
		Name = "SlidingRailTrack",
		Position = UDim2.fromOffset(8, 46),
		Size = UDim2.new(0, 4, 1, -46),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = Registry.zLayers.Sidebar + 3,
		Parent = sidebar,
	}) :: Frame

	local slidingRail = Theme.create("Frame", {
		Name = "SlidingActiveRail",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromOffset(2, 24),
		Visible = false,
		ZIndex = Registry.zLayers.Sidebar + 4,
		Parent = slidingRailTrack,
	}, {
		BackgroundColor3 = "AccentHover",
	}) :: Frame

	return {
		brandHeader = brandHeader,
		watermarkImage = watermarkImage,
		sidebarScroll = sidebarScroll,
		slidingRail = slidingRail,
	}
end

local function buildTopHeader(contentArea: Frame, config: Types.WindowConfig)
	local topHeader = Theme.create("Frame", {
		Name = "TopHeader",
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.StickyHeader,
		Parent = contentArea,
	}) :: Frame

	Theme.create("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.StickyHeader + 1,
		Parent = topHeader,
	}, {
		BackgroundColor3 = "BorderSubtle",
	})

	local headerMeta = Theme.create("Frame", {
		Name = "HeaderMeta",
		Position = UDim2.fromOffset(14, 6),
		Size = UDim2.new(1, -322, 0, 12),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = Registry.zLayers.StickyHeader + 1,
		Parent = topHeader,
	}) :: Frame
	local metaLayout = Common.addListLayout(headerMeta, 6, Enum.FillDirection.Horizontal)
	metaLayout.VerticalAlignment = Enum.VerticalAlignment.Center

	local breadcrumbLabel = Theme.create("TextLabel", {
		LayoutOrder = 1,
		Size = UDim2.fromOffset(0, 12),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "workspace",
		TextSize = 10,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = Registry.zLayers.StickyHeader + 1,
		Parent = headerMeta,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Theme.registerFont(breadcrumbLabel, "Mono")

	local subtitleLabel = Theme.create("TextLabel", {
		Name = "SubtitleLabel",
		LayoutOrder = 2,
		Size = UDim2.fromOffset(0, 12),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "",
		TextSize = 10,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Left,
		Visible = false,
		ZIndex = Registry.zLayers.StickyHeader + 1,
		Parent = headerMeta,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Theme.registerFont(subtitleLabel, "Mono")

	local pageTitleLabel = Theme.create("TextLabel", {
		Position = UDim2.fromOffset(14, 18),
		Size = UDim2.new(1, -322, 0, 20),
		BackgroundTransparency = 1,
		Text = "overview",
		TextSize = 16,
		FontFace = Theme.Fonts.PrimaryBold,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = Registry.zLayers.StickyHeader + 1,
		Parent = topHeader,
	}, {
		TextColor3 = "TextPrimary",
	}) :: TextLabel
	Theme.registerFont(pageTitleLabel, "PrimaryBold")

	local showSearch = config.ShowSearch ~= false
	local initialPrefix = if config.PresetPrefix ~= nil then config.PresetPrefix else "preset: "
	local initialValue = if config.PresetLabel ~= nil and config.PresetLabel ~= "" then config.PresetLabel else "default"
	local configStatusPill = Theme.create("Frame", {
		Name = "ConfigStatusPill",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, if showSearch then -218 else -14, 0.5, 0),
		Size = UDim2.fromOffset(0, 22),
		AutomaticSize = Enum.AutomaticSize.X,
		Visible = config.ShowPresetPill ~= false,
		ZIndex = Registry.zLayers.StickyHeader + 1,
		Parent = topHeader,
	}, {
		BackgroundColor3 = "BgSurface",
	}) :: Frame
	Common.addStroke(configStatusPill, "BorderStrong", 1)
	Common.addPadding(configStatusPill, 0, 8, 0, 8)
	Theme.registerSurface(configStatusPill, { BackgroundTransparency = "SurfaceTransparency" })

	local configStatusLabel = Theme.create("TextLabel", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = Common.formatText(initialPrefix .. initialValue),
		TextSize = 10,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = Registry.zLayers.StickyHeader + 2,
		Parent = configStatusPill,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Theme.registerFont(configStatusLabel, "Mono")

	local searchWrap = Theme.create("Frame", {
		Name = "SearchWrap",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(196, 26),
		Visible = showSearch,
		ZIndex = Registry.zLayers.StickyHeader + 1,
		Parent = topHeader,
	}, {
		BackgroundColor3 = "BgSurface",
	}) :: Frame
	Theme.registerSurface(searchWrap, { BackgroundTransparency = "SurfaceTransparency" })
	local searchStroke = Common.addStroke(searchWrap, "BorderSubtle", 1)

	local searchIconWrap = Theme.create("Frame", {
		Name = "SearchIcon",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0),
		Size = UDim2.fromOffset(12, 12),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.StickyHeader + 2,
		Parent = searchWrap,
	}) :: Frame

	local searchLens = Theme.create("Frame", {
		Name = "Lens",
		Position = UDim2.fromOffset(1, 1),
		Size = UDim2.fromOffset(7, 7),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.StickyHeader + 2,
		Parent = searchIconWrap,
	}) :: Frame
	Common.addCorner(searchLens, 4)
	local searchLensStroke = Common.addStroke(searchLens, "TextMuted", 1.3)

	local searchHandle = Theme.create("Frame", {
		Name = "Handle",
		Position = UDim2.fromOffset(7, 8),
		Size = UDim2.fromOffset(4, 1),
		Rotation = 45,
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.StickyHeader + 2,
		Parent = searchIconWrap,
	}, {
		BackgroundColor3 = "TextMuted",
	}) :: Frame

	local searchIconImage = Theme.create("ImageLabel", {
		Name = "SearchIconImage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Image = "",
		Visible = false,
		ZIndex = Registry.zLayers.StickyHeader + 2,
		Parent = searchIconWrap,
	}, {
		ImageColor3 = "TextMuted",
	}) :: ImageLabel

	local searchBox = Theme.create("TextBox", {
		Position = UDim2.fromOffset(25, 0),
		Size = UDim2.new(1, -71, 1, 0),
		BackgroundTransparency = 1,
		ClearTextOnFocus = false,
		PlaceholderText = Common.formatText(config.SearchPlaceholder or "search..."),
		Text = "",
		TextSize = 11,
		FontFace = Theme.Fonts.Primary,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = Registry.zLayers.StickyHeader + 2,
		Parent = searchWrap,
	}, {
		TextColor3 = "TextPrimary",
		PlaceholderColor3 = "TextMuted",
	}) :: TextBox

	local clearButton = Theme.create("TextButton", {
		Name = "ClearSearch",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -5, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "×",
		TextSize = 12,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = Registry.zLayers.StickyHeader + 3,
		Parent = searchWrap,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextButton
	Theme.registerFont(clearButton, "Mono")

	local shortcutBadge = Theme.create("TextLabel", {
		Name = "ShortcutHint",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -5, 0.5, 0),
		Size = UDim2.fromOffset(38, 16),
		Text = "ctrl+k",
		TextSize = 9,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = Registry.zLayers.StickyHeader + 2,
		Parent = searchWrap,
	}, {
		BackgroundColor3 = "BgCanvas",
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Common.addStroke(shortcutBadge, "BorderSubtle", 1)
	Theme.registerFont(shortcutBadge, "Mono")

	return {
		topHeader = topHeader,
		headerMeta = headerMeta,
		breadcrumbLabel = breadcrumbLabel,
		subtitleLabel = subtitleLabel,
		pageTitleLabel = pageTitleLabel,
		configStatusPill = configStatusPill,
		configStatusLabel = configStatusLabel,
		searchWrap = searchWrap,
		searchIcon = searchIconWrap,
		searchLens = searchLens,
		searchHandle = searchHandle,
		searchIconImage = searchIconImage,
		searchBox = searchBox,
		clearButton = clearButton,
		shortcutBadge = shortcutBadge,
		searchStroke = searchStroke,
		searchLensStroke = searchLensStroke,
	}
end

local SHOWCASE_GROW_SPLIT = 0.42
local SHOWCASE_MIN_SCALE = 0.34
local SHOWCASE_OPEN_DURATION = 0.78
local SHOWCASE_CLOSE_DURATION = 0.66
local SHOWCASE_SPINE_WIDTH = 6
local SHOWCASE_PERSPECTIVE_BOW = 0.03
local SHOWCASE_GLARE_SEQUENCE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.42, 1),
	NumberSequenceKeypoint.new(0.50, 0.90),
	NumberSequenceKeypoint.new(0.58, 1),
	NumberSequenceKeypoint.new(1, 1),
})

type ShowcaseShell = {
	card: Frame,
	cardStroke: UIStroke,
	accentTop: Frame,
	spineHighlight: Frame,
	glareOverlay: Frame,
	glareGradient: UIGradient,
	backFace: Frame,
	frontShell: Frame,
	shellSidebar: Frame,
	shellContent: Frame,
	animDrive: NumberValue,
}

local function evaluateSmootherstep(unitProgress: number): number
	local t = math.clamp(unitProgress, 0, 1)
	return t * t * t * (t * (t * 6 - 15) + 10)
end

local function calculateWindowCenter(mainFrame: Frame, windowSize: Vector2, scale: number): UDim2
	local position = mainFrame.Position
	return UDim2.new(
		position.X.Scale,
		position.X.Offset + math.round((windowSize.X * scale) * 0.5),
		position.Y.Scale,
		position.Y.Offset + math.round((windowSize.Y * scale) * 0.5)
	)
end

local function buildShowcaseShell(
	screenGui: ScreenGui,
	windowSize: Vector2,
	sidebarWidth: number
): ShowcaseShell
	local showcaseCard = Theme.create("Frame", {
		Name = "ShowcaseFlipCard",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(windowSize.X, windowSize.Y),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Visible = false,
		ZIndex = Registry.zLayers.Modal,
		Parent = screenGui,
	}, {
		BackgroundColor3 = "BgCanvas",
	}) :: Frame
	local cardStroke = Common.addStroke(showcaseCard, "BorderStrong", 1)

	local animDrive = Theme.create("NumberValue", {
		Name = "FlipProgressDrive",
		Value = 0,
		Parent = showcaseCard,
	}) :: NumberValue

	local accentTop = Theme.create("Frame", {
		Name = "ShowcaseAccentTop",
		Size = UDim2.new(1, 0, 0, 2),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 5,
		Parent = showcaseCard,
	}, {
		BackgroundColor3 = "AccentPrimary",
	}) :: Frame

	local spineHighlight = Theme.create("Frame", {
		Name = "ShowcaseSpineHighlight",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 6,
		Parent = showcaseCard,
	}, {
		BackgroundColor3 = "AccentPrimary",
	}) :: Frame

	local glareOverlay = Theme.create("Frame", {
		Name = "ShowcaseGlare",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 5,
		Parent = showcaseCard,
	}, {
		BackgroundColor3 = "TextPrimary",
	}) :: Frame

	local glareGradient = Theme.create("UIGradient", {
		Rotation = 22,
		Transparency = SHOWCASE_GLARE_SEQUENCE,
		Offset = Vector2.new(-0.9, 0),
		Parent = glareOverlay,
	}) :: UIGradient

	local showcaseBackFace = Theme.create("Frame", {
		Name = "BackFace",
		Size = UDim2.fromScale(1, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 2,
		Parent = showcaseCard,
	}, {
		BackgroundColor3 = "BgSidebar",
	}) :: Frame

	local showcaseFrontShell = Theme.create("Frame", {
		Name = "FrontShell",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = Registry.zLayers.Modal + 2,
		Parent = showcaseCard,
	}) :: Frame

	-- Proportional X scales allow the front layout to foreshorten with the flip without left-edge clipping.
	local initialSidebarRatio = math.clamp(sidebarWidth / math.max(1, windowSize.X), 0.05, 0.45)
	local shellSidebar = Theme.create("Frame", {
		Size = UDim2.fromScale(initialSidebarRatio, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 2,
		Parent = showcaseFrontShell,
	}, {
		BackgroundColor3 = "BgSidebar",
	}) :: Frame

	Theme.create("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 1, 1, 0),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 3,
		Parent = shellSidebar,
	}, {
		BackgroundColor3 = "BorderSubtle",
	})

	local shellContent = Theme.create("Frame", {
		Position = UDim2.fromScale(initialSidebarRatio, 0),
		Size = UDim2.fromScale(1 - initialSidebarRatio, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 2,
		Parent = showcaseFrontShell,
	}) :: Frame

	Theme.create("Frame", {
		Position = UDim2.fromOffset(0, 57),
		Size = UDim2.new(1, 0, 0, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 3,
		Parent = shellContent,
	}, {
		BackgroundColor3 = "BorderSubtle",
	})

	local shellLeftCol = Theme.create("Frame", {
		Position = UDim2.new(0.03, 0, 0, 74),
		Size = UDim2.new(0.45, 0, 1, -92),
		BackgroundTransparency = 0.25,
		ZIndex = Registry.zLayers.Modal + 2,
		Parent = shellContent,
	}, {
		BackgroundColor3 = "BgSurface",
	}) :: Frame
	Common.addStroke(shellLeftCol, "BorderSubtle", 1)

	local shellRightCol = Theme.create("Frame", {
		Position = UDim2.new(0.52, 0, 0, 74),
		Size = UDim2.new(0.45, 0, 1, -92),
		BackgroundTransparency = 0.25,
		ZIndex = Registry.zLayers.Modal + 2,
		Parent = shellContent,
	}, {
		BackgroundColor3 = "BgSurface",
	}) :: Frame
	Common.addStroke(shellRightCol, "BorderSubtle", 1)

	return {
		card = showcaseCard,
		cardStroke = cardStroke,
		accentTop = accentTop,
		spineHighlight = spineHighlight,
		glareOverlay = glareOverlay,
		glareGradient = glareGradient,
		backFace = showcaseBackFace,
		frontShell = showcaseFrontShell,
		shellSidebar = shellSidebar,
		shellContent = shellContent,
		animDrive = animDrive,
	}
end

local function offsetUDim2(base: UDim2, offsetX: number, offsetY: number): UDim2
	return UDim2.new(base.X.Scale, base.X.Offset + offsetX, base.Y.Scale, base.Y.Offset + offsetY)
end

function Window.new(library: any, screenGui: ScreenGui, config: Types.WindowConfig)
	local initialViewport = Common.getViewportSize(screenGui)
	local rawSize: any = config.Size
	local defaultSize: Vector2
	if rawSize == nil then
		defaultSize = Vector2.new(760, 520)
	elseif type(rawSize.X) == "table" or typeof(rawSize) == "UDim2" then
		local refViewport = initialViewport or Vector2.new(1920, 1080)
		defaultSize = Vector2.new(
			math.round(rawSize.X.Scale * refViewport.X + rawSize.X.Offset),
			math.round(rawSize.Y.Scale * refViewport.Y + rawSize.Y.Offset)
		)
	else
		defaultSize = rawSize :: Vector2
	end
	local minWindowSize = config.MinSize or Vector2.new(math.min(540, math.max(320, defaultSize.X)), math.min(380, math.max(240, defaultSize.Y)))
	local sidebarWidth = config.SidebarWidth or 86
	local autoScaleEnabled = config.AutoScale ~= false
	local manualScaleOverride: number? = if type(config.Scale) == "number" and config.Scale == config.Scale
		then math.clamp(config.Scale, 0.75, 1.75)
		else nil

	local function resolveBaseScale(viewport: Vector2?): number
		if manualScaleOverride ~= nil then
			return manualScaleOverride
		end
		if autoScaleEnabled and viewport ~= nil then
			return Common.computeResponsiveScale(viewport)
		end
		return 1
	end

	local function computeClampedWindowDimensions(
		targetWidth: number,
		targetHeight: number,
		scale: number,
		viewport: Vector2?
	): Vector2
		local roundedWidth = math.round(targetWidth)
		local roundedHeight = math.round(targetHeight)
		if viewport == nil or viewport.X <= 0 or viewport.Y <= 0 then
			return Vector2.new(math.max(minWindowSize.X, roundedWidth), math.max(minWindowSize.Y, roundedHeight))
		end
		local maxLogicalWidth = math.max(240, math.floor((viewport.X - 16) / scale))
		local maxLogicalHeight = math.max(200, math.floor((viewport.Y - 16) / scale))
		local effectiveMinWidth = math.min(minWindowSize.X, maxLogicalWidth)
		local effectiveMinHeight = math.min(minWindowSize.Y, maxLogicalHeight)
		return Vector2.new(
			math.clamp(roundedWidth, effectiveMinWidth, maxLogicalWidth),
			math.clamp(roundedHeight, effectiveMinHeight, maxLogicalHeight)
		)
	end

	local function computeCenteredPosition(size: Vector2, scale: number): UDim2
		return UDim2.new(
			0.5,
			-math.round((size.X * scale) * 0.5),
			0.5,
			-math.round((size.Y * scale) * 0.5)
		)
	end

	local activeBaseScale = resolveBaseScale(initialViewport)
	local desiredWindowSize = Vector2.new(math.max(defaultSize.X, minWindowSize.X), math.max(defaultSize.Y, minWindowSize.Y))
	local currentWindowSize = computeClampedWindowDimensions(
		desiredWindowSize.X,
		desiredWindowSize.Y,
		activeBaseScale,
		initialViewport
	)
	local hasCustomPosition = config.Position ~= nil
	local hasUserDragged = false

	if config.ToggleKey then
		Registry.toggleKey = config.ToggleKey
	end

	local initialPos = config.Position
	if initialPos == nil then
		if config.Center ~= false then
			initialPos = computeCenteredPosition(currentWindowSize, activeBaseScale)
		else
			initialPos = UDim2.fromOffset(80, 80)
		end
	end

	local isBackdropDimEnabled = if config.BackdropDim ~= nil
		then config.BackdropDim == true
		else Registry.backdropDim
	local backdrop = Theme.create("Frame", {
		Name = "WindowBackdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = if isBackdropDimEnabled then 0.78 else 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 0,
		Parent = screenGui,
	}) :: Frame

	-- Sink pointer input over the window so CameraModule and scripts receive gameProcessed = true on right-click hold.
	local mainFrame = Theme.create("Frame", {
		Name = "MainWindow",
		Position = initialPos,
		Size = UDim2.fromOffset(currentWindowSize.X, currentWindowSize.Y),
		Active = true,
		ClipsDescendants = true,
		Visible = false,
		ZIndex = Registry.zLayers.Base,
		Parent = screenGui,
	}, {
		BackgroundColor3 = "BgCanvas",
	}) :: Frame

	-- Keeps Roblox's cursor unlocked in first-person / LockCenter camera games while the UI is open.
	local modalButton = Theme.create("TextButton", {
		Name = "ModalUnlocker",
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = "",
		Active = false,
		Selectable = false,
		Visible = true,
		Modal = false,
		ZIndex = 0,
		Parent = screenGui,
	}) :: TextButton
	Common.addStroke(mainFrame, "BorderSubtle", 1)
	Theme.registerSurface(mainFrame, { BackgroundTransparency = "WindowTransparency" })
	local _, mainSpecularGradient = Common.addSpecularTopLine(mainFrame, "AccentPrimary", Registry.zLayers.StickyHeader + 2)
	local windowScale = Theme.create("UIScale", {
		Name = "WindowScale",
		Scale = activeBaseScale,
		Parent = mainFrame,
	}) :: UIScale
	if initialViewport ~= nil then
		mainFrame.Position = Common.clampFramePosition(
			mainFrame,
			initialPos,
			Vector2.new(currentWindowSize.X * activeBaseScale, currentWindowSize.Y * activeBaseScale),
			initialViewport,
			8
		)
	end

	local sidebarParts = buildSidebar(mainFrame, sidebarWidth)

	local contentArea = Theme.create("Frame", {
		Name = "ContentArea",
		Position = UDim2.fromOffset(sidebarWidth, 0),
		Size = UDim2.new(1, -sidebarWidth, 1, 0),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base,
		Parent = mainFrame,
	}) :: Frame

	local headerParts = buildTopHeader(contentArea, config)

	local pagesRoot = Theme.create("Frame", {
		Name = "PagesRoot",
		Position = UDim2.fromOffset(0, 44),
		Size = UDim2.new(1, 0, 1, -44),
		BackgroundTransparency = 1,
		ZIndex = Registry.zLayers.Base,
		Parent = contentArea,
	}) :: Frame

	local footerBar = Theme.create("Frame", {
		Name = "FooterBar",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = Registry.zLayers.StickyHeader,
		Parent = contentArea,
	}) :: Frame
	Theme.create("Frame", {
		Size = UDim2.new(1, 0, 0, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.StickyHeader + 1,
		Parent = footerBar,
	}, {
		BackgroundColor3 = "BorderSubtle",
	})
	local footerLabel = Theme.create("TextLabel", {
		Name = "FooterLabel",
		Position = UDim2.fromOffset(14, 1),
		Size = UDim2.new(1, -28, 1, -1),
		BackgroundTransparency = 1,
		Text = "",
		TextSize = 10,
		FontFace = Theme.Fonts.Mono,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = Registry.zLayers.StickyHeader + 1,
		Parent = footerBar,
	}, {
		TextColor3 = "TextMuted",
	}) :: TextLabel
	Theme.registerFont(footerLabel, "Mono")

	local function getRenderedWindowSize(): Vector2
		return Vector2.new(currentWindowSize.X * activeBaseScale, currentWindowSize.Y * activeBaseScale)
	end
	local function markWindowDragged()
		hasUserDragged = true
	end
	Common.makeDraggable(sidebarParts.brandHeader, mainFrame, nil, getRenderedWindowSize, markWindowDragged)
	Common.makeDraggable(headerParts.topHeader, mainFrame, nil, getRenderedWindowSize, markWindowDragged)

	local lastTopHeaderHeight = -1
	local lastFooterHeight = -1
	local lastFooterVisible: boolean? = nil
	local lastPillHeight = -1
	local lastLeftClearance = -1
	local userShowPresetPill = config.ShowPresetPill ~= false

	local searchState = {
		visible = config.ShowSearch ~= false,
		width = 196,
		height = 26,
		showShortcutBadge = true,
		shortcutText = nil :: string?,
		clearButtonEnabled = true,
		autoSwitchTab = true,
		onSearch = nil :: ((query: string, matchCount: number) -> ())?,
	}

	local function resolvePillWidth(): number
		if not userShowPresetPill then
			return 0
		end
		if headerParts.configStatusPill.Visible and headerParts.configStatusPill.AbsoluteSize.X > 0 then
			return headerParts.configStatusPill.AbsoluteSize.X
		end
		local pillText = headerParts.configStatusLabel.Text
		return math.ceil(#pillText * (headerParts.configStatusLabel.TextSize * 0.56)) + 16
	end

	local function syncChromeMetrics()
		local metaHeight = Common.computeLineHeight(
			math.max(headerParts.breadcrumbLabel.TextSize, headerParts.subtitleLabel.TextSize),
			2,
			12
		)
		local titleHeight = Common.computeLineHeight(headerParts.pageTitleLabel.TextSize, 4, 20)
		local titleY = metaHeight + 6
		local searchContentHeight = Common.computeLineHeight(
			math.max(headerParts.searchBox.TextSize, headerParts.shortcutBadge.TextSize),
			15,
			26
		)
		local resolvedSearchHeight = math.max(searchState.height, searchContentHeight)
		local baseHeaderHeight = math.max(44, titleY + titleHeight + 6)
		local topHeaderHeight = if searchState.visible
			then math.max(baseHeaderHeight, resolvedSearchHeight + 12)
			else baseHeaderHeight
		local pillHeight = Common.computeLineHeight(headerParts.configStatusLabel.TextSize, 12, 22)
		local footerHeight = Common.computeLineHeight(footerLabel.TextSize, 12, 22)
		local isFooterVisible = footerBar.Visible

		local contentWidth = math.max(120, currentWindowSize.X - sidebarWidth)
		local minTitleWidth = 120
		local minSearchWidth = 96
		local pillWidth = resolvePillWidth()
		local effectiveSearchWidth = searchState.width
		local showPillNow = userShowPresetPill

		if searchState.visible then
			local rightBudget = contentWidth - 14 - minTitleWidth
			local fullNeeded = searchState.width + (if userShowPresetPill then (pillWidth + 18) else 8)
			if fullNeeded > rightBudget then
				if userShowPresetPill and (minSearchWidth + pillWidth + 18 <= rightBudget) then
					effectiveSearchWidth = math.clamp(rightBudget - pillWidth - 18, minSearchWidth, searchState.width)
					showPillNow = true
				else
					showPillNow = false
					effectiveSearchWidth = math.clamp(rightBudget - 8, minSearchWidth, searchState.width)
				end
			end
		else
			showPillNow = userShowPresetPill and (pillWidth + 24 <= contentWidth - minTitleWidth)
		end

		headerParts.searchWrap.Visible = searchState.visible
		headerParts.searchWrap.Size = UDim2.fromOffset(effectiveSearchWidth, resolvedSearchHeight)
		headerParts.configStatusPill.Visible = showPillNow

		local pillRightOffset = if searchState.visible then (14 + effectiveSearchWidth + 8) else 14
		headerParts.configStatusPill.Position = UDim2.new(1, -pillRightOffset, 0.5, 0)

		local activePillWidth = if showPillNow then pillWidth else 0
		local computedLeftClearance = 14
			+ (if searchState.visible then (effectiveSearchWidth + 8) else 0)
			+ (if showPillNow then (activePillWidth + 10) else 0)
		local leftClearance = math.min(computedLeftClearance, math.max(14, contentWidth - 80))

		local topHeaderChanged = topHeaderHeight ~= lastTopHeaderHeight
		if topHeaderChanged then
			lastTopHeaderHeight = topHeaderHeight
			headerParts.topHeader.Size = UDim2.new(1, 0, 0, topHeaderHeight)
			headerParts.pageTitleLabel.Position = UDim2.fromOffset(14, titleY)
			pagesRoot.Position = UDim2.fromOffset(0, topHeaderHeight)
		end
		if topHeaderChanged or leftClearance ~= lastLeftClearance then
			lastLeftClearance = leftClearance
			headerParts.headerMeta.Size = UDim2.new(1, -leftClearance, 0, metaHeight)
			headerParts.pageTitleLabel.Size = UDim2.new(1, -leftClearance, 0, titleHeight)
		end

		if pillHeight ~= lastPillHeight then
			lastPillHeight = pillHeight
			headerParts.configStatusPill.Size = UDim2.fromOffset(0, pillHeight)
		end

		local footerChanged = footerHeight ~= lastFooterHeight or isFooterVisible ~= lastFooterVisible
		if footerChanged then
			lastFooterHeight = footerHeight
			lastFooterVisible = isFooterVisible
			footerBar.Size = UDim2.new(1, 0, 0, footerHeight)
		end

		if topHeaderChanged or footerChanged then
			local bottomInset = if isFooterVisible then footerHeight else 0
			pagesRoot.Size = UDim2.new(1, 0, 1, -(topHeaderHeight + bottomInset))
		end
	end
	syncChromeMetrics()
	Theme.registerTextLayoutCallback(mainFrame, syncChromeMetrics)
	Registry.trackSignal(headerParts.configStatusPill:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncChromeMetrics))

	local navOrder = 0
	local tabs: { any } = {}
	local activeTab: any = nil
	local currentTileHeight = 58
	local visibilityNonce = 0

	local windowObject: any = {
		MainFrame = mainFrame,
		PagesRoot = pagesRoot,
		Tabs = tabs,
		IsOpen = config.AutoShow ~= false,
	}

	local function syncSlidingRail(instant: boolean)
		local slidingRail = sidebarParts.slidingRail
		if activeTab == nil or activeTab.IsHidden then
			slidingRail.Visible = false
			return
		end

		local visibleIndex = 0
		local found = false
		for _, tabObject in tabs do
			if not tabObject.IsHidden then
				visibleIndex += 1
				if tabObject == activeTab then
					found = true
					break
				end
			end
		end
		if not found then
			slidingRail.Visible = false
			return
		end

		slidingRail.Visible = true
		local railHeight = math.clamp(math.round(currentTileHeight * 0.42), 18, 34)
		local targetY = 6
			+ (visibleIndex - 1) * (currentTileHeight + 4)
			+ math.floor((currentTileHeight - railHeight) / 2)
			- sidebarParts.sidebarScroll.CanvasPosition.Y
		local targetPos = UDim2.fromOffset(0, targetY)
		local targetSize = UDim2.fromOffset(2, railHeight)

		if instant then
			Registry.cancelTween(slidingRail)
			slidingRail.Position = targetPos
			slidingRail.Size = targetSize
		else
			Overlay.tween(slidingRail, 0.15, {
				Position = targetPos,
				Size = targetSize,
			})
		end
	end

	sidebarParts.sidebarScroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		syncSlidingRail(true)
	end)

	local function reflowSidebarTabs(force: boolean?)
		local availableHeight = math.max(180, currentWindowSize.Y - 58 - 14)
		local visibleCount = 0
		for _, tabObject in tabs do
			if not tabObject.IsHidden then
				visibleCount += 1
			end
		end
		local effectiveCount = math.max(1, visibleCount)
		local nextTileHeight = math.clamp(math.floor((availableHeight - (effectiveCount - 1) * 4) / effectiveCount), 58, 92)

		if force or nextTileHeight ~= currentTileHeight then
			currentTileHeight = nextTileHeight
			local iconSize = if currentTileHeight >= 80 then 30 elseif currentTileHeight >= 68 then 26 else 24
			for _, tabObject in tabs do
				if not tabObject.IsHidden then
					tabObject:SetTileMetrics(currentTileHeight, iconSize)
				end
			end
		end
		syncSlidingRail(true)
	end

	local function selectTab(targetTab: any)
		if activeTab == targetTab then
			return
		end
		local isInitial = activeTab == nil
		if activeTab then
			activeTab:SetActive(false)
		end
		activeTab = targetTab
		targetTab:SetActive(true)
		headerParts.breadcrumbLabel.Text = targetTab.SectionName
		headerParts.pageTitleLabel.Text = targetTab.Name
		syncSlidingRail(isInitial)
	end

	local function handleTabVisibilityChanged(tabObject: any, isVisible: boolean)
		reflowSidebarTabs(false)
		if not isVisible and activeTab == tabObject then
			tabObject:SetActive(false)
			activeTab = nil
			for _, candidate in tabs do
				if not candidate.IsHidden then
					selectTab(candidate)
					break
				end
			end
		elseif isVisible and activeTab == nil then
			selectTab(tabObject)
		end
	end

	local lastSearchQuery = ""
	local matchedEntries: { Registry.SearchEntry } = {}
	local nextMatchedEntries: { Registry.SearchEntry } = {}
	local groupboxVisibleCount: { [GuiObject]: number } = {}

	local function setVisibleIfChanged(instance: GuiObject, visible: boolean)
		if instance.Visible ~= visible then
			instance.Visible = visible
		end
	end

	local function updateSearchFilter(rawQuery: string)
		local query = string.lower((string.gsub(rawQuery, "^%s*(.-)%s*$", "%1")))
		if query == lastSearchQuery then
			return
		end

		if query == "" then
			lastSearchQuery = ""
			table.clear(matchedEntries)
			for _, entry in Registry.searchEntries do
				setVisibleIfChanged(entry.rowInstance, not Registry.userHiddenRows[entry.rowInstance])
				setVisibleIfChanged(entry.groupbox, true)
			end
			if searchState.onSearch then
				task.spawn(searchState.onSearch, "", 0)
			end
			return
		end

		-- Exact substring mode (<3 chars) is monotonic, so narrowing matchedEntries is valid only without fuzzy edits.
		local isPrefixNarrowing = #query < 3
			and lastSearchQuery ~= ""
			and string.sub(query, 1, #lastSearchQuery) == lastSearchQuery
		local sourceEntries: { Registry.SearchEntry } = if isPrefixNarrowing then matchedEntries else Registry.searchEntries

		table.clear(groupboxVisibleCount)
		table.clear(nextMatchedEntries)
		local firstMatchedTab: any = nil

		for _, entry in sourceEntries do
			if groupboxVisibleCount[entry.groupbox] == nil then
				groupboxVisibleCount[entry.groupbox] = 0
			end
			if entry.tab.IsHidden or Registry.userHiddenRows[entry.rowInstance] then
				setVisibleIfChanged(entry.rowInstance, false)
				continue
			end
			local matched = Common.scoreSearchMatch(query, entry.keywords, entry.tokens) ~= nil
			setVisibleIfChanged(entry.rowInstance, matched)
			if matched then
				table.insert(nextMatchedEntries, entry)
				groupboxVisibleCount[entry.groupbox] += 1
				if firstMatchedTab == nil then
					firstMatchedTab = entry.tab
				end
			end
		end

		for groupboxFrame, visibleRows in groupboxVisibleCount do
			setVisibleIfChanged(groupboxFrame, visibleRows > 0)
		end

		lastSearchQuery = query
		matchedEntries, nextMatchedEntries = nextMatchedEntries, matchedEntries

		if searchState.onSearch then
			task.spawn(searchState.onSearch, query, #matchedEntries)
		end

		if searchState.autoSwitchTab and firstMatchedTab and (activeTab == nil or firstMatchedTab ~= activeTab) then
			selectTab(firstMatchedTab)
		end
	end

	local SHORTCUT_MODIFIER_LABELS: { [string]: string } = {
		LeftControl = "ctrl",
		RightControl = "ctrl",
		LeftShift = "shift",
		RightShift = "shift",
		LeftAlt = "alt",
		RightAlt = "alt",
	}

	local function formatShortcutBadgeText(): string
		if searchState.shortcutText ~= nil then
			return Common.formatText(searchState.shortcutText)
		end
		local shortcutKey = Registry.searchShortcutKey
		if shortcutKey == nil then
			return ""
		end
		local keyLabel = Common.formatKeyName(shortcutKey)
		local modKey = Registry.searchShortcutModifier
		if modKey == nil then
			return keyLabel
		end
		local modLabel = SHORTCUT_MODIFIER_LABELS[modKey.Name] or Common.formatKeyName(modKey)
		return modLabel .. "+" .. keyLabel
	end

	local isSearchFocused = false
	local searchBox = headerParts.searchBox
	local clearButton = headerParts.clearButton
	local shortcutBadge = headerParts.shortcutBadge

	local function syncSearchControls()
		local hasQuery = searchBox.Text ~= ""
		local showClear = searchState.clearButtonEnabled and hasQuery
		clearButton.Visible = showClear

		local badgeText = formatShortcutBadgeText()
		local showBadge = searchState.showShortcutBadge and not isSearchFocused and not hasQuery and badgeText ~= ""
		shortcutBadge.Text = badgeText
		local badgeHeight = Common.computeLineHeight(shortcutBadge.TextSize, 7, 16)
		local badgeWidth = if showBadge
			then math.max(38, math.ceil(#badgeText * (shortcutBadge.TextSize * 0.62)) + 10)
			else 0
		shortcutBadge.Size = UDim2.fromOffset(badgeWidth, badgeHeight)
		shortcutBadge.Visible = showBadge

		local rightClearance = 8
			+ (if showBadge then badgeWidth else 0)
			+ (if showClear then 18 else 0)
		searchBox.Size = UDim2.new(1, -(25 + rightClearance), 1, 0)
	end

	syncSearchControls()
	Theme.registerTextLayoutCallback(headerParts.searchWrap, syncSearchControls)

	clearButton.MouseEnter:Connect(function()
		Theme.register(clearButton, { TextColor3 = "AccentPrimary" })
	end)
	clearButton.MouseLeave:Connect(function()
		Theme.register(clearButton, { TextColor3 = "TextMuted" })
	end)
	clearButton.MouseButton1Click:Connect(function()
		windowObject:ClearSearch()
	end)

	searchBox.Focused:Connect(function()
		isSearchFocused = true
		Theme.register(headerParts.searchStroke, { Color = "AccentPrimary" })
		Overlay.tweenTheme(headerParts.searchLensStroke, { Color = "AccentPrimary" }, 0.10)
		Overlay.tweenTheme(headerParts.searchHandle, { BackgroundColor3 = "AccentPrimary" }, 0.10)
		Overlay.tweenTheme(headerParts.searchIconImage, { ImageColor3 = "AccentPrimary" }, 0.10)
		syncSearchControls()
	end)
	searchBox.FocusLost:Connect(function()
		isSearchFocused = false
		Theme.register(headerParts.searchStroke, { Color = "BorderSubtle" })
		Overlay.tweenTheme(headerParts.searchLensStroke, { Color = "TextMuted" }, 0.10)
		Overlay.tweenTheme(headerParts.searchHandle, { BackgroundColor3 = "TextMuted" }, 0.10)
		Overlay.tweenTheme(headerParts.searchIconImage, { ImageColor3 = "TextMuted" }, 0.10)
		syncSearchControls()
	end)
	searchBox:GetPropertyChangedSignal("Text"):Connect(function()
		syncSearchControls()
		updateSearchFilter(searchBox.Text)
	end)

	Registry.onSearchShortcut = function()
		if mainFrame.Visible and searchState.visible then
			searchBox:CaptureFocus()
		end
	end

	function windowObject:SetSearchIcon(iconSource: string?)
		if iconSource == nil or iconSource == "" then
			headerParts.searchIconImage.Image = ""
			headerParts.searchIconImage.Visible = false
			headerParts.searchLens.Visible = true
			headerParts.searchHandle.Visible = true
			return
		end
		Icons.resolveAsync(iconSource, function(assetId: string)
			if headerParts.searchIconImage.Parent == nil then
				return
			end
			headerParts.searchIconImage.Image = assetId
			headerParts.searchIconImage.Visible = true
			headerParts.searchLens.Visible = false
			headerParts.searchHandle.Visible = false
		end)
	end

	function windowObject:SetSearchVisible(visible: boolean)
		searchState.visible = visible == true
		if not searchState.visible and searchBox.Text ~= "" then
			windowObject:ClearSearch()
		end
		syncChromeMetrics()
	end

	function windowObject:SetSearchPlaceholder(placeholder: string)
		searchBox.PlaceholderText = Common.formatText(placeholder)
	end

	function windowObject:SetSearchText(query: string)
		local nextText = tostring(query or "")
		if searchBox.Text ~= nextText then
			searchBox.Text = nextText
		end
		syncSearchControls()
		updateSearchFilter(searchBox.Text)
	end

	function windowObject:ClearSearch()
		windowObject:SetSearchText("")
	end

	function windowObject:FocusSearch()
		if mainFrame.Visible and searchState.visible then
			searchBox:CaptureFocus()
		end
	end

	function windowObject:SetSearchConfig(searchConfig: Types.SearchConfig)
		if type(searchConfig) ~= "table" then
			return
		end
		if searchConfig.Visible ~= nil then
			searchState.visible = searchConfig.Visible == true
			if not searchState.visible and searchBox.Text ~= "" then
				windowObject:ClearSearch()
			end
		end
		if type(searchConfig.Width) == "number" and searchConfig.Width == searchConfig.Width then
			searchState.width = math.clamp(math.round(searchConfig.Width), 96, 420)
		end
		if type(searchConfig.Height) == "number" and searchConfig.Height == searchConfig.Height then
			searchState.height = math.clamp(math.round(searchConfig.Height), 20, 48)
		end
		if searchConfig.Placeholder ~= nil then
			searchBox.PlaceholderText = Common.formatText(searchConfig.Placeholder)
		end
		if searchConfig.Icon ~= nil then
			windowObject:SetSearchIcon(searchConfig.Icon)
		end
		if searchConfig.FontRole ~= nil then
			Theme.registerFont(searchBox, searchConfig.FontRole)
		end
		if searchConfig.TextSize ~= nil then
			Theme.setInstanceTextSize(searchBox, searchConfig.TextSize, true)
		end
		if searchConfig.ShowShortcutBadge ~= nil then
			searchState.showShortcutBadge = searchConfig.ShowShortcutBadge == true
		end
		if searchConfig.ShortcutKey == false then
			Registry.searchShortcutKey = nil
		elseif typeof(searchConfig.ShortcutKey) == "EnumItem" then
			Registry.searchShortcutKey = searchConfig.ShortcutKey :: Enum.KeyCode
		end
		if searchConfig.ShortcutModifier == false then
			Registry.searchShortcutModifier = nil
		elseif typeof(searchConfig.ShortcutModifier) == "EnumItem" then
			Registry.searchShortcutModifier = searchConfig.ShortcutModifier :: Enum.KeyCode
		end
		if searchConfig.ShortcutText ~= nil then
			searchState.shortcutText = if searchConfig.ShortcutText == "" then nil else searchConfig.ShortcutText
		end
		if searchConfig.ClearButton ~= nil then
			searchState.clearButtonEnabled = searchConfig.ClearButton == true
		end
		if searchConfig.AutoSwitchTab ~= nil then
			searchState.autoSwitchTab = searchConfig.AutoSwitchTab == true
		end
		if searchConfig.OnSearch ~= nil then
			searchState.onSearch = searchConfig.OnSearch
		end
		syncSearchControls()
		syncChromeMetrics()
	end

	if config.SearchIcon ~= nil and config.SearchIcon ~= "" then
		windowObject:SetSearchIcon(config.SearchIcon)
	end
	if config.Search ~= nil then
		windowObject:SetSearchConfig(config.Search)
	end

	function windowObject:SetWindowTitle(_newTitle: string) end

	windowObject.SetTitle = windowObject.SetWindowTitle

	function windowObject:SetSubtitle(subtitleText: string?)
		if type(subtitleText) == "string" and subtitleText ~= "" then
			headerParts.subtitleLabel.Text = "· " .. Common.formatText(subtitleText)
			headerParts.subtitleLabel.Visible = true
		else
			headerParts.subtitleLabel.Text = ""
			headerParts.subtitleLabel.Visible = false
		end
	end

	function windowObject:SetFooterText(text: string?)
		if type(text) == "string" and text ~= "" then
			footerLabel.Text = Common.formatText(text)
			footerBar.Visible = true
		else
			footerLabel.Text = ""
			footerBar.Visible = false
		end
		syncChromeMetrics()
	end

	function windowObject:SetLogoIcon(_iconSource: string?) end

	Icons.resolveAsync(BuiltinBrand.LogoName, function(assetId: string)
		if sidebarParts.watermarkImage.Parent == nil then
			return
		end
		sidebarParts.watermarkImage.Image = assetId
	end)
	if config.Subtitle ~= nil and config.Subtitle ~= "" then
		windowObject:SetSubtitle(config.Subtitle)
	end
	if config.FooterText ~= nil and config.FooterText ~= "" then
		windowObject:SetFooterText(config.FooterText)
	end

	function windowObject:SetPosition(newPosition: UDim2)
		hasCustomPosition = true
		hasUserDragged = true
		local viewport = Common.getViewportSize(screenGui)
		mainFrame.Position = Common.clampFramePosition(
			mainFrame,
			newPosition,
			getRenderedWindowSize(),
			viewport,
			8
		)
	end

	function windowObject:SelectTab(tabOrName: any): boolean
		if type(tabOrName) == "table" and tabOrName.Page ~= nil then
			if tabOrName.IsHidden then
				return false
			end
			selectTab(tabOrName)
			return true
		end
		if type(tabOrName) == "string" then
			local targetLower = string.lower(tabOrName)
			for _, tabObject in tabs do
				if not tabObject.IsHidden and string.lower(tabObject.Name) == targetLower then
					selectTab(tabObject)
					return true
				end
			end
		end
		return false
	end

	local activePresetPrefix = if config.PresetPrefix ~= nil then config.PresetPrefix else "preset: "
	local activePresetValue = if config.PresetLabel ~= nil and config.PresetLabel ~= "" then config.PresetLabel else "default"

	local function syncConfigStatusLabel()
		headerParts.configStatusLabel.Text = Common.formatText(activePresetPrefix .. activePresetValue)
		syncChromeMetrics()
	end

	function windowObject:SetConfigLabel(presetName: string, prefixOverride: string?)
		if prefixOverride ~= nil then
			activePresetPrefix = prefixOverride
		end
		activePresetValue = presetName
		syncConfigStatusLabel()
	end

	function windowObject:SetPresetPrefix(prefix: string)
		activePresetPrefix = prefix
		syncConfigStatusLabel()
	end

	local function applyWindowDimensions(targetWidth: number, targetHeight: number, updateDesired: boolean?)
		if updateDesired ~= false then
			desiredWindowSize = Vector2.new(
				math.max(minWindowSize.X, math.round(targetWidth)),
				math.max(minWindowSize.Y, math.round(targetHeight))
			)
		end
		local viewport = Common.getViewportSize(screenGui)
		local clampedSize = computeClampedWindowDimensions(targetWidth, targetHeight, activeBaseScale, viewport)
		local sizeChanged = clampedSize.X ~= currentWindowSize.X or clampedSize.Y ~= currentWindowSize.Y
		if sizeChanged then
			currentWindowSize = clampedSize
			mainFrame.Size = UDim2.fromOffset(clampedSize.X, clampedSize.Y)
			reflowSidebarTabs(false)
			syncChromeMetrics()
		end
		if viewport ~= nil then
			local renderedSize = getRenderedWindowSize()
			local candidatePos = if config.Center ~= false and not hasCustomPosition and not hasUserDragged
				then computeCenteredPosition(currentWindowSize, activeBaseScale)
				else mainFrame.Position
			mainFrame.Position = Common.clampFramePosition(mainFrame, candidatePos, renderedSize, viewport, 8)
		end
	end

	local function syncViewportLayout(closePopovers: boolean?)
		local viewport = Common.getViewportSize(screenGui)
		local nextScale = resolveBaseScale(viewport)
		if nextScale ~= activeBaseScale then
			activeBaseScale = nextScale
			windowScale.Scale = activeBaseScale
		end
		applyWindowDimensions(desiredWindowSize.X, desiredWindowSize.Y, false)
		Hud.clampToViewport()
		if closePopovers then
			Overlay.closeActivePopover()
		end
	end

	Registry.trackSignal(screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		syncViewportLayout(true)
	end))

	function windowObject:SetSize(newSize: Vector2)
		applyWindowDimensions(newSize.X, newSize.Y, true)
	end

	function windowObject:SetScale(scale: number?)
		if scale == nil then
			manualScaleOverride = nil
		elseif type(scale) == "number" and scale == scale then
			manualScaleOverride = math.clamp(scale, 0.75, 1.75)
		else
			return
		end
		syncViewportLayout(false)
	end

	if config.Resizable ~= false then
		local resizeGrip = Theme.create("TextButton", {
			Name = "ResizeGrip",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.fromScale(1, 1),
			Size = UDim2.fromOffset(14, 14),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Text = "",
			ZIndex = Registry.zLayers.StickyHeader + 3,
			Parent = mainFrame,
		}) :: TextButton

		local gripCornerDot = Theme.create("Frame", {
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -3, 1, -3),
			Size = UDim2.fromOffset(4, 4),
			BorderSizePixel = 0,
			BackgroundTransparency = 0.25,
			ZIndex = Registry.zLayers.StickyHeader + 4,
			Parent = resizeGrip,
		}, {
			BackgroundColor3 = "TextMuted",
		}) :: Frame

		resizeGrip.MouseEnter:Connect(function()
			Overlay.tweenTheme(gripCornerDot, { BackgroundColor3 = "AccentPrimary" }, 0.10)
		end)
		resizeGrip.MouseLeave:Connect(function()
			Overlay.tweenTheme(gripCornerDot, { BackgroundColor3 = "TextMuted" }, 0.10)
		end)
		resizeGrip.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
				return
			end
			Overlay.closeActivePopover()
			local dragStartX = input.Position.X
			local dragStartY = input.Position.Y
			local startWidth = currentWindowSize.X
			local startHeight = currentWindowSize.Y
			Registry.activeDrag = function(pointerX: number, pointerY: number)
				applyWindowDimensions(
					startWidth + (pointerX - dragStartX) / activeBaseScale,
					startHeight + (pointerY - dragStartY) / activeBaseScale,
					true
				)
			end
		end)
	end

	local function createTab(sectionName: string, tabName: string, iconSource: string?)
		navOrder += 1
		local newTab = Tab.new(
			library,
			sidebarParts.sidebarScroll,
			pagesRoot,
			sectionName,
			tabName,
			iconSource,
			navOrder,
			selectTab,
			handleTabVisibilityChanged
		)
		table.insert(tabs, newTab)
		reflowSidebarTabs(true)
		if #tabs == 1 then
			selectTab(newTab)
		end
		return newTab
	end

	function windowObject:AddSection(sectionName: string)
		local sectionObject: any = {}
		function sectionObject:AddTab(tabName: string, iconSource: string?)
			return createTab(sectionName, tabName, iconSource)
		end
		return sectionObject
	end

	function windowObject:AddTab(tabName: string, iconSource: string?)
		return createTab("general", tabName, iconSource)
	end

	local function syncBlurEffect()
		local targetBlur = if windowObject.IsOpen then Theme.CurrentSurface.BlurSize else 0
		if targetBlur > 0 then
			local blur = Registry.blurEffect
			if not blur or not blur.Parent then
				blur = Theme.create("BlurEffect", {
					Name = "DevoidBlur_" .. Services.HttpService:GenerateGUID(false),
					Size = 0,
					Enabled = true,
					Parent = Services.Lighting,
				}) :: BlurEffect
				Registry.blurEffect = blur
			end
			if blur then
				blur.Enabled = true
				Overlay.tween(blur, 0.16, { Size = targetBlur })
			end
		elseif Registry.blurEffect and Registry.blurEffect.Parent ~= nil then
			local blur = Registry.blurEffect
			Overlay.tween(blur, 0.10, { Size = 0 }, function()
				if blur.Parent ~= nil and (not windowObject.IsOpen or Theme.CurrentSurface.BlurSize <= 0) then
					blur.Enabled = false
				end
			end)
		end
	end

	function windowObject:SyncSurfaceEffects()
		syncBlurEffect()
	end

	function windowObject:SetBackdropDim(enabled: boolean)
		isBackdropDimEnabled = enabled == true
		if not windowObject.IsOpen then
			return
		end
		if isBackdropDimEnabled then
			backdrop.Visible = true
			Overlay.tween(backdrop, 0.16, { BackgroundTransparency = 0.78 })
		else
			Overlay.tween(backdrop, 0.12, { BackgroundTransparency = 1 }, function()
				if not isBackdropDimEnabled or not windowObject.IsOpen then
					backdrop.Visible = false
				end
			end)
		end
	end

	local showcase = buildShowcaseShell(screenGui, currentWindowSize, sidebarWidth)
	local flipState = {
		enabled = config.FlipAnimation ~= false,
		progress = if windowObject.IsOpen then 1 else 0,
		startProgress = if windowObject.IsOpen then 1 else 0,
		targetProgress = if windowObject.IsOpen then 1 else 0,
	}

	local function applyShowcaseFlipProgress(rawProgress: number)
		local progress = math.clamp(rawProgress, 0, 1)
		local windowCenter = calculateWindowCenter(mainFrame, currentWindowSize, activeBaseScale)
		local renderedWidth = currentWindowSize.X * activeBaseScale
		local renderedHeight = currentWindowSize.Y * activeBaseScale

		if progress <= SHOWCASE_GROW_SPLIT then
			local normalizedStep = progress / SHOWCASE_GROW_SPLIT
			local eased = evaluateSmootherstep(normalizedStep)
			local scaleFactor = SHOWCASE_MIN_SCALE + ((1 - SHOWCASE_MIN_SCALE) * eased)
			local cardWidth = math.max(12, math.round(renderedWidth * scaleFactor))
			local cardHeight = math.max(12, math.round(renderedHeight * scaleFactor))
			local verticalOffset = math.round(16 * (1 - eased))
			local edgeAlpha = if normalizedStep < 0.35 then (1 - (normalizedStep / 0.35)) else 0

			showcase.card.Size = UDim2.fromOffset(cardWidth, cardHeight)
			showcase.card.Position = offsetUDim2(windowCenter, 0, verticalOffset)
			showcase.frontShell.Visible = false
			showcase.backFace.Visible = true
			showcase.card.BackgroundTransparency = edgeAlpha
			showcase.backFace.BackgroundTransparency = edgeAlpha
			showcase.cardStroke.Transparency = edgeAlpha
			showcase.accentTop.BackgroundTransparency = edgeAlpha
			showcase.glareOverlay.BackgroundTransparency = edgeAlpha
			showcase.glareGradient.Offset = Vector2.new(-0.9 + (0.6 * eased), 0)
			showcase.spineHighlight.BackgroundTransparency = 1
			return
		end

		local normalizedStep = (progress - SHOWCASE_GROW_SPLIT) / (1 - SHOWCASE_GROW_SPLIT)
		local eased = evaluateSmootherstep(normalizedStep)
		local rotationAngle = math.pi * (1 - eased)
		local cosTheta = math.cos(rotationAngle)
		local absCosTheta = math.abs(cosTheta)
		local sinTheta = math.sin(rotationAngle)

		local perspectiveScaleY = 1 + (SHOWCASE_PERSPECTIVE_BOW * sinTheta)
		local cardWidth = math.max(SHOWCASE_SPINE_WIDTH, math.round(renderedWidth * absCosTheta))
		local cardHeight = math.max(16, math.round(renderedHeight * perspectiveScaleY))

		showcase.card.Size = UDim2.fromOffset(cardWidth, cardHeight)
		showcase.card.Position = windowCenter
		showcase.cardStroke.Transparency = 0
		showcase.accentTop.BackgroundTransparency = 0
		showcase.glareOverlay.BackgroundTransparency = 0
		showcase.glareGradient.Offset = Vector2.new(-0.3 + (1.2 * eased), 0)
		showcase.spineHighlight.BackgroundTransparency = 1 - (math.pow(sinTheta, 8) * 0.34)

		if cosTheta >= 0 then
			showcase.backFace.Visible = false
			showcase.frontShell.Visible = true
			showcase.card.BackgroundTransparency = Theme.CurrentSurface.WindowTransparency
			local sidebarRatio = math.clamp(sidebarWidth / math.max(1, currentWindowSize.X), 0.05, 0.45)
			showcase.shellSidebar.Size = UDim2.fromScale(sidebarRatio, 1)
			showcase.shellContent.Position = UDim2.fromScale(sidebarRatio, 0)
			showcase.shellContent.Size = UDim2.fromScale(1 - sidebarRatio, 1)
		else
			showcase.frontShell.Visible = false
			showcase.backFace.Visible = true
			showcase.card.BackgroundTransparency = 0
			showcase.backFace.BackgroundTransparency = 0
		end
	end

	-- Linear driver updates one continuous [0, 1] curve so mid-flip reversals remain continuous without dual-tween hitches.
	Registry.trackSignal(showcase.animDrive:GetPropertyChangedSignal("Value"):Connect(function()
		if Registry.activeTweens[showcase.animDrive] ~= nil and showcase.card.Visible and not Registry.isUnloaded then
			local driverValue = math.clamp(showcase.animDrive.Value, 0, 1)
			local interpolated = flipState.startProgress + ((flipState.targetProgress - flipState.startProgress) * driverValue)
			flipState.progress = interpolated
			applyShowcaseFlipProgress(interpolated)
		end
	end))

	local function tweenShowcaseFlip(targetProgress: number, fullDuration: number, activeNonce: number, onDone: () -> ())
		Registry.cancelTween(showcase.animDrive)
		local delta = math.abs(targetProgress - flipState.progress)
		if delta <= 0.001 then
			flipState.progress = targetProgress
			applyShowcaseFlipProgress(targetProgress)
			if visibilityNonce == activeNonce and not Registry.isUnloaded then
				onDone()
			end
			return
		end

		flipState.startProgress = flipState.progress
		flipState.targetProgress = targetProgress
		showcase.animDrive.Value = 0

		local scaledDuration = math.max(0.10, fullDuration * delta)
		Overlay.tween(showcase.animDrive, scaledDuration, { Value = 1 }, function()
			if visibilityNonce == activeNonce and not Registry.isUnloaded then
				flipState.progress = targetProgress
				applyShowcaseFlipProgress(targetProgress)
				onDone()
			end
		end, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut)
	end

	function windowObject:SetFlipAnimation(enabled: boolean)
		flipState.enabled = enabled == true
	end

	function windowObject:PulseSpecular()
		mainSpecularGradient.Offset = Vector2.new(-0.9, 0)
		Overlay.tween(mainSpecularGradient, 0.38, { Offset = Vector2.new(0.9, 0) }, function()
			if mainSpecularGradient.Parent ~= nil then
				mainSpecularGradient.Offset = Vector2.new(0, 0)
			end
		end)
	end

	local cursorState = {
		enabled = config.CustomCursor ~= false,
		active = false,
		hasSavedMouseIcon = false,
		savedMouseIconEnabled = true,
		cachedAccentColor = nil :: Color3?,
		cachedBgCanvas = nil :: Color3?,
		cachedOutlineColor = nil :: Color3?,
		lastMouseX = -1,
		lastMouseY = -1,
		fill = nil :: any,
		outline = nil :: any,
		connection = nil :: RBXScriptConnection?,
	}

	local function ensureCursorDrawings(): boolean
		if cursorState.fill ~= nil and cursorState.outline ~= nil then
			return true
		end
		local fill = Services.createDrawing("Triangle")
		if fill == nil then
			return false
		end
		local outline = Services.createDrawing("Triangle")
		if outline == nil then
			Services.destroyDrawing(fill)
			return false
		end

		fill.Thickness = 1
		fill.Filled = true
		fill.Transparency = 1
		fill.ZIndex = 1000
		fill.Visible = false

		outline.Thickness = 1
		outline.Filled = false
		outline.Transparency = 1
		outline.ZIndex = 1001
		outline.Visible = false

		cursorState.fill = fill
		cursorState.outline = outline
		return true
	end

	local function updateCursorFrame()
		if not cursorState.active or Registry.isUnloaded or screenGui.Parent == nil then
			return
		end
		local userInput = Services.UserInputService
		if userInput.MouseIconEnabled then
			userInput.MouseIconEnabled = false
		end

		local fill = cursorState.fill
		local outline = cursorState.outline
		local accentColor = Theme.Current.AccentPrimary
		if cursorState.cachedAccentColor ~= accentColor then
			cursorState.cachedAccentColor = accentColor
			fill.Color = accentColor
		end
		local bgCanvas = Theme.Current.BgCanvas
		if cursorState.cachedBgCanvas ~= bgCanvas or cursorState.cachedOutlineColor == nil then
			cursorState.cachedBgCanvas = bgCanvas
			local outlineColor = Theme.getColor("BorderOuter")
			cursorState.cachedOutlineColor = outlineColor
			outline.Color = outlineColor
		end

		local mousePos = userInput:GetMouseLocation()
		local mouseX = mousePos.X
		local mouseY = mousePos.Y
		if cursorState.lastMouseX ~= mouseX or cursorState.lastMouseY ~= mouseY or not fill.Visible then
			cursorState.lastMouseX = mouseX
			cursorState.lastMouseY = mouseY
			local pointA = Vector2.new(mouseX, mouseY)
			local pointB = Vector2.new(mouseX + 16, mouseY + 6)
			local pointC = Vector2.new(mouseX + 6, mouseY + 16)
			fill.PointA = pointA
			fill.PointB = pointB
			fill.PointC = pointC
			outline.PointA = pointA
			outline.PointB = pointB
			outline.PointC = pointC
		end
		if not fill.Visible then
			fill.Visible = true
		end
		if not outline.Visible then
			outline.Visible = true
		end
	end

	local function stopCursorLoop()
		cursorState.active = false
		cursorState.lastMouseX = -1
		cursorState.lastMouseY = -1
		if cursorState.connection ~= nil then
			cursorState.connection:Disconnect()
			cursorState.connection = nil
		end
		if cursorState.fill ~= nil then
			cursorState.fill.Visible = false
		end
		if cursorState.outline ~= nil then
			cursorState.outline.Visible = false
		end
	end

	local function syncMouseAndCursor(isOpen: boolean)
		modalButton.Modal = isOpen

		if not isOpen then
			stopCursorLoop()
			if cursorState.hasSavedMouseIcon then
				Services.UserInputService.MouseIconEnabled = cursorState.savedMouseIconEnabled
				cursorState.hasSavedMouseIcon = false
			end
			return
		end

		if not cursorState.hasSavedMouseIcon then
			cursorState.savedMouseIconEnabled = Services.UserInputService.MouseIconEnabled == true
			cursorState.hasSavedMouseIcon = true
		end

		if cursorState.enabled and ensureCursorDrawings() then
			cursorState.active = true
			if cursorState.connection == nil then
				cursorState.connection = Services.RunService.RenderStepped:Connect(updateCursorFrame)
			end
			updateCursorFrame()
		else
			stopCursorLoop()
			Services.UserInputService.MouseIconEnabled = true
		end
	end

	table.insert(Registry.unloadCallbacks, function()
		syncMouseAndCursor(false)
		Services.destroyDrawing(cursorState.fill)
		Services.destroyDrawing(cursorState.outline)
		cursorState.fill = nil
		cursorState.outline = nil
	end)

	function windowObject:SetCustomCursor(enabled: boolean)
		cursorState.enabled = enabled == true
		if windowObject.IsOpen then
			syncMouseAndCursor(true)
		end
	end

	function windowObject:SetVisible(visible: boolean)
		local nextOpen = visible == true
		windowObject.IsOpen = nextOpen
		visibilityNonce += 1
		local activeNonce = visibilityNonce
		Registry.cancelTween(showcase.animDrive)
		Hud.syncKeybindVisibility()
		syncBlurEffect()
		syncMouseAndCursor(nextOpen)

		if nextOpen then
			if isBackdropDimEnabled then
				backdrop.Visible = true
				backdrop.BackgroundTransparency = 1
				Overlay.tween(backdrop, if flipState.enabled then 0.44 else 0.16, { BackgroundTransparency = 0.78 })
			end

			if not flipState.enabled then
				flipState.progress = 1
				showcase.card.Visible = false
				mainFrame.Visible = true
				windowScale.Scale = 0.96 * activeBaseScale
				Overlay.tween(windowScale, 0.14, { Scale = activeBaseScale })
				return
			end

			mainFrame.Visible = false
			windowScale.Scale = activeBaseScale
			if not showcase.card.Visible then
				flipState.progress = 0
			end
			applyShowcaseFlipProgress(flipState.progress)
			showcase.card.Visible = true

			tweenShowcaseFlip(1, SHOWCASE_OPEN_DURATION, activeNonce, function()
				if windowObject.IsOpen then
					showcase.card.Visible = false
					mainFrame.Visible = true
					windowObject:PulseSpecular()
				end
			end)
		else
			Overlay.closeActivePopover()
			Overlay.hideTooltip()

			if backdrop.Visible then
				Overlay.tween(backdrop, if flipState.enabled then 0.52 else 0.10, { BackgroundTransparency = 1 }, function()
					if visibilityNonce == activeNonce and not windowObject.IsOpen then
						backdrop.Visible = false
					end
				end)
			end

			if not flipState.enabled then
				flipState.progress = 0
				showcase.card.Visible = false
				Overlay.tween(windowScale, 0.10, { Scale = 0.97 * activeBaseScale }, function()
					if visibilityNonce == activeNonce and not windowObject.IsOpen then
						mainFrame.Visible = false
						windowScale.Scale = activeBaseScale
					end
				end)
				return
			end

			if mainFrame.Visible then
				flipState.progress = 1
			end
			mainFrame.Visible = false
			windowScale.Scale = activeBaseScale
			applyShowcaseFlipProgress(flipState.progress)
			showcase.card.Visible = true

			tweenShowcaseFlip(0, SHOWCASE_CLOSE_DURATION, activeNonce, function()
				if not windowObject.IsOpen then
					showcase.card.Visible = false
				end
			end)
		end
	end

	if windowObject.IsOpen then
		windowObject:SetVisible(true)
	end

	return windowObject
end

return Window
