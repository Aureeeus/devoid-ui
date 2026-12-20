--!strict

local testCount = 0
local passCount = 0
local failCount = 0

local function describe(suiteName: string, suiteFn: () -> ())
	print(string.format("\n=== %s ===", suiteName))
	suiteFn()
end

local function test(testName: string, testFn: () -> ())
	testCount += 1
	local success, err = pcall(testFn)
	if success then
		passCount += 1
		print(string.format("  [PASS] %s", testName))
	else
		failCount += 1
		print(string.format("  [FAIL] %s: %s", testName, tostring(err)))
	end
end

local function assertEqual<T>(actual: T, expected: T, message: string?)
	if actual ~= expected then
		error(string.format("%s (expected '%s', got '%s')", message or "Assertion failed", tostring(expected), tostring(actual)), 2)
	end
end

local function assertAlmostEqual(actual: number, expected: number, epsilon: number?, message: string?)
	local eps = epsilon or 0.001
	if math.abs(actual - expected) > eps then
		error(string.format("%s (expected '%s' [+/-%s], got '%s')", message or "Float assertion failed", tostring(expected), tostring(eps), tostring(actual)), 2)
	end
end

local function assertTrue(condition: boolean, message: string?)
	if not condition then
		error(message or "Expected true, got false", 2)
	end
end

local function assertFalse(condition: boolean, message: string?)
	if condition then
		error(message or "Expected false, got true", 2)
	end
end

local function assertNil(value: any, message: string?)
	if value ~= nil then
		error(string.format("%s (expected nil, got '%s')", message or "Expected nil", tostring(value)), 2)
	end
end

local function makeMockColor(r: number, g: number, b: number)
	return { R = r, G = g, B = b }
end

local Serializer = require("../src/Core/Serializer")

describe("Serializer Math & Color Utilities", function()
	test("sanitizes filenames to prevent path traversal", function()
		assertEqual(Serializer.sanitizeFileName("  ../bad/name?.json "), "badnamejson", "Unsafe characters were not stripped")
		assertEqual(Serializer.sanitizeFileName("legit_preset-01"), "legit_preset-01", "Valid characters were altered")
	end)

	test("clamps numbers to min and max boundaries", function()
		assertEqual(Serializer.clampNumber(-5, 0, 10), 0, "Lower clamp failed")
		assertEqual(Serializer.clampNumber(25, 0, 10), 10, "Upper clamp failed")
		assertEqual(Serializer.clampNumber(4.5, 0, 10), 4.5, "In-range value altered")
	end)

	test("rounds numbers cleanly to configured decimal precision", function()
		assertEqual(Serializer.roundToDecimals(3.74, 0), 4, "Integer rounding failed")
		assertAlmostEqual(Serializer.roundToDecimals(0.126, 2), 0.13, 0.0001, "2-decimal rounding failed")
	end)

	test("converts Color3 RGB components to lowercase 6-char hex and back", function()
		local hex = Serializer.rgbToHex(makeMockColor(43 / 255, 149 / 255, 255 / 255) :: any)
		assertEqual(hex, "2b95ff", "Hex encoding mismatch")

		local r, g, b = Serializer.hexToRgb("#2B95FF")
		assertAlmostEqual(r :: number, 43 / 255, 0.002, "Red channel mismatch")
		assertAlmostEqual(g :: number, 149 / 255, 0.002, "Green channel mismatch")
		assertAlmostEqual(b :: number, 1, 0.002, "Blue channel mismatch")
	end)

	test("returns nil tuple for malformed hex strings", function()
		local r, g, b = Serializer.hexToRgb("ZZZZZZ")
		assertNil(r, "Expected nil red")
		assertNil(g, "Expected nil green")
		assertNil(b, "Expected nil blue")
	end)
end)

