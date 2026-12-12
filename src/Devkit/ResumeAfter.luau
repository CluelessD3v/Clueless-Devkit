--!strict
--[[
    ResumeAfter (Shared)
    ====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/11

    ResumeAfter lets you wait for signals, tweens, sounds, animation tracks,
    and functions in the same call. I use it to write each step in the order
    it happens without having to chain promises.

    first() resumes your thread as soon as one input finishes. all() waits
    for every input to finish. Both return a bin of connections and threads
    right away. Save it, then call coroutine.yield() on the next line.

    Say we want to fade a menu in and slide it into place at the same time.
    Once both tweens finish, we'll wait for a click on either button:

        const resumeAfter = Devkit.ResumeAfter
        const bin: Devkit.RCleanupBin = {}

        bin.sequence = task.defer(function()
            bin.fade = resumeAfter.all(fadeIn, slideIn)
            coroutine.yield()

            bin.buttons = resumeAfter.first(play.Activated, back.Activated)
            coroutine.yield()
        end)

    We yield outside the call so we can save the handles before the thread
    pauses. If the menu closes early, Devkit.CleanupUtil.empty(bin) cancels
    the sequence and disconnects its listeners. The menu still owns the tweens.

    Pass a tween, sound, or animation track to play it, or pass its signal
    to wait for something already playing. Functions run in deferred threads.
    If you pass a function, use assert(coroutine.yield()) to propagate errors.
    The yield returns true on success or false and the error message on failure.
]]

type Connection = { read Disconnect: (any) -> () }
type Signal = { read Connect: (any, () -> ()) -> Connection }
type Playable = { read Play: (any) -> () }
type Input = Tween | Sound | AnimationTrack | RBXScriptSignal | Signal | (() -> ())
type Handles = { Connection | thread }

const ResumeAfter = {}

--[=[
	@private

	schedule
	========

	Connect every listener before starting playback. A signal can fire
	during setup, before the caller has had a chance to yield.
]=]
const function schedule(remaining: number, ...: Input): Handles
	const inputs = { ... }
	const caller = coroutine.running()
	const handles: Handles = {}

	const function resume(problem: string?)
		for index, handle in handles do
			if type(handle) ~= "thread" then
				handle:Disconnect()
				handles[index] = nil
			end
		end

		if coroutine.status(caller) == "suspended" then
			task.spawn(caller, problem == nil, problem)
		end
	end

	const function complete(problem: string?)
		if remaining == 0 then
			-- A function can still fail after another input won.
			if problem then
				error(problem, 0)
			end
			return
		end

		remaining = if problem then 0 else remaining - 1
		if remaining == 0 and coroutine.status(caller) == "suspended" then
			resume(problem)
		end
	end

	const function run(index: number, callback: () -> ())
		const ok, message = pcall(callback)
		handles[index] = nil
		complete(if ok then nil else tostring(message))
	end

	for index, input in inputs do
		if type(input) == "function" then
			continue
		end

		const signal: Signal = if typeof(input) ~= "Instance" then input
			elseif input:IsA("Tween") then input.Completed
			elseif input:IsA("Sound") or input:IsA("AnimationTrack") then input.Ended
			else error(`[ResumeAfter] Can't play {input.ClassName}`)

		local fired = false
		handles[index] = signal:Connect(function()
			if not fired then
				fired = true
				complete(nil)
			end
		end)
	end

	for index, input in inputs do
		if type(input) == "function" then
			handles[index] = task.defer(run, index, input)
		elseif typeof(input) == "Instance" then
			const playable: Playable = input
			playable:Play()
		end
	end

	-- An empty all() or a synchronous signal still needs a matching yield.
	if remaining == 0 then
		const index = #handles + 1
		handles[index] = task.defer(function()
			handles[index] = nil
			resume(nil)
		end)
	end
	return handles
end

--[=[
	first
	=====

	Resume the caller once, as soon as one input finishes. Save the returned
	bin, then call `coroutine.yield()` on the next line. If a click beats a
	tween, we disconnect our listeners and the tween keeps playing.

	@return Handles -- Keep this bin if you want to cancel unfinished functions.

	@error "NoInputs" -- Pass at least one input.
]=]
function ResumeAfter.first(input: Input, ...: Input): Handles
	assert(input ~= nil, "[ResumeAfter.first] Expected at least one input")
	return schedule(1, input, ...)
end

--[=[
	all
	===

	Resume the caller once every input has finished. Save the returned bin,
	then call `coroutine.yield()` on the next line. A function error ends the
	wait early. With no inputs, the caller resumes on the next scheduler cycle.

	@return Handles -- The caller owns the connections and deferred threads.
]=]
function ResumeAfter.all(...: Input): Handles
	return schedule(select("#", ...), ...)
end

return ResumeAfter
