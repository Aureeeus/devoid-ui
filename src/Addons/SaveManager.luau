--!strict

local Types = require("../Types")
local Services = require("../Core/Services")
local Serializer = require("../Core/Serializer")

local DEFAULT_FOLDER = "DevoidUI"
local DEFAULT_SUBFOLDER = "settings"
local DEFAULT_AUTOLOAD_FILE = "autoload.txt"

local THEME_SETTING_INDEXES: { string } = {
	"DevoidThemePreset",
	"DevoidFontFamily",
	"DevoidThemeCustomName",
	"DevoidThemeList",
	"DevoidAccentColor",
	"DevoidBgCanvas",
	"DevoidBgSidebar",
	"DevoidBgSurface",
	"DevoidWindowTransparency",
	"DevoidSurfaceTransparency",
	"DevoidBackdropBlur",
	"DevoidTextScale",
}

local DEFAULT_LAYOUT: { Types.ConfigLayoutItem } = {
	"NameInput",
	"ConfigList",
	"AutoloadStatus",
	"Create",
	"Divider",
	"Load",
	"Overwrite",
	"Delete",
	"Refresh",
	"SetAutoload",
	"DisableAutoload",
	"Divider",
	"Unload",
}

local DEFAULT_TEXTS: { [string]: string } = {
	Title = "configuration",
	NameInput = "config name",
	ConfigList = "saved presets",
	Create = "create config",
	Load = "load config",
	Overwrite = "overwrite config",
	Delete = "delete config",
	Refresh = "refresh list",
	SetAutoload = "set as autoload",
	DisableAutoload = "disable autoload",
	Unload = "unload",
}

local DEFAULT_STYLES: { [string]: Types.ButtonStyle } = {
	Create = "Accent",
	Overwrite = "Accent",
	Delete = "Danger",
}

local function sanitizeAutoloadFileName(rawName: string?): string
	if type(rawName) ~= "string" then
		return DEFAULT_AUTOLOAD_FILE
	end
	local trimmed = string.gsub(rawName, "^%s*(.-)%s*$", "%1")
	local cleaned = string.gsub(trimmed, "[^%w%-_%.]", "")
	cleaned = string.gsub(cleaned, "^%.+", "")
	if cleaned == "" then
		return DEFAULT_AUTOLOAD_FILE
	end
	return cleaned
end

local function getSortedCustomKeys(customData: { [string]: Types.CustomDataHandler }): { string }
	local keys: { string } = {}
	for key in customData do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

local SaveManager = {
	Folder = DEFAULT_FOLDER,
	SubFolder = DEFAULT_SUBFOLDER,
	AutoloadFile = DEFAULT_AUTOLOAD_FILE,
	IgnoreIndexes = {} :: { [string]: boolean },
	CustomData = {} :: { [string]: Types.CustomDataHandler },
	Library = nil :: any,
}

function SaveManager:SetLibrary(library: any)
	self.Library = library
end

function SaveManager:GetSettingsFolder(): string
	local rootFolder = Services.normalizeRelativePath(self.Folder)
	local subFolder = Services.normalizeRelativePath(self.SubFolder)
	if rootFolder ~= "" and subFolder ~= "" then
		return rootFolder .. "/" .. subFolder
	end
	return if rootFolder ~= "" then rootFolder else subFolder
end

function SaveManager:SetFolder(folderPath: string)
	self.Folder = Services.normalizeRelativePath(folderPath)
	self:BuildFolderTree()
end

function SaveManager:SetSubFolder(subFolderPath: string)
	self.SubFolder = Services.normalizeRelativePath(subFolderPath)
	self:BuildFolderTree()
end

function SaveManager:SetAutoloadFile(fileName: string)
	self.AutoloadFile = sanitizeAutoloadFileName(fileName)
end

function SaveManager:SetIgnoreIndexes(indexes: { string })
	for _, key in indexes do
		self.IgnoreIndexes[key] = true
	end
end

function SaveManager:IgnoreThemeSettings()
	self:SetIgnoreIndexes(THEME_SETTING_INDEXES)
end

function SaveManager:RegisterCustomData(key: string, getter: () -> any, setter: (value: any) -> ())
	assert(type(key) == "string" and key ~= "", "SaveManager:RegisterCustomData requires a non-empty string key")
	assert(type(getter) == "function", "SaveManager:RegisterCustomData requires a getter function")
	assert(type(setter) == "function", "SaveManager:RegisterCustomData requires a setter function")
	self.CustomData[key] = {
		get = getter,
		set = setter,
	}
