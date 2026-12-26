--!strict

local Types = require("../Types")
local Registry = require("./Registry")

local Theme = {}

local COLOR_BLACK = Color3.new(0, 0, 0)
local COLOR_LIGHT_CONTRAST = Color3.fromRGB(248, 249, 252)

local DERIVED_TOKENS: { [string]: string } = {
	AccentPrimary = "AccentDark",
	BgCanvas = "BorderOuter",
}

local function colorsEqual(left: Color3, right: Color3): boolean
	return left.R == right.R and left.G == right.G and left.B == right.B
end

local function makeSingleFontPack(fontFace: Font)
	return {
		Primary = fontFace,
		PrimaryMedium = fontFace,
		PrimaryBold = fontFace,
	}
end

Theme.FontPresets = {
	buildersans = {
		Primary = Font.fromEnum(Enum.Font.BuilderSans),
		PrimaryMedium = Font.fromEnum(Enum.Font.BuilderSansMedium),
		PrimaryBold = Font.fromEnum(Enum.Font.BuilderSansBold),
	},
	sourcesans = {
		Primary = Font.fromEnum(Enum.Font.SourceSans),
		PrimaryMedium = Font.fromEnum(Enum.Font.SourceSansSemibold),
		PrimaryBold = Font.fromEnum(Enum.Font.SourceSansBold),
	},
	gotham = {
		Primary = Font.fromEnum(Enum.Font.Gotham),
		PrimaryMedium = Font.fromEnum(Enum.Font.GothamMedium),
		PrimaryBold = Font.fromEnum(Enum.Font.GothamBold),
	},
	ubuntu = makeSingleFontPack(Font.fromEnum(Enum.Font.Ubuntu)),
	robotomono = makeSingleFontPack(Font.fromEnum(Enum.Font.RobotoMono)),
	code = makeSingleFontPack(Font.fromEnum(Enum.Font.Code)),
	jura = makeSingleFontPack(Font.fromEnum(Enum.Font.Jura)),
	arcade = makeSingleFontPack(Font.fromEnum(Enum.Font.Arcade)),
}

Theme.CurrentFontName = "code"

local DEFAULT_ROLE_SIZES: Types.TextSizeMap = table.freeze({
	Title = 16,
	Header = 14,
	Label = 12,
	Control = 11,
	Meta = 10,
	Micro = 9,
}) :: Types.TextSizeMap

local BASE_SIZE_TO_ROLE: { [number]: string } = {
	[16] = "Title",
	[14] = "Header",
	[12] = "Label",
	[11] = "Control",
	[10] = "Meta",
	[9] = "Micro",
}

Theme.TextScale = 1
Theme.DefaultRoleSizes = DEFAULT_ROLE_SIZES
Theme.RoleSizes = table.clone(DEFAULT_ROLE_SIZES) :: Types.TextSizeMap

Theme.Fonts = {
	Primary = Theme.FontPresets.code.Primary,
	PrimaryMedium = Theme.FontPresets.code.PrimaryMedium,
	PrimaryBold = Theme.FontPresets.code.PrimaryBold,
	Mono = Theme.FontPresets.code.Primary,
}

Theme._fontToRole = {} :: { [Font]: string }

local function rebuildFontLookup()
	table.clear(Theme._fontToRole)
	-- Register Primary last so shared single-weight fonts (like Code) map default text to Primary rather than Mono.
	Theme._fontToRole[Theme.Fonts.Mono] = "Mono"
	Theme._fontToRole[Theme.Fonts.PrimaryBold] = "PrimaryBold"
	Theme._fontToRole[Theme.Fonts.PrimaryMedium] = "PrimaryMedium"
	Theme._fontToRole[Theme.Fonts.Primary] = "Primary"
end

rebuildFontLookup()

