
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PathfindingService = game:GetService("PathfindingService")
const NamedSignal = require(ReplicatedStorage.Devkit.NamedSignal)

export type Waypoint = {
	position: Vector3,
	status: "walk" | "jump" | "freeFall",
	label: string,
}

export type FinishedReason = 'timeout' | 'reached'
local moveToFinished = NamedSignal.new() :: NamedSignal.Signal<(instance: PVInstance, goal: Vector3, reason: FinishedReason) -> ()>

local PathUtil = {
	moveToFinished = moveToFinished
}

-- MoveTo tuning
local MOVE_TO_DEFAULT_SPEED = 16
local MOVE_TO_ARRIVE_EPSILON = 1

-- Global signal: fired only on reach or timeout

-- Track active MoveTo per PVInstance so we can cancel previous ones
local activeMoveTos: {[PVInstance]: () -> ()} = {}

local function groundUnder(point: Vector3, maxDistance: number, rp: RaycastParams?): boolean
	-- Cast straight down from a hair above the point to avoid starting inside geometry
	local origin = point + Vector3.new(0, 0.5, 0)
	local direction = Vector3.new(0, -maxDistance, 0)
	return workspace:Raycast(origin, direction, rp) ~= nil
end


--[[
	getWaypoints

	Builds a cleaned waypoint list on top of Roblox PathfindingService.

	Why:
		Roblox PathWaypoints often mislabel jumps and drops. This helper:
		- Computes the path if needed (when Status == NoPath)
		- Skips the first waypoint (agent start)
		- Classifies each step as:
			- "walk"     when vertical change is within thresholds
			- "jump"     when it rises above jumpHeight
			- "freeFall" when it drops below fallHeight and there is no ground
		- Copies PathWaypoint.Label into Waypoint.label

	Params:
		path          - Path instance (reused across calls if you want)
		start         - agent start position
		finish        - goal position
		jumpHeight    - max upwards step considered walk
		fallHeight    - optional; drop size considered a fall
		raycastParams - optional; used to confirm free-fall vs stepping onto ground

	Returns:
		Array of Waypoint:
			{
				position : Vector3,
				status   : "walk" | "jump" | "freeFall",
				label    : string,
			}
]]
function PathUtil.getWaypoints(
	start: Vector3,
	finish: Vector3,
	jumpHeight: number,
	fallHeight: number?,           -- optional: defaults to floor(1.5 * jumpHeight)
	raycastParams: RaycastParams?,  -- optional: pass to control filtering
	path: Path?
): {Waypoint}
	local pathCreatedHere = (path == nil)
	local path = path or PathfindingService:CreatePath()
	-- Ensure the path has been computed before we try to read waypoints
	if path.Status == Enum.PathStatus.NoPath then
		path:ComputeAsync(start, finish)
	end

	-- Pull raw waypoints from the path; bail out if there is nothing useful
	local waypoints: {PathWaypoint} = path:GetWaypoints()
	if #waypoints == 0 then
		return {}
	end

	-- Use provided fallHeight or derive a slightly looser default from jumpHeight
	local resolvedFall = fallHeight or math.floor(1.5 * jumpHeight)

	-- Accumulate cleaned Waypoint records here
	local results: {Waypoint} = {}

	for i = 2, #waypoints do
		-- Roblox waypoint 1 mirrors the agent; skip it by starting at 2.
		local wp = waypoints[i]
		local prevPos: Vector3 = if i == 2 then start else waypoints[i - 1].Position

		-- Vertical delta between the previous point and this waypoint
		local dy = wp.Position.Y - prevPos.Y
		local status: "walk" | "jump" | "freeFall" = "walk"

		-- Tag this waypoint as a jump if it rises above the jumpHeight threshold
		if dy > jumpHeight then
			status = "jump"
		elseif dy <= -resolvedFall then
			-- Confirm it's actually a drop without ground along the segment.
			local mid = (prevPos + wp.Position) * 0.5
			local probe = math.max(resolvedFall * 1.25, 6)
			if not groundUnder(mid, probe, raycastParams) then
				status = "freeFall"
			end
		end

		-- Store the cleaned waypoint with its resolved movement status
		results[#results + 1] = {
			position = wp.Position,
			status = status,
			label = wp.Label or "",
		}
	end
	
	if pathCreatedHere then
		path:Destroy()
	end
	
	return results
