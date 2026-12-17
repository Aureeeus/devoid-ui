--!strict

local Services = require("./Services")
local Serializer = require("./Serializer")
local BuiltinIcons = require("./BuiltinIcons")
local BuiltinBrand = require("./BuiltinBrand")

local PNG_MAGIC_HEADER = "\137PNG\r\n\26\n"
local JPEG_MAGIC_HEADER = "\255\216\255"

type PendingEntry = {
	iconSource: string,
	onResolved: (assetId: string) -> (),
	owner: Instance?,
}

type EmbeddedAssetEntry = {
	base64: string,
	ext: string,
}

local Icons = {
	Folder = "DevoidUI/icons",
	BaseUrl = nil :: string?,
	customIcons = {} :: { [string]: string },
	embeddedAssets = {} :: { [string]: EmbeddedAssetEntry },
	resolvedCache = {} :: { [string]: string },
	inFlight = {} :: { [string]: { (assetId: string) -> () } },
	_verifiedLocalFiles = {} :: { [string]: boolean },
	_pending = {} :: { PendingEntry },
}

local ICON_ALIASES: { [string]: string } = {
	home = "main",
	house = "main",
	menu = "main",
	dashboard = "main",
	aim = "combat",
	aimbot = "combat",
	sword = "combat",
	target = "combat",
	crosshair = "combat",
	esp = "visuals",
	eye = "visuals",
	player = "visuals",
	players = "visuals",
	globe = "world",
	map = "world",
	cog = "settings",
	gear = "settings",
	config = "settings",
	configs = "settings",
	wrench = "misc",
	tools = "misc",
	sliders = "misc",
}

local function normalizePath(rawPath: string): string
	local trimmed = string.gsub(rawPath, "^%s*(.-)%s*$", "%1")
	local forward = string.gsub(trimmed, "\\", "/")
	local stripped = string.gsub(forward, "^%./+", "")
	return stripped
end

local function detectImageExtension(bytes: string): string?
	if #bytes >= 8 and string.sub(bytes, 1, 8) == PNG_MAGIC_HEADER then
		return ".png"
	end
	if #bytes >= 3 and string.sub(bytes, 1, 3) == JPEG_MAGIC_HEADER then
		return ".jpg"
	end
	return nil
end

local function tryResolveLocalFile(filePath: string): string?
	if Icons._verifiedLocalFiles[filePath] then
		if not Services.FileSystem.safeIsFile(filePath) then
			Icons._verifiedLocalFiles[filePath] = nil
			return nil
		end
		local cachedAssetId = Services.getCustomAsset(filePath)
		return if cachedAssetId ~= "" then cachedAssetId else nil
	end

	local okRead, bytes = Services.FileSystem.safeReadFile(filePath)
	if not okRead or detectImageExtension(bytes) == nil then
		return nil
	end
	Icons._verifiedLocalFiles[filePath] = true
	local assetId = Services.getCustomAsset(filePath)
	if assetId == "" then
		return nil
	end
	return assetId
end

local function addUniqueCandidate(list: { string }, seen: { [string]: boolean }, candidate: string)
	if candidate ~= "" and not seen[candidate] then
		seen[candidate] = true
		table.insert(list, candidate)
	end
end