Theme.Presets = {
	["default"] = {
		BgCanvas = Color3.fromRGB(14, 14, 14),
		BgSidebar = Color3.fromRGB(17, 17, 17),
		BgSurface = Color3.fromRGB(20, 20, 20),
		BgElevated = Color3.fromRGB(28, 28, 28),
		BgHover = Color3.fromRGB(36, 36, 36),
		BorderSubtle = Color3.fromRGB(38, 38, 38),
		BorderStrong = Color3.fromRGB(50, 50, 50),
		TextPrimary = Color3.fromRGB(255, 255, 255),
		TextSecondary = Color3.fromRGB(205, 205, 205),
		TextMuted = Color3.fromRGB(145, 145, 145),
		TextOnAccent = Color3.fromRGB(255, 255, 255),
		AccentPrimary = Color3.fromRGB(214, 86, 109),
		AccentHover = Color3.fromRGB(232, 110, 132),
		StatusSuccess = Color3.fromRGB(64, 204, 134),
		StatusWarning = Color3.fromRGB(240, 178, 66),
		StatusDanger = Color3.fromRGB(255, 50, 50),
	},
}

Theme.DefaultSurface = {
	WindowTransparency = 0,
	SurfaceTransparency = 0,
	BlurSize = 0,
} :: Types.SurfaceTokens

Theme.CurrentPresetName = "default"
Theme.Current = table.clone(Theme.Presets["default"]) :: Types.ThemeTokens
Theme.CurrentSurface = table.clone(Theme.DefaultSurface) :: Types.SurfaceTokens

local function linearizeChannel(channel: number): number
	if channel <= 0.04045 then
		return channel / 12.92
	end
	return ((channel + 0.055) / 1.055) ^ 2.4
end

local roleSizeMap = DEFAULT_ROLE_SIZES :: { [string]: number }
local currentRoleSizes = Theme.RoleSizes :: { [string]: number }
local fontPackMap = Theme.Fonts :: { [string]: Font }

function Theme.getColor(tokenName: string): Color3
	if tokenName == "AccentDark" then
		return Theme.getDarkerColor(Theme.Current.AccentPrimary)
	elseif tokenName == "BorderOuter" then
		local canvas = Theme.Current.BgCanvas
		if canvas.R < 0.09 and canvas.G < 0.09 and canvas.B < 0.09 then
			return COLOR_BLACK
		end
		return canvas:Lerp(COLOR_BLACK, 0.55)
	end
	local color = (Theme.Current :: { [string]: Color3 })[tokenName]
	if color ~= nil then
		return color
	end
	return Theme.Current.TextPrimary
end

function Theme.getDarkerColor(color: Color3): Color3
	return color:Lerp(COLOR_BLACK, 0.35)
end

function Theme.getContrastingTextColor(color: Color3): Color3
	local luminance = 0.2126 * linearizeChannel(color.R)
		+ 0.7152 * linearizeChannel(color.G)
		+ 0.0722 * linearizeChannel(color.B)
	if luminance > 0.36 then
		return Theme.Current.BgCanvas
	end
	return COLOR_LIGHT_CONTRAST
end

function Theme.getSurfaceValue(tokenName: string): number
	local value = (Theme.CurrentSurface :: { [string]: number })[tokenName]
	if type(value) == "number" then
		return value
	end
	return 0
end

local function addToTokenIndex(
	tokenIndex: { [string]: { [Instance]: { [string]: boolean } } },
	tokenName: string,
	instance: Instance,
	propertyName: string
)
	local bucket = tokenIndex[tokenName]
	if bucket == nil then
		bucket = {}
		tokenIndex[tokenName] = bucket
	end
	local propertySet = bucket[instance]
	if propertySet == nil then
		propertySet = {}
		bucket[instance] = propertySet
	end
	propertySet[propertyName] = true
end

local function removeFromTokenIndex(
	tokenIndex: { [string]: { [Instance]: { [string]: boolean } } },
	tokenName: string,
	instance: Instance,
	propertyName: string
)
	local bucket = tokenIndex[tokenName]
	if bucket == nil then
		return
	end
	local propertySet = bucket[instance]
	if propertySet == nil then
		return
	end
	propertySet[propertyName] = nil
	if next(propertySet) == nil then
		bucket[instance] = nil
		if next(bucket) == nil then
			tokenIndex[tokenName] = nil
		end
	end
end

local function setThemeBinding(instance: Instance, propertyName: string, tokenName: string)
	local existing = Registry.themeBindings[instance]
	if existing == nil then
		existing = {}
		Registry.themeBindings[instance] = existing
	else
		local oldToken = existing[propertyName]
		if oldToken ~= nil and oldToken ~= tokenName then
			removeFromTokenIndex(Registry.themeTokenIndex, oldToken, instance, propertyName)
		end
	end
	existing[propertyName] = tokenName
	addToTokenIndex(Registry.themeTokenIndex, tokenName, instance, propertyName)
