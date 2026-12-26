--!strict

local Registry = require("../../Core/Registry")
local Layout = require("../../Core/Layout")
local Theme = require("../../Core/Theme")
local Overlay = require("../../Core/Overlay")
local Common = require("../Common")

local Shared = {}

export type WidgetContext = {
	library: any,
	tab: any,
	groupbox: GuiObject,
	groupboxTitle: string,
	container: GuiObject,
	nextOrder: () -> number,
}

function Shared.destroyPopoverFrame(frame: Frame?)
	if frame ~= nil then
		Theme.unbindSubtree(frame)
		if frame.Parent ~= nil then
			frame:Destroy()
		end
	end
end

function Shared.dismissRegisteredPopover(popover: Frame?, closeFn: (() -> ())?)
	if popover ~= nil and closeFn ~= nil then
		Overlay.unregisterPopover(popover)
		closeFn()
	end
end

function Shared.cancelActiveKeyPickerListener()
	if Registry.listeningKeyPicker ~= nil and Registry.listeningKeyPicker.cancel then
		Registry.listeningKeyPicker.cancel()
		Registry.listeningKeyPicker = nil
	end
end

function Shared.registerSearchEntry(
	widgetContext: WidgetContext,
	labelText: string,
	rowInstance: GuiObject
): Registry.SearchEntry?
	if not widgetContext.tab then
		return nil
	end
	local keywords = string.lower(labelText .. " " .. widgetContext.groupboxTitle .. " " .. (widgetContext.tab.Name or ""))
	local entry: Registry.SearchEntry = {
		tab = widgetContext.tab,
		groupbox = widgetContext.groupbox,
		rowInstance = rowInstance,
		keywords = keywords,
		tokens = Common.tokenizeWords(keywords),
	}
	table.insert(Registry.searchEntries, entry)
	return entry
end

function Shared.updateSearchEntry(
	widgetContext: WidgetContext,
	entry: Registry.SearchEntry?,
	labelText: string
)
	if entry == nil or not widgetContext.tab then
		return
	end
	local keywords = string.lower(labelText .. " " .. widgetContext.groupboxTitle .. " " .. (widgetContext.tab.Name or ""))
	entry.keywords = keywords
	entry.tokens = Common.tokenizeWords(keywords)
end

function Shared.applyOptionalTypography(
	targets: { GuiObject },
	textSize: number?,
	fontRole: string?
)
	for _, target in targets do
		if fontRole ~= nil then
			Theme.registerFont(target, fontRole)
		end
		if textSize ~= nil then
			-- Suppress global layout broadcast during construction; each widget runs its own initial sync.
			Theme.setInstanceTextSize(target, textSize, true)
		end
	end
end

function Shared.setTargetsTextSize(targets: { GuiObject }, textSize: number?, syncLayout: (() -> ())?): boolean
	local allSucceeded = true
	for _, target in targets do
		if not Theme.setInstanceTextSize(target, textSize, syncLayout ~= nil) then
			allSucceeded = false
		end
	end
	if syncLayout ~= nil then
		syncLayout()
	end
	return allSucceeded
end

function Shared.bindAttachmentRowLayout(row: GuiObject, primaryLabel: TextLabel, attachments: Frame): () -> ()
	local lastRowHeight = -1
	local function syncLayout()
		local minRowHeight = Layout.getDensityMetrics().rowMinHeight
		local rowHeight = Common.computeLineHeight(primaryLabel.TextSize, 6, minRowHeight)
		if rowHeight == lastRowHeight then
			return
		end
		lastRowHeight = rowHeight
		row.Size = UDim2.new(1, 0, 0, rowHeight)
		attachments.Size = UDim2.fromOffset(0, Common.computeLineHeight(primaryLabel.TextSize, 4, math.max(16, minRowHeight - 2)))
	end
	syncLayout()
	Theme.registerTextLayoutCallback(row, syncLayout)
	return syncLayout
end

function Shared.bindTitledBoxLayout(
	row: Frame,
	titleLabel: TextLabel?,
	boxOuter: GuiObject,
	resolveBoxTextSize: () -> number,
	onPostSync: (() -> ())?
): () -> ()
	local lastRowHeight = -1
	local lastBoxHeight = -1
	local lastTitleHeight = -1
	local function syncLayout()
		local titleHeight = if titleLabel then Common.computeLineHeight(titleLabel.TextSize, 3, 15) else 0
		local boxHeight = Common.computeLineHeight(resolveBoxTextSize(), 8, Layout.getDensityMetrics().boxMinHeight)
		local boxY = if titleLabel then titleHeight + 3 else 0
		local rowHeight = boxY + boxHeight

		local titleChanged = titleHeight ~= lastTitleHeight
		if titleChanged and titleLabel then
			lastTitleHeight = titleHeight
			titleLabel.Size = UDim2.new(1, 0, 0, titleHeight)
		end
		if boxHeight ~= lastBoxHeight or titleChanged then
			lastBoxHeight = boxHeight
			boxOuter.Size = UDim2.new(1, 0, 0, boxHeight)
			boxOuter.Position = UDim2.fromOffset(0, boxY)
		end
		if rowHeight ~= lastRowHeight then
			lastRowHeight = rowHeight
			row.Size = UDim2.new(1, 0, 0, rowHeight)
		end
		if onPostSync ~= nil then
			onPostSync()
		end
	end
	syncLayout()
	Theme.registerTextLayoutCallback(row, syncLayout)
	return syncLayout
end

return Shared
