--!strict

-- Isolate SUNC executor globals and cross-executor aliases once at the adapter boundary.
local clonerefApi: any = cloneref or clonereference
local gethuiApi: any = gethui or get_hidden_gui
local getcustomassetApi: any = getcustomasset or getsynasset
local httpLib: any = http
local requestApi: any = request or http_request or (if type(httpLib) == "table" then httpLib.request else nil)
local isfolderApi: any = isfolder
local makefolderApi: any = makefolder
local isfileApi: any = isfile
local readfileApi: any = readfile
local writefileApi: any = writefile
local delfileApi: any = delfile or deletefile
local listfilesApi: any = listfiles
local setclipboardApi: any = setclipboard or toclipboard
local getgenvApi: any = getgenv
local drawingApi: any = Drawing
local drawingNewApi: any = if drawingApi ~= nil then drawingApi.new else nil
local cryptApi: any = crypt
local base64Lib: any = base64
local nativeBase64Decode: any = (
	if type(cryptApi) == "table"
		then (
			cryptApi.base64decode
			or cryptApi.base64_decode
			or (if type(cryptApi.base64) == "table" then cryptApi.base64.decode else nil)
		)
		else nil
)
	or base64decode
	or base64_decode
	or (if type(base64Lib) == "table" then base64Lib.decode else nil)

local function cloneService<T>(serviceName: string): T
	local service = game:GetService(serviceName)
	if clonerefApi ~= nil then
		return (clonerefApi(service) :: any) :: T
	end
	return (service :: any) :: T
end

local BASE64_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local base64Lookup: { number }? = nil

local function getBase64Lookup(): { number }
	if base64Lookup ~= nil then
		return base64Lookup
	end
	local lookup = table.create(256, -1)
	for index = 1, #BASE64_ALPHABET do
		lookup[string.byte(BASE64_ALPHABET, index)] = index - 1
	end
	base64Lookup = lookup
	return lookup
end

local Services = {
	Players = cloneService("Players") :: Players,
	Teams = cloneService("Teams") :: Teams,
	UserInputService = cloneService("UserInputService") :: UserInputService,
	GuiService = cloneService("GuiService") :: GuiService,
	TweenService = cloneService("TweenService") :: TweenService,
	HttpService = cloneService("HttpService") :: HttpService,
	Lighting = cloneService("Lighting") :: Lighting,
	TextService = cloneService("TextService") :: TextService,
	RunService = cloneService("RunService") :: RunService,
}

local guiParentOverride: Instance? = nil

function Services.setGuiParentOverride(container: Instance?)
	guiParentOverride = container
end

local function getPlayerGui(waitForChildIfMissing: boolean): Instance?
	local localPlayer: any = Services.Players.LocalPlayer
	if localPlayer == nil then
		return nil
	end
	local playerGui: Instance? = nil
	if type(localPlayer.FindFirstChildOfClass) == "function" then
		local ok, found = pcall(localPlayer.FindFirstChildOfClass, localPlayer, "PlayerGui")
		if ok and found ~= nil then
			playerGui = found
		end
	end
	if playerGui == nil and waitForChildIfMissing and type(localPlayer.WaitForChild) == "function" then
		local ok, found = pcall(localPlayer.WaitForChild, localPlayer, "PlayerGui", 5)
		if ok and found ~= nil then
			playerGui = found
		end
	end
	return playerGui
end

function Services.getGuiParent(): Instance?
	if guiParentOverride ~= nil then
		return guiParentOverride
	end
	if gethuiApi ~= nil then
		local ok, container = pcall(gethuiApi)
		if ok and container ~= nil then
			return container
		end
	end
	local okCore, coreGui = pcall(cloneService, "CoreGui")
	if okCore and coreGui ~= nil then
		return coreGui :: Instance
	end
	return getPlayerGui(false)
end

function Services.mountScreenGui(screenGui: ScreenGui): Instance?
	local candidate = Services.getGuiParent()
	if candidate ~= nil then
		local ok = pcall(function()
			screenGui.Parent = candidate
		end)
		if ok and screenGui.Parent ~= nil then
			return screenGui.Parent
		end
	end
	local playerGui = getPlayerGui(true)
	if playerGui ~= nil then
		pcall(function()
			screenGui.Parent = playerGui
		end)
	end
	return screenGui.Parent
end

function Services.getCustomAsset(filePath: string): string
	if getcustomassetApi == nil then
		return ""
	end
	local ok, result = pcall(getcustomassetApi, filePath)
	if ok and type(result) == "string" and result ~= "" then
		return result
	end
	return ""
end

