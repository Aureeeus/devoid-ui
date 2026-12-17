--!strict

local Services = require("../Core/Services")
local Registry = require("../Core/Registry")
local Theme = require("../Core/Theme")
local Icons = require("../Core/Icons")
local BuiltinBrand = require("../Core/BuiltinBrand")
local Common = require("../Components/Common")
local Types = require("../Types")

local Loader = {}

local PALETTE = {
	HotPink = Color3.fromRGB(255, 20, 120),
	NeonMagenta = Color3.fromRGB(201, 0, 117),
	ElectricCyan = Color3.fromRGB(0, 229, 240),
	DeepPurple = Color3.fromRGB(50, 16, 68),
	VintageCream = Color3.fromRGB(240, 216, 181),
	Obsidian = Color3.fromRGB(9, 7, 13),
	VoidBlack = Color3.fromRGB(5, 4, 8),
	PureWhite = Color3.new(1, 1, 1),
}

local DEFAULTS = {
	Title = "INITIALIZING DEVOID",
	CompleteTitle = "INITIALIZATION COMPLETE",
	CompleteStatus = "READY — LAUNCHING INTERFACE",
	StatusPrefix = "// ",
	FaultTitle = "INITIALIZATION FAULT",
	DismissText = "[ DISMISS ]",
	MinDuration = 2.4,
	HoldCompleteDuration = 0.45,
	ExitDuration = 0.4,
	StatusMessages = {
		"ESTABLISHING CONNECTION...",
		"PREPARING ENVIRONMENT...",
		"LOADING COMPONENTS...",
		"INITIALIZING INTERFACE...",
		"ALMOST THERE...",
	},
}

type SkylineTower = {
	x: number,
	w: number,
	h: number,
	rim: string?,
	windows: number,
}

local SKYLINE_TOWERS: { SkylineTower } = {
	{ x = 0.03, w = 0.045, h = 0.14, rim = "pink", windows = 2 },
	{ x = 0.08, w = 0.035, h = 0.21, rim = nil, windows = 3 },
	{ x = 0.12, w = 0.055, h = 0.16, rim = "cyan", windows = 2 },
	{ x = 0.18, w = 0.04, h = 0.26, rim = nil, windows = 4 },
	{ x = 0.23, w = 0.03, h = 0.19, rim = "pink", windows = 2 },
	{ x = 0.27, w = 0.05, h = 0.30, rim = nil, windows = 3 },
	{ x = 0.33, w = 0.035, h = 0.22, rim = nil, windows = 2 },
	{ x = 0.38, w = 0.04, h = 0.17, rim = "cyan", windows = 1 },
	{ x = 0.44, w = 0.05, h = 0.13, rim = nil, windows = 1 },
	{ x = 0.51, w = 0.045, h = 0.15, rim = nil, windows = 2 },
	{ x = 0.57, w = 0.04, h = 0.24, rim = "pink", windows = 3 },
	{ x = 0.62, w = 0.035, h = 0.18, rim = nil, windows = 2 },
	{ x = 0.67, w = 0.055, h = 0.29, rim = "cyan", windows = 4 },
	{ x = 0.73, w = 0.04, h = 0.21, rim = nil, windows = 2 },
	{ x = 0.78, w = 0.05, h = 0.25, rim = "pink", windows = 3 },
	{ x = 0.84, w = 0.035, h = 0.17, rim = nil, windows = 2 },
	{ x = 0.89, w = 0.045, h = 0.22, rim = nil, windows = 3 },
	{ x = 0.94, w = 0.045, h = 0.15, rim = "cyan", windows = 2 },
}

-- Progressive lower-hemisphere sky cutouts (thin near equator, widening toward horizon); 4 bands = 18 NumberSequence keypoints (<= 20 Roblox limit).
local SUN_CUTOUT_BANDS = {
	{ start = 0.51, stop = 0.535 },
	{ start = 0.60, stop = 0.640 },
	{ start = 0.71, stop = 0.768 },
	{ start = 0.84, stop = 0.905 },
}

-- Tapered specular ribbons constrained to SunDisc width so water reflection tracks directly beneath the sunset cone.
local WATER_SHIMMER_SPECS = {
	{ y = 0.03, w = 0.72, h = 2, color = PALETTE.VintageCream, alpha = 0.56 },
	{ y = 0.09, w = 0.62, h = 2, color = PALETTE.HotPink, alpha = 0.50 },
	{ y = 0.16, w = 0.52, h = 2, color = PALETTE.HotPink, alpha = 0.56 },
	{ y = 0.24, w = 0.42, h = 1, color = PALETTE.NeonMagenta, alpha = 0.60 },
	{ y = 0.33, w = 0.32, h = 1, color = PALETTE.NeonMagenta, alpha = 0.66 },
	{ y = 0.43, w = 0.22, h = 1, color = PALETTE.HotPink, alpha = 0.72 },
	{ y = 0.54, w = 0.14, h = 1, color = PALETTE.NeonMagenta, alpha = 0.78 },
}

local SCANLINE_COUNT = 16
local GRAIN_COUNT = 10
local EQUALIZER_BAR_COUNT = 5

local function buildSunsetTransparencySequence(): NumberSequence
	local keypoints = { NumberSequenceKeypoint.new(0, 0) }
	for _, band in SUN_CUTOUT_BANDS do
		table.insert(keypoints, NumberSequenceKeypoint.new(band.start, 0))
		table.insert(keypoints, NumberSequenceKeypoint.new(band.start + 0.004, 1))
		table.insert(keypoints, NumberSequenceKeypoint.new(band.stop, 1))
		table.insert(keypoints, NumberSequenceKeypoint.new(band.stop + 0.004, 0))
	end
	table.insert(keypoints, NumberSequenceKeypoint.new(1, 0))
	return NumberSequence.new(keypoints)
end

local function createInstance(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className) :: any
	for key, value in props do
		instance[key] = value
	end
	if parent ~= nil then
		instance.Parent = parent
	end
	return instance
end

local function applyLoaderFont(props: { [string]: any }, customFont: any, defaultEnumFont: Enum.Font)
	if typeof(customFont) == "EnumItem" then
		props.Font = customFont
	elseif customFont ~= nil then
		props.FontFace = customFont
	else
		props.Font = defaultEnumFont
	end
end

local function resolveLoaderScale(config: Types.LoaderConfig): number
	if type(config.TextScale) == "number" and config.TextScale == config.TextScale then
		return Theme.clampTextScale(config.TextScale)
	end
	return 1