end

function SaveManager:UnregisterCustomData(key: string)
	self.CustomData[key] = nil
end

function SaveManager:Configure(settings: Types.SaveManagerSettings)
	if type(settings) ~= "table" then
		return
	end
	if settings.Folder ~= nil then
		self.Folder = Services.normalizeRelativePath(settings.Folder)
	end
	if settings.SubFolder ~= nil then
		self.SubFolder = Services.normalizeRelativePath(settings.SubFolder)
	end
	if settings.AutoloadFile ~= nil then
		self.AutoloadFile = sanitizeAutoloadFileName(settings.AutoloadFile)
	end
	if type(settings.IgnoreIndexes) == "table" then
		self:SetIgnoreIndexes(settings.IgnoreIndexes)
	end
	if settings.IgnoreThemeSettings then
		self:IgnoreThemeSettings()
	end
	self:BuildFolderTree()
end

function SaveManager:BuildFolderTree()
	local settingsFolder = self:GetSettingsFolder()
	if settingsFolder ~= "" then
		Services.FileSystem.ensureFolderTree(settingsFolder)
	end
end

function SaveManager:GetConfigPath(configName: string): string
	local safeName = Serializer.sanitizeFileName(configName)
	local settingsFolder = self:GetSettingsFolder()
	if settingsFolder == "" then
		return safeName .. ".json"
	end
	return settingsFolder .. "/" .. safeName .. ".json"
end

function SaveManager:GetAutoloadPath(): string
	local autoloadFile = sanitizeAutoloadFileName(self.AutoloadFile)
	local settingsFolder = self:GetSettingsFolder()
	if settingsFolder == "" then
		return autoloadFile
	end
	return settingsFolder .. "/" .. autoloadFile
end

function SaveManager:RefreshConfigList(): { string }
	return Services.FileSystem.listJsonNames(self:GetSettingsFolder())
end

function SaveManager:Save(configName: string): (boolean, string?)
	if not self.Library then
		return false, "SaveManager has no library attached"
	end
	local safeName = Serializer.sanitizeFileName(configName)
	if safeName == "" then
		return false, "Invalid configuration name"
	end

	local customPayload: { [string]: any }? = nil
	if next(self.CustomData) ~= nil then
		for _, key in getSortedCustomKeys(self.CustomData) do
			-- Re-read per iteration in case an earlier getter mutates CustomData.
			local handler = self.CustomData[key]
			if handler ~= nil then
				local value = handler.get()
				if value ~= nil then
					if customPayload == nil then
						customPayload = {}
					end
					customPayload[key] = value
				end
			end
		end
	end

	self:BuildFolderTree()
	local payload = Serializer.encodeConfigPayload(
		self.Library.Toggles,
		self.Library.Options,
		self.IgnoreIndexes,
		customPayload
	)
	local encodeOk, encoded = pcall(Services.HttpService.JSONEncode, Services.HttpService, payload)
	if not encodeOk then
		return false, "Failed to encode configuration JSON"
	end

	local writeOk, writeErr = Services.FileSystem.safeWriteFile(self:GetConfigPath(safeName), encoded or "")
	if not writeOk then
		return false, writeErr or "Failed to write configuration file"
	end

	if self.Library.ActiveWindow then
		self.Library.ActiveWindow:SetConfigLabel(safeName)
		self.Library.ActiveWindow:PulseSpecular()
	end
	return true, safeName
end