function Services.httpGetBinary(url: string): (boolean, string)
	if requestApi ~= nil then
		local ok, response = pcall(requestApi, {
			Url = url,
			Method = "GET",
		})
		if ok and type(response) == "table" and type(response.Body) == "string" then
			local succeeded = response.Success == true
				or (response.Success == nil and type(response.StatusCode) == "number" and response.StatusCode >= 200 and response.StatusCode < 300)
			if succeeded then
				return true, response.Body
			end
		end
		return false, ""
	end

	local okHttp, body = pcall(function()
		return (game :: any):HttpGet(url)
	end)
	if okHttp and type(body) == "string" and #body > 0 then
		return true, body
	end
	return false, ""
end

local function normalizeFolderPath(rawPath: string): string
	local trimmed = string.gsub(rawPath, "^%s*(.-)%s*$", "%1")
	local forward = string.gsub(trimmed, "\\", "/")
	local stripped = string.gsub(forward, "^%./+", "")
	return (string.gsub(stripped, "/+$", ""))
end

local FileSystem = {
	isFolder = isfolderApi :: ((path: string) -> boolean)?,
	makeFolder = makefolderApi :: ((path: string) -> ())?,
	isFile = isfileApi :: ((path: string) -> boolean)?,
	readFile = readfileApi :: ((path: string) -> string)?,
	writeFile = writefileApi :: ((path: string, contents: string) -> ())?,
	deleteFile = delfileApi :: ((path: string) -> ())?,
	listFiles = listfilesApi :: ((path: string) -> { string })?,
	_verifiedFolders = {} :: { [string]: boolean },
}

function FileSystem.isAvailable(): boolean
	return isfolderApi ~= nil
		and makefolderApi ~= nil
		and isfileApi ~= nil
		and readfileApi ~= nil
		and writefileApi ~= nil
		and delfileApi ~= nil
		and listfilesApi ~= nil
end

function FileSystem.safeIsFile(filePath: string): boolean
	if isfileApi == nil then
		return false
	end
	local ok, exists = pcall(isfileApi, filePath)
	return ok and exists == true
end

function FileSystem.ensureFolderTree(folderPath: string): boolean
	if isfolderApi == nil or makefolderApi == nil then
		return false
	end
	local normalized = normalizeFolderPath(folderPath)
	if normalized == "" then
		return true
	end
	if FileSystem._verifiedFolders[normalized] then
		local okCached, existsCached = pcall(isfolderApi, normalized)
		if okCached and existsCached then
			return true
		end
	end
	local current = ""
	for _, segment in string.split(normalized, "/") do
		if segment == "" then
			continue
		end
		current = if current == "" then segment else (current .. "/" .. segment)
		local okCheck, exists = pcall(isfolderApi, current)
		if not okCheck then
			return false
		end
		if not exists then
			local okMake = pcall(makefolderApi, current)
			if not okMake then
				return false
			end
		end
	end
	FileSystem._verifiedFolders[normalized] = true
	return true
end

function FileSystem.safeReadFile(filePath: string): (boolean, string)
	if readfileApi == nil or isfileApi == nil then
		return false, "Filesystem API unavailable"
	end
	if not FileSystem.safeIsFile(filePath) then
		return false, "File not found"
	end
	local ok, contents = pcall(readfileApi, filePath)
	if not ok or type(contents) ~= "string" then
		return false, "Failed to read file"
	end
	return true, contents
end

function FileSystem.safeWriteFile(filePath: string, contents: string): (boolean, string?)
	if writefileApi == nil then
		return false, "Filesystem API unavailable"
	end
	local ok, err = pcall(writefileApi, filePath, contents)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

function FileSystem.safeDeleteFile(filePath: string): (boolean, string?)
	if delfileApi == nil or isfileApi == nil then
		return false, "Filesystem API unavailable"
	end
	if not FileSystem.safeIsFile(filePath) then
		return false, "File not found"
	end
	local ok, err = pcall(delfileApi, filePath)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

function FileSystem.listJsonNames(folderPath: string): { string }
	if listfilesApi == nil then
		return {}
	end
	if not FileSystem.ensureFolderTree(folderPath) then
		return {}
	end
	local okList, files = pcall(listfilesApi, folderPath)
	if not okList or type(files) ~= "table" then
		return {}
	end
	local names: { string } = {}
	for _, fullPath in files do
		if type(fullPath) ~= "string" then
			continue
		end
		if isfolderApi ~= nil then
			local okDir, isDir = pcall(isfolderApi, fullPath)
			if okDir and isDir then
				continue
			end
		end
		local normalized = string.gsub(fullPath, "\\", "/")
		local matchName = string.match(normalized, "/([^/]+)%.json$") or string.match(normalized, "^([^/]+)%.json$")
		if matchName then
			table.insert(names, matchName)
		end
	end
	table.sort(names)
	return names
