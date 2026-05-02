--!strict
--[[
	TargetDeviceUtil
	================

	Passive utility for detecting the player's active input device and scaling
	UI values to a target design resolution.

	Device detection
	----------------
	Listens to UserInputService.LastInputTypeChanged and collapses the raw
	Roblox enum into three canonical strings:

	  'pc'      — keyboard or mouse input
	  'gamepad' — any connected gamepad
	  'mobile'  — touch input

	Resolution scaling
	------------------
	`scaleFromTargetResolution` lets you author a value against a known design
	resolution and receive a screen-adjusted result at runtime. Useful for
	UIStroke thickness and TextLabel size constraints.
]]

local UserInputService = game:GetService('UserInputService')
local ReplicatedStorage = game:GetService('ReplicatedStorage')

local NamedSignal = require(ReplicatedStorage.Vendor.NamedSignal)

-- =======================
-- Types
-- =======================

export type DeviceType = 'pc' | 'gamepad' | 'mobile'

-- =======================
-- Device detection
-- =======================

local function toDeviceType(inputType: Enum.UserInputType): DeviceType
	if inputType == Enum.UserInputType.Touch then
		return 'mobile'
	elseif
		inputType == Enum.UserInputType.Gamepad1 or
		inputType == Enum.UserInputType.Gamepad2 or
		inputType == Enum.UserInputType.Gamepad3 or
		inputType == Enum.UserInputType.Gamepad4
	then
		return 'gamepad'
	else
		return 'pc'
	end
end

local currentDevice: DeviceType = toDeviceType(UserInputService.LastInputType)

local deviceChanged: NamedSignal.Signal<(device: DeviceType) -> ()> = NamedSignal.new()

UserInputService.LastInputTypeChanged:Connect(function(inputType: Enum.UserInputType)
	local next = toDeviceType(inputType)
	if next == currentDevice then return end
	currentDevice = next
	deviceChanged:Fire(currentDevice)
end)

-- =======================
-- Public API
-- =======================

local function getLastInput(): DeviceType
	return currentDevice
end


-- =======================
-- Resolution scaling
-- =======================

--[=[
	Scales `value` from the design resolution to the current viewport size.

	The scale factor is derived from the Y axis (height), which is the primary
	axis for UI sizing. An optional `multiplier` can nudge the result further.

	Example — a 2px stroke at 1080p design:
	  scaleFromTargetResolution(2, Vector2.new(1920, 1080))
]=]
local function scaleFromTargetResolution(value: number, targetResolution: Vector2, multiplier: number?): number
	local viewport = workspace.CurrentCamera.ViewportSize
	local scale    = viewport.Y / targetResolution.Y
	return value * scale * (multiplier or 1)
end

-- =======================

return {
	getLastInput              = getLastInput,
	deviceChanged             = deviceChanged,
	scaleFromTargetResolution = scaleFromTargetResolution,
}