function SaveManager:Load(configName: string): (boolean, string?)
	if not self.Library then
		return false, "SaveManager has no library attached"
	end
	local safeName = Serializer.sanitizeFileName(configName)
	if safeName == "" then
		return false, "No configuration selected"
	end

	local readOk, raw = Services.FileSystem.safeReadFile(self:GetConfigPath(safeName))
	if not readOk then
		return false, if raw == "File not found"
			then string.format("Configuration '%s' does not exist", safeName)
			else raw
	end

	local decodeOk, decoded = pcall(Services.HttpService.JSONDecode, Services.HttpService, raw)
	if not decodeOk then
		return false, "Invalid JSON syntax"
	end

	local applyOk, applyErr = Serializer.applyConfigPayload(
		decoded,
		self.Library.Toggles,
		self.Library.Options,
		self.IgnoreIndexes,
		Color3.new
	)
	if not applyOk then
		return false, applyErr
	end

	if type(decoded.custom) == "table" and next(self.CustomData) ~= nil then
		for _, key in getSortedCustomKeys(self.CustomData) do
			local value = decoded.custom[key]
			if value ~= nil then
				-- Re-read per iteration in case an earlier setter mutates CustomData.
				local handler = self.CustomData[key]
				if handler ~= nil then
					handler.set(value)
				end
			end
		end
	end

	if self.Library.ActiveWindow then
		self.Library.ActiveWindow:SetConfigLabel(safeName)
		self.Library.ActiveWindow:PulseSpecular()
	end
	return true, safeName
end

function SaveManager:Delete(configName: string): (boolean, string?)
	local safeName = Serializer.sanitizeFileName(configName)
	if safeName == "" then
		return false, "No configuration selected"
	end
	local deletedOk, deleteErr = Services.FileSystem.safeDeleteFile(self:GetConfigPath(safeName))
	if not deletedOk then
		return false, if deleteErr == "File not found" then "Configuration file not found" else deleteErr
	end
	if self:GetAutoloadName() == safeName then
		self:ClearAutoload()
	end
	return true, safeName
end

function SaveManager:SetAutoload(configName: string): (boolean, string?)
	local safeName = Serializer.sanitizeFileName(configName)
	if safeName == "" then
		return false, "Select a configuration first"
	end
	self:BuildFolderTree()
	local writeOk, writeErr = Services.FileSystem.safeWriteFile(self:GetAutoloadPath(), safeName)
	if not writeOk then
		return false, writeErr or "Failed to write autoload file"
	end
	return true, safeName
end

function SaveManager:ClearAutoload(): boolean
	local path = self:GetAutoloadPath()
	if Services.FileSystem.safeIsFile(path) then
		Services.FileSystem.safeDeleteFile(path)
	end
	return true
end

function SaveManager:GetAutoloadName(): string?
	local readOk, raw = Services.FileSystem.safeReadFile(self:GetAutoloadPath())
	if not readOk then
		return nil
	end
	local cleaned = Serializer.sanitizeFileName(raw)
	if cleaned == "" then
		return nil
	end
	return cleaned
end

function SaveManager:LoadAutoloadConfig(): (boolean, string?)
	local autoName = self:GetAutoloadName()
	if not autoName then
		return false, nil
	end
	local ok, errorOrName = self:Load(autoName)
	if ok and self.Library then
		self.Library:Notify("Auto-loaded Config", string.format("Loaded preset '%s'", autoName), 3, "Success")
	end
	return ok, errorOrName
end

local function resolveTargetGroup(target: any, title: string, side: ("Left" | "Right" | number)?): any
	if type(target.AddInput) == "function" then
		return target
	end
	if side == "Left" or side == 1 then
		return target:AddLeftGroupbox(title)
	end
	return target:AddRightGroupbox(title)
end

local function isItemVisible(key: string, options: Types.ConfigSectionConfig): boolean
	if key == "NameInput" then
		return options.ShowNameInput ~= false
	elseif key == "ConfigList" then
		return options.ShowConfigList ~= false
	elseif key == "AutoloadStatus" or key == "SetAutoload" or key == "DisableAutoload" then
		return options.ShowAutoload ~= false
	elseif key == "Create" then
		return options.ShowCreate ~= false
	elseif key == "Load" then
		return options.ShowLoad ~= false
	elseif key == "Overwrite" then
		return options.ShowOverwrite ~= false
	elseif key == "Delete" then
		return options.ShowDelete ~= false
	elseif key == "Refresh" then
		return options.ShowRefresh ~= false
	elseif key == "Unload" then
		return options.ShowUnload ~= false
	end
	return false
end

