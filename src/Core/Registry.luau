--!strict

export type SearchEntry = {
	tab: any,
	groupbox: GuiObject,
	rowInstance: GuiObject,
	keywords: string,
	tokens: { string },
}

export type KeybindEntry = {
	key: string,
	onInputBegan: () -> (),
	onInputEnded: () -> (),
}

export type ActivePopover = {
	container: GuiObject,
	anchor: GuiObject?,
	anchorButton: Enum.UserInputType?,
	close: () -> (),
}

export type ListeningKeyPicker = {
	onInput: (input: InputObject) -> (),
	cancel: () -> (),
}

export type ToastEntry = {
	queueIndex: number,
	dismissed: boolean,
	timerThread: thread?,
	dismiss: () -> (),
}

export type TextSizeBinding = {
	baseSize: number,
	role: string?,
	override: number?,
}

-- Consolidated mutable state in one table to conserve Luau's 200-register chunk limit.
local Registry = {
	screenGui = nil :: ScreenGui?,
	hudLayer = nil :: Frame?,
	overlayLayer = nil :: Frame?,
	toastLayer = nil :: Frame?,
	toastListLayout = nil :: UIListLayout?,
	watermarkFrame = nil :: Frame?,
	keybindFrame = nil :: Frame?,
	mainWindow = nil :: any,
	activeLoader = nil :: any,
	signals = {} :: { RBXScriptConnection },
	unloadCallbacks = {} :: { () -> () },
	-- Keep strong instance references so Roblox GC cannot evict unreferenced leaf UI proxies
	-- (e.g. HeaderRule, HeaderRuleRight, SpecularTopLine); stale entries are pruned on refresh and Unload.
	themeBindings = {} :: { [Instance]: { [string]: string } },
	themeTokenIndex = {} :: { [string]: { [Instance]: { [string]: boolean } } },
	surfaceBindings = {} :: { [Instance]: { [string]: string } },
	surfaceTokenIndex = {} :: { [string]: { [Instance]: { [string]: boolean } } },
	fontBindings = {} :: { [Instance]: string },
	fontRoleIndex = {} :: { [string]: { [Instance]: boolean } },
	textSizeBindings = {} :: { [Instance]: TextSizeBinding },
	textSizeRoleIndex = {} :: { [string]: { [Instance]: boolean } },
	textLayoutCallbacks = {} :: { [any]: () -> () },
	activeTweens = {} :: { [Instance]: any },
	blurEffect = nil :: BlurEffect?,
	activePopover = nil :: ActivePopover?,
	activeDrag = nil :: ((pointerX: number, pointerY: number) -> ())?,
	activeDragOwner = nil :: any,
	onDragEnd = nil :: (() -> ())?,
	viewportSize = nil :: Vector2?,
	onSearchShortcut = nil :: (() -> ())?,
	searchShortcutKey = Enum.KeyCode.K :: Enum.KeyCode?,
	searchShortcutModifier = Enum.KeyCode.LeftControl :: Enum.KeyCode?,
	listeningKeyPicker = nil :: ListeningKeyPicker?,
	activeTooltipTarget = nil :: GuiObject?,
	tooltipFrame = nil :: Frame?,
	tooltipLabel = nil :: TextLabel?,
	colorClipboard = nil :: Color3?,
	keybindBuckets = {} :: { [string]: { [KeybindEntry]: boolean } },
	keybindHudEntries = {} :: { [any]: any },
	dependencyBoxes = {} :: { any },
	dependencyWatchers = {} :: { [any]: { [any]: boolean } },
	playerDropdowns = {} :: { any },
	teamDropdowns = {} :: { any },
	isPlayerWatcherBound = false,
	isTeamWatcherBound = false,
	searchEntries = {} :: { SearchEntry },
	userHiddenRows = {} :: { [GuiObject]: boolean },
	compactSliders = false,
	lowercaseText = true,
	backdropDim = true,
	isUnloaded = false,
	keybindStyle = "Tactical" :: string,
	notificationPosition = "TopLeft" :: string,
	maxNotifications = 15,
	activeToastQueue = {} :: { [number]: ToastEntry },
	activeToastHead = 1,
	activeToastTail = 0,
	activeToastCount = 0,
	toastOrderCounter = 0,
	keybindListEnabled = false,
	keybindAutoHideEmpty = true,
	toggleKey = Enum.KeyCode.RightShift,
	zLayers = {
		Base = 1,
		Sidebar = 10,
		StickyHeader = 20,
		Hud = 30,
		Popover = 40,
		Modal = 50,
		Tooltip = 55,
		Toast = 60,
	},
}