end

Services.FileSystem = FileSystem

function Services.base64Decode(encoded: string): string
	if nativeBase64Decode ~= nil then
		local ok, decoded = pcall(nativeBase64Decode, encoded)
		if ok and type(decoded) == "string" then
			return decoded
		end
		return ""
	end

	local encodedLength = #encoded
	if encodedLength == 0 or encodedLength % 4 ~= 0 then
		return ""
	end

	local paddingBytes = 0
	if string.byte(encoded, encodedLength) == 61 then
		paddingBytes = 1
		if string.byte(encoded, encodedLength - 1) == 61 then
			paddingBytes = 2
		end
	end

	local outputLength = (encodedLength // 4) * 3 - paddingBytes
	if outputLength <= 0 then
		return ""
	end

	local lookup = getBase64Lookup()
	local outputBuffer = buffer.create(outputLength)
	local writeOffset = 0
	for readOffset = 1, encodedLength, 4 do
		local value1 = lookup[string.byte(encoded, readOffset) or 0] or -1
		local value2 = lookup[string.byte(encoded, readOffset + 1) or 0] or -1
		if value1 < 0 or value2 < 0 then
			return ""
		end

		local byte3Char = string.byte(encoded, readOffset + 2)
		local byte4Char = string.byte(encoded, readOffset + 3)
		local value3 = if byte3Char == 61 then -1 else (lookup[byte3Char or 0] or -1)
		local value4 = if byte4Char == 61 then -1 else (lookup[byte4Char or 0] or -1)

		if byte3Char ~= 61 and value3 < 0 then
			return ""
		end
		if byte4Char ~= 61 and value4 < 0 then
			return ""
		end

		buffer.writeu8(outputBuffer, writeOffset, bit32.bor(bit32.lshift(value1, 2), bit32.rshift(value2, 4)))
		writeOffset += 1

		if value3 >= 0 and writeOffset < outputLength then
			buffer.writeu8(outputBuffer, writeOffset, bit32.band(bit32.bor(bit32.lshift(value2, 4), bit32.rshift(value3, 2)), 255))
			writeOffset += 1
		end
		if value4 >= 0 and writeOffset < outputLength then
			buffer.writeu8(outputBuffer, writeOffset, bit32.band(bit32.bor(bit32.lshift(value3, 6), value4), 255))
			writeOffset += 1
		end
	end

	return buffer.tostring(outputBuffer)
end

function Services.copyToClipboard(text: string): boolean
	if setclipboardApi == nil then
		return false
	end
	local ok = pcall(setclipboardApi, text)
	return ok
end

function Services.createDrawing(kind: string): any?
	if drawingNewApi == nil then
		return nil
	end
	local ok, drawingObject = pcall(drawingNewApi, kind)
	if ok and drawingObject ~= nil then
		return drawingObject
	end
	return nil
end

function Services.destroyDrawing(drawingObject: any)
	if drawingObject == nil then
		return
	end
	if type(drawingObject.Destroy) == "function" then
		pcall(drawingObject.Destroy, drawingObject)
	elseif type(drawingObject.Remove) == "function" then
		pcall(drawingObject.Remove, drawingObject)
	end
end

function Services.getGlobalEnv(): { [string]: any }?
	if getgenvApi == nil then
		return nil
	end
	local ok, env = pcall(getgenvApi)
	if ok and type(env) == "table" then
		return env
	end
	return nil
end

local textBoundsParamsPool: { GetTextBoundsParams } = {}

function Services.measureTextWidth(text: string, fontFace: Font, textSize: number): number?
	local activeParams: GetTextBoundsParams
	local pooledParams = table.remove(textBoundsParamsPool)
	if pooledParams then
		activeParams = pooledParams
	else
		local okCreate, created = pcall(Instance.new, "GetTextBoundsParams")
		if not okCreate or not created then
			return nil
		end
		activeParams = created :: GetTextBoundsParams
		activeParams.Width = 10000
	end

	activeParams.Text = text
	activeParams.Font = fontFace
	activeParams.Size = textSize

	local okMeasure, bounds = pcall(Services.TextService.GetTextBoundsAsync, Services.TextService, activeParams)
	if #textBoundsParamsPool < 4 then
		table.insert(textBoundsParamsPool, activeParams)
	end
	if okMeasure and bounds and type(bounds.X) == "number" then
		return bounds.X
	end
	return nil
end

return Services