local function collectLocalCandidates(normalized: string, hasImageExt: boolean, hasSlash: boolean): ({ string }, string)
	local candidates: { string } = {}
	local seen: { [string]: boolean } = {}

	local baseName = string.match(normalized, "([^/]+)$") or normalized
	local stem = string.gsub(string.gsub(baseName, "%.[Pp][Nn][Gg]$", ""), "%.[Jj][Pp][Ee]?[Gg]$", "")
	local lowerStem = string.lower(stem)

	if hasImageExt or hasSlash then
		local directWithExt = if hasImageExt then normalized else (normalized .. ".png")
		addUniqueCandidate(candidates, seen, directWithExt)
		local lowerDirect = string.lower(directWithExt)
		if lowerDirect ~= directWithExt then
			addUniqueCandidate(candidates, seen, lowerDirect)
		end

		local fileName = if hasImageExt then baseName else (baseName .. ".png")
		local lowerFileName = if hasImageExt then string.lower(baseName) else (lowerStem .. ".png")
		for _, folder in { Icons.Folder, "assets/icons" } do
			if folder ~= "" then
				addUniqueCandidate(candidates, seen, folder .. "/" .. fileName)
				if lowerFileName ~= fileName then
					addUniqueCandidate(candidates, seen, folder .. "/" .. lowerFileName)
				end
			end
		end
		addUniqueCandidate(candidates, seen, fileName)
		if lowerFileName ~= fileName then
			addUniqueCandidate(candidates, seen, lowerFileName)
		end
	else
		local safeName = Serializer.sanitizeFileName(normalized)
		if safeName ~= "" then
			local safeLower = string.lower(safeName)
			local tryLower = safeLower ~= safeName
			for _, ext in { ".png", ".jpg" } do
				for _, folder in { Icons.Folder, "assets/icons" } do
					if folder ~= "" then
						addUniqueCandidate(candidates, seen, folder .. "/" .. safeName .. ext)
						if tryLower then
							addUniqueCandidate(candidates, seen, folder .. "/" .. safeLower .. ext)
						end
					end
				end
				addUniqueCandidate(candidates, seen, safeName .. ext)
				if tryLower then
					addUniqueCandidate(candidates, seen, safeLower .. ext)
				end
			end
		end
	end

	return candidates, lowerStem
end

local function deriveCacheFileName(url: string, extOverride: string?): string
	local filePart = string.match(url, "/([^/%?]+)%??") or "icon"
	local stem = string.gsub(string.gsub(filePart, "%.[Pp][Nn][Gg]$", ""), "%.[Jj][Pp][Ee]?[Gg]$", "")
	local safeStem = Serializer.sanitizeFileName(stem)
	if safeStem == "" then
		safeStem = "icon"
	end

	-- Split FNV-1a prime 16777619 = 2^24 + 403 so 32-bit products stay within IEEE-754 53-bit exact integers.
	local hash = 2166136261
	for i = 1, #url do
		hash = bit32.bxor(hash, string.byte(url, i))
		hash = (bit32.lshift(hash, 24) + hash * 403) % 4294967296
	end
	return string.format("%s_%08x%s", safeStem, hash, extOverride or ".png")
end

local function enqueuePending(iconSource: string, onResolved: (assetId: string) -> (), ownerInstance: Instance?)
	if ownerInstance ~= nil then
		for _, existing in Icons._pending do
			if existing.owner == ownerInstance then
				existing.iconSource = iconSource
				existing.onResolved = onResolved
				return
			end
		end
	end
	table.insert(Icons._pending, {
		iconSource = iconSource,
		onResolved = onResolved,
		owner = ownerInstance,
	})
end

local function retryPending()
	if #Icons._pending == 0 then
		return
	end
	local snapshot = table.clone(Icons._pending)
	table.clear(Icons._pending)
	for _, entry in snapshot do
		if entry.owner == nil or entry.owner.Parent ~= nil then
			Icons.resolveAsync(entry.iconSource, entry.onResolved, entry.owner)
		end
	end
end

function Icons.clearPending()
	table.clear(Icons._pending)
	table.clear(Icons.inFlight)
	table.clear(Icons._verifiedLocalFiles)
end

function Icons.register(name: string, source: string)
	if type(name) ~= "string" or name == "" or type(source) ~= "string" or source == "" then
		return
	end
	local key = string.lower((string.gsub(name, "^%s*(.-)%s*$", "%1")))
	if key == "" then
		return
	end
	Icons.customIcons[key] = source
	Icons.resolvedCache[name] = nil
	Icons.resolvedCache[key] = nil
	retryPending()
end

function Icons.setFolder(folderPath: string)
	local normalized = Services.normalizeRelativePath(folderPath)
	if normalized ~= Icons.Folder then
		Icons.Folder = normalized
		table.clear(Icons.resolvedCache)
		table.clear(Icons._verifiedLocalFiles)
		retryPending()
	end
end

function Icons.setBaseUrl(baseUrl: string?)
	local nextUrl: string? = nil
	if baseUrl ~= nil and baseUrl ~= "" then
		if string.sub(baseUrl, -1) == "/" then
			nextUrl = baseUrl
		else
			nextUrl = baseUrl .. "/"
		end
	end
	if nextUrl ~= Icons.BaseUrl then
		Icons.BaseUrl = nextUrl
		table.clear(Icons.resolvedCache)
		retryPending()
	end
