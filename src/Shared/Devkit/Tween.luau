--!strict
--[[
    Tween (Shared)
    ==============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Tween animates properties over a set amount of time. You can pass a
    TweenInfo or just the fields you want to change.

    Say a menu should fade out in a quarter of a second:

        bin.fade = Devkit.Tween.target(frame, { BackgroundTransparency = 1 }, { Time = 0.25 })

    Use create() instead if you want to connect Completed before playback
    or pass the tween to ResumeAfter. Both take the same arguments.
]]

const RunService = game:GetService("RunService")
const TweenService = game:GetService("TweenService")

export type Cleanup = () -> ()
export type PropertyTable = { [string]: any }
type TweenParams = {
	Time: number?,
	EasingStyle: Enum.EasingStyle?,
	EasingDirection: Enum.EasingDirection?,
	RepeatCount: number?,
	Reverses: boolean?,
	DelayTime: number?,
}
export type TInfo = TweenInfo | TweenParams

const Tween = {}

--[=[
	create
	======

	Create a tween without playing it. By default it runs once for 0.1 seconds
	with linear easing, no delay, and no reversal.

	@return Tween -- You own the tween. Keep it in a bin or destroy it when you're done.
]=]
function Tween.create(instance: Instance, properties: PropertyTable, info: TInfo?): Tween
	if typeof(info) == "TweenInfo" then
		return TweenService:Create(instance, info, properties)
	end

	const params: TweenParams = info or {}
	const tweenInfo = TweenInfo.new(
		params.Time or 0.1,
		params.EasingStyle or Enum.EasingStyle.Linear,
		params.EasingDirection or Enum.EasingDirection.InOut,
		params.RepeatCount or 0,
		params.Reverses or false,
		params.DelayTime or 0
	)
	return TweenService:Create(instance, tweenInfo, properties)
end

--[=[
	@tag Cleanup

	target
	======

	Play immediately and destroy the tween when it finishes. Keep the
	cleanup if you might close the menu before the animation ends.

	@return Cleanup -- Cancels and destroys this tween. Safe to call after completion.
]=]
function Tween.target(instance: Instance, properties: PropertyTable, info: TInfo?): Cleanup
	const tween = Tween.create(instance, properties, info)
	local active: Tween? = tween
	const completed = tween.Completed:Once(function()
		if active then
			active = nil
			tween:Destroy()
		end
	end)
	tween:Play()

	return function()
		const current = active
		if not current then return end
		active = nil
		completed:Disconnect()
		current:Cancel()
		current:Destroy()
	end
end

--[=[
	easeValue
	=========

	Ease a number when there's no property to tween. For example, you can
	round the value each frame to count up the coins in a reward label.

	A zero or negative duration delivers the goal with dt = 0 and calls
	onCompleted before returning.

	@return RBXScriptConnection -- Disconnect to stop early without calling onCompleted.
]=]
function Tween.easeValue(
	origin: number,
	goal: number,
	duration: number?,
	easingStyle: Enum.EasingStyle?,
	easingDirection: Enum.EasingDirection?,
	onChanged: ((value: number, dt: number) -> ())?,
	onCompleted: (() -> ())?
): RBXScriptConnection
	const seconds = duration or 1
	const style = easingStyle or Enum.EasingStyle.Linear
	const direction = easingDirection or Enum.EasingDirection.InOut
	local elapsed = 0
	local connection: RBXScriptConnection

	const function step(dt: number)
		elapsed += dt
		if elapsed >= seconds then
			connection:Disconnect()
			if onChanged then onChanged(goal, dt) end
			if onCompleted then onCompleted() end
			return
		end

		if onChanged then
			const alpha = TweenService:GetValue(elapsed / seconds, style, direction)
			onChanged(origin + (goal - origin) * alpha, dt)
		end
	end

	connection = RunService.Heartbeat:Connect(step)
	if seconds <= 0 then
		step(0)
	end
	return connection
end

return Tween
