--!strict
local RunService = game:GetService("RunService")

export type RunServiceEventName =
	"PreSimulation"
| "PreAnimation"
| "PreRender"
| "PostSimulation"
| "Heartbeat"

type Callback = (dt: number) -> ()

type TaskNode = {
	interval: number,
	callback: Callback,
	timeSinceLastCall: number,
	native: boolean,
}

-- Explicit arrays for maximum iteration speed
local tasksPreSimulation: { TaskNode } = {}
local tasksPreAnimation: { TaskNode } = {}
local tasksPreRender: { TaskNode } = {}
local tasksPostSimulation: { TaskNode } = {}
local tasksHeartbeat: { TaskNode } = {}

-- ===========================
-- Utilities
-- ===========================

local function swapPop(arr: {any}, i: number): any
	if i < 1 or i > #arr then
		return nil
	end

	local last = #arr
	local value = arr[i]

	if i ~= last then
		arr[i] = arr[last]
	end

	arr[last] = nil
	return value
end

-- ===========================
-- Hardcoded Batched Loops
-- ===========================

RunService.PreSimulation:Connect(function(dt: number)
	for i = #tasksPreSimulation, 1, -1 do
		local taskNode = tasksPreSimulation[i]
		if taskNode.native then
			taskNode.callback(dt)
		else
			taskNode.timeSinceLastCall += dt
			while taskNode.timeSinceLastCall >= taskNode.interval do
				taskNode.callback(taskNode.interval)
				taskNode.timeSinceLastCall -= taskNode.interval
			end
		end
	end
end)

RunService.PreAnimation:Connect(function(dt: number)
	for i = #tasksPreAnimation, 1, -1 do
		local taskNode = tasksPreAnimation[i]
		if taskNode.native then
			taskNode.callback(dt)
		else
			taskNode.timeSinceLastCall += dt
			while taskNode.timeSinceLastCall >= taskNode.interval do
				taskNode.callback(taskNode.interval)
				taskNode.timeSinceLastCall -= taskNode.interval
			end
		end
	end
end)

RunService.PreRender:Connect(function(dt: number)
	for i = #tasksPreRender, 1, -1 do
		local taskNode = tasksPreRender[i]
		if taskNode.native then
			taskNode.callback(dt)
		else
			taskNode.timeSinceLastCall += dt
			while taskNode.timeSinceLastCall >= taskNode.interval do
				taskNode.callback(taskNode.interval)
				taskNode.timeSinceLastCall -= taskNode.interval
			end
		end
	end
end)

RunService.PostSimulation:Connect(function(dt: number)
	for i = #tasksPostSimulation, 1, -1 do
		local taskNode = tasksPostSimulation[i]
		if taskNode.native then
			taskNode.callback(dt)
		else
			taskNode.timeSinceLastCall += dt
			while taskNode.timeSinceLastCall >= taskNode.interval do
				taskNode.callback(taskNode.interval)
				taskNode.timeSinceLastCall -= taskNode.interval
			end
		end
	end
end)

RunService.Heartbeat:Connect(function(dt: number)
	for i = #tasksHeartbeat, 1, -1 do
		local taskNode = tasksHeartbeat[i]
		if taskNode.native then
			taskNode.callback(dt)
		else
			taskNode.timeSinceLastCall += dt
			while taskNode.timeSinceLastCall >= taskNode.interval do
				taskNode.callback(taskNode.interval)
				taskNode.timeSinceLastCall -= taskNode.interval
			end
		end
	end
end)

-- ===========================
-- Task Insertion & Cleanup
-- ===========================

local function insertBatchedTask(
	runServiceEvent: RunServiceEventName,
	interval: number,
	callback: Callback,
	native: boolean?
): () -> ()

	local taskNode: TaskNode = {
		interval = interval,
		callback = callback,
		timeSinceLastCall = 0,
		native = native == true,
	}

	-- Route to the correct array
	local targetArray
	if runServiceEvent == "PreSimulation" then targetArray = tasksPreSimulation
	elseif runServiceEvent == "PreAnimation" then targetArray = tasksPreAnimation
	elseif runServiceEvent == "PreRender" then targetArray = tasksPreRender
	elseif runServiceEvent == "PostSimulation" then targetArray = tasksPostSimulation
	elseif runServiceEvent == "Heartbeat" then targetArray = tasksHeartbeat
	else error(`UpdateEvery: Invalid RunService event '{runServiceEvent}'`) end

	table.insert(targetArray, taskNode)

	-- Fast O(1) Cleanup Function
	return function()
		local index = table.find(targetArray, taskNode)
		if index then
			swapPop(targetArray, index)
		end
	end
end

-- ===========================
-- Builder API
-- ===========================

local function updateEvery(value: number)
	local builder = {} :: {
		hertz: (runServiceEvent: RunServiceEventName, callback: Callback) -> () -> (),
		seconds: (runServiceEvent: RunServiceEventName, callback: Callback) -> () -> (),
	}

	function builder.hertz(runServiceEvent: RunServiceEventName, callback: Callback): () -> ()
		local timesPerSecond = math.clamp(value, 1, 60)
		if timesPerSecond >= 60 then
			-- At native framerate: bypass accumulator to avoid frame-skip jitter
			return insertBatchedTask(runServiceEvent, 0, callback, true)
		end
		local interval = 1 / timesPerSecond
		return insertBatchedTask(runServiceEvent, interval, callback)
	end

	function builder.seconds(runServiceEvent: RunServiceEventName, callback: Callback): () -> ()
		local interval = math.clamp(value, 1 / 60, 60)
		return insertBatchedTask(runServiceEvent, interval, callback)
	end

	return builder
end

return updateEvery