end

function Icons.registerEmbedded(name: string, base64Data: string, extension: string?)
	if type(name) ~= "string" or name == "" or type(base64Data) ~= "string" or base64Data == "" then
		return
	end
	local key = string.lower((string.gsub(name, "^%s*(.-)%s*$", "%1")))
	if key == "" then
		return
	end
	local ext = if type(extension) == "string" and extension ~= ""
		then (if string.sub(extension, 1, 1) == "." then string.lower(extension) else ("." .. string.lower(extension)))
		else ".png"
	Icons.embeddedAssets[key] = {
		base64 = base64Data,
		ext = ext,
	}
	Icons.resolvedCache[name] = nil
	Icons.resolvedCache[key] = nil
	retryPending()
end

local function getEmbeddedEntry(stem: string): EmbeddedAssetEntry?
	local customEntry = Icons.embeddedAssets[stem]
	if customEntry ~= nil then
		return customEntry
	end
	local builtinBase64 = BuiltinIcons[stem]
	if builtinBase64 ~= nil then
		return {
			base64 = builtinBase64,
			ext = ".png",
		}
	end
	return nil
end

local function resolveEmbeddedStem(iconSource: string, embeddedStem: string, targetFolder: string): string?
	local entry = getEmbeddedEntry(embeddedStem)
	if entry == nil then
		return nil
	end
	local embeddedPath = targetFolder .. "/" .. embeddedStem .. entry.ext
	local existingAssetId = tryResolveLocalFile(embeddedPath)
	if existingAssetId then
		Icons.resolvedCache[iconSource] = existingAssetId
		Icons.resolvedCache[embeddedStem] = existingAssetId
		return existingAssetId
	end

	local imageBytes = Services.base64Decode(entry.base64)
	if detectImageExtension(imageBytes) ~= nil and Services.FileSystem.ensureFolderTree(targetFolder) then
		local okWrite = Services.FileSystem.safeWriteFile(embeddedPath, imageBytes)
		if okWrite then
			Icons._verifiedLocalFiles[embeddedPath] = true
			local assetId = Services.getCustomAsset(embeddedPath)
			if assetId ~= "" then
				Icons.resolvedCache[iconSource] = assetId
				Icons.resolvedCache[embeddedStem] = assetId
				return assetId
			end
		end
	end
	return nil
end