end

local function scaleLoaderSize(baseSize: number?, defaultSize: number, textScale: number): number
	local raw = if type(baseSize) == "number" and baseSize == baseSize
		then Theme.clampTextSize(baseSize)
		else defaultSize
	return math.max(8, math.round(raw * textScale))
end

local function createSunWidthColumn(name: string, anchorPoint: Vector2, position: UDim2, zIndex: number, root: Instance): Frame
	local column = createInstance("Frame", {
		Name = name,
		AnchorPoint = anchorPoint,
		Position = position,
		Size = UDim2.fromScale(0.46, 0.46),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = zIndex,
	}, root)
	createInstance("UIAspectRatioConstraint", { AspectRatio = 1 }, column)
	createInstance("UISizeConstraint", {
		MinSize = Vector2.new(220, 220),
		MaxSize = Vector2.new(430, 430),
	}, column)
	return column
end

local function buildBackdropAndSunset(root: Instance)
	local backdrop = createInstance("Frame", {
		Name = "TwilightBackdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = PALETTE.PureWhite,
		BorderSizePixel = 0,
		ZIndex = 1,
	}, root)
	createInstance("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.Obsidian),
			ColorSequenceKeypoint.new(0.36, PALETTE.DeepPurple),
			ColorSequenceKeypoint.new(0.65, Color3.fromRGB(118, 18, 86)),
			ColorSequenceKeypoint.new(0.71, Color3.fromRGB(42, 12, 56)),
			ColorSequenceKeypoint.new(1, PALETTE.Obsidian),
		}),
	}, backdrop)

	local horizonLine = createInstance("Frame", {
		Name = "HorizonRule",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.68),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = PALETTE.HotPink,
		BackgroundTransparency = 0.52,
		BorderSizePixel = 0,
		ZIndex = 14,
	}, root)

	local waterColumn = createSunWidthColumn("WaterReflectionColumn", Vector2.new(0.5, 0), UDim2.fromScale(0.5, 0.68), 14, root)
	local shimmerFade = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.18, 0),
		NumberSequenceKeypoint.new(0.82, 0),
		NumberSequenceKeypoint.new(1, 1),
	})

	local waterReflections = {}
	for i, spec in WATER_SHIMMER_SPECS do
		local shimmer = createInstance("Frame", {
			Name = "WaterShimmer_" .. tostring(i),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, spec.y),
			Size = UDim2.new(spec.w, 0, 0, spec.h),
			BackgroundColor3 = spec.color,
			BackgroundTransparency = spec.alpha,
			BorderSizePixel = 0,
			ZIndex = 14,
		}, waterColumn)
		createInstance("UIGradient", {
			Rotation = 0,
			Transparency = shimmerFade,
		}, shimmer)
		table.insert(waterReflections, shimmer)
	end

	local sunsetContainer = createSunWidthColumn("SunsetLayer", Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.42), 6, root)

	local sunDisc = createInstance("Frame", {
		Name = "SunDisc",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = PALETTE.PureWhite,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, sunsetContainer)
	createInstance("UICorner", { CornerRadius = UDim.new(0.5, 0) }, sunDisc)
	-- Use UIGradient Transparency instead of child frames because ClipsDescendants does not mask UICorner curves.
	local sunGradient = createInstance("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.VintageCream),
			ColorSequenceKeypoint.new(0.24, PALETTE.HotPink),
			ColorSequenceKeypoint.new(0.62, PALETTE.NeonMagenta),
			ColorSequenceKeypoint.new(1, PALETTE.DeepPurple),
		}),
		Transparency = buildSunsetTransparencySequence(),
	}, sunDisc) :: UIGradient

	return {
		horizonLine = horizonLine,
		waterColumn = waterColumn,
		waterReflections = waterReflections,
		sunsetContainer = sunsetContainer,
		sunDisc = sunDisc,
		sunGradient = sunGradient,
	}
end

local function buildSkyline(root: Instance)
	local skylineLayer = createInstance("Frame", {
		Name = "SkylineLayer",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 13,
	}, root)

	for index, spec in SKYLINE_TOWERS do
		local tower = createInstance("Frame", {
			Name = "Tower_" .. tostring(index),
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(spec.x, 0.68),
			Size = UDim2.fromScale(spec.w, spec.h),
			BackgroundColor3 = PALETTE.Obsidian,
			BorderSizePixel = 0,
			ZIndex = 14,
		}, skylineLayer)

		if spec.rim ~= nil then
			createInstance("Frame", {
				Name = "Rim",
				Size = UDim2.new(0, 1, 1, 0),
				Position = UDim2.fromScale(if spec.rim == "cyan" then 0 else 1, 0),
				BackgroundColor3 = if spec.rim == "cyan" then PALETTE.ElectricCyan else PALETTE.HotPink,
				BackgroundTransparency = 0.65,
				BorderSizePixel = 0,
				ZIndex = 15,
			}, tower)
		end

		for winIndex = 1, spec.windows do
			createInstance("Frame", {
				Name = "Win_" .. tostring(winIndex),
				Position = UDim2.fromScale(0.24 + ((winIndex + index) % 2) * 0.34, 0.14 + winIndex * 0.15),
				Size = UDim2.fromOffset(4, 2),
				BackgroundColor3 = if (winIndex + index) % 3 == 0 then PALETTE.ElectricCyan else PALETTE.VintageCream,
				BackgroundTransparency = 0.62,
				BorderSizePixel = 0,
				ZIndex = 15,
			}, tower)
		end
	end

	createInstance("Frame", {
		Name = "GroundBase",
		Position = UDim2.fromScale(0, 0.68),
		Size = UDim2.fromScale(1, 0.32),
		BackgroundColor3 = Color3.fromRGB(22, 8, 34),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ZIndex = 13,
	}, skylineLayer)

	return {
		skylineLayer = skylineLayer,
	}
end