end

local function setSurfaceBinding(instance: Instance, propertyName: string, tokenName: string)
	local existing = Registry.surfaceBindings[instance]
	if existing == nil then
		existing = {}
		Registry.surfaceBindings[instance] = existing
	else
		local oldToken = existing[propertyName]
		if oldToken ~= nil and oldToken ~= tokenName then
			removeFromTokenIndex(Registry.surfaceTokenIndex, oldToken, instance, propertyName)
		end
	end
	existing[propertyName] = tokenName
	addToTokenIndex(Registry.surfaceTokenIndex, tokenName, instance, propertyName)
end

function Theme.register(instance: Instance, tokenMap: { [string]: string })
	-- Merge per-property bindings so updating one property never drops sibling token bindings on the same instance.
	local target = instance :: any
	for propertyName, tokenName in tokenMap do
		setThemeBinding(instance, propertyName, tokenName)
		target[propertyName] = Theme.getColor(tokenName)
	end
end

function Theme.bindTokensForTween(instance: Instance, tokenMap: { [string]: string }): { [string]: Color3 }
	local properties: { [string]: Color3 } = {}
	for propertyName, tokenName in tokenMap do
		setThemeBinding(instance, propertyName, tokenName)
		properties[propertyName] = Theme.getColor(tokenName)
	end
	return properties
end

function Theme.unbindProperty(instance: Instance, propertyName: string)
	local existing = Registry.themeBindings[instance]
	if existing == nil then
		return
	end
	local oldToken = existing[propertyName]
	if oldToken ~= nil then
		existing[propertyName] = nil
		removeFromTokenIndex(Registry.themeTokenIndex, oldToken, instance, propertyName)
		if next(existing) == nil then
			Registry.themeBindings[instance] = nil
		end
	end
end

function Theme.registerSurface(instance: Instance, tokenMap: { [string]: string })
	local target = instance :: any
	for propertyName, tokenName in tokenMap do
		setSurfaceBinding(instance, propertyName, tokenName)
		target[propertyName] = Theme.getSurfaceValue(tokenName)
	end
end

function Theme.unbindSurface(instance: Instance)
	local existing = Registry.surfaceBindings[instance]
	if existing == nil then
		return
	end
	for propertyName, tokenName in existing do
		removeFromTokenIndex(Registry.surfaceTokenIndex, tokenName, instance, propertyName)
	end
	Registry.surfaceBindings[instance] = nil
end

local function addToRoleIndex(
	roleIndex: { [string]: { [Instance]: boolean } },
	roleName: string,
	instance: Instance
)
	local bucket = roleIndex[roleName]
	if bucket == nil then
		bucket = {}
		roleIndex[roleName] = bucket
	end
	bucket[instance] = true
end

local function removeFromRoleIndex(
	roleIndex: { [string]: { [Instance]: boolean } },
	roleName: string,
	instance: Instance
)
	local bucket = roleIndex[roleName]
	if bucket == nil then
		return
	end
	bucket[instance] = nil
	if next(bucket) == nil then
		roleIndex[roleName] = nil
	end
end

local function isBindingAlive(instance: Instance): boolean
	return instance.Parent ~= nil
end

function Theme.unbindInstance(instance: Instance)
	Registry.cancelTween(instance)
	local themeMap = Registry.themeBindings[instance]
	if themeMap ~= nil then
		for propertyName, tokenName in themeMap do
			removeFromTokenIndex(Registry.themeTokenIndex, tokenName, instance, propertyName)
		end
		Registry.themeBindings[instance] = nil
	end
	Theme.unbindSurface(instance)
	local fontRole = Registry.fontBindings[instance]
	if fontRole ~= nil then
		removeFromRoleIndex(Registry.fontRoleIndex, fontRole, instance)
		Registry.fontBindings[instance] = nil
	end
	local sizeBinding = Registry.textSizeBindings[instance]
	if sizeBinding ~= nil then
		if sizeBinding.role ~= nil and sizeBinding.override == nil then
			removeFromRoleIndex(Registry.textSizeRoleIndex, sizeBinding.role, instance)
		end
		Registry.textSizeBindings[instance] = nil
	end
	Registry.textLayoutCallbacks[instance] = nil
