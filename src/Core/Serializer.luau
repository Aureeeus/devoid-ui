--!strict

local Types = require("../Types")

local Serializer = {}

Serializer.SCHEMA_VERSION = 1

function Serializer.sanitizeFileName(name: string): string
	local trimmed = string.gsub(tostring(name or ""), "^%s*(.-)%s*$", "%1")
	local cleaned = string.gsub(trimmed, "[^%w%-_%s]", "")
	return cleaned
end

function Serializer.clampNumber(value: number, minValue: number, maxValue: number): number
	return math.clamp(value, minValue, maxValue)
end

function Serializer.roundToDecimals(value: number, decimals: number): number
	if decimals <= 0 then
		return math.round(value)
	end
	local factor = 10 ^ decimals
	return math.round(value * factor) / factor
end

function Serializer.rgbToHex(color: Color3): string
	local red = math.clamp(math.round(color.R * 255), 0, 255)
	local green = math.clamp(math.round(color.G * 255), 0, 255)
	local blue = math.clamp(math.round(color.B * 255), 0, 255)
	return string.format("%02x%02x%02x", red, green, blue)
end

function Serializer.hexToRgb(hexString: string): (number?, number?, number?)
	if type(hexString) ~= "string" then
		return nil, nil, nil
	end
	local cleaned = string.gsub(hexString, "^#", "")
	cleaned = string.gsub(cleaned, "%s+", "")
	if #cleaned ~= 6 then
		return nil, nil, nil
	end
	local red = tonumber(string.sub(cleaned, 1, 2), 16)
	local green = tonumber(string.sub(cleaned, 3, 4), 16)
	local blue = tonumber(string.sub(cleaned, 5, 6), 16)
	if red == nil or green == nil or blue == nil then
		return nil, nil, nil
	end
	return red / 255, green / 255, blue / 255
end

function Serializer.encodeConfigPayload(
	toggles: { [string]: any },
	options: { [string]: any },
	ignoreIndexes: { [string]: boolean }?,
	customData: { [string]: any }?
): Types.ConfigPayload
	local ignored = ignoreIndexes or {}
	local entries: { Types.ConfigEntry } = {}

	for idx, toggle in toggles do
		if ignored[idx] or toggle.Ignore then
			continue
		end
		table.insert(entries, {
			type = "Toggle",
			idx = idx,
			value = toggle.Value == true,
		})
	end

	for idx, option in options do
		if ignored[idx] or option.Ignore then
			continue
		end

		if option.Type == "Slider" then
			table.insert(entries, {
				type = "Slider",
				idx = idx,
				value = option.Value,
			})
		elseif option.Type == "Dropdown" then
			table.insert(entries, {
				type = "Dropdown",
				idx = idx,
				value = option.Value,
			})
		elseif option.Type == "Input" then
			table.insert(entries, {
				type = "Input",
				idx = idx,
				text = tostring(option.Value or ""),
			})
		elseif option.Type == "ColorPicker" then
			table.insert(entries, {
				type = "ColorPicker",
				idx = idx,
				color = Serializer.rgbToHex(option.Value),
				transparency = option.Transparency or 0,
			})
		elseif option.Type == "KeyPicker" then
			local entry: Types.ConfigEntry = {
				type = "KeyPicker",
				idx = idx,
				key = tostring(option.Value or "None"),
				mode = tostring(option.Mode or "Toggle"),
			}
			if option.Pinned == true then
				entry.pinned = true
			end
			table.insert(entries, entry)
		end
	end

	-- Sort entries deterministically so saved JSON diffs remain clean and predictable.
	table.sort(entries, function(left: Types.ConfigEntry, right: Types.ConfigEntry)
		if left.type ~= right.type then
			return left.type < right.type
		end
		return left.idx < right.idx
	end)

	local payload: Types.ConfigPayload = {
		version = Serializer.SCHEMA_VERSION,
		objects = entries,
	}
	-- Omit custom when empty so legacy configs and clean payloads stay byte-compatible.
	if customData ~= nil and next(customData) ~= nil then
		payload.custom = customData
	end
	return payload
end

function Serializer.applyConfigPayload(
	payload: any,
	toggles: { [string]: any },
	options: { [string]: any },
	ignoreIndexes: { [string]: boolean }?,
	colorFactory: ((red: number, green: number, blue: number) -> Color3)?
): (boolean, string?)
	if type(payload) ~= "table" or type(payload.objects) ~= "table" then
		return false, "Invalid configuration payload structure"
	end

	local ignored = ignoreIndexes or {}
	local makeColor: (number, number, number) -> Color3 = colorFactory or (Color3.new :: (number, number, number) -> Color3)

	for _, entry in payload.objects do
		if type(entry) ~= "table" or type(entry.idx) ~= "string" then
			continue
		end

		local idx = entry.idx
		if ignored[idx] then
			continue
		end

		if entry.type == "Toggle" then
			local toggle = toggles[idx]
			if toggle and not toggle.Ignore and type(entry.value) == "boolean" then
				toggle:SetValue(entry.value)
			end
		elseif entry.type == "Slider" then
			local slider = options[idx]
			if slider and not slider.Ignore and type(entry.value) == "number" then
				slider:SetValue(entry.value)
			end
		elseif entry.type == "Dropdown" then
			local dropdown = options[idx]
			if dropdown and not dropdown.Ignore and entry.value ~= nil then
				dropdown:SetValue(entry.value)
			end
		elseif entry.type == "Input" then
			local input = options[idx]
			if input and not input.Ignore and type(entry.text) == "string" then
				input:SetValue(entry.text)
			end
		elseif entry.type == "ColorPicker" then
			local picker = options[idx]
			if picker and not picker.Ignore and type(entry.color) == "string" then
				local red, green, blue = Serializer.hexToRgb(entry.color)
				if red ~= nil and green ~= nil and blue ~= nil then
					local colorValue = makeColor(red, green, blue)
					local transparencyValue = if type(entry.transparency) == "number"
						then math.clamp(entry.transparency, 0, 1)
						else 0
					picker:SetValueRGB(colorValue, transparencyValue)
				end
			end
		elseif entry.type == "KeyPicker" then
			local keyPicker = options[idx]
			if keyPicker and not keyPicker.Ignore and type(entry.key) == "string" then
				keyPicker:SetValue({ entry.key, entry.mode or keyPicker.Mode })
				if type(keyPicker.SetPinned) == "function" then
					keyPicker:SetPinned(entry.pinned == true)
				end
			end
		end
	end

	return true, nil
end

return Serializer
