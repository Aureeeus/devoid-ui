--!strict

local Services = require("./Services")
local Registry = require("./Registry")
local Types = require("../Types")

local Input = {}

local PRIMARY_POINTER_TYPES: { [Enum.UserInputType]: boolean } = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.Touch] = true,
}

local DISMISS_POINTER_TYPES: { [Enum.UserInputType]: boolean } = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.MouseButton2] = true,
	[Enum.UserInputType.Touch] = true,
}

local DESKTOP_INPUT_TYPES: { [Enum.UserInputType]: boolean } = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.MouseButton2] = true,
	[Enum.UserInputType.MouseButton3] = true,
	[Enum.UserInputType.MouseMovement] = true,
	[Enum.UserInputType.MouseWheel] = true,
	[Enum.UserInputType.Keyboard] = true,
}

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function resolveDetectedMode(): Types.ResolvedInputMode
	local userInput = Services.UserInputService
	-- Treat touch devices lacking a hardware keyboard (e.g., Android/emulators reporting MouseEnabled) as Touch immediately.
	if userInput.TouchEnabled == true and (userInput.MouseEnabled ~= true or userInput.KeyboardEnabled == false) then
		return "Touch"
	end
	return "Desktop"
end

local function syncResolvedMode()
	local nextMode: Types.ResolvedInputMode = if Registry.inputModePreference == "Auto"
		then (Registry.detectedInputMode :: Types.ResolvedInputMode)
		else (Registry.inputModePreference :: Types.ResolvedInputMode)
	if nextMode == Registry.resolvedInputMode then
		return
	end
	Registry.resolvedInputMode = nextMode
	if Registry.isUnloaded then
		return
	end
	for listener in table.clone(Registry.inputModeListeners) do
		if Registry.isUnloaded then
			break
		end
		if Registry.inputModeListeners[listener] then
			listener(nextMode)
		end
	end
end

function Input.isPrimaryPointer(inputType: Enum.UserInputType?): boolean
	return inputType ~= nil and PRIMARY_POINTER_TYPES[inputType] == true
end

function Input.getPrimaryPointerType(): Enum.UserInputType
	return if Input.isTouchMode() then Enum.UserInputType.Touch else Enum.UserInputType.MouseButton1
end

function Input.getFocusedTextBox(): TextBox?
	local userInput = Services.UserInputService :: any
	local ok, focused = pcall(userInput.GetFocusedTextBox, userInput)
	if ok then
		return focused :: TextBox?
	end
	return nil
end

function Input.releaseTextBoxFocus(textBox: TextBox)
	local target = textBox :: any
	pcall(target.ReleaseFocus, target)
end

function Input.isDismissPointer(inputType: Enum.UserInputType?): boolean
	return inputType ~= nil and DISMISS_POINTER_TYPES[inputType] == true
end

function Input.isTouchMode(): boolean
	return Registry.resolvedInputMode == "Touch"
end

function Input.hasHoverPointer(): boolean
	return Registry.resolvedInputMode == "Desktop"
end

function Input.getMode(): Types.ResolvedInputMode
	return Registry.resolvedInputMode :: Types.ResolvedInputMode
end

function Input.getModePreference(): Types.InputMode
	return Registry.inputModePreference :: Types.InputMode
end

function Input.setMode(mode: Types.InputMode): boolean
	if mode ~= "Auto" and mode ~= "Desktop" and mode ~= "Touch" then
		return false
	end
	Registry.inputModePreference = mode
	syncResolvedMode()
	return true
end

function Input.onModeChanged(callback: (mode: Types.ResolvedInputMode) -> ()): () -> ()
	Registry.inputModeListeners[callback] = true
	return function()
		Registry.inputModeListeners[callback] = nil
	end
end

function Input.setLongPressDuration(seconds: number): boolean
	if not isFiniteNumber(seconds) then
		return false
	end
	Registry.longPressDuration = math.clamp(seconds, 0.18, 1.5)
	return true
end

function Input.setTouchDragThreshold(pixels: number): boolean
	if not isFiniteNumber(pixels) then
		return false
	end
	Registry.touchDragThreshold = math.clamp(pixels, 2, 32)
	return true
end

function Input.init()
	Registry.detectedInputMode = resolveDetectedMode()
	syncResolvedMode()

	local userInput = Services.UserInputService :: any
	local lastInputChanged = userInput.LastInputTypeChanged
	if lastInputChanged ~= nil then
		Registry.trackSignal(lastInputChanged:Connect(function(inputType: Enum.UserInputType)
			if inputType == Enum.UserInputType.Touch then
				Registry.detectedInputMode = "Touch"
				syncResolvedMode()
			elseif DESKTOP_INPUT_TYPES[inputType] then
				-- Ignore virtual/IME soft-keyboard keystrokes emitted while editing a TextBox on Touch devices.
				if inputType == Enum.UserInputType.Keyboard then
					if userInput.KeyboardEnabled == false then
						return
					end
					if Registry.resolvedInputMode == "Touch" and Input.getFocusedTextBox() ~= nil then
						return
					end
				end
				Registry.detectedInputMode = "Desktop"
				syncResolvedMode()
			end
		end))
	end
end

function Input.reset()
	Registry.inputModePreference = "Auto"
	Registry.detectedInputMode = "Desktop"
	Registry.resolvedInputMode = "Desktop"
	Registry.longPressDuration = 0.42
	Registry.touchDragThreshold = 8
	table.clear(Registry.inputModeListeners)
end

return Input
