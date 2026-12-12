--!strict
--[[
    SpringInstance (Shared)
    =======================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    SpringInstance moves properties toward a target. If you change your
    mind halfway through, the spring keeps its velocity and heads toward
    the new value. I use this when a button grows on hover and the cursor
    leaves before it's finished growing.

        const spring = Devkit.SpringInstance
        spring.target(scale, 18, 0.8, { Scale = 1.1 })

    To start a little later, pass a SpringInfo table. Keep the cleanup
    if the button might disappear before the animation starts or settles.

        const info = { frequency = 18, damping = 0.8, delayTime = 0.15 }
        bin.hover = spring.target(scale, info, { Scale = 1.1 })
]]

const Spring = require(script.Parent.SonaSpringUtil)

export type SpringInfo = {
	frequency: number,
	damping: number,
	delayTime: number?,
}

type Properties = { [string]: any }
type Cleanup = () -> ()
type Target = ((instance: Instance, frequency: number, damping: number, properties: Properties) -> Cleanup)
	& ((instance: Instance, info: SpringInfo, properties: Properties) -> Cleanup)
type Motion = Spring.Spring<any> | Spring.SpringColor3 | Spring.SpringCFrame | Spring.SpringUDim2
type State = {
	active: { [string]: { spring: Motion, owner: Cleanup } },
	pending: { [string]: { thread: thread, owner: Cleanup } },
	destroying: RBXScriptConnection,
}

const states: { [Instance]: State } = {}

--[=[
	@private

	releaseIfIdle
	=============

	A spring can settle while another target is still waiting on a delay.
	Keep the destruction listener until both lists are empty.
]=]
const function releaseIfIdle(instance: Instance, state: State)
	if not next(state.active) and not next(state.pending) then
		state.destroying:Disconnect()
		states[instance] = nil
	end
end

--[=[
	@private

	cancel
	======

	A bin may outlive the animation it started. Only stop properties that
	still belong to that call, unless we're stopping the whole instance.
]=]
const function cancel(instance: Instance, owner: Cleanup?)
	const state = states[instance]
	if not state then return end

	for property, pending in state.pending do
		if not owner or pending.owner == owner then
			task.cancel(pending.thread)
			state.pending[property] = nil
		end
	end
	for property, active in state.active do
		if not owner or active.owner == owner then
			active.spring.disconnect()
			state.active[property] = nil
		end
	end
	releaseIfIdle(instance, state)
end

--[=[
	@private

	retarget
	========

	UDim2 has separate scale and pixel springs. CFrame has separate position
	and rotation springs. Retune both parts without resetting their velocity.
]=]
const function retarget(spring: Motion, frequency: number, damping: number, goal: any)
	if typeof(spring.position) == "UDim2" then
		const size = spring :: Spring.SpringUDim2
		size.scaleFrequency, size.pixelFrequency = frequency, frequency
		size.scaleDamping, size.pixelDamping = damping, damping
	else
		const linear = spring :: Spring.Spring<any> | Spring.SpringColor3 | Spring.SpringCFrame
		linear.frequency, linear.damping = frequency, damping
		if typeof(spring.position) == "CFrame" then
			const frame = spring :: Spring.SpringCFrame
			frame.angularFrequency, frame.angularDamping = frequency, damping
		end
	end
	spring.target = goal
end

--[=[
	@tag Cleanup

	target
	======

	Start a spring or retarget one that's already moving. A newer target
	replaces any pending delay for the same property. Other properties
	keep moving independently.

	Pass frequency in radians per second and a damping ratio, or pass
	a SpringInfo table with an optional delayTime in seconds.

	@return Cleanup -- Stops this call's pending and active properties.
	    Safe to call after they settle or another call takes over.
]=]
const function target(
	instance: Instance,
	infoOrFrequency: SpringInfo | number,
	dampingOrProperties: number | Properties,
	properties: Properties?
): Cleanup
	local frequency: number
	local damping: number
	local delayTime = 0
	local goals: Properties
	if type(infoOrFrequency) == "number" then
		assert(type(dampingOrProperties) == "number" and properties, "[SpringInstance.target] Expected damping and properties")
		frequency, damping, goals = infoOrFrequency, dampingOrProperties, properties
	else
		assert(type(dampingOrProperties) == "table", "[SpringInstance.target] Expected properties after SpringInfo")
		frequency, damping = infoOrFrequency.frequency, infoOrFrequency.damping
		delayTime = infoOrFrequency.delayTime or 0
		goals = dampingOrProperties
	end

	assert(next(goals), "[SpringInstance.target] Expected at least one property")
	const state: State = states[instance] or {
		active = {},
		pending = {},
		destroying = instance.Destroying:Once(function()
			cancel(instance, nil)
		end),
	}
	states[instance] = state

	const function cleanup()
		cancel(instance, cleanup)
	end

	const function start(property: string, goal: any)
		state.pending[property] = nil
		const active = state.active[property]
		if active then
			active.owner = cleanup
			retarget(active.spring, frequency, damping, goal)
			return
		end

		const function onChanged(spring: Motion)
			-- Writing the final value can trigger a new target on this property.
			if spring.sleeping then
				spring.disconnect()
				state.active[property] = nil
				releaseIfIdle(instance, state)
			end
			(instance :: any)[property] = spring.position
		end

		const current = (instance :: any)[property]
		const kind = typeof(current)
		local spring: Motion
		if kind == "number" or kind == "vector" or kind == "Vector3" or kind == "Vector2" or kind == "Vector3int16" or kind == "Vector2int16" then
			spring = Spring.new(current, frequency, damping, onChanged)
		elseif kind == "Color3" then
			spring = Spring.color3(current, frequency, damping, onChanged)
		elseif kind == "UDim2" then
			spring = Spring.udim2(current, frequency, damping, frequency, damping, onChanged)
		elseif kind == "CFrame" then
			spring = Spring.cframe(current, frequency, damping, frequency, damping, onChanged)
		else
			releaseIfIdle(instance, state)
			error(`[SpringInstance.target] Unsupported {kind} property: {property}`)
		end
		state.active[property] = { spring = spring, owner = cleanup }
		spring.target = goal
	end

	for property, goal in goals do
		const pending = state.pending[property]
		if pending then
			task.cancel(pending.thread)
		end

		if delayTime > 0 then
			state.pending[property] = { thread = task.delay(delayTime, start, property, goal), owner = cleanup }
		else
			start(property, goal)
		end
	end
	return cleanup
end

const SpringInstance = { target = target :: Target }

--[=[
	recenter
	========

	Move each active spring's target to its current position. It keeps its
	velocity. Pending targets still start at their scheduled times.
]=]
function SpringInstance.recenter(instance: Instance, frequency: number, damping: number)
	const state = states[instance]
	if not state then return end
	for _, active in state.active do
		retarget(active.spring, frequency, damping, active.spring.position)
	end
end

--[=[
	stop
	====

	Cancel all delays and stop every active spring on this instance.
	The properties keep their current values.
]=]
function SpringInstance.stop(instance: Instance)
	cancel(instance, nil)
end

--[=[
	@yields

	wait
	====

	Wait for the named properties to settle or stop, including any delay
	before they start. Omit the names to wait for the whole instance.
]=]
function SpringInstance.wait(instance: Instance, ...: string)
	const properties = { ... }
	while states[instance] do
		const state = states[instance]
		local waiting = #properties == 0
		for _, property in properties do
			if state.active[property] or state.pending[property] then
				waiting = true
				break
			end
		end
		if not waiting then break end
		task.wait()
	end
end

return SpringInstance