end

function Theme.unbindInstances(instances: { Instance })
	for _, instance in instances do
		Theme.unbindInstance(instance)
	end
end

function Theme.unbindSubtree(root: Instance)
	Theme.unbindInstance(root)
	for _, descendant in root:GetDescendants() do
		Theme.unbindInstance(descendant)
	end
end

local function refreshSurfaceTokens(dirtyTokens: { [string]: boolean })
	local deadInstances: { Instance } = {}
	for tokenName in dirtyTokens do
		local bucket = Registry.surfaceTokenIndex[tokenName]
		if bucket == nil then
			continue
		end
		local resolvedValue = Theme.getSurfaceValue(tokenName)
		for instance, propertySet in bucket do
			if not isBindingAlive(instance) then
				table.insert(deadInstances, instance)
				continue
			end
			local target = instance :: any
			for propertyName in propertySet do
				target[propertyName] = resolvedValue
			end
		end
	end
	Theme.unbindInstances(deadInstances)
end

function Theme.refreshSurfaces()
	local deadInstances: { Instance } = {}
	for tokenName, bucket in Registry.surfaceTokenIndex do
		local resolvedValue = Theme.getSurfaceValue(tokenName)
		for instance, propertySet in bucket do
			if not isBindingAlive(instance) then
				table.insert(deadInstances, instance)
				continue
			end
			local target = instance :: any
			for propertyName in propertySet do
				target[propertyName] = resolvedValue
			end
		end
	end
	Theme.unbindInstances(deadInstances)
	if Registry.mainWindow then
		Registry.mainWindow:SyncSurfaceEffects()
	end
end

function Theme.setSurfaceStyle(config: Types.SurfaceConfig)
	local dirtyTokens: { [string]: boolean } = {}
	local hasDirtyTransparency = false
	local blurChanged = false

	if config.WindowTransparency ~= nil then
		local clamped = math.clamp(config.WindowTransparency, 0, 0.85)
		if Theme.CurrentSurface.WindowTransparency ~= clamped then
			Theme.CurrentSurface.WindowTransparency = clamped
			dirtyTokens.WindowTransparency = true
			hasDirtyTransparency = true
		end
	end
	if config.SurfaceTransparency ~= nil then
		local clamped = math.clamp(config.SurfaceTransparency, 0, 0.85)
		if Theme.CurrentSurface.SurfaceTransparency ~= clamped then
			Theme.CurrentSurface.SurfaceTransparency = clamped
			dirtyTokens.SurfaceTransparency = true
			hasDirtyTransparency = true
		end
	end
	if config.BlurSize ~= nil then
		local clamped = math.clamp(math.round(config.BlurSize), 0, 24)
		if Theme.CurrentSurface.BlurSize ~= clamped then
			Theme.CurrentSurface.BlurSize = clamped
			blurChanged = true
		end
	end

	if hasDirtyTransparency then
		refreshSurfaceTokens(dirtyTokens)
	end
	if blurChanged and Registry.mainWindow then
		Registry.mainWindow:SyncSurfaceEffects()
	end
end

local MIN_TEXT_SIZE = 8
local MAX_TEXT_SIZE = 28
local MIN_TEXT_SCALE = 0.75
local MAX_TEXT_SCALE = 1.50

function Theme.clampTextSize(rawSize: number): number
	return math.clamp(math.round(rawSize), MIN_TEXT_SIZE, MAX_TEXT_SIZE)
end

function Theme.clampTextScale(rawScale: number): number
	return math.clamp(rawScale, MIN_TEXT_SCALE, MAX_TEXT_SCALE)
end

local function notifyTextLayoutCallbacks()
	local deadKeys: { any } = {}
	for key, callback in Registry.textLayoutCallbacks do
		if typeof(key) == "Instance" and not isBindingAlive(key) then
			table.insert(deadKeys, key)
			continue
		end
		callback()
	end
	for _, deadKey in deadKeys do
		Registry.textLayoutCallbacks[deadKey] = nil
	end
end

function Theme.registerTextLayoutCallback(key: any, callback: () -> ())
	Registry.textLayoutCallbacks[key] = callback