describe("Serializer Config Encoding & Decoding", function()
	test("encodes toggles and options deterministically while skipping ignored indexes", function()
		local toggles = {
			FeatureA = { Type = "Toggle", Value = true },
			IgnoredToggle = { Type = "Toggle", Value = true, Ignore = true },
			BlacklistToggle = { Type = "Toggle", Value = true },
		}
		local options = {
			SpeedSlider = { Type = "Slider", Value = 0.45 },
			ModeSelect = { Type = "Dropdown", Value = "High" },
			LabelInput = { Type = "Input", Value = "Alpha" },
			AccentPicker = { Type = "ColorPicker", Value = makeMockColor(1, 0, 0.5), Transparency = 0.2 },
			MenuKey = { Type = "KeyPicker", Value = "F", Mode = "Toggle" },
		}

		local payload = Serializer.encodeConfigPayload(toggles, options, { BlacklistToggle = true })
		assertEqual(payload.version, 1, "Schema version mismatch")
		assertEqual(#payload.objects, 6, "Expected 6 serialized objects")
	end)

	test("applies decoded payload across all control types and invokes SetValue", function()
		local toggles = {
			FeatureA = {
				Type = "Toggle",
				Value = false,
				SetValue = function(self, val)
					self.Value = val
				end,
			},
		}
		local options = {
			SpeedSlider = {
				Type = "Slider",
				Value = 0,
				SetValue = function(self, val)
					self.Value = val
				end,
			},
			AccentPicker = {
				Type = "ColorPicker",
				Value = makeMockColor(0, 0, 0),
				Transparency = 0,
				SetValueRGB = function(self, col, trans)
					self.Value = col
					self.Transparency = trans
				end,
			},
			MenuKey = {
				Type = "KeyPicker",
				Value = "None",
				Mode = "Toggle",
				SetValue = function(self, data)
					self.Value = data[1]
					self.Mode = data[2]
				end,
			},
		}

		local payload = {
			version = 1,
			objects = {
				{ type = "Toggle", idx = "FeatureA", value = true },
				{ type = "Slider", idx = "SpeedSlider", value = 0.75 },
				{ type = "ColorPicker", idx = "AccentPicker", color = "ff0080", transparency = 0.4 },
				{ type = "KeyPicker", idx = "MenuKey", key = "G", mode = "Hold" },
			},
		}

		local ok, err = Serializer.applyConfigPayload(payload, toggles, options, nil, makeMockColor :: any)
		assertTrue(ok, tostring(err))
		assertNil(err)
		assertTrue(toggles.FeatureA.Value, "Toggle was not applied")
		assertAlmostEqual(options.SpeedSlider.Value, 0.75, 0.0001, "Slider was not applied")
		assertAlmostEqual(options.AccentPicker.Value.R, 1, 0.01, "ColorPicker R mismatch")
		assertAlmostEqual(options.AccentPicker.Transparency, 0.4, 0.001, "ColorPicker transparency mismatch")
		assertEqual(options.MenuKey.Value, "G", "KeyPicker key mismatch")
		assertEqual(options.MenuKey.Mode, "Hold", "KeyPicker mode mismatch")
	end)

	test("rejects malformed payload gracefully without throwing", function()
		local ok, err = Serializer.applyConfigPayload("not-a-table", {}, {})
		assertFalse(ok, "Malformed payload should fail")
		assertTrue(err ~= nil, "Expected error description")
	end)

	test("includes custom payload only when non-empty and stays compatible with legacy payloads", function()
		local emptyPayload = Serializer.encodeConfigPayload({}, {}, nil, {})
		assertNil(emptyPayload.custom, "Empty custom table should be omitted from payload")

		local nilPayload = Serializer.encodeConfigPayload({}, {}, nil, nil)
		assertNil(nilPayload.custom, "Nil custom table should be omitted from payload")

		local customPayload = Serializer.encodeConfigPayload({}, {}, nil, {
			watermark = { x = 12, y = 62 },
			flag = false,
		})
		assertTrue(customPayload.custom ~= nil, "Non-empty custom table should be preserved")
		assertEqual((customPayload.custom :: any).watermark.x, 12, "Custom watermark x mismatch")
		assertEqual((customPayload.custom :: any).flag, false, "Custom false value should be preserved")

		local okLegacy, errLegacy = Serializer.applyConfigPayload({ version = 1, objects = {} }, {}, {}, nil, makeMockColor :: any)
		assertTrue(okLegacy, tostring(errLegacy))
		assertNil(errLegacy)
	end)
end)

print("\n=======================================================")
print(string.format("Serializer Suite: %d Total | %d Passed | %d Failed", testCount, passCount, failCount))
print("=======================================================")
if failCount > 0 then
	error(string.format("Test suite failed with %d error(s)", failCount), 0)
end
