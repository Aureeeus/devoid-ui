--!strict

-- Isolate SUNC executor globals and official aliases once at the adapter boundary.
local clonerefApi: any = cloneref or clonereference
local gethuiApi: any = gethui or get_hidden_gui
local getcustomassetApi: any = if type(getcustomasset) == "function"
	then getcustomasset
	elseif type(getsynasset) == "function" then getsynasset
	else nil
local httpLib: any = http
local getgenvApi: any = if type(getgenv) == "function" then getgenv else nil

local function safeGetGlobalEnv(): { [string]: any }?
	if getgenvApi == nil then
		return nil
	end
	local ok, env = pcall(getgenvApi)
	if ok and type(env) == "table" then
		return env
	end
	return nil
end

local function resolveRequestApi(): any?
	if type(request) == "function" then
		return request
	end
	if type(http_request) == "function" then
		return http_request
	end
	if type(httpLib) == "table" then
		local okHttp, httpRequestFn = pcall(function()
			return httpLib.request
		end)
		if okHttp and type(httpRequestFn) == "function" then
			return httpRequestFn
		end
	end
	local globalEnv = safeGetGlobalEnv()
	if globalEnv ~= nil then
		local okGenvReq, genvRequestFn = pcall(function()
			return globalEnv.httprequest
		end)
		if okGenvReq and type(genvRequestFn) == "function" then
			return genvRequestFn
		end
	end
	return nil
end

local requestApi: any = resolveRequestApi()
local isfolderApi: any = if type(isfolder) == "function" then isfolder else nil
local makefolderApi: any = if type(makefolder) == "function" then makefolder else nil
local isfileApi: any = if type(isfile) == "function" then isfile else nil
local readfileApi: any = if type(readfile) == "function" then readfile else nil
local writefileApi: any = if type(writefile) == "function" then writefile else nil
local delfileApi: any = if type(delfile) == "function" then delfile else nil
local listfilesApi: any = if type(listfiles) == "function" then listfiles else nil
local setclipboardApi: any = setclipboard or toclipboard
local drawingApi: any = Drawing
local drawingNewApi: any = if drawingApi ~= nil then drawingApi.new else nil
local cryptApi: any = crypt
local nativeBase64Decode: any = (if type(cryptApi) == "table" then cryptApi.base64decode else nil) or base64decode

local function cloneService<T>(serviceName: string): T
	local service = game:GetService(serviceName)
	if clonerefApi ~= nil then
		return (clonerefApi(service) :: any) :: T
	end
	return (service :: any) :: T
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
	return nil
end

function Services.mountScreenGui(screenGui: ScreenGui): Instance?
	local candidate = Services.getGuiParent()
	if candidate ~= nil then
		pcall(function()
			screenGui.Parent = candidate
		end)
	end
	return screenGui.Parent
end

function Services.hasCustomAsset(): boolean
	return getcustomassetApi ~= nil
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
	local activeRequest = requestApi or resolveRequestApi()
	if activeRequest == nil then
		return false, ""
	end
	requestApi = activeRequest
	local ok, response = pcall(activeRequest, {
		Url = url,
		Method = "GET",
	})
	if ok and type(response) == "table" and type(response.Body) == "string" then
		local statusCode = response.StatusCode
		local hasValidStatus = type(statusCode) == "number" and statusCode >= 200 and statusCode <= 299
		if hasValidStatus or response.Success == true then
			return true, response.Body
		end
	end
	return false, ""
end

function Services.normalizeRelativePath(rawPath: string?): string
	if type(rawPath) ~= "string" then
		return ""
	end
	local forward = string.gsub(rawPath, "\\", "/")
	local segments: { string } = {}
	for _, segment in string.split(forward, "/") do
		local trimmed = string.gsub(segment, "^%s*(.-)%s*$", "%1")
		if trimmed == "" or trimmed == "." then
			continue
		elseif trimmed == ".." then
			-- Prevent path traversal outside the executor workspace root.
			if #segments > 0 then
				table.remove(segments)
			end
		else
			table.insert(segments, trimmed)
		end
	end
	return table.concat(segments, "/")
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

function FileSystem.canReadWrite(): boolean
	return isfolderApi ~= nil
		and makefolderApi ~= nil
		and isfileApi ~= nil
		and readfileApi ~= nil
		and writefileApi ~= nil
end

function FileSystem.isAvailable(): boolean
	return FileSystem.canReadWrite()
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
	local normalized = Services.normalizeRelativePath(folderPath)
	if normalized == "" then
		return true
	end
	if FileSystem._verifiedFolders[normalized] then
		return true
	end
	local current = ""
	for _, segment in string.split(normalized, "/") do
		if segment == "" then
			continue
		end
		current = if current == "" then segment else (current .. "/" .. segment)
		if not FileSystem._verifiedFolders[current] then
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
			FileSystem._verifiedFolders[current] = true
		end
	end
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
	if nativeBase64Decode == nil then
		return ""
	end
	local ok, decoded = pcall(nativeBase64Decode, encoded)
	if ok and type(decoded) == "string" then
		return decoded
	end
	return ""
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
	return safeGetGlobalEnv()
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

function Services.reset()
	guiParentOverride = nil
	table.clear(FileSystem._verifiedFolders)
	table.clear(textBoundsParamsPool)
end

return Services
