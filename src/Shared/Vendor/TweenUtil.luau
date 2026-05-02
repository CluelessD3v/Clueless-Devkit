--!strict
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

--[[
	TweenUtil
	=========
	
	A utility library providing a flexible interface for TweenService, designed to 
	simplify tween creation and value easing.
	
	This module allows for a more concise syntax by supporting table-based 
	TweenInfo definitions and offers a lightweight method for easing raw numbers 
	using Heartbeat for custom animation logic.
]]

export type TInfo =
	TweenInfo
| {
	Time: number?,
	EasingStyle: Enum.EasingStyle?,
	EasingDirection: Enum.EasingDirection?,
	RepeatCount: number?,
	Reverses: boolean?,
	DelayTime: number?,
}

local TweenUtil = {}

--[[
	Creates a tween for the given instance with a more flexible TweenInfo definition which
	accepts a table to construct TweenInfo letting you define only the arguments you need.

	Params
	- instance Instance
	- propertyTable {[string]: any}
	- info TInfo?

	Returns
	- Tween
]]
function TweenUtil.createTween(instance: Instance, propertyTable: { [string]: any }, info: TInfo?): Tween
	local resolvedInfo = (info or {}) :: TInfo

	local tweenInfo = typeof(resolvedInfo) == "TweenInfo" and resolvedInfo
		or TweenInfo.new(
			(resolvedInfo :: any).Time or 0.1,
			(resolvedInfo :: any).EasingStyle or Enum.EasingStyle.Linear,
			(resolvedInfo :: any).EasingDirection or Enum.EasingDirection.InOut,
			(resolvedInfo :: any).RepeatCount or 0,
			(resolvedInfo :: any).Reverses or false,
			(resolvedInfo :: any).DelayTime or 0
		)

	return TweenService:Create(instance, tweenInfo, propertyTable)
end

--[[
	TweenUtil.easeValue
	===================

	**Description**
	Eases a number from origin to goal using TweenService:GetValue and calls `onChanged`
	every frame with the computed value.

	**Behavior**
	- Uses TweenService:GetValue to apply easing curve.
	- Disconnects automatically once duration elapses.
	- Returns the connection so callers can disconnect early.

	**Params**
	- origin          `number`                              -- Starting value.
	- goal            `number`                              -- Ending value.
	- onChanged       `(newValue: number) -> ()`            -- Called every step with the eased value.
	- duration        `number?`                             -- Seconds, defaults to 1.
	- easingStyle     `Enum.EasingStyle?`                   -- Defaults to Linear.
	- easingDirection `Enum.EasingDirection?`               -- Defaults to InOut.

	**Returns**
	- connection `RBXScriptConnection` -- Heartbeat connection driving the easing.
]]
function TweenUtil.easeValue(
	origin: number,
	goal: number,
	duration: number?,
	easingStyle: Enum.EasingStyle?,
	easingDirection: Enum.EasingDirection?,
	onChanged: (newValue: number, dt: number) -> ()?,
	onCompleted: (() -> ())?
): RBXScriptConnection
	local duration = duration or 1
	local style = easingStyle or Enum.EasingStyle.Linear
	local direction = easingDirection or Enum.EasingDirection.InOut
	local onChanged = onChanged or function() end
	local onCompleted = onCompleted or function() end
	
	if duration <= 0 then
		onCompleted()
		return RunService.Heartbeat:Connect(function() end)
	end

	local elapsed = 0
	local cn: RBXScriptConnection

	cn = RunService.Heartbeat:Connect(function(dt)
		elapsed = math.min(elapsed + dt, duration)

		local t = elapsed / duration
		local alpha = TweenService:GetValue(t, style, direction)
		local value = origin + (goal - origin) * alpha

		onChanged(value, dt)

		if elapsed >= duration then
			cn:Disconnect()
			onCompleted()
		end
	end)

	return cn
end

return TweenUtil