local function buildCenterStage(root: Instance, config: Types.LoaderConfig)
	local hasCustomLogoSize = config.LogoSize ~= nil
	local logoSizeUDim = if typeof(config.LogoSize) == "UDim2"
		then config.LogoSize :: UDim2
		elseif typeof(config.LogoSize) == "Vector2"
		then UDim2.fromOffset((config.LogoSize :: Vector2).X, (config.LogoSize :: Vector2).Y)
		else UDim2.new(1, 0, 0, 158)

	local centerColumn = createInstance("Frame", {
		Name = "CenterColumn",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.49),
		Size = UDim2.new(0.86, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 20,
	}, root)
	createInstance("UISizeConstraint", {
		MinSize = Vector2.new(280, 0),
		MaxSize = Vector2.new(476, 1000),
	}, centerColumn)
	createInstance("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 18),
	}, centerColumn)

	-- Frameless wordmark stage lets the live animated sunset & skyline show behind the transparent brush lettering.
	local logoFrame = createInstance("Frame", {
		Name = "LogoStage",
		LayoutOrder = 1,
		Size = logoSizeUDim,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 21,
	}, centerColumn)
	if not hasCustomLogoSize then
		createInstance("UIAspectRatioConstraint", {
			AspectRatio = 3,
			DominantAxis = Enum.DominantAxis.Width,
		}, logoFrame)
	end
	local logoScale = createInstance("UIScale", {
		Name = "LogoScale",
		Scale = 1.12,
	}, logoFrame)

	local logoRevealClip = createInstance("Frame", {
		Name = "LogoRevealClip",
		Size = UDim2.fromScale(0, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 22,
	}, logoFrame)

	local chromaticCyan = createInstance("ImageLabel", {
		Name = "ChromaticCyan",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = "",
		ImageColor3 = PALETTE.ElectricCyan,
		ImageTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 22,
	}, logoRevealClip)

	local chromaticMagenta = createInstance("ImageLabel", {
		Name = "ChromaticMagenta",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = "",
		ImageColor3 = PALETTE.HotPink,
		ImageTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 22,
	}, logoRevealClip)

	local logoImage = createInstance("ImageLabel", {
		Name = "BrandLogoImage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = "",
		ImageColor3 = PALETTE.PureWhite,
		ImageTransparency = 0,
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 24,
	}, logoRevealClip)

	local completionFlash = createInstance("Frame", {
		Name = "CompletionFlash",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, 0, 0, 2),
		BackgroundColor3 = PALETTE.VintageCream,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 25,
	}, logoFrame)

	local infoConsoleSlot = createInstance("Frame", {
		Name = "LoadingInfoSlot",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 22,
	}, centerColumn)

	local infoConsole = createInstance("Frame", {
		Name = "LoadingInfo",
		Position = UDim2.fromOffset(0, 12),
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = PALETTE.VoidBlack,
		BackgroundTransparency = 0.10,
		Visible = false,
		BorderSizePixel = 0,
		ZIndex = 22,
	}, infoConsoleSlot)
	createInstance("UIStroke", {
		Color = PALETTE.HotPink,
		Thickness = 1,
		Transparency = 0.35,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, infoConsole)
	createInstance("UIPadding", {
		PaddingTop = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 14),
		PaddingBottom = UDim.new(0, 12),
		PaddingLeft = UDim.new(0, 14),
	}, infoConsole)
	createInstance("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = Enum.FillDirection.Vertical,
		Padding = UDim.new(0, 9),
	}, infoConsole)

	local loaderScale = resolveLoaderScale(config)
	local titleTextSize = scaleLoaderSize(config.TitleTextSize, 16, loaderScale)
	local statusTextSize = scaleLoaderSize(config.StatusTextSize, 14, loaderScale)
	local dismissTextSize = scaleLoaderSize(nil, 13, loaderScale)

	local headerRow = createInstance("Frame", {
		Name = "HeaderRow",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, math.max(24, titleTextSize + 8)),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 23,
	}, infoConsole)

	local titleProps: { [string]: any } = {
		Name = "TitleLabel",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, -128, 1, 0),
		BackgroundTransparency = 1,
		Text = string.upper(config.Title or DEFAULTS.Title),
		TextSize = titleTextSize,
		TextColor3 = PALETTE.VintageCream,
		TextTransparency = 0,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 24,
	}
	applyLoaderFont(titleProps, config.TitleFont or config.Font, Enum.Font.GothamBlack)
	local titleLabel = createInstance("TextLabel", titleProps, headerRow)
	Common.applyTextStroke(titleLabel)

	local equalizerTrack = createInstance("Frame", {
		Name = "EqualizerTrack",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -58, 0.5, 0),
		Size = UDim2.fromOffset(32, 14),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 24,
	}, headerRow)
	createInstance("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		Padding = UDim.new(0, 3),
	}, equalizerTrack)

	local equalizerBars = {}
	for i = 1, EQUALIZER_BAR_COUNT do
		local bar = createInstance("Frame", {
			Name = "EqBar_" .. tostring(i),
			LayoutOrder = i,
			Size = UDim2.fromOffset(3, 4),
			BackgroundColor3 = if i % 2 == 0 then PALETTE.ElectricCyan else PALETTE.HotPink,
			BorderSizePixel = 0,
			ZIndex = 24,
		}, equalizerTrack)
		table.insert(equalizerBars, bar)
	end

	local percentProps: { [string]: any } = {
		Name = "PercentLabel",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 52, 1, 0),
		BackgroundTransparency = 1,
		Text = "00%",
		TextSize = titleTextSize,
		TextColor3 = PALETTE.ElectricCyan,
		TextTransparency = 0,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 24,
	}
	applyLoaderFont(percentProps, config.Font, Enum.Font.Code)
	local percentLabel = createInstance("TextLabel", percentProps, headerRow)
	Common.applyTextStroke(percentLabel)

	local progressTrack = createInstance("Frame", {
		Name = "ProgressTrack",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 10),
		BackgroundColor3 = PALETTE.Obsidian,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 23,
	}, infoConsole)
	createInstance("UIStroke", {
		Color = PALETTE.HotPink,
		Thickness = 1,
		Transparency = 0.25,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, progressTrack)

	local progressFill = createInstance("Frame", {
		Name = "ProgressFill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = PALETTE.PureWhite,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 24,
	}, progressTrack)
	createInstance("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.HotPink),
			ColorSequenceKeypoint.new(0.52, PALETTE.NeonMagenta),
			ColorSequenceKeypoint.new(1, PALETTE.ElectricCyan),
		}),
	}, progressFill)

	local highlightSweep = createInstance("Frame", {
		Name = "HighlightSweep",
		Position = UDim2.fromScale(-0.2, 0),
		Size = UDim2.new(0, 42, 1, 0),
		BackgroundColor3 = PALETTE.VintageCream,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ZIndex = 25,
	}, progressFill)
	createInstance("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.15),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, highlightSweep)

	local tickRow = createInstance("Frame", {
		Name = "TickRow",
		LayoutOrder = 3,
		Size = UDim2.new(1, 0, 0, 4),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 23,
	}, infoConsole)
	for _, tickScale in { 0.25, 0.5, 0.75 } do
		createInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(tickScale, 0),
			Size = UDim2.fromOffset(1, 4),
			BackgroundColor3 = PALETTE.NeonMagenta,
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			ZIndex = 23,
		}, tickRow)
	end

	local statusRow = createInstance("Frame", {
		Name = "StatusRow",
		LayoutOrder = 4,
		Size = UDim2.new(1, 0, 0, math.max(22, statusTextSize + 8)),
		BackgroundColor3 = PALETTE.Obsidian,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		ZIndex = 23,
	}, infoConsole)

	createInstance("Frame", {
		Name = "StatusAccent",
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = PALETTE.ElectricCyan,
		BorderSizePixel = 0,
		ZIndex = 24,
	}, statusRow)

	local statusPrefix = if config.StatusPrefix ~= nil then config.StatusPrefix else DEFAULTS.StatusPrefix
	local statusPool: { string } = if config.StatusMessages ~= nil and #config.StatusMessages > 0
		then config.StatusMessages
		else DEFAULTS.StatusMessages
	local initialStatus = if type(config.InitialStatus) == "string" and config.InitialStatus ~= ""
		then config.InitialStatus
		else statusPool[1]

	local statusProps: { [string]: any } = {
		Name = "StatusLabel",
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -14, 1, 0),
		BackgroundTransparency = 1,
		Text = statusPrefix .. string.upper(initialStatus),
		TextSize = statusTextSize,
		TextColor3 = PALETTE.VintageCream,
		TextTransparency = 0,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 24,
	}
	applyLoaderFont(statusProps, config.Font, Enum.Font.Code)
	local statusLabel = createInstance("TextLabel", statusProps, statusRow)

	local dismissProps: { [string]: any } = {
		Name = "DismissButton",
		LayoutOrder = 5,
		Size = UDim2.new(0, 140, 0, math.max(36, dismissTextSize + 23)),
		BackgroundColor3 = PALETTE.Obsidian,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = string.upper(config.DismissText or DEFAULTS.DismissText),
		TextSize = dismissTextSize,
		TextColor3 = PALETTE.HotPink,
		Visible = false,
		ZIndex = 26,
	}
	applyLoaderFont(dismissProps, config.Font, Enum.Font.Code)
	local dismissButton = createInstance("TextButton", dismissProps, infoConsole)
	createInstance("UIStroke", {
		Color = PALETTE.HotPink,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, dismissButton)

	return {
		centerColumn = centerColumn,
		logoFrame = logoFrame,
		logoScale = logoScale,
		logoRevealClip = logoRevealClip,
		chromaticCyan = chromaticCyan,
		chromaticMagenta = chromaticMagenta,
		logoImage = logoImage,
		completionFlash = completionFlash,
		infoConsole = infoConsole,
		titleLabel = titleLabel,
		equalizerBars = equalizerBars,
		percentLabel = percentLabel,
		progressFill = progressFill,
		highlightSweep = highlightSweep,
		statusLabel = statusLabel,
		dismissButton = dismissButton,
	}
end

local function buildAtmosphere(root: Instance)
	local scanlineHost = createInstance("Frame", {
		Name = "ScanlineOverlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 40,
	}, root)

	-- Scroll a single container holding SCANLINE_COUNT + 1 lines so frame ticks write 1 Position instead of 17.
	local scanlineStep = 1 / SCANLINE_COUNT
	local scanlineScroller = createInstance("Frame", {
		Name = "ScanlineScroller",
		Size = UDim2.fromScale(1, 1 + scanlineStep),
		Position = UDim2.fromScale(0, -scanlineStep),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 40,
	}, scanlineHost)

	for i = 1, SCANLINE_COUNT + 1 do
		createInstance("Frame", {
			Name = "Scanline_" .. tostring(i),
			Position = UDim2.fromScale(0, (i - 1) / (SCANLINE_COUNT + 1)),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = PALETTE.VoidBlack,
			BackgroundTransparency = 0.82,
			BorderSizePixel = 0,
			ZIndex = 40,
		}, scanlineScroller)
	end

	local grainDots = {}
	for i = 1, GRAIN_COUNT do
		local dot = createInstance("Frame", {
			Name = "VhsGrain_" .. tostring(i),
			Position = UDim2.fromScale(((i * 37) % 97) / 100, ((i * 53) % 93) / 100),
			Size = UDim2.fromOffset(2 + (i % 4), 1),
			BackgroundColor3 = if i % 4 == 0
				then PALETTE.ElectricCyan
				elseif i % 3 == 0 then PALETTE.HotPink
				else PALETTE.VintageCream,
			BackgroundTransparency = 0.84,
			BorderSizePixel = 0,
			ZIndex = 42,
		}, root)
		table.insert(grainDots, dot)
	end

	local glitchBandPrimary = createInstance("Frame", {
		Name = "TrackingGlitchA",
		Position = UDim2.fromScale(0, 0.36),
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = PALETTE.ElectricCyan,
		BackgroundTransparency = 0.24,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 46,
	}, root)

	local glitchBandSecondary = createInstance("Frame", {
		Name = "TrackingGlitchB",
		Position = UDim2.fromScale(0, 0.58),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = PALETTE.HotPink,
		BackgroundTransparency = 0.22,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 46,
	}, root)

	local glitchHeadSwitch = createInstance("Frame", {
		Name = "TrackingHeadSwitch",
		Position = UDim2.fromScale(0, 0.93),
		Size = UDim2.new(1, 0, 0, 4),
		BackgroundColor3 = PALETTE.VintageCream,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 46,
	}, root)

	local powerBeam = createInstance("Frame", {
		Name = "PowerBeam",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Size = UDim2.new(0, 0, 0, 2),
		BackgroundColor3 = PALETTE.ElectricCyan,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		ZIndex = 66,
	}, root)

	local blackoutVeil = createInstance("Frame", {
		Name = "EntranceBlackout",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = PALETTE.Obsidian,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		ZIndex = 65,
	}, root)

	return {
		scanlineScroller = scanlineScroller,
		scanlineStep = scanlineStep,
		grainDots = grainDots,
		glitchBandPrimary = glitchBandPrimary,
		glitchBandSecondary = glitchBandSecondary,
		glitchHeadSwitch = glitchHeadSwitch,
		powerBeam = powerBeam,
		blackoutVeil = blackoutVeil,
	}
end

type ActiveLoaderTween = {
	tween: Tween,
	connection: RBXScriptConnection,
}

function Loader.new(library: any, config: Types.LoaderConfig?): Types.LoaderHandle
	local loaderConfig: Types.LoaderConfig = (config or {}) :: Types.LoaderConfig
	local statusPool: { string } = if loaderConfig.StatusMessages ~= nil and #loaderConfig.StatusMessages > 0
		then loaderConfig.StatusMessages
		else DEFAULTS.StatusMessages

	local screenGui = createInstance("ScreenGui", {
		Name = Services.HttpService:GenerateGUID(false),
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 1000,
	}) :: ScreenGui

	if loaderConfig.Parent ~= nil then
		screenGui.Parent = loaderConfig.Parent
	else
		Services.mountScreenGui(screenGui)
	end

	-- Keep LoaderRoot as a native Frame during loading so Roblox renders all typography at native DPI without CanvasGroup blur.
	local root = createInstance("Frame", {
		Name = "LoaderRoot",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = PALETTE.Obsidian,
		BorderSizePixel = 0,
	}, screenGui) :: Frame
	local rootScale = createInstance("UIScale", {
		Name = "LoaderRootScale",
		Scale = 1,
	}, root)

	local skyRefs = buildBackdropAndSunset(root)
	local cityRefs = buildSkyline(root)
	local stageRefs = buildCenterStage(root, loaderConfig)
	local vhsRefs = buildAtmosphere(root)

	local hasCustomInitialStatus = type(loaderConfig.InitialStatus) == "string" and loaderConfig.InitialStatus ~= ""
	local statusPrefix = if loaderConfig.StatusPrefix ~= nil then loaderConfig.StatusPrefix else DEFAULTS.StatusPrefix
	local showCursor = loaderConfig.ShowCursor ~= false

	local state = {
		isDestroyed = false,
		isCompleted = false,
		isCompleting = false,
		isFailed = false,
		failError = nil :: string?,
		elapsed = 0,
		completeHoldElapsed = 0,
		minDuration = if loaderConfig.MinDuration ~= nil then math.max(0, loaderConfig.MinDuration) else DEFAULTS.MinDuration,
		holdCompleteDuration = if loaderConfig.HoldCompleteDuration ~= nil then math.max(0, loaderConfig.HoldCompleteDuration) else DEFAULTS.HoldCompleteDuration,
		exitDuration = if loaderConfig.ExitDuration ~= nil then math.max(0, loaderConfig.ExitDuration) else DEFAULTS.ExitDuration,
		autoRevealWindow = loaderConfig.AutoRevealWindow ~= false,
		pendingTasks = 0,
		isWorkComplete = false,
		hasManualProgress = false,
		manualTarget = 0,
		displayedProgress = 0,
		hasCustomStatus = hasCustomInitialStatus,
		currentStatusText = string.upper(if hasCustomInitialStatus then (loaderConfig.InitialStatus :: string) else statusPool[1]),
		lastStatusIndex = 1,
		lastRenderedStatus = "",
		lastRenderedPercent = -1,
		grainAccumulator = 0,
		nextGlitchAt = 0.65,
		glitchRemaining = 0,
		glitchDirection = 1,
		rngSeed = 1989,
		activeTweens = {} :: { [Instance]: ActiveLoaderTween },
		connections = {} :: { RBXScriptConnection },
		waiters = {} :: { thread },
		entranceBeat = 0,
		logoEntranceRevealed = false,
	}

	local handle: Types.LoaderHandle

	local function resumeWaiters()
		if #state.waiters == 0 then
			return
		end
		local snapshot = table.clone(state.waiters)
		table.clear(state.waiters)
		local succeeded = not state.isFailed
		for _, waiter in snapshot do
			if coroutine.status(waiter) == "suspended" then
				task.spawn(waiter, succeeded, state.failError)
			end
		end
	end

	local function cleanupInstancesAndConnections()
		if state.isDestroyed then
			return
		end
		state.isDestroyed = true

		for _, connection in state.connections do
			if connection.Connected then
				connection:Disconnect()
			end
		end
		table.clear(state.connections)

		for instance, activeEntry in state.activeTweens do
			state.activeTweens[instance] = nil
			if activeEntry.connection.Connected then
				activeEntry.connection:Disconnect()
			end
			pcall(activeEntry.tween.Cancel, activeEntry.tween)
		end

		if Registry.activeLoader == handle then
			Registry.activeLoader = nil
		end

		if screenGui.Parent ~= nil or not (screenGui :: any).Destroyed then
			pcall(screenGui.Destroy, screenGui)
		end
	end

	local function playLoaderTween(instance: Instance, durationSeconds: number, properties: { [string]: any }, onComplete: (() -> ())?)
		if state.isDestroyed then
			return
		end
		local existingEntry = state.activeTweens[instance]
		if existingEntry then
			state.activeTweens[instance] = nil
			if existingEntry.connection.Connected then
				existingEntry.connection:Disconnect()
			end
			pcall(existingEntry.tween.Cancel, existingEntry.tween)
		end
		if durationSeconds <= 0 then
			local target = instance :: any
			for prop, val in properties do
				target[prop] = val
			end
			if onComplete then
				onComplete()
			end
			return
		end
		local info = TweenInfo.new(durationSeconds, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		local tween = Services.TweenService:Create(instance, info, properties)
		local connection: RBXScriptConnection
		connection = tween.Completed:Connect(function(playbackState: Enum.PlaybackState?)
			if connection and connection.Connected then
				connection:Disconnect()
			end
			local tracked = state.activeTweens[instance]
			if tracked and tracked.tween == tween then
				state.activeTweens[instance] = nil
			end
			if state.isDestroyed or playbackState == Enum.PlaybackState.Cancelled then
				return
			end
			if onComplete then
				onComplete()
			end
		end)
		state.activeTweens[instance] = {
			tween = tween,
			connection = connection,
		}
		tween:Play()
	end

	local function finalizeAndClose()
		if state.isDestroyed or state.isCompleted then
			return
		end
		state.isCompleted = true
		handle.IsCompleted = true
		handle.IsActive = false
		cleanupInstancesAndConnections()
		resumeWaiters()
		if loaderConfig.OnComplete then
			pcall(loaderConfig.OnComplete)
		end
	end

	local function beginExitSequence()
		if state.isDestroyed or state.isCompleted then
			return
		end
		if state.autoRevealWindow and library and library.ActiveWindow and library.ActiveWindow.IsOpen ~= true then
			pcall(library.ActiveWindow.SetVisible, library.ActiveWindow, true)
		end
		if state.exitDuration <= 0 then
			finalizeAndClose()
			return
		end
		local exitFadeGroup = createInstance("CanvasGroup", {
			Name = "ExitFadeGroup",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			GroupTransparency = 0,
		}, screenGui) :: CanvasGroup
		root.Parent = exitFadeGroup
		playLoaderTween(rootScale, state.exitDuration, { Scale = 0.97 })
		playLoaderTween(exitFadeGroup, state.exitDuration, { GroupTransparency = 1 }, finalizeAndClose)
	end

	local function beginCompletionSequence()
		if state.isDestroyed or state.isCompleting or state.isFailed then
			return
		end
		state.isCompleting = true
		state.displayedProgress = 1
		state.completeHoldElapsed = 0
		state.entranceBeat = 3

		vhsRefs.blackoutVeil.BackgroundTransparency = 1
		vhsRefs.powerBeam.Visible = false
		stageRefs.logoRevealClip.Size = UDim2.fromScale(1, 1)
		stageRefs.infoConsole.Visible = true
		stageRefs.infoConsole.Position = UDim2.fromOffset(0, 0)

		stageRefs.progressFill.Size = UDim2.fromScale(1, 1)
		stageRefs.percentLabel.Text = "100%"
		stageRefs.titleLabel.Text = string.upper(loaderConfig.CompleteTitle or DEFAULTS.CompleteTitle)
		stageRefs.titleLabel.TextColor3 = PALETTE.ElectricCyan
		stageRefs.statusLabel.Text = statusPrefix .. string.upper(loaderConfig.CompleteStatus or DEFAULTS.CompleteStatus)
		stageRefs.statusLabel.TextColor3 = PALETTE.ElectricCyan

		stageRefs.logoScale.Scale = 1.04
		playLoaderTween(stageRefs.logoScale, 0.28, { Scale = 1 })

		stageRefs.chromaticCyan.Position = UDim2.new(0.5, -6, 0.5, 0)
		stageRefs.chromaticMagenta.Position = UDim2.new(0.5, 6, 0.5, 0)
		stageRefs.chromaticCyan.ImageTransparency = 0.25
		stageRefs.chromaticMagenta.ImageTransparency = 0.25

		stageRefs.completionFlash.Size = UDim2.new(0, 0, 0, 2)
		stageRefs.completionFlash.BackgroundTransparency = 0.1
		playLoaderTween(stageRefs.completionFlash, 0.24, {
			Size = UDim2.new(1, 0, 0, 2),
			BackgroundTransparency = 1,
		})
		playLoaderTween(stageRefs.chromaticCyan, 0.26, {
			Position = UDim2.fromScale(0.5, 0.5),
			ImageTransparency = 1,
		})
		playLoaderTween(stageRefs.chromaticMagenta, 0.26, {
			Position = UDim2.fromScale(0.5, 0.5),
			ImageTransparency = 1,
		})

		if state.holdCompleteDuration <= 0 then
			beginExitSequence()
		end
	end

	local function tryAdvanceToCompletion()
		if state.isDestroyed or state.isCompleting or state.isFailed then
			return
		end
		if state.isWorkComplete and state.elapsed >= state.minDuration then
			beginCompletionSequence()
		end
	end

	local function updateAtmosphericEffects(deltaTime: number)
		local elapsed = state.elapsed

		-- 3-beat staggered entrance choreography: CRT power beam -> wordmark scale/RGB lock-in -> console slide-up.
		if state.entranceBeat == 0 then
			state.entranceBeat = 1
			playLoaderTween(vhsRefs.powerBeam, 0.14, {
				Size = UDim2.new(1, 0, 0, 2),
				BackgroundTransparency = 1,
			})
			playLoaderTween(vhsRefs.blackoutVeil, 0.34, { BackgroundTransparency = 1 })
		elseif state.entranceBeat == 1 and elapsed >= 0.08 then
			state.entranceBeat = 2
			state.logoEntranceRevealed = true
			vhsRefs.powerBeam.Visible = false
			playLoaderTween(stageRefs.logoRevealClip, 0.40, { Size = UDim2.fromScale(1, 1) })
			playLoaderTween(stageRefs.logoScale, 0.42, { Scale = 1 })
			stageRefs.chromaticCyan.Position = UDim2.new(0.5, -10, 0.5, 0)
			stageRefs.chromaticMagenta.Position = UDim2.new(0.5, 10, 0.5, 0)
			stageRefs.chromaticCyan.ImageTransparency = 0.32
			stageRefs.chromaticMagenta.ImageTransparency = 0.32
			playLoaderTween(stageRefs.chromaticCyan, 0.42, {
				Position = UDim2.fromScale(0.5, 0.5),
				ImageTransparency = 1,
			})
			playLoaderTween(stageRefs.chromaticMagenta, 0.42, {
				Position = UDim2.fromScale(0.5, 0.5),
				ImageTransparency = 1,
			})
		elseif state.entranceBeat == 2 and elapsed >= 0.22 then
			state.entranceBeat = 3
			stageRefs.infoConsole.Visible = true
			playLoaderTween(stageRefs.infoConsole, 0.32, {
				Position = UDim2.fromOffset(0, 0),
			})
		end

		-- Calm subordinate sunset drift and smooth GPU UIGradient offset so foreground wordmark stays the focal anchor.
		local sunPulse = math.sin(elapsed * 0.9)
		skyRefs.sunsetContainer.Position = UDim2.new(0.5, 0, 0.42, math.round(sunPulse * 2))
		skyRefs.sunDisc.BackgroundTransparency = 0.04 + (sunPulse + 1) * 0.025
		skyRefs.sunGradient.Offset = Vector2.new(0, math.sin(elapsed * 0.65) * 0.02)

		-- Subtle parallax drift across skyline silhouette.
		local parallaxX = math.sin(elapsed * 0.38) * 4
		cityRefs.skylineLayer.Position = UDim2.fromOffset(math.round(parallaxX), 0)

		-- Subtle specular ripple beneath SunDisc aligned above GroundBase.
		for index, shimmer in skyRefs.waterReflections do
			local spec = WATER_SHIMMER_SPECS[index]
			local ripple = math.sin(elapsed * 1.4 - index * 0.65)
			shimmer.Position = UDim2.new(0.5, math.round(ripple * (1 + index * 0.35)), spec.y, 0)
			shimmer.BackgroundTransparency = spec.alpha + (ripple + 1) * 0.08
		end

		-- Scroll single ScanlineScroller container instead of mutating each scanline frame per tick.
		local scanScrollOffset = ((elapsed * 0.14) % vhsRefs.scanlineStep) - vhsRefs.scanlineStep
		vhsRefs.scanlineScroller.Position = UDim2.fromScale(0, scanScrollOffset)

		-- Throttled ~12Hz VHS grain speckle jitter.
		state.grainAccumulator += deltaTime
		if state.grainAccumulator >= 0.083 then
			state.grainAccumulator = 0
			for index, dot in vhsRefs.grainDots do
				state.rngSeed = (state.rngSeed * 1103515245 + 12345) % 2147483648
				local posX = (state.rngSeed % 98) / 100
				state.rngSeed = (state.rngSeed * 1103515245 + 12345) % 2147483648
				local posY = (state.rngSeed % 98) / 100
				dot.Position = UDim2.fromScale(posX, posY)
				dot.BackgroundTransparency = if index % 3 == 0 then 0.82 else 0.90
			end
		end

		-- 2-phase physical VHS tracking distortion: tape-slip displacement + scan tear + alpha RGB split.
		if elapsed >= state.nextGlitchAt and state.glitchRemaining <= 0 then
			state.glitchRemaining = 0.14
			state.rngSeed = (state.rngSeed * 1103515245 + 12345) % 2147483648
			state.glitchDirection = if state.rngSeed % 2 == 0 then 1 else -1
			state.nextGlitchAt = elapsed + 1.15 + (state.rngSeed % 70) / 100
			vhsRefs.glitchBandPrimary.Position = UDim2.fromScale(0, 0.22 + ((state.rngSeed % 56) / 100))
			vhsRefs.glitchBandSecondary.Position = UDim2.fromScale(0, 0.28 + (((state.rngSeed // 7) % 52) / 100))
			vhsRefs.glitchHeadSwitch.Position = UDim2.fromScale(0, 0.91 + ((state.rngSeed % 6) / 100))
			vhsRefs.glitchBandPrimary.Visible = true
			vhsRefs.glitchBandSecondary.Visible = true
			vhsRefs.glitchHeadSwitch.Visible = true
		end

		if state.glitchRemaining > 0 then
			state.glitchRemaining -= deltaTime
			if state.glitchRemaining > 0 then
				local isPrimaryPhase = state.glitchRemaining > 0.07
				local slipSign = if isPrimaryPhase then state.glitchDirection else -state.glitchDirection
				local slipPx = if isPrimaryPhase then 6 else 4
				vhsRefs.glitchBandSecondary.Position = UDim2.fromScale(
					0,
					if isPrimaryPhase then 0.44 else 0.64
				)
				skyRefs.sunsetContainer.Position = UDim2.new(0.5, -slipSign * 3, 0.42, math.round(sunPulse * 2))
				skyRefs.waterColumn.Position = UDim2.new(0.5, -slipSign * 3, 0.68, 0)
				if state.logoEntranceRevealed and not state.isCompleting then
					stageRefs.centerColumn.Position = UDim2.new(0.5, slipSign * slipPx, 0.49, 0)
					stageRefs.chromaticCyan.Position = UDim2.new(0.5, -slipSign * 7, 0.5, 0)
					stageRefs.chromaticMagenta.Position = UDim2.new(0.5, slipSign * 7, 0.5, 0)
					stageRefs.chromaticCyan.ImageTransparency = 0.22
					stageRefs.chromaticMagenta.ImageTransparency = 0.22
				end
			else
				vhsRefs.glitchBandPrimary.Visible = false
				vhsRefs.glitchBandSecondary.Visible = false
				vhsRefs.glitchHeadSwitch.Visible = false
				skyRefs.waterColumn.Position = UDim2.fromScale(0.5, 0.68)
				if state.logoEntranceRevealed and not state.isCompleting then
					stageRefs.centerColumn.Position = UDim2.fromScale(0.5, 0.49)
					stageRefs.chromaticCyan.Position = UDim2.fromScale(0.5, 0.5)
					stageRefs.chromaticMagenta.Position = UDim2.fromScale(0.5, 0.5)
					stageRefs.chromaticCyan.ImageTransparency = 1
					stageRefs.chromaticMagenta.ImageTransparency = 1
				end
			end
		end

		-- Equalizer bars & breathe-and-sweep eased highlight cadence.
		for index, bar in stageRefs.equalizerBars do
			local level = 0.25 + 0.75 * math.abs(math.sin(elapsed * 5.8 - index * 0.75))
			bar.Size = UDim2.fromOffset(3, math.round(4 + level * 10))
		end
		local sweepCycle = elapsed % 1.75
		if sweepCycle <= 0.65 then
			local norm = sweepCycle / 0.65
			local eased = norm * norm * (3 - 2 * norm)
			stageRefs.highlightSweep.Position = UDim2.fromScale(-0.2 + eased * 1.4, 0)
		else
			stageRefs.highlightSweep.Position = UDim2.fromScale(-0.25, 0)
		end
	end

	local function onRenderStep(rawDelta: number)
		if state.isDestroyed or state.isCompleted or state.isFailed then
			return
		end
		local deltaTime = math.clamp(rawDelta, 0, 0.1)
		state.elapsed += deltaTime

		updateAtmosphericEffects(deltaTime)

		if state.isCompleting then
			state.completeHoldElapsed += deltaTime
			if state.completeHoldElapsed >= state.holdCompleteDuration then
				-- Guard against multiple calls while fade tween is running.
				state.holdCompleteDuration = math.huge
				beginExitSequence()
			end
			return
		end

		-- Cycle default status messages only when the developer hasn't provided an explicit status.
		if not state.hasCustomStatus and #statusPool > 1 then
			local statusIndex = math.min(#statusPool, 1 + math.floor(state.elapsed / 0.9))
			if statusIndex ~= state.lastStatusIndex then
				state.lastStatusIndex = statusIndex
				state.currentStatusText = string.upper(statusPool[statusIndex])
			end
		end

		local blinkCursor = if showCursor and math.floor(state.elapsed * 2.4) % 2 == 0 then "_" else ""
		local nextRenderedStatus = statusPrefix .. state.currentStatusText .. blinkCursor
		if nextRenderedStatus ~= state.lastRenderedStatus then
			state.lastRenderedStatus = nextRenderedStatus
			stageRefs.statusLabel.Text = nextRenderedStatus
		end

		-- Never allow displayed progress past 96% until all attached worker threads finish.
		local targetProgress: number
		if state.isWorkComplete then
			targetProgress = 1
		elseif state.hasManualProgress then
			targetProgress = math.min(0.96, state.manualTarget)
		else
			targetProgress = 0.92 * (1 - math.exp(-state.elapsed * 0.55))
		end

		local lerpFactor = math.min(1, deltaTime * 8)
		state.displayedProgress += (targetProgress - state.displayedProgress) * lerpFactor
		if not state.isWorkComplete then
			state.displayedProgress = math.min(0.96, state.displayedProgress)
		end

		local clampedDisplay = math.clamp(state.displayedProgress, 0, 1)
		local displayPercent = math.floor(clampedDisplay * 100 + 0.5)
		if not state.isWorkComplete and displayPercent > 96 then
			displayPercent = 96
		end

		stageRefs.progressFill.Size = UDim2.fromScale(clampedDisplay, 1)
		if displayPercent ~= state.lastRenderedPercent then
			state.lastRenderedPercent = displayPercent
			stageRefs.percentLabel.Text = string.format("%02d%%", displayPercent)
		end

		tryAdvanceToCompletion()
	end

	handle = {
		ScreenGui = screenGui,
		IsActive = true,
		IsCompleted = false,
		IsFailed = false,
		SetTitle = function(_, title: string)
			if state.isDestroyed or state.isCompleting or state.isFailed then
				return
			end
			if type(title) == "string" and title ~= "" then
				stageRefs.titleLabel.Text = string.upper(title)
			end
		end,
		SetProgress = function(_, progress: number, status: string?)
			if state.isDestroyed or state.isCompleting or state.isFailed then
				return
			end
			state.hasManualProgress = true
			state.manualTarget = math.clamp(progress, 0, 1)
			if status ~= nil and status ~= "" then
				state.hasCustomStatus = true
				state.currentStatusText = string.upper(status)
				local rendered = statusPrefix .. state.currentStatusText
				state.lastRenderedStatus = rendered
				stageRefs.statusLabel.Text = rendered
			end
		end,
		SetStatus = function(_, message: string)
			if state.isDestroyed or state.isCompleting or state.isFailed then
				return
			end
			if type(message) == "string" and message ~= "" then
				state.hasCustomStatus = true
				state.currentStatusText = string.upper(message)
				local rendered = statusPrefix .. state.currentStatusText
				state.lastRenderedStatus = rendered
				stageRefs.statusLabel.Text = rendered
			end
		end,
		Step = function(self: Types.LoaderHandle, progress: number, status: string)
			self:SetProgress(progress, status)
		end,
		AttachTask = function(_, taskFn: (loader: Types.LoaderHandle) -> ())
			if state.isDestroyed or state.isCompleting or state.isCompleted or state.isFailed or type(taskFn) ~= "function" then
				return
			end
			state.isWorkComplete = false
			state.pendingTasks += 1

			task.spawn(function()
				local ok, err = pcall(function()
					taskFn(handle)
				end)
				if state.isDestroyed or state.isFailed then
					return
				end
				if not ok then
					handle:Fail(tostring(err))
					return
				end
				state.pendingTasks = math.max(0, state.pendingTasks - 1)
				if state.pendingTasks == 0 then
					state.isWorkComplete = true
					tryAdvanceToCompletion()
				end
			end)
		end,
		Finish = function(_)
			if state.isDestroyed or state.isCompleting or state.isFailed then
				return
			end
			if state.pendingTasks == 0 then
				state.isWorkComplete = true
				tryAdvanceToCompletion()
			end
		end,
		Fail = function(_, errorMessage: string)
			if state.isDestroyed or state.isCompleted or state.isFailed then
				return
			end
			state.isFailed = true
			state.failError = errorMessage
			state.logoEntranceRevealed = true
			handle.IsFailed = true
			handle.IsActive = false

			vhsRefs.blackoutVeil.BackgroundTransparency = 1
			vhsRefs.powerBeam.Visible = false
			stageRefs.logoRevealClip.Size = UDim2.fromScale(1, 1)
			stageRefs.logoScale.Scale = 1
			stageRefs.infoConsole.Visible = true
			stageRefs.infoConsole.Position = UDim2.fromOffset(0, 0)
			stageRefs.titleLabel.Text = string.upper(loaderConfig.FaultTitle or DEFAULTS.FaultTitle)
			stageRefs.titleLabel.TextColor3 = PALETTE.HotPink
			stageRefs.statusLabel.Text = statusPrefix .. "ERROR: " .. string.upper(errorMessage)
			stageRefs.statusLabel.TextColor3 = PALETTE.HotPink
			stageRefs.dismissButton.Visible = true

			resumeWaiters()
			if loaderConfig.OnError then
				pcall(loaderConfig.OnError, errorMessage)
			end
		end,
		Wait = function(_)
			if state.isCompleted or state.isDestroyed or state.isFailed then
				return not state.isFailed, state.failError
			end
			local current = coroutine.running()
			table.insert(state.waiters, current)
			return coroutine.yield()
		end,
		Destroy = function(_)
			if state.isDestroyed then
				return
			end
			handle.IsActive = false
			cleanupInstancesAndConnections()
			resumeWaiters()
		end,
	}

	table.insert(
		state.connections,
		stageRefs.dismissButton.MouseButton1Click:Connect(function()
			handle:Destroy()
		end)
	)
	table.insert(
		state.connections,
		Services.UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
			if gameProcessed or not state.isFailed or state.isDestroyed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Escape then
				handle:Destroy()
			end
		end)
	)
	table.insert(state.connections, Services.RunService.RenderStepped:Connect(onRenderStep))

	-- Resolve the supplied DEVOID brand wordmark asynchronously via SUNC getcustomasset.
	local logoSource = if type(loaderConfig.Logo) == "string" and loaderConfig.Logo ~= "" then loaderConfig.Logo else BuiltinBrand.LogoName
	Icons.resolveAsync(logoSource, function(assetId: string)
		if state.isDestroyed then
			return
		end
		stageRefs.logoImage.Image = assetId
		stageRefs.chromaticCyan.Image = assetId
		stageRefs.chromaticMagenta.Image = assetId
	end, stageRefs.logoImage)

	if loaderConfig.Task ~= nil then
		handle:AttachTask(loaderConfig.Task)
	end

	return handle
end

return Loader
