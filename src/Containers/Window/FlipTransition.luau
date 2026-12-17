--!strict

local Registry = require("../../Core/Registry")
local Theme = require("../../Core/Theme")
local Overlay = require("../../Core/Overlay")
local Common = require("../../Components/Common")

local FlipTransition = {}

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

local function offsetUDim2(base: UDim2, offsetX: number, offsetY: number): UDim2
	return UDim2.new(base.X.Scale, base.X.Offset + offsetX, base.Y.Scale, base.Y.Offset + offsetY)
end

function FlipTransition.new(
	screenGui: ScreenGui,
	mainFrame: Frame,
	sidebarWidth: number,
	initialOpen: boolean,
	enabled: boolean,
	getSizeAndScale: () -> (Vector2, number)
)
	local initialWindowSize = getSizeAndScale()
	local showcaseCard = Theme.create("Frame", {
		Name = "ShowcaseFlipCard",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(initialWindowSize.X, initialWindowSize.Y),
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

	local backFace = Theme.create("Frame", {
		Name = "BackFace",
		Size = UDim2.fromScale(1, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 2,
		Parent = showcaseCard,
	}, {
		BackgroundColor3 = "BgSidebar",
	}) :: Frame

	local frontShell = Theme.create("Frame", {
		Name = "FrontShell",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = Registry.zLayers.Modal + 2,
		Parent = showcaseCard,
	}) :: Frame

	-- Proportional X scales allow the front layout to foreshorten with the flip without left-edge clipping.
	local initialSidebarRatio = math.clamp(sidebarWidth / math.max(1, initialWindowSize.X), 0.05, 0.45)
	local shellSidebar = Theme.create("Frame", {
		Size = UDim2.fromScale(initialSidebarRatio, 1),
		BorderSizePixel = 0,
		ZIndex = Registry.zLayers.Modal + 2,
		Parent = frontShell,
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
		Parent = frontShell,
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

	local flipState = {
		enabled = enabled,
		progress = if initialOpen then 1 else 0,
		startProgress = if initialOpen then 1 else 0,
		targetProgress = if initialOpen then 1 else 0,
		lastSidebarRatio = initialSidebarRatio,
	}

	local function applyFlipProgress(rawProgress: number)
		local progress = math.clamp(rawProgress, 0, 1)
		local windowSize, activeScale = getSizeAndScale()
		local windowCenter = calculateWindowCenter(mainFrame, windowSize, activeScale)
		local renderedWidth = windowSize.X * activeScale
		local renderedHeight = windowSize.Y * activeScale

		if progress <= SHOWCASE_GROW_SPLIT then
			local normalizedStep = progress / SHOWCASE_GROW_SPLIT
			local eased = evaluateSmootherstep(normalizedStep)
			local scaleFactor = SHOWCASE_MIN_SCALE + ((1 - SHOWCASE_MIN_SCALE) * eased)
			local cardWidth = math.max(12, math.round(renderedWidth * scaleFactor))
			local cardHeight = math.max(12, math.round(renderedHeight * scaleFactor))
			local verticalOffset = math.round(16 * (1 - eased))
			local edgeAlpha = if normalizedStep < 0.35 then (1 - (normalizedStep / 0.35)) else 0

			showcaseCard.Size = UDim2.fromOffset(cardWidth, cardHeight)
			showcaseCard.Position = offsetUDim2(windowCenter, 0, verticalOffset)
			frontShell.Visible = false
			backFace.Visible = true
			showcaseCard.BackgroundTransparency = edgeAlpha
			backFace.BackgroundTransparency = edgeAlpha
			cardStroke.Transparency = edgeAlpha
			accentTop.BackgroundTransparency = edgeAlpha
			glareOverlay.BackgroundTransparency = edgeAlpha
			glareGradient.Offset = Vector2.new(-0.9 + (0.6 * eased), 0)
			spineHighlight.BackgroundTransparency = 1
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

		showcaseCard.Size = UDim2.fromOffset(cardWidth, cardHeight)
		showcaseCard.Position = windowCenter
		cardStroke.Transparency = 0
		accentTop.BackgroundTransparency = 0
		glareOverlay.BackgroundTransparency = 0
		glareGradient.Offset = Vector2.new(-0.3 + (1.2 * eased), 0)
		spineHighlight.BackgroundTransparency = 1 - (math.pow(sinTheta, 8) * 0.34)

		if cosTheta >= 0 then
			backFace.Visible = false
			frontShell.Visible = true
			showcaseCard.BackgroundTransparency = Theme.CurrentSurface.WindowTransparency
			local sidebarRatio = math.clamp(sidebarWidth / math.max(1, windowSize.X), 0.05, 0.45)
			if sidebarRatio ~= flipState.lastSidebarRatio then
				flipState.lastSidebarRatio = sidebarRatio
				shellSidebar.Size = UDim2.fromScale(sidebarRatio, 1)
				shellContent.Position = UDim2.fromScale(sidebarRatio, 0)
				shellContent.Size = UDim2.fromScale(1 - sidebarRatio, 1)
			end
		else
			frontShell.Visible = false
			backFace.Visible = true
			showcaseCard.BackgroundTransparency = 0
			backFace.BackgroundTransparency = 0
		end
	end

	-- Linear driver updates one continuous [0, 1] curve so mid-flip reversals remain continuous without dual-tween hitches.
	Registry.trackSignal(animDrive:GetPropertyChangedSignal("Value"):Connect(function()
		if Registry.activeTweens[animDrive] ~= nil and showcaseCard.Visible and not Registry.isUnloaded then
			local driverValue = math.clamp(animDrive.Value, 0, 1)
			local interpolated = flipState.startProgress + ((flipState.targetProgress - flipState.startProgress) * driverValue)
			flipState.progress = interpolated
			applyFlipProgress(interpolated)
		end
	end))

	local function tweenFlip(
		targetProgress: number,
		fullDuration: number,
		activeNonce: number,
		isStillValid: (nonce: number) -> boolean,
		onDone: () -> ()
	)
		Registry.cancelTween(animDrive)
		local delta = math.abs(targetProgress - flipState.progress)
		if delta <= 0.001 then
			flipState.progress = targetProgress
			applyFlipProgress(targetProgress)
			if isStillValid(activeNonce) and not Registry.isUnloaded then
				onDone()
			end
			return
		end

		flipState.startProgress = flipState.progress
		flipState.targetProgress = targetProgress
		animDrive.Value = 0

		local scaledDuration = math.max(0.10, fullDuration * delta)
		Overlay.tween(animDrive, scaledDuration, { Value = 1 }, function()
			if isStillValid(activeNonce) and not Registry.isUnloaded then
				flipState.progress = targetProgress
				applyFlipProgress(targetProgress)
				onDone()
			end
		end, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut)
	end

	local controller = {}

	function controller.isEnabled(): boolean
		return flipState.enabled
	end

	function controller.setEnabled(nextEnabled: boolean)
		flipState.enabled = nextEnabled == true
	end

	function controller.cancel()
		Registry.cancelTween(animDrive)
	end

	function controller.hideImmediate(progressValue: number)
		flipState.progress = progressValue
		showcaseCard.Visible = false
	end

	function controller.playOpen(activeNonce: number, isStillValid: (nonce: number) -> boolean, onDone: () -> ())
		if not showcaseCard.Visible then
			flipState.progress = 0
		end
		applyFlipProgress(flipState.progress)
		showcaseCard.Visible = true
		tweenFlip(1, SHOWCASE_OPEN_DURATION, activeNonce, isStillValid, function()
			showcaseCard.Visible = false
			onDone()
		end)
	end

	function controller.playClose(
		activeNonce: number,
		isStillValid: (nonce: number) -> boolean,
		wasMainVisible: boolean,
		onDone: () -> ()
	)
		if wasMainVisible then
			flipState.progress = 1
		end
		applyFlipProgress(flipState.progress)
		showcaseCard.Visible = true
		tweenFlip(0, SHOWCASE_CLOSE_DURATION, activeNonce, isStillValid, function()
			showcaseCard.Visible = false
			onDone()
		end)
	end

	return controller
end

return FlipTransition
