--!strict

local Services = require("../Core/Services")
local Serializer = require("../Core/Serializer")

local COLOR_WHITE = Color3.new(1, 1, 1)

local ThemeManager = {
	Folder = "DevoidUI",
	Library = nil :: any,
}

function ThemeManager:SetLibrary(library: any)
	self.Library = library
end

function ThemeManager:GetThemesFolder(): string
	local rootFolder = Services.normalizeRelativePath(self.Folder)
	return if rootFolder ~= "" then (rootFolder .. "/themes") else "themes"
end

function ThemeManager:SetFolder(folderPath: string)
	self.Folder = Services.normalizeRelativePath(folderPath)
	self:BuildFolderTree()
end

function ThemeManager:BuildFolderTree()
	Services.FileSystem.ensureFolderTree(self:GetThemesFolder())
end

function ThemeManager:RefreshThemeList(): { string }
	return Services.FileSystem.listJsonNames(self:GetThemesFolder())
end

function ThemeManager:GetPresetNames(): { string }
	local names: { string } = {}
	if self.Library and self.Library.Theme and self.Library.Theme.Presets then
		for presetName in self.Library.Theme.Presets do
			table.insert(names, presetName)
		end
		table.sort(names)
	end
	return names
end

local function syncThemeControls(manager: any, presetName: string?)
	local library = manager.Library
	if not library or not library.Theme then
		return
	end
	local options = library.Options
	if not options then
		return
	end

	-- Sync controls silently so preset/custom loads do not re-trigger token mutation callbacks.
	if presetName ~= nil and options.DevoidThemePreset then
		options.DevoidThemePreset:SetValue(presetName, true)
	end

	local current = library.Theme.Current
	if options.DevoidAccentColor then
		options.DevoidAccentColor:SetValueRGB(current.AccentPrimary, 0, true)
	end
	if options.DevoidBgCanvas then
		options.DevoidBgCanvas:SetValueRGB(current.BgCanvas, 0, true)
	end
	if options.DevoidBgSidebar then
		options.DevoidBgSidebar:SetValueRGB(current.BgSidebar, 0, true)
	end
	if options.DevoidBgSurface then
		options.DevoidBgSurface:SetValueRGB(current.BgSurface, 0, true)
	end

	local surface = library.Theme.CurrentSurface
	if surface then
		if options.DevoidWindowTransparency then
			options.DevoidWindowTransparency:SetValue(surface.WindowTransparency, true)
		end
		if options.DevoidSurfaceTransparency then
			options.DevoidSurfaceTransparency:SetValue(surface.SurfaceTransparency, true)
		end
		if options.DevoidBackdropBlur then
			options.DevoidBackdropBlur:SetValue(surface.BlurSize, true)
		end
	end
	if options.DevoidTextScale and library.Theme.TextScale then
		options.DevoidTextScale:SetValue(library.Theme.TextScale, true)
	end
	if options.DevoidFontFamily and library.Theme.CurrentFontName then
		options.DevoidFontFamily:SetValue(library.Theme.CurrentFontName, true)
	end
end

function ThemeManager:ApplyPreset(presetName: string): boolean
	if type(presetName) ~= "string" or not self.Library or not self.Library.Theme then
		return false
	end
	local applied = self.Library.Theme.applyPreset(presetName)
	if not applied then
		return false
	end

	syncThemeControls(self, self.Library.Theme.CurrentPresetName)
	if self.Library.ActiveWindow then
		self.Library.ActiveWindow:PulseSpecular()
	end
	return true
end

function ThemeManager:SaveCustomTheme(themeName: string): (boolean, string?)
	if not self.Library or not self.Library.Theme then
		return false, "ThemeManager has no library attached"
	end
	local cleaned = Serializer.sanitizeFileName(themeName)
	if cleaned == "" then
		return false, "Invalid theme name"
	end

	self:BuildFolderTree()
	local exported: { [string]: any } = {}
	for tokenName, colorValue in self.Library.Theme.Current do
		exported[tokenName] = Serializer.rgbToHex(colorValue)
	end
	local surface = self.Library.Theme.CurrentSurface
	if surface then
		exported.Surface = {
			WindowTransparency = surface.WindowTransparency,
			SurfaceTransparency = surface.SurfaceTransparency,
			BlurSize = surface.BlurSize,
		}
	end
	if self.Library.Theme.TextScale then
		exported.TextScale = self.Library.Theme.TextScale
	end
	if type(self.Library.Theme.RoleSizes) == "table" then
		exported.RoleSizes = table.clone(self.Library.Theme.RoleSizes)
	end
	if type(self.Library.Theme.CurrentFontName) == "string" then
		exported.FontName = self.Library.Theme.CurrentFontName
	end
	local ok, json = pcall(Services.HttpService.JSONEncode, Services.HttpService, exported)
	if not ok then
		return false, "Failed to encode theme JSON"
	end
	local writeOk, writeErr = Services.FileSystem.safeWriteFile(
		string.format("%s/%s.json", self:GetThemesFolder(), cleaned),
		json
	)
	if not writeOk then
		return false, writeErr or "Failed to write theme file"
	end
	return true, cleaned