end

local function resolveTextRole(baseSize: number, explicitRole: string?): string?
	if explicitRole ~= nil and roleSizeMap[explicitRole] ~= nil then
		return explicitRole
	end
	return BASE_SIZE_TO_ROLE[baseSize]
end

local function syncTextSizeRoleIndex(
	instance: Instance,
	oldRole: string?,
	oldOverride: number?,
	newRole: string?,
	newOverride: number?
)
	local wasIndexed = oldRole ~= nil and oldOverride == nil
	local shouldIndex = newRole ~= nil and newOverride == nil
	if wasIndexed and (not shouldIndex or oldRole ~= newRole) then
		removeFromRoleIndex(Registry.textSizeRoleIndex, oldRole :: string, instance)
	end
	if shouldIndex and (not wasIndexed or oldRole ~= newRole) then
		addToRoleIndex(Registry.textSizeRoleIndex, newRole :: string, instance)
	end
end

function Theme.getScaledTextSize(baseSize: number, role: string?, override: number?): number
	local resolvedBase = baseSize
	if override ~= nil then
		resolvedBase = override
	else
		local resolvedRole = resolveTextRole(baseSize, role)
		if resolvedRole ~= nil then
			resolvedBase = currentRoleSizes[resolvedRole]
		end
	end
	return math.max(MIN_TEXT_SIZE, math.round(resolvedBase * Theme.TextScale))
end

function Theme.registerTextSize(instance: Instance, baseSize: number, role: string?, override: number?)
	if type(baseSize) ~= "number" or baseSize ~= baseSize then
		return
	end
	local previous = Registry.textSizeBindings[instance]
	local resolvedRole = resolveTextRole(baseSize, role)
	local sanitizedOverride = if type(override) == "number" and override == override
		then Theme.clampTextSize(override)
		else nil
	syncTextSizeRoleIndex(
		instance,
		if previous then previous.role else nil,
		if previous then previous.override else nil,
		resolvedRole,
		sanitizedOverride
	)
	Registry.textSizeBindings[instance] = {
		baseSize = baseSize,
		role = resolvedRole,
		override = sanitizedOverride,
	}
	local target = instance :: any
	target.TextSize = Theme.getScaledTextSize(baseSize, resolvedRole, sanitizedOverride)
end

function Theme.setInstanceTextSize(instance: Instance, size: number?, suppressLayoutBroadcast: boolean?): boolean
	local existing = Registry.textSizeBindings[instance]
	if size == nil then
		if existing == nil or existing.override == nil then
			return true
		end
		syncTextSizeRoleIndex(instance, existing.role, existing.override, existing.role, nil)
		existing.override = nil
		local target = instance :: any
		target.TextSize = Theme.getScaledTextSize(existing.baseSize, existing.role, nil)
		if not suppressLayoutBroadcast then
			local callback = Registry.textLayoutCallbacks[instance]
			if callback ~= nil then
				callback()
			end
		end
		return true
	end
	if type(size) ~= "number" or size ~= size then
		return false
	end
	local clamped = Theme.clampTextSize(size)
	if existing == nil then
		existing = {
			baseSize = clamped,
			role = BASE_SIZE_TO_ROLE[clamped],
			override = clamped,
		}
		Registry.textSizeBindings[instance] = existing
	else
		if existing.override == clamped then
			return true
		end
		syncTextSizeRoleIndex(instance, existing.role, existing.override, existing.role, clamped)
		existing.override = clamped
	end
	local target = instance :: any
	target.TextSize = Theme.getScaledTextSize(existing.baseSize, existing.role, clamped)
	if not suppressLayoutBroadcast then
		local callback = Registry.textLayoutCallbacks[instance]
		if callback ~= nil then
			callback()
		end
	end
	return true
end