end



local MOVE_TO_DEFAULT_TURN_RATE = math.rad(200) -- radians/sec

local function wrapRadiansPi(r: number): number
	-- Wrap to (-pi, pi]
	r = (r + math.pi) % (2 * math.pi) - math.pi
	return r
end

local function getYawFromLook(look: Vector3): number
	-- For CFrame.Angles(0, yaw, 0), LookVector ~= (-sin(yaw), 0, -cos(yaw))
	return math.atan2(-look.X, -look.Z)
end

local function getYawFromDir(dir: Vector3): number
	return math.atan2(-dir.X, -dir.Z)
end

--[[
	MoveTo

	Utility MoveTo for arbitrary PVInstances. Exists for cases where you
	want Humanoid:MoveTo-style motion without requiring a Humanoid.

	Specially useful for custom humanoids or when you just feel silly
	a want to make a part MoveTo :>

	Drives a PVInstance toward a goal at constant speed.
	Does not yield. Uses a Heartbeat loop.

	-- TODO: This implementation is rather dated, this function shouldn't take a `shouldFinish` callback, instead it should expose lifecycle hooks.
	Arguments:
		instance         - PVInstance to move
		goal             - world position to move toward
		walkSpeedGetter  - optional function returning speed (studs/sec) each frame
		shouldFinish     - optional function that can force-finish early
		timeout          - optional seconds before timing out


	Behavior:
		- Cancels any previous MoveTo on the same instance
		- Fires PathUtil.MoveToFinished(instance, goal, "reached") on arrival
		- Fires PathUtil.MoveToFinished(instance, goal, "timeout") on timeout
		- Does not fire if cancelled manually or destroyed

	Returns:
		() -> () cleanup function that cancels this MoveTo without firing the signal.
]]
function PathUtil.moveTo(
	instance: PVInstance,
	goal: Vector3,
	walkSpeedGetter: (() -> number)?,
	shouldFinish: ((goal: Vector3) -> boolean)?,
	timeout: number?
): () -> ()
	-- Cancel any previous MoveTo for this instance
	local previousCleanup = activeMoveTos[instance]
	if previousCleanup then
		previousCleanup()
	end

	local shouldFinishFn = shouldFinish or function(_: Vector3): boolean
		return false
	end

	-- Coalesce to a getter that always returns a number
	local getWalkSpeed = walkSpeedGetter or function(): number
		return MOVE_TO_DEFAULT_SPEED
	end

	-- Track if we already signaled finished
	local finished = false

	-- Connections for movement and destruction
	local moveConnection: RBXScriptConnection? = nil
	local destroyConnection: RBXScriptConnection? = nil

	-- Track elapsed time for timeout, if any
	local elapsed = 0
	local hasTimeout = (timeout ~= nil and timeout > 0)

	-- Local cleanup: disconnects everything and clears the lookup
	local function cleanup()
		if moveConnection then
			moveConnection:Disconnect()
			moveConnection = nil
		end

		if destroyConnection then
			destroyConnection:Disconnect()
			destroyConnection = nil
		end

		activeMoveTos[instance] = nil
	end

	-- Watch for the instance being destroyed and stop silently
	destroyConnection = instance.Destroying:Connect(function()
		cleanup()
	end)

	-- Heartbeat driven movement loop
	moveConnection = RunService.Heartbeat:Connect(function(dt: number)
		-- If the instance left the tree, stop silently
		if instance.Parent == nil then
			cleanup()
			return
		end

		-- Advance timeout clock and check timeout
		if hasTimeout then
			elapsed += dt
			if elapsed >= (timeout :: number) then
				cleanup()
				if not finished then
					finished = true
					moveToFinished:Fire(instance, goal, "timeout")
				end
				return
			end
		end

		-- Optional early-finish hook
		if shouldFinishFn(goal) then
			cleanup()
			if not finished then
				finished = true
				moveToFinished:Fire(instance, goal, "reached")
			end
			return
		end

		-- Get current pivot and position
		local pivot = instance:GetPivot()
		local pos = pivot.Position

		-- Compute vector to goal
		local toGoal = goal - pos
		local distance = toGoal.Magnitude

		-- Check arrival
		if distance <= MOVE_TO_ARRIVE_EPSILON then
			cleanup()
			if not finished then
				finished = true
				moveToFinished:Fire(instance, goal, "reached")
			end
			return
		end

		-- Decide the speed for this frame
		local speed = getWalkSpeed()
		if speed <= 0 then
			-- Zero speed: do nothing this frame
			return
		end

		-- Move toward the goal at the chosen speed
		local dir = toGoal / distance
		local step = speed * dt
		if step > distance then
			step = distance
		end

		local newPos = pos + dir * step

		-- Rotate toward movement direction (yaw only), with a max turn rate like Humanoid
		local desiredFlat = Vector3.new(dir.X, 0, dir.Z)
		if desiredFlat.Magnitude >= 1e-4 then
			desiredFlat = desiredFlat.Unit

			local currentLook = pivot.LookVector
			local currentFlat = Vector3.new(currentLook.X, 0, currentLook.Z)

			local currentYaw: number
			if currentFlat.Magnitude < 1e-4 then
				-- If current facing is unusable (vertical / tiny), start from desired
				currentYaw = getYawFromDir(desiredFlat)
			else
				currentYaw = getYawFromLook(currentFlat.Unit)
			end

			local desiredYaw = getYawFromDir(desiredFlat)
			local delta = wrapRadiansPi(desiredYaw - currentYaw)

			local maxStep = MOVE_TO_DEFAULT_TURN_RATE * dt
			local yawStep = math.clamp(delta, -maxStep, maxStep)
			local newYaw = currentYaw + yawStep

			local cf = CFrame.new(newPos) * CFrame.Angles(0, newYaw, 0)
			instance:PivotTo(cf)
		else
			-- No meaningful horizontal direction, keep current rotation and just translate
			local cf = CFrame.new(newPos) * pivot.Rotation
			instance:PivotTo(cf)
		end
	end)

	-- Store so subsequent MoveTo calls can cancel this one
	activeMoveTos[instance] = cleanup

	-- Public cleanup cancels the MoveTo without firing the signal
	return cleanup