end

function ThemeManager:LoadCustomTheme(themeName: string): (boolean, string?)
	if not self.Library or not self.Library.Theme then
		return false, "ThemeManager has no library attached"
	end
	local path = string.format("%s/%s.json", self:GetThemesFolder(), Serializer.sanitizeFileName(themeName))
	local readOk, raw = Services.FileSystem.safeReadFile(path)
	if not readOk then
		return false, if raw == "File not found" then "Theme file not found" else raw
	end
	local ok, decoded = pcall(Services.HttpService.JSONDecode, Services.HttpService, raw)
	if not ok or type(decoded) ~= "table" then
		return false, "Malformed theme JSON"
	end

	local updatedTokens: { [string]: Color3 } = {}
	for tokenName, hex in decoded do
		if type(hex) == "string" and (self.Library.Theme.Current :: any)[tokenName] ~= nil then
			local red, green, blue = Serializer.hexToRgb(hex)
			if red and green and blue then
				updatedTokens[tokenName] = Color3.new(red, green, blue)
			end
		end
	end
	self.Library.Theme.setTokens(updatedTokens)

	if type(decoded.Surface) == "table" then
		self.Library.Theme.setSurfaceStyle(decoded.Surface)
	else
		self.Library.Theme.setSurfaceStyle(self.Library.Theme.DefaultSurface)
	end
	if type(decoded.TextScale) == "number" then
		self.Library.Theme.setTextScale(decoded.TextScale)
	end
	if type(decoded.RoleSizes) == "table" and type(self.Library.Theme.setFontSizes) == "function" then
		self.Library.Theme.setFontSizes(decoded.RoleSizes)
	elseif type(self.Library.Theme.DefaultRoleSizes) == "table" and type(self.Library.Theme.setFontSizes) == "function" then
		self.Library.Theme.setFontSizes(self.Library.Theme.DefaultRoleSizes)
	end
	if type(decoded.FontName) == "string" and type(self.Library.SetFont) == "function" then
		self.Library:SetFont(decoded.FontName)
	end
	syncThemeControls(self, nil)
	if self.Library.ActiveWindow then
		self.Library.ActiveWindow:PulseSpecular()
	end
	return true, themeName
end

function ThemeManager:DeleteCustomTheme(themeName: string): (boolean, string?)
	local cleaned = Serializer.sanitizeFileName(themeName)
	if cleaned == "" then
		return false, "No custom theme selected"
	end
	local path = string.format("%s/%s.json", self:GetThemesFolder(), cleaned)
	local deletedOk, deleteErr = Services.FileSystem.safeDeleteFile(path)
	if not deletedOk then
		return false, if deleteErr == "File not found" then "Theme file not found" else deleteErr
	end
	return true, cleaned
end

