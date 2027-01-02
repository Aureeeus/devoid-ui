--!strict

local Services = require("./Services")

local FontLoader = {}

local GLOBAL_CACHE_KEY = "_DevoidUiCozetteVectorFont"
local FONT_FOLDER = "devoid/fonts"
local TTF_PATH = "devoid/fonts/CozetteVector.ttf"
local JSON_PATH = "devoid/fonts/CozetteVector.json"
local MIN_FONT_BYTES = 1024

local CANDIDATE_URLS: { string } = {
	"https://github.com/the-moonwitch/Cozette/releases/download/v.3.0.0/CozetteVector.ttf",
	"https://github.com/slavfox/Cozette/releases/latest/download/CozetteVector.ttf",
}

local VALID_FONT_HEADERS: { [string]: boolean } = {
	["\0\1\0\0"] = true,
	["true"] = true,
	["ttcf"] = true,
	["OTTO"] = true,
}

local function isValidFontBytes(data: any): boolean
	if type(data) ~= "string" or #data < MIN_FONT_BYTES then
		return false
	end
	local header = string.sub(data, 1, 4)
	return VALID_FONT_HEADERS[header] == true
end

function FontLoader.loadCozetteVector(): Font?
	local globalEnv = Services.getGlobalEnv()
	if globalEnv ~= nil then
		local okCache, cachedFont = pcall(function()
			return globalEnv[GLOBAL_CACHE_KEY]
		end)
		if okCache and typeof(cachedFont) == "Font" then
			return cachedFont :: Font
		end
	end

	if not Services.FileSystem.canReadWrite() or not Services.hasCustomAsset() then
		return nil
	end

	if not Services.FileSystem.ensureFolderTree(FONT_FOLDER) then
		return nil
	end

	local okRead, cachedBytes = Services.FileSystem.safeReadFile(TTF_PATH)
	local hasValidTtf = okRead and isValidFontBytes(cachedBytes)

	if not hasValidTtf then
		for _, candidateUrl in CANDIDATE_URLS do
			local okHttp, body = Services.httpGetBinary(candidateUrl)
			if okHttp and isValidFontBytes(body) then
				local okWrite = Services.FileSystem.safeWriteFile(TTF_PATH, body)
				if okWrite then
					hasValidTtf = true
					break
				end
			end
		end
	end

	if not hasValidTtf then
		return nil
	end

	local ttfAsset = Services.getCustomAsset(TTF_PATH)
	if ttfAsset == "" then
		return nil
	end

	local okEncode, encodedJson = pcall(Services.HttpService.JSONEncode, Services.HttpService, {
		name = "CozetteVector",
		faces = {
			{
				name = "Regular",
				weight = 400,
				style = "normal",
				assetId = ttfAsset,
			},
		},
	})
	if not okEncode or type(encodedJson) ~= "string" or encodedJson == "" then
		return nil
	end

	-- Rewrite the family JSON every session so session-scoped getcustomasset URIs remain valid.
	local okWriteJson = Services.FileSystem.safeWriteFile(JSON_PATH, encodedJson)
	if not okWriteJson then
		return nil
	end

	local jsonAsset = Services.getCustomAsset(JSON_PATH)
	if jsonAsset == "" then
		return nil
	end

	local okFont, loadedFont = pcall(function()
		return Font.new(jsonAsset, Enum.FontWeight.Regular, Enum.FontStyle.Normal)
	end)
	if not okFont or typeof(loadedFont) ~= "Font" then
		return nil
	end

	if globalEnv ~= nil then
		pcall(function()
			globalEnv[GLOBAL_CACHE_KEY] = loadedFont
		end)
	end

	return loadedFont :: Font
end

return FontLoader
