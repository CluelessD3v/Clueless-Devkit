--!strict
--[[
    ResumeAfter (Shared)
    ====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/11

    Say you want to fade in a menu, wait for the player to pick a button,
    then fade it out. I prefer to write those steps in the order they happen:

        const resumeAfter = Devkit.ResumeAfter
        resumeAfter.all(fadeIn, slideIn)
        resumeAfter.first(play.Activated, back.Activated)
        resumeAfter.all(fadeOut)

    A promise chain would work too. For this, I only need to know when to
    resume the thread I'm already in.

    Pass in a tween, sound, or animation track to play it, a function to
    run it, or a signal to wait for it. Inputs in the same call run together.
    To wait for something that's already playing, pass its signal instead.
]]

type Connection = { read Disconnect: (any) -> () }
type Signal = { read Connect: (any, () -> ()) -> Connection }
type Playable = { read Play: (any) -> () }
type Input = Tween | Sound | AnimationTrack | RBXScriptSignal | Signal | (() -> ())

const ResumeAfter = {}

--[=[
	@private
	@yields

	waitFor
	=======

	Connect everything before calling Play. Starting one tween can cancel
	another and fire its Completed signal before we get to the next input.
]=]
const function waitFor(remaining: number, ...: Input)
	const inputs = { ... }
	const caller = coroutine.running()
	const connections: { Connection } = {}
	local failure: string? = nil

	const function complete(problem: string?)
		if remaining == 0 then
			-- A function can still fail after first() has returned.
			if problem then
				error(problem, 0)
			end
			return
		end

		failure = problem
		remaining = if problem then 0 else remaining - 1
		if remaining == 0 and coroutine.status(caller) == "suspended" then
			task.spawn(caller)
		end
	end

	const function run(callback: () -> ())
		const ok, message = pcall(callback)
		complete(if ok then nil else tostring(message))
	end

	for _, input in inputs do
		if type(input) == "function" then
			continue
		end

		const signal: Signal = if typeof(input) ~= "Instance" then input
			elseif input:IsA("Tween") then input.Completed
			elseif input:IsA("Sound") or input:IsA("AnimationTrack") then input.Ended
			else error(`[ResumeAfter] Can't play {input.ClassName}`)

		local fired = false
		table.insert(connections, signal:Connect(function()
			if not fired then
				fired = true
				complete(nil)
			end
		end))
	end

	for _, input in inputs do
		if type(input) == "function" then
			task.defer(run, input)
		elseif typeof(input) == "Instance" then
			const playable: Playable = input
			playable:Play()
		end
	end

	if remaining > 0 then
		coroutine.yield()
	end
	for _, connection in connections do
		connection:Disconnect()
	end
	if failure then
		error(failure, 0)
	end
end

--[=[
	@yields

	first
	=====

	Continue as soon as one input finishes. If a click beats a tween, the
	tween keeps playing. We disconnect our listeners before returning, so
	the tween can't resume your next wait. If a function wins by raising
	an error, the caller gets that error.

	@error "NoInputs" -- Pass at least one input.
]=]
function ResumeAfter.first(input: Input, ...: Input)
	assert(input ~= nil, "[ResumeAfter.first] Expected at least one input")
	waitFor(1, input, ...)
end

--[=[
	@yields

	all
	===

	Wait for each signal to fire once, each function to return, and each
	tween, sound, or track to finish. An empty call returns immediately.
	If a function raises, the wait ends and the caller gets the error.
]=]
function ResumeAfter.all(...: Input)
	waitFor(select("#", ...), ...)
end

return ResumeAfter