function ThemeManager:BuildThemeSection(tab: any)
	assert(self.Library ~= nil, "Call ThemeManager:SetLibrary(Library) before BuildThemeSection")
	local library = self.Library
	local group = tab:AddLeftGroupbox("appearance & theme")
	local currentTheme = library.Theme.Current

	group:AddDropdown("DevoidThemePreset", {
		Text = "built-in theme",
		Values = self:GetPresetNames(),
		Default = library.Theme.CurrentPresetName,
		Ignore = true,
		Callback = function(presetName)
			self:ApplyPreset(presetName)
		end,
	})

	group:AddDropdown("DevoidFontFamily", {
		Text = "font family",
		Values = library.Theme.getFontPresetNames(),
		Default = library.Theme.CurrentFontName,
		Ignore = true,
		Callback = function(fontName)
			library:SetFont(fontName)
		end,
	})

	group:AddLabel("accent color"):AddColorPicker("DevoidAccentColor", {
		Title = "accent color",
		Default = currentTheme.AccentPrimary,
		Ignore = true,
		Callback = function(color)
			library.Theme.setTokens({
				AccentPrimary = color,
				AccentHover = color:Lerp(COLOR_WHITE, 0.18),
				TextOnAccent = library.Theme.getContrastingTextColor(color),
			})
		end,
	})

	group:AddLabel("canvas background"):AddColorPicker("DevoidBgCanvas", {
		Title = "canvas background",
		Default = currentTheme.BgCanvas,
		Ignore = true,
		Callback = function(color)
			library.Theme.setToken("BgCanvas", color)
		end,
	})

	group:AddLabel("sidebar background"):AddColorPicker("DevoidBgSidebar", {
		Title = "sidebar background",
		Default = currentTheme.BgSidebar,
		Ignore = true,
		Callback = function(color)
			library.Theme.setToken("BgSidebar", color)
		end,
	})

	group:AddLabel("groupbox surface"):AddColorPicker("DevoidBgSurface", {
		Title = "groupbox surface",
		Default = currentTheme.BgSurface,
		Ignore = true,
		Callback = function(color)
			library.Theme.setToken("BgSurface", color)
		end,
	})

	group:AddSlider("DevoidWindowTransparency", {
		Text = "window transparency",
		Default = library.Theme.CurrentSurface.WindowTransparency,
		Min = 0,
		Max = 0.65,
		Rounding = 2,
		Compact = true,
		Ignore = true,
		Callback = function(value)
			library.Theme.setSurfaceStyle({ WindowTransparency = value })
		end,
	})

	group:AddSlider("DevoidSurfaceTransparency", {
		Text = "surface transparency",
		Default = library.Theme.CurrentSurface.SurfaceTransparency,
		Min = 0,
		Max = 0.65,
		Rounding = 2,
		Compact = true,
		Ignore = true,
		Callback = function(value)
			library.Theme.setSurfaceStyle({ SurfaceTransparency = value } :: any)
		end,
	})

	group:AddSlider("DevoidBackdropBlur", {
		Text = "backdrop blur",
		Default = library.Theme.CurrentSurface.BlurSize,
		Min = 0,
		Max = 20,
		Rounding = 0,
		Compact = true,
		Ignore = true,
		Callback = function(value)
			library.Theme.setSurfaceStyle({ BlurSize = value } :: any)
		end,
	})

	group:AddSlider("DevoidTextScale", {
		Text = "text scale",
		Default = library.Theme.TextScale or 1,
		Min = 0.85,
		Max = 1.25,
		Rounding = 2,
		Compact = true,
		Ignore = true,
		Callback = function(value)
			library.Theme.setTextScale(value)
		end,
	})

	group:AddDivider()

	group:AddInput("DevoidThemeCustomName", {
		Text = "custom theme name",
		Placeholder = "e.g. ocean-slate",
		Ignore = true,
	})

	local themeDropdown = group:AddDropdown("DevoidThemeList", {
		Text = "saved themes",
		Values = self:RefreshThemeList(),
		AllowNull = true,
		Searchable = true,
		Ignore = true,
	})

	local function notifyThemeResult(ok: boolean, title: string, detail: any)
		library:Notify(title, tostring(detail), 3, if ok then "Success" else "Danger")
	end

	local function resolveThemeName(preferInput: boolean): string
		if preferInput then
			local inputObj = library.Options.DevoidThemeCustomName
			local typedName = if inputObj then tostring(inputObj.Value or "") else ""
			if typedName ~= "" then
				return typedName
			end
		end
		return tostring(themeDropdown.Value or "")
	end

	group:AddButton({
		Text = "save custom theme",
		Style = "Accent",
		Func = function()
			local ok, result = self:SaveCustomTheme(resolveThemeName(true))
			if ok then
				themeDropdown:SetValues(self:RefreshThemeList())
				themeDropdown:SetValue(result, true)
			end
			notifyThemeResult(ok, if ok then "theme saved" else "theme save failed", result)
		end,
	})

	local themeActions = group:AddButton({
		Text = "load custom",
		Func = function()
			local ok, result = self:LoadCustomTheme(resolveThemeName(false))
			notifyThemeResult(ok, if ok then "theme loaded" else "theme load failed", result)
		end,
	})
	themeActions:AddButton({
		Text = "delete custom",
		Style = "Danger",
		DoubleClick = true,
		Func = function()
			local ok, result = self:DeleteCustomTheme(resolveThemeName(false))
			if ok then
				themeDropdown:SetValues(self:RefreshThemeList())
			end
			notifyThemeResult(ok, if ok then "theme deleted" else "theme delete failed", result)
		end,
	})

	group:AddButton({
		Text = "refresh themes",
		Func = function()
			themeDropdown:SetValues(self:RefreshThemeList())
		end,
	})

	return group
end

return ThemeManager