function Theme.refreshTextSizes(dirtyRoles: { [string]: boolean }?)
	local deadInstances: { Instance } = {}
	if dirtyRoles ~= nil then
		for roleName in dirtyRoles do
			local bucket = Registry.textSizeRoleIndex[roleName]
			if bucket == nil then
				continue
			end
			for instance in bucket do
				if not isBindingAlive(instance) then
					table.insert(deadInstances, instance)
					continue
				end
				local binding = Registry.textSizeBindings[instance]
				if binding ~= nil and binding.override == nil then
					local target = instance :: any
					target.TextSize = Theme.getScaledTextSize(binding.baseSize, binding.role, nil)
				end
			end
		end
	else
		for instance, binding in Registry.textSizeBindings do
			if not isBindingAlive(instance) then
				table.insert(deadInstances, instance)
				continue
			end
			local target = instance :: any
			target.TextSize = Theme.getScaledTextSize(binding.baseSize, binding.role, binding.override)
		end
	end
	Theme.unbindInstances(deadInstances)
	notifyTextLayoutCallbacks()
end

function Theme.notifyTextLayoutCallbacks()
	notifyTextLayoutCallbacks()
end

function Theme.setTextScale(scale: number): boolean
	if type(scale) ~= "number" or scale ~= scale then
		return false
	end
	local clamped = Theme.clampTextScale(scale)
	if math.abs(clamped - Theme.TextScale) <= 0.0001 then
		return true
	end
	Theme.TextScale = clamped
	Theme.refreshTextSizes(nil)
	return true
end

function Theme.setFontSizes(sizes: Types.TextSizeConfig): boolean
	if type(sizes) ~= "table" then
		return false
	end
	local dirtyRoles: { [string]: boolean } = {}
	local changed = false
	local inputMap = sizes :: { [string]: number? }
	for roleName in roleSizeMap do
		local rawValue = inputMap[roleName]
		if type(rawValue) == "number" and rawValue == rawValue then
			local clamped = Theme.clampTextSize(rawValue)
			if currentRoleSizes[roleName] ~= clamped then
				currentRoleSizes[roleName] = clamped
				dirtyRoles[roleName] = true
				changed = true
			end
		end
	end
	if changed then
		Theme.refreshTextSizes(dirtyRoles)
	end
	return true
end

function Theme.resetTextSizes()
	Theme.TextScale = 1
	for roleName, defaultVal in roleSizeMap do
		currentRoleSizes[roleName] = defaultVal
	end
end

local function setFontBinding(instance: Instance, role: string)
	local previousRole = Registry.fontBindings[instance]
	if previousRole ~= nil and previousRole ~= role then
		removeFromRoleIndex(Registry.fontRoleIndex, previousRole, instance)
	end
	Registry.fontBindings[instance] = role
	addToRoleIndex(Registry.fontRoleIndex, role, instance)
end

function Theme.registerFont(instance: Instance, role: string)
	local fontFace = fontPackMap[role]
	if fontFace == nil then
		return
	end
	setFontBinding(instance, role)
	local target = instance :: any
	target.FontFace = fontFace
end

function Theme.refreshFonts(dirtyRoles: { [string]: boolean }?)
	local deadInstances: { Instance } = {}
	if dirtyRoles ~= nil then
		for roleName in dirtyRoles do
			local bucket = Registry.fontRoleIndex[roleName]
			local fontFace = fontPackMap[roleName]
			if bucket == nil or fontFace == nil then
				continue
			end
			for instance in bucket do
				if not isBindingAlive(instance) then
					table.insert(deadInstances, instance)
					continue
				end
				local target = instance :: any
				target.FontFace = fontFace
			end
		end
	else
		for instance, role in Registry.fontBindings do
			if not isBindingAlive(instance) then
				table.insert(deadInstances, instance)
				continue
			end
			local fontFace = fontPackMap[role]
			if fontFace ~= nil then
				local target = instance :: any
				target.FontFace = fontFace
			end
		end
	end
	Theme.unbindInstances(deadInstances)
	notifyTextLayoutCallbacks()
end

function Theme.notifyTextLayoutCallbacks()
	notifyTextLayoutCallbacks()
end

function Theme.getPresetNames(): { string }
	local names: { string } = {}
	for presetName in Theme.Presets :: { [string]: any } do
		table.insert(names, presetName)
	end
	table.sort(names)
	return names
end

function Theme.registerPreset(name: string, tokens: Types.ThemeTokens): boolean
	if type(name) ~= "string" or type(tokens) ~= "table" then
		return false
	end
	local key = string.lower((string.gsub(name, "^%s*(.-)%s*$", "%1")))
	if key == "" then
		return false
	end
	local cloned = table.clone(Theme.Current) :: any
	for tokenName, colorValue in tokens :: any do
		if cloned[tokenName] ~= nil and colorValue ~= nil then
			cloned[tokenName] = colorValue
		end
	end
	Theme.Presets[key] = cloned
	return true