end


--[[
	getStandOffPosition
	===================
	**Description**
	Computes a standoff point along the line from `origin` toward `targetPosition`,
	stopping short of the destination or any blocking geometry.

	i.e: you want your humanoid to stop walking when its in front of its target
	instead of walking into it.

	The function raycasts toward the target and returns the furthest valid point
	the mover can reach without intersecting geometry, adjusted by an optional
	padding distance.

	**Behavior**
	- Raycasts from `origin` toward `targetPosition`
	- Stops before the first blocking hit, if any
	- Otherwise stops before the target position
	- Applies `stopDistancePadding` in both cases
	- Returns the RaycastResult only when a world hit caused the stop

	**Params**
	- [origin] [Vector3] -- starting position
	- [targetPosition] [Vector3] -- desired destination
	- [raycastParams] [RaycastParams] -- raycast filtering rules
	- [stopDistancePadding] [number] -- distance to stop before the hit or target

	**Returns**
	- [standOffPosition] [Vector3] -- computed stopping position
	- [hit] [RaycastResult?] -- hit that caused the stop, if any
]]
function PathUtil.getStandOffPosition(
	origin: Vector3,
	targetPosition: Vector3,
	raycastParams: RaycastParams,
	stopDistancePadding: number?
): (Vector3, RaycastResult?)
	local stopDistancePadding = stopDistancePadding or 0
	local padding = math.max(0, stopDistancePadding)
	local toTarget = targetPosition - origin
	local dist = toTarget.Magnitude
	if dist <= 1e-6 then
		return origin, nil
	end

	local dir = toTarget / dist

	local hit = workspace:Raycast(origin, dir * dist, raycastParams)
	if hit then
		local stopDist = math.max(0, hit.Distance - padding)
		return origin + dir * stopDist, hit
	end

	local stopDist = math.max(0, dist - padding)
	return origin + dir * stopDist, nil
end


return PathUtil