function SaveManager:BuildConfigSection(target: any, sectionConfig: Types.ConfigSectionConfig?)
	assert(self.Library ~= nil, "Call SaveManager:SetLibrary(Library) before BuildConfigSection")
	assert(target ~= nil, "Pass a Tab, Groupbox, or Tabbox subtab to BuildConfigSection")

	local options: Types.ConfigSectionConfig = sectionConfig or ({} :: Types.ConfigSectionConfig)
	self:Configure({
		Folder = options.Folder,
		SubFolder = options.SubFolder,
		AutoloadFile = options.AutoloadFile,
		IgnoreIndexes = options.IgnoreIndexes,
		IgnoreThemeSettings = options.IgnoreThemeSettings,
	})

	local library = self.Library
	local textOverrides: { [string]: string } = options.Texts or {}
	local styleOverrides: { [string]: Types.ButtonStyle } = options.Styles or {}
	local indexOverrides: { NameInput: string?, ConfigList: string? } = options.Indexes or {}

	local function getText(key: string): string
		return textOverrides[key] or DEFAULT_TEXTS[key] or key
	end

	local nameInputIdx = indexOverrides.NameInput or "DevoidConfigName"
	local configListIdx = indexOverrides.ConfigList or "DevoidConfigList"
	local autoloadPrefix = options.AutoloadPrefix or "autoload: "
	local autoloadNoneText = options.AutoloadNoneText or "none"
	local shouldNotify = options.NotifyOnAction ~= false

	local group = resolveTargetGroup(target, getText("Title"), options.Side)
	local configDropdown: any = nil
	local autoloadLabel: any = nil

	local function notifyResult(ok: boolean, title: string, detail: string)
		if shouldNotify then
			library:Notify(title, detail, 3, if ok then "Success" else "Danger")
		end
	end

	local function syncAutoloadText(activeAutoload: string?)
		if autoloadLabel ~= nil then
			autoloadLabel:SetText(autoloadPrefix .. (activeAutoload or autoloadNoneText))
		end
	end

	local function resolveConfigTarget(preferInput: boolean): string
		if preferInput or configDropdown == nil then
			local inputObj = library.Options[nameInputIdx]
			local typedName = if inputObj then tostring(inputObj.Value or "") else ""
			if typedName ~= "" then
				return typedName
			end
		end
		if configDropdown ~= nil then
			return tostring(configDropdown.Value or "")
		end
		local listObj = library.Options[configListIdx]
		return if listObj then tostring(listObj.Value or "") else ""
	end

	local buttonSpecs: { [string]: () -> Types.ButtonConfig } = {
		Create = function()
			return {
				Text = getText("Create"),
				Style = styleOverrides.Create or DEFAULT_STYLES.Create,
				Func = function()
					local ok, result = self:Save(resolveConfigTarget(true))
					if ok then
						if configDropdown ~= nil then
							configDropdown:SetValues(self:RefreshConfigList())
							configDropdown:SetValue(result, true)
						end
						notifyResult(true, "config saved", string.format("saved '%s'", tostring(result)))
						if options.OnSave then
							options.OnSave(tostring(result))
						end
					else
						notifyResult(false, "save failed", tostring(result))
					end
				end,
			}
		end,
		Load = function()
			return {
				Text = getText("Load"),
				Style = styleOverrides.Load,
				Func = function()
					local ok, result = self:Load(resolveConfigTarget(false))
					if ok then
						notifyResult(true, "config loaded", string.format("applied '%s'", tostring(result)))
						if options.OnLoad then
							options.OnLoad(tostring(result))
						end
					else
						notifyResult(false, "load failed", tostring(result))
					end
				end,
			}
		end,
		Overwrite = function()
			return {
				Text = getText("Overwrite"),
				Style = styleOverrides.Overwrite or DEFAULT_STYLES.Overwrite,
				Func = function()
					local ok, result = self:Save(resolveConfigTarget(false))
					if ok then
						notifyResult(true, "config updated", string.format("overwrote '%s'", tostring(result)))
						if options.OnSave then
							options.OnSave(tostring(result))
						end
					else
						notifyResult(false, "update failed", tostring(result))
					end
				end,
			}
		end,
		Delete = function()
			return {
				Text = getText("Delete"),
				Style = styleOverrides.Delete or DEFAULT_STYLES.Delete,
				DoubleClick = options.ConfirmDelete ~= false,
				Func = function()
					local ok, result = self:Delete(resolveConfigTarget(false))
					if ok then
						if configDropdown ~= nil then
							configDropdown:SetValues(self:RefreshConfigList())
						end
						local currentAutoload = self:GetAutoloadName()
						syncAutoloadText(currentAutoload)
						if library.ActiveWindow then
							local fallbackLabel = if configDropdown ~= nil
								then tostring(configDropdown.Value or "default")
								else "default"
							library.ActiveWindow:SetConfigLabel(fallbackLabel)
						end
						notifyResult(true, "config deleted", string.format("removed '%s'", tostring(result)))
						if options.OnDelete then
							options.OnDelete(tostring(result))
						end
					else
						notifyResult(false, "delete failed", tostring(result))
					end
				end,
			}
		end,
		Refresh = function()
			return {
				Text = getText("Refresh"),
				Style = styleOverrides.Refresh,
				Func = function()
					if configDropdown ~= nil then
						configDropdown:SetValues(self:RefreshConfigList())
					end
					syncAutoloadText(self:GetAutoloadName())
				end,
			}
		end,
		SetAutoload = function()
			return {
				Text = getText("SetAutoload"),
				Style = styleOverrides.SetAutoload,
				Func = function()
					local ok, result = self:SetAutoload(resolveConfigTarget(false))
					if ok then
						syncAutoloadText(result)
						notifyResult(true, "autoload updated", string.format("'%s' loads on startup", tostring(result)))
						if options.OnAutoloadChange then
							options.OnAutoloadChange(result)
						end
					else
						notifyResult(false, "autoload failed", tostring(result))
					end
				end,
			}
		end,
		DisableAutoload = function()
			return {
				Text = getText("DisableAutoload"),
				Style = styleOverrides.DisableAutoload,
				Func = function()
					self:ClearAutoload()
					syncAutoloadText(nil)
					notifyResult(true, "autoload cleared", "disabled startup autoload")
					if options.OnAutoloadChange then
						options.OnAutoloadChange(nil)
					end
				end,
			}
		end,
		Unload = function()
			return {
				Text = getText("Unload"),
				Style = styleOverrides.Unload,
				DoubleClick = options.ConfirmUnload ~= false,
				Tooltip = "destroys the ui and disconnects all active connections",
				Func = function()
					library:Unload()
				end,
			}
		end,
	}

	local layout = options.Layout or DEFAULT_LAYOUT
	local renderedAny = false
	local pendingDivider = false

	local function flushPendingDivider()
		if pendingDivider and renderedAny then
			group:AddDivider()
		end
		pendingDivider = false
	end

	local function renderElement(key: string)
		if key == "NameInput" then
			group:AddInput(nameInputIdx, {
				Text = getText("NameInput"),
				Placeholder = options.NamePlaceholder or "e.g. legit, performance",
				Ignore = true,
			})
			return true
		elseif key == "ConfigList" then
			configDropdown = group:AddDropdown(configListIdx, {
				Text = getText("ConfigList"),
				Values = self:RefreshConfigList(),
				AllowNull = true,
				Searchable = true,
				Ignore = true,
			})
			return true
		elseif key == "AutoloadStatus" then
			local initialAutoload: string = self:GetAutoloadName() or autoloadNoneText
			autoloadLabel = group:AddLabel(autoloadPrefix .. initialAutoload)
			return true
		end

		local specFactory = buttonSpecs[key]
		if specFactory then
			group:AddButton(specFactory())
			return true
		end
		return false
	end

	for _, item in layout do
		if type(item) == "string" then
			if item == "Divider" then
				if renderedAny then
					pendingDivider = true
				end
			elseif isItemVisible(item, options) then
				flushPendingDivider()
				if renderElement(item) then
					renderedAny = true
				end
			end
		elseif type(item) == "table" then
			local rowButtonKeys: { string } = {}
			for _, subKey in item do
				if type(subKey) == "string" and buttonSpecs[subKey] ~= nil and isItemVisible(subKey, options) then
					table.insert(rowButtonKeys, subKey)
				end
			end
			if #rowButtonKeys > 0 then
				flushPendingDivider()
				-- Widgets.addButton supports up to 2 split buttons per row; chunk larger arrays into pairs.
				for index = 1, #rowButtonKeys, 2 do
					local leftKey = rowButtonKeys[index]
					local rightKey = rowButtonKeys[index + 1]
					local rowButton = group:AddButton(buttonSpecs[leftKey]())
					if rightKey ~= nil then
						rowButton:AddButton(buttonSpecs[rightKey]())
					end
				end
				renderedAny = true
			end
		end
	end

	return group
end

return SaveManager