end

function Theme.getFontPresetNames(): { string }
	local names: { string } = {}
	for presetName in Theme.FontPresets :: { [string]: any } do
		table.insert(names, presetName)
	end
	table.sort(names)
	return names
end

local function coerceFont(fontInput: any): Font?
	if typeof(fontInput) == "EnumItem" then
		return Font.fromEnum(fontInput :: Enum.Font)
	end
	if typeof(fontInput) == "Font" or (type(fontInput) == "table" and fontInput.Family ~= nil) then
		return fontInput :: Font
	end
	return nil
end

local function resolveFontPack(fontSpec: any): (boolean, { Primary: Font, PrimaryMedium: Font, PrimaryBold: Font }?, string?)
	if type(fontSpec) == "string" then
		local key = string.lower(fontSpec)
		local preset = Theme.FontPresets[key]
		if preset then
			return true, preset, key
		end
		return false, nil, nil
	end
	if type(fontSpec) == "table" and fontSpec.Primary ~= nil and fontSpec.Family == nil then
		local primary = coerceFont(fontSpec.Primary)
		if not primary then
			return false, nil, nil
		end
		return true, {
			Primary = primary,
			PrimaryMedium = coerceFont(fontSpec.PrimaryMedium) or primary,
			PrimaryBold = coerceFont(fontSpec.PrimaryBold) or primary,
		}, "custom"
	end
	local singleFont = coerceFont(fontSpec)
	if singleFont then
		local resolvedName = if typeof(fontSpec) == "EnumItem" then string.lower(fontSpec.Name) else "custom"
		return true, makeSingleFontPack(singleFont), resolvedName
	end
	return false, nil, nil
end

function Theme.setFont(fontSpec: string | Enum.Font | Font | Types.FontPackInput): boolean
	local ok, pack, resolvedName = resolveFontPack(fontSpec)
	if not ok or not pack then
		return false
	end
	Theme.Fonts.Primary = pack.Primary
	Theme.Fonts.PrimaryMedium = pack.PrimaryMedium
	Theme.Fonts.PrimaryBold = pack.PrimaryBold
	Theme.CurrentFontName = resolvedName or "custom"
	rebuildFontLookup()
	Theme.refreshFonts({
		Primary = true,
		PrimaryMedium = true,
		PrimaryBold = true,
	})
	return true
end

function Theme.setMonoFont(fontSpec: string | Enum.Font | Font): boolean
	local ok, pack = resolveFontPack(fontSpec)
	if not ok or not pack then
		return false
	end
	Theme.Fonts.Mono = pack.Primary
	rebuildFontLookup()
	Theme.refreshFonts({ Mono = true })
	return true
end

function Theme.registerFontPreset(name: string, fontSpec: Enum.Font | Font | Types.FontPackInput): boolean
	if type(name) ~= "string" then
		return false
	end
	local key = string.lower((string.gsub(name, "^%s*(.-)%s*$", "%1")))
	if key == "" then
		return false
	end
	local ok, pack = resolveFontPack(fontSpec)
	if not ok or not pack then
		return false
	end
	Theme.FontPresets[key] = pack
	return true
end

function Theme.create(
	className: string,
	properties: { [string]: any },
	tokenMap: { [string]: string }?,
	fontRole: Types.FontRole?
): Instance
	local instance = Instance.new(className)
	local target = instance :: any
	for propertyName, value in properties do
		if propertyName ~= "Parent" then
			target[propertyName] = value
		end
	end

	if fontRole ~= nil then
		local roleFont = fontPackMap[fontRole]
		if roleFont ~= nil then
			target.FontFace = roleFont
			setFontBinding(instance, fontRole)
		end
	elseif properties.FontFace ~= nil then
		local role = Theme._fontToRole[properties.FontFace]
		if role then
			setFontBinding(instance, role)
		end
	end

	if type(properties.TextSize) == "number" then
		Theme.registerTextSize(instance, properties.TextSize)
	end

	if tokenMap then
		Theme.register(instance, tokenMap)
	end

	if properties.Parent ~= nil then
		instance.Parent = properties.Parent
	end
	return instance