function Registry.trackSignal(connection: RBXScriptConnection): RBXScriptConnection
	table.insert(Registry.signals, connection)
	return connection
end

function Registry.cancelTween(instance: Instance)
	local activeTween = Registry.activeTweens[instance]
	if activeTween ~= nil then
		-- Clear before Cancel() so synchronous/re-entrant Completed handlers never double-cancel.
		Registry.activeTweens[instance] = nil
		activeTween:Cancel()
	end
end

function Registry.cancelAllTweens()
	for instance, activeTween in Registry.activeTweens do
		Registry.activeTweens[instance] = nil
		activeTween:Cancel()
	end
end

function Registry.registerDependencyBox(boxEntry: any)
	table.insert(Registry.dependencyBoxes, boxEntry)
end

function Registry.bindDependencyWatchers(boxEntry: any, dependencies: { { any } })
	if boxEntry._watchedControls then
		for control in boxEntry._watchedControls do
			local watchers = Registry.dependencyWatchers[control]
			if watchers then
				watchers[boxEntry] = nil
				if next(watchers) == nil then
					Registry.dependencyWatchers[control] = nil
				end
			end
		end
	end

	local nextWatched: { [any]: boolean } = {}
	for _, rule in dependencies do
		local control = rule[1]
		if control ~= nil then
			nextWatched[control] = true
			local watchers = Registry.dependencyWatchers[control]
			if not watchers then
				watchers = {}
				Registry.dependencyWatchers[control] = watchers
			end
			watchers[boxEntry] = true
		end
	end
	boxEntry._watchedControls = nextWatched
end

function Registry.notifyDependents(control: any)
	local watchers = Registry.dependencyWatchers[control]
	if not watchers then
		return
	end
	for boxEntry in watchers do
		boxEntry:Update()
	end
end

function Registry.bindKeyEntry(entry: KeybindEntry, newKey: string)
	local previousBucket = Registry.keybindBuckets[entry.key]
	if previousBucket then
		previousBucket[entry] = nil
		if next(previousBucket) == nil then
			Registry.keybindBuckets[entry.key] = nil
		end
	end
	entry.key = newKey
	if newKey == "" or newKey == "None" then
		return
	end
	local bucket = Registry.keybindBuckets[newKey]
	if not bucket then
		bucket = {}
		Registry.keybindBuckets[newKey] = bucket
	end
	bucket[entry] = true
end

function Registry.beginDrag(
	owner: any,
	onMove: (pointerX: number, pointerY: number) -> (),
	onEnd: (() -> ())?
)
	local previousOnEnd = Registry.onDragEnd
	Registry.activeDrag = nil
	Registry.activeDragOwner = nil
	Registry.onDragEnd = nil
	if previousOnEnd ~= nil then
		previousOnEnd()
	end
	Registry.activeDragOwner = owner
	Registry.activeDrag = onMove
	Registry.onDragEnd = onEnd
end

function Registry.endDrag(expectedOwner: any?)
	if expectedOwner ~= nil and Registry.activeDragOwner ~= expectedOwner then
		return
	end
	local activeOnEnd = Registry.onDragEnd
	Registry.activeDrag = nil
	Registry.activeDragOwner = nil
	Registry.onDragEnd = nil
	if activeOnEnd ~= nil then
		activeOnEnd()
	end
end

function Registry.disconnectAllSignals()
	for _, connection in Registry.signals do
		if connection.Connected then
			connection:Disconnect()
		end
	end
	table.clear(Registry.signals)
end

return Registry