function Icons.resolveAsync(iconSource: string?, onResolved: (assetId: string) -> (), ownerInstance: Instance?)
	if type(iconSource) ~= "string" or iconSource == "" then
		return
	end

	local cached = Icons.resolvedCache[iconSource]
	if cached then
		onResolved(cached)
		return
	end

	local normalized = normalizePath(iconSource)
	if normalized == "" then
		return
	end

	local customOverride = Icons.customIcons[string.lower(normalized)]
	if customOverride ~= nil and string.lower(customOverride) ~= string.lower(normalized) then
		Icons.resolveAsync(customOverride, function(assetId: string)
			Icons.resolvedCache[iconSource] = assetId
			onResolved(assetId)
		end, ownerInstance)
		return
	end

	if string.sub(normalized, 1, 13) == "rbxassetid://" or string.sub(normalized, 1, 11) == "rbxasset://" then
		Icons.resolvedCache[iconSource] = normalized
		onResolved(normalized)
		return
	end

	local targetFolder = if Icons.Folder ~= "" then Icons.Folder else "DevoidUI/icons"
	local isHttpUrl = string.sub(normalized, 1, 8) == "https://" or string.sub(normalized, 1, 7) == "http://"
	local targetUrl: string? = nil
	local localCachePath: string? = nil

	if isHttpUrl then
		targetUrl = normalized
		local lowerUrl = string.lower(string.match(normalized, "^([^%?]+)") or normalized)
		local hintExt = if string.sub(lowerUrl, -4) == ".jpg" or string.sub(lowerUrl, -5) == ".jpeg" then ".jpg" else ".png"
		local resolvedCachePath = targetFolder .. "/" .. deriveCacheFileName(normalized, hintExt)
		localCachePath = resolvedCachePath
		local cachedAssetId = tryResolveLocalFile(resolvedCachePath)
		if cachedAssetId then
			Icons.resolvedCache[iconSource] = cachedAssetId
			onResolved(cachedAssetId)
			return
		end
	else
		local lowerNormalized = string.lower(normalized)
		local hasImageExt = string.sub(lowerNormalized, -4) == ".png"
			or string.sub(lowerNormalized, -4) == ".jpg"
			or string.sub(lowerNormalized, -5) == ".jpeg"
		local hasSlash = string.find(normalized, "/", 1, true) ~= nil
		local candidates, lowerStem = collectLocalCandidates(normalized, hasImageExt, hasSlash)

		if Services.FileSystem.isFile ~= nil and Services.FileSystem.readFile ~= nil then
			for _, candidatePath in candidates do
				local assetId = tryResolveLocalFile(candidatePath)
				if assetId then
					Icons.resolvedCache[iconSource] = assetId
					onResolved(assetId)
					return
				end
			end
		end

		local embeddedStem = if getEmbeddedEntry(lowerStem) ~= nil
			then lowerStem
			else (if Icons.BaseUrl == nil then ICON_ALIASES[lowerStem] else nil)
		if embeddedStem then
			local embeddedAssetId = resolveEmbeddedStem(iconSource, embeddedStem, targetFolder)
			if embeddedAssetId then
				onResolved(embeddedAssetId)
				return
			end
		end

		-- 1-2 character strings without paths/extensions represent text glyphs, not remote icon names.
		if not hasImageExt and not hasSlash and #normalized <= 2 then
			return
		end

		if not hasImageExt and not hasSlash then
			local safeName = Serializer.sanitizeFileName(normalized)
			if safeName ~= "" then
				localCachePath = targetFolder .. "/" .. safeName .. ".png"
				if Icons.BaseUrl ~= nil then
					targetUrl = Icons.BaseUrl .. safeName .. ".png"
				end
			end
		end
	end

	if not targetUrl or not localCachePath then
		if not isHttpUrl then
			enqueuePending(iconSource, onResolved, ownerInstance)
		end
		return
	end

	-- Deduplicate concurrent downloads for identical icon keys.
	local waiters = Icons.inFlight[iconSource]
	if waiters then
		table.insert(waiters, onResolved)
		return
	end

	local fallbackAliasStem = if not isHttpUrl then ICON_ALIASES[string.lower(normalized)] else nil
	local newWaiters = { onResolved }
	Icons.inFlight[iconSource] = newWaiters

	task.spawn(function()
		local ok, body = Services.httpGetBinary(targetUrl :: string)
		Icons.inFlight[iconSource] = nil

		local detectedExt = if ok then detectImageExtension(body) else nil
		if not ok or detectedExt == nil then
			if fallbackAliasStem ~= nil and getEmbeddedEntry(fallbackAliasStem) ~= nil then
				local fallbackAssetId = resolveEmbeddedStem(iconSource, fallbackAliasStem, targetFolder)
				if fallbackAssetId then
					for _, callback in newWaiters do
						callback(fallbackAssetId)
					end
				end
			end
			return
		end

		local resolvedCachePath = if isHttpUrl
			then (targetFolder .. "/" .. deriveCacheFileName(targetUrl :: string, detectedExt))
			else (localCachePath :: string)

		if not Services.FileSystem.ensureFolderTree(targetFolder) then
			return
		end
		local okWrite = Services.FileSystem.safeWriteFile(resolvedCachePath, body)
		if not okWrite then
			return
		end
		Icons._verifiedLocalFiles[resolvedCachePath] = true

		local assetId = Services.getCustomAsset(resolvedCachePath)
		if assetId == "" then
			return
		end
		Icons.resolvedCache[iconSource] = assetId

		for _, callback in newWaiters do
			callback(assetId)
		end
	end)
end

if BuiltinBrand.LogoBase64 ~= "" then
	Icons.registerEmbedded(BuiltinBrand.LogoName, BuiltinBrand.LogoBase64, BuiltinBrand.LogoExtension)
end

return Icons