end

function Theme.refreshTokens(dirtyTokens: { [string]: boolean })
	local expandedTokens: { [string]: boolean } = {}
	for tokenName, isDirty in dirtyTokens do
		if isDirty then
			expandedTokens[tokenName] = true
			local derivedToken = DERIVED_TOKENS[tokenName]
			if derivedToken ~= nil then
				expandedTokens[derivedToken] = true
			end
		end
	end

	local deadInstances: { Instance } = {}
	for tokenName in expandedTokens do
		local bucket = Registry.themeTokenIndex[tokenName]
		if bucket == nil then
			continue
		end
		local resolvedColor = Theme.getColor(tokenName)
		for instance, propertySet in bucket do
			if not isBindingAlive(instance) then
				table.insert(deadInstances, instance)
				continue
			end
			local target = instance :: any
			for propertyName in propertySet do
				target[propertyName] = resolvedColor
			end
		end
	end
	Theme.unbindInstances(deadInstances)
end

function Theme.applyPreset(presetName: string): boolean
	local key = string.lower((string.gsub(presetName, "^%s*(.-)%s*$", "%1")))
	local preset = Theme.Presets[key]
	if not preset then
		return false
	end

	Theme.CurrentPresetName = key
	local currentTheme = Theme.Current :: { [string]: Color3 }
	local dirtyThemeTokens: { [string]: boolean } = {}
	local hasDirtyTheme = false
	for tokenName, colorValue in preset do
		local existing = currentTheme[tokenName]
		if existing == nil or not colorsEqual(existing, colorValue) then
			currentTheme[tokenName] = colorValue
			dirtyThemeTokens[tokenName] = true
			hasDirtyTheme = true
		end
	end

	local currentSurface = Theme.CurrentSurface :: { [string]: number }
	local dirtySurfaceTokens: { [string]: boolean } = {}
	local hasDirtySurface = false
	local blurChanged = false
	for surfaceToken, surfaceValue in Theme.DefaultSurface :: { [string]: number } do
		if currentSurface[surfaceToken] ~= surfaceValue then
			currentSurface[surfaceToken] = surfaceValue
			if surfaceToken == "BlurSize" then
				blurChanged = true
			else
				dirtySurfaceTokens[surfaceToken] = true
				hasDirtySurface = true
			end
		end
	end

	if hasDirtyTheme then
		Theme.refreshTokens(dirtyThemeTokens)
	end
	if hasDirtySurface then
		refreshSurfaceTokens(dirtySurfaceTokens)
	end
	if blurChanged and Registry.mainWindow then
		Registry.mainWindow:SyncSurfaceEffects()
	end
	return true
end

function Theme.setToken(tokenName: string, colorValue: Color3)
	local currentTheme = Theme.Current :: { [string]: Color3 }
	local existing = currentTheme[tokenName]
	if existing ~= nil and colorsEqual(existing, colorValue) then
		return
	end
	currentTheme[tokenName] = colorValue
	Theme.refreshTokens({ [tokenName] = true })
end

function Theme.setTokens(tokenUpdates: { [string]: Color3 })
	local currentTheme = Theme.Current :: { [string]: Color3 }
	local dirtyTokens: { [string]: boolean } = {}
	local hasDirty = false
	for tokenName, colorValue in tokenUpdates do
		local existing = currentTheme[tokenName]
		if existing == nil or not colorsEqual(existing, colorValue) then
			currentTheme[tokenName] = colorValue
			dirtyTokens[tokenName] = true
			hasDirty = true
		end
	end
	if hasDirty then
		Theme.refreshTokens(dirtyTokens)
	end
end

function Theme.refreshAll()
	local deadInstances: { Instance } = {}
	for tokenName, bucket in Registry.themeTokenIndex do
		local resolvedColor = Theme.getColor(tokenName)
		for instance, propertySet in bucket do
			if not isBindingAlive(instance) then
				table.insert(deadInstances, instance)
				continue
			end
			local target = instance :: any
			for propertyName in propertySet do
				target[propertyName] = resolvedColor
			end
		end
	end
	Theme.unbindInstances(deadInstances)
end

return Theme
