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
const LineUtil = require(script.Parent.LineUtil)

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
const activeMoves: { [BasePart | Model]: Cleanup } = {}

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

--[=[
	@tag Cleanup

	movePVInstanceAlongBezier
	=========================

	Move a part or a whole model along a cubic curve. We measure the curve
	once so the object travels at roughly the same speed through each bend.
	The object's pivot faces along the path. A model doesn't need a PrimaryPart.

	    const c1, c2 = Devkit.LineUtil.controlsFromStartEnd(a, b, Vector3.yAxis * 20, 0.25)
	    bin.move = Devkit.Tween.movePVInstanceAlongBezier(model, a, c1, c2, b, 2)

	Starting another move on the same object or destroying it stops the first
	move. Stopping leaves the object in place and releases the parts we anchored.

	@param duration -- Seconds. Zero or less places the object at the end immediately.
	@param onCompleted -- Runs after the parts are released, unless you stopped the move.
	@return Cleanup -- Stops this move. Safe to keep in a bin after it finishes.
]=]
function Tween.movePVInstanceAlongBezier(
	instance: BasePart | Model,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	duration: number,
	onCompleted: (() -> ())?
): Cleanup
	assert(math.abs(duration) < math.huge, "[Tween.movePVInstanceAlongBezier] duration must be finite")
	const previous = activeMoves[instance]
	if previous then previous() end

	const length, path = LineUtil.bezierLength(p0, p1, p2, p3)
	const anchored: { BasePart } = {}
	if instance:IsA("Model") then
		for _, part in instance:GetDescendants() do
			if part:IsA("BasePart") and not part.Anchored then
				table.insert(anchored, part)
			end
		end
	elseif not instance.Anchored then
		table.insert(anchored, instance)
	end

	local connection: RBXScriptConnection?
	local destroying: RBXScriptConnection
	const function stop()
		if activeMoves[instance] ~= stop then return end
		activeMoves[instance] = nil
		destroying:Disconnect()
		if connection then connection:Disconnect() end
		for _, part in anchored do
			part.Anchored = false
		end
		table.clear(anchored)
	end

	local rotation = instance:GetPivot().Rotation
	const function move(distance: number)
		const position, t = LineUtil.pointAtDistance(path, distance)
		local tangent = LineUtil.bezierTangentAt(p0, p1, p2, p3, t)
		if tangent.Magnitude <= 1e-6 and (t == 0 or t == 1) then
			-- A handle can coincide with its endpoint. Try the next handle inward.
			tangent = if t == 0 then p2 - p0 else p3 - p1
			if tangent.Magnitude <= 1e-6 then tangent = p3 - p0 end
		end

		if tangent.Magnitude > 1e-6 then
			const forward = tangent.Unit
			const up = if math.abs(forward:Dot(rotation.UpVector)) > 0.999
				then rotation.RightVector:Cross(forward)
				else rotation.UpVector
			rotation = CFrame.lookAlong(Vector3.zero, forward, up)
		end
		instance:PivotTo(rotation + position)
	end

	activeMoves[instance] = stop
	destroying = instance.Destroying:Once(stop)
	for _, part in anchored do
		part.Anchored = true
	end

	connection = Tween.easeValue(0, length, duration, nil, nil, move, function()
		if activeMoves[instance] ~= stop then return end
		stop()
		if onCompleted then onCompleted() end
	end)
	if duration > 0 then move(0) end
	return stop
end

return Tween
