--!strict
--[[
    PathUtil (Shared)
    =================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    PathfindingService gives you a route. Without a Humanoid, you
    still have to move the NPC along it, turn at corners and stop
    when its plans change. PathUtil does this for a Model or BasePart
    so you don't have to write a Heartbeat loop for each NPC.

    Say a shopkeeper leaves the counter to greet a customer. The
    customer can keep walking, so give moveTo a function that reads
    their position each frame.

        const PathUtil = Devkit.PathUtil
        bin.greeting = PathUtil.moveTo(shopkeeper, function()
            return customer:GetPivot().Position
        end, {
            speed = 8,
            arrivalRadius = 4,
            timeout = 5,
        })

    The shopkeeper stops four studs away. If the counter is in the
    way, use getWaypoints to plan a route and followPath to walk it.
    Both movers use PivotTo and don't check for collisions. If the
    aisle gets blocked, you'll need to plan another route.

    Why only one move per instance?
    -------------------------------
    The shopkeeper breaks off the greeting to restock a shelf.
    Cleaning up the greeting used to erase our record of the trip to
    the shelf. The next order left two moves fighting over the same
    model. Now each cleanup function can only cancel its own move.
]]

const PathfindingService = game:GetService("PathfindingService")
const RunService = game:GetService("RunService")
const Workspace = game:GetService("Workspace")

const CleanupUtil = require(script.Parent.CleanupUtil)

export type RWaypoint = {
    position: Vector3,
    status: "walk" | "jump" | "freeFall" | "custom",
    label: string,
}

export type WaypointParams = {
    path: Path?,
    jumpHeight: number?,
    fallHeight: number?,
    raycastParams: RaycastParams?,
}

export type MoveDestination = Vector3 | (() -> Vector3)
export type MoveFinishedReason = "reached" | "timeout"
export type MoveParams = {
    speed: (number | (() -> number))?,
    turnRate: number?,
    arrivalRadius: number?,
    timeout: number?,
    onFinished: ((reason: MoveFinishedReason) -> ())?,
}

type WaypointCallback = (waypoint: RWaypoint, index: number) -> ()
export type FollowPathParams = MoveParams & {
    onWaypointReached: WaypointCallback?,
}

const PathUtil = {}
const active: { [PVInstance]: () -> () } = {}

--[=[
    @yields

    getWaypoints
    ============

    Reuse a Path for its agent settings. Its Success status can refer
    to the last trip. We used to skip ComputeAsync in that case and
    send the shopkeeper back to the previous goal. We now compute
    every trip and skip the first waypoint, which is the start.

        const route = PathUtil.getWaypoints(start, goal, { path = shopkeeperPath })

    We used to treat a jump across a level gap as a walk because the
    height never changed. Roblox's Jump and Custom actions take
    priority now. For other steps we check the climb or drop. The
    default step height is 2 studs and the fall threshold is 1.5
    times that height.

    @param params -- You own any Path you pass in. Wait for this call to
        finish before computing another route on the same Path.
    @return {RWaypoint} -- Empty if there is no route or no step to take.
]=]
function PathUtil.getWaypoints(start: Vector3, goal: Vector3, params: WaypointParams?): {RWaypoint}
    const settings: WaypointParams = params or {}
    const jumpHeight = settings.jumpHeight or 2
    const fallHeight = settings.fallHeight or jumpHeight * 1.5
    assert(jumpHeight >= 0 and jumpHeight < math.huge, "[PathUtil] expected a finite, nonnegative jumpHeight")
    assert(fallHeight >= 0 and fallHeight < math.huge, "[PathUtil] expected a finite, nonnegative fallHeight")

    const path = settings.path or PathfindingService:CreatePath()
    const ok, raw = pcall(function(): {PathWaypoint}
        path:ComputeAsync(start, goal)
        if path.Status ~= Enum.PathStatus.Success then
            return {}
        end
        return path:GetWaypoints()
    end)
    if not settings.path then
        path:Destroy()
    end
    if not ok then
        error(raw, 0)
    end

    const waypoints: {RWaypoint} = {}
    for i = 2, #raw do
        const previous = raw[i - 1].Position
        const point = raw[i]
        const rise = point.Position.Y - previous.Y
        local status: "walk" | "jump" | "freeFall" | "custom" = "walk"
        if point.Action == Enum.PathWaypointAction.Custom then
            status = "custom"
        elseif point.Action == Enum.PathWaypointAction.Jump or rise > jumpHeight then
            status = "jump"
        elseif rise < 0 and -rise >= fallHeight then
            -- Probe from the ledge's height. A ray starting halfway down
            -- the drop could mistake the landing for a walkable step.
            const middle = previous:Lerp(point.Position, 0.5)
            const origin = Vector3.new(middle.X, previous.Y + 0.5, middle.Z)
            if not Workspace:Raycast(origin, -Vector3.yAxis * (fallHeight + 0.5), settings.raycastParams) then
                status = "freeFall"
            end
        end

        waypoints[i - 1] = { position = point.Position, status = status, label = point.Label }
    end
    return waypoints
end

--[=[
    getStandOffPosition
    ===================

    Stop short of the goal or the first obstruction, whichever comes
    first. If you're already closer than the padding, stay where you are.
    A single ray checks the center line. It doesn't test whether the
    whole model fits.

        const stop, hit = PathUtil.getStandOffPosition(start, goal, 4, filter)
]=]
function PathUtil.getStandOffPosition(
    origin: Vector3,
    target: Vector3,
    padding: number?,
    raycastParams: RaycastParams?
): (Vector3, RaycastResult?)
    const offset = target - origin
    const distance = offset.Magnitude
    if distance <= 1e-6 then
        return origin, nil
    end

    const hit = Workspace:Raycast(origin, offset, raycastParams)
    const limit = if hit then hit.Distance else distance
    const travel = math.max(0, limit - math.max(0, padding or 0))
    return origin + offset * (travel / distance), hit
end

--[=[
    @private

    advance
    =======

    Spend only the time this segment takes. A fast mover might reach
    several corners in one frame. Turning uses the same time budget
    as translation so short segments don't grant extra rotation.
]=]
const function advance(
    instance: PVInstance,
    goal: Vector3,
    radius: number,
    speed: number,
    turnRate: number,
    dt: number
): (boolean, number)
    const pivot = instance:GetPivot()
    const offset = goal - pivot.Position
    const distance = offset.Magnitude
    assert(distance < math.huge, "[PathUtil] expected a finite destination")
    const travel = distance - radius
    if travel <= 0 then
        return true, dt
    end
    if speed == 0 or dt <= 0 then
        return false, 0
    end

    const reached = travel <= speed * dt
    const used = if reached then travel / speed else dt
    const direction = offset / distance
    const nextPosition = if reached then goal - direction * radius else pivot.Position + direction * (speed * dt)
    local rotation = pivot.Rotation
    if turnRate > 0 and direction.X ^ 2 + direction.Z ^ 2 > 1e-8 then
        const look = pivot.LookVector
        const current = math.atan2(-look.X, -look.Z)
        const desired = math.atan2(-direction.X, -direction.Z)
        const delta = (desired - current + math.pi) % (2 * math.pi) - math.pi
        const limit = turnRate * used
        rotation = CFrame.Angles(0, current + math.clamp(delta, -limit, limit), 0)
    end
    instance:PivotTo(CFrame.new(nextPosition) * rotation)
    return reached, math.max(0, dt - used)
end

--[=[
    @private

    startMove
    =========

    At 10 studs per second, a two-stud trip takes 0.2 seconds. That's
    enough to beat a timeout of 0.25 seconds. We used to check for
    arrival on the next frame, so a frame at 0.3 seconds could report
    a timeout after the mover had already arrived. Limit the step to
    the time left and check for arrival in the same frame.

    A waypoint callback can start another move. Check which move is
    still active before advancing or firing onFinished.
]=]
const function startMove(
    instance: PVInstance,
    destination: MoveDestination | {RWaypoint},
    params: MoveParams?,
    onWaypointReached: WaypointCallback?
): () -> ()
    const settings: MoveParams = params or {}
    const speed = settings.speed or 16
    const turnRate = math.rad(settings.turnRate or 200)
    const radius = settings.arrivalRadius or 0
    const onFinished = settings.onFinished
    local remaining = settings.timeout or math.huge
    assert(type(speed) == "function" or (speed >= 0 and speed < math.huge), "[PathUtil] expected a nonnegative speed")
    assert(turnRate >= 0 and turnRate < math.huge, "[PathUtil] expected a finite, nonnegative turnRate")
    assert(radius >= 0 and radius < math.huge, "[PathUtil] expected a finite, nonnegative arrivalRadius")
    assert(remaining > 0, "[PathUtil] timeout must be positive")

    const previous = active[instance]
    if previous then
        previous()
    end

    const bin: CleanupUtil.RCleanupBin = {}
    const function cancel()
        if active[instance] == cancel then
            active[instance] = nil
            CleanupUtil.empty(bin)
        end
    end

    const count = if type(destination) == "table" then #destination else 1
    local index = 1
    const function step(dt: number): MoveFinishedReason?
        const rate = if type(speed) == "function" then speed() else speed
        assert(rate >= 0 and rate < math.huge, "[PathUtil] speed must be finite and nonnegative")
        local budget = math.min(dt, remaining)
        remaining -= budget
        while index <= count and active[instance] == cancel do
            const route = destination
            const reachedWaypoint = onWaypointReached
            local goal: Vector3
            if type(route) == "table" then
                goal = route[index].position
            elseif type(route) == "function" then
                goal = route()
            else
                goal = route
            end
            if active[instance] ~= cancel or not instance.Parent then
                cancel()
                return nil
            end

            const tolerance = if index == count then radius else 0
            const arrived, leftover = advance(instance, goal, tolerance, rate, turnRate, budget)
            if not arrived or active[instance] ~= cancel then
                break
            end
            if reachedWaypoint and type(route) == "table" then
                reachedWaypoint(route[index], index)
            end
            if index == count then
                return "reached"
            end
            index += 1
            budget = leftover
        end
        if remaining <= 0 then
            return "timeout"
        end
        return nil
    end

    local stepping = false
    active[instance] = cancel
    bin.destroying = instance.Destroying:Connect(cancel)
    bin.heartbeat = RunService.Heartbeat:Connect(function(dt: number)
        if not instance.Parent then
            cancel()
            return
        end
        if stepping or active[instance] ~= cancel then
            return
        end

        stepping = true
        const ok, reason = pcall(step, dt)
        stepping = false
        if not ok then
            cancel()
            error(reason, 0)
        end
        if not instance.Parent then
            cancel()
        elseif reason and active[instance] == cancel then
            cancel()
            if onFinished then
                onFinished(reason)
            end
        end
    end)
    return cancel
end

--[=[
    @tag Cleanup

    moveTo
    ======

    Move straight toward a position. A function lets you change the goal
    or speed each frame without starting another move. Keep both getters
    quick and don't yield.

        bin.walk = PathUtil.moveTo(shopkeeper, counter.Position, {
            speed = function()
                return walkSpeed.value.Value
            end,
            turnRate = 0,
            onFinished = function(reason)
                if reason == "reached" then
                    openShop()
                end
            end,
        })

    Speed defaults to 16 studs per second. Zero pauses translation while
    the timeout keeps ticking. Turn rate defaults to 200 degrees per
    second. Set it to zero to leave rotation entirely up to you.

    @param params -- arrivalRadius defaults to zero. A positive timeout
        limits the whole move in seconds. Reaching the goal right at the
        deadline counts as "reached".
    @return () -> () -- Cancel silently. Replacing the move or removing
        the instance also stops it without firing onFinished.
]=]
function PathUtil.moveTo(instance: PVInstance, destination: MoveDestination, params: MoveParams?): () -> ()
    assert(typeof(destination) == "Vector3" or type(destination) == "function",
        "[PathUtil.moveTo] expected a Vector3 or a function returning one")
    return startMove(instance, destination, params, nil)
end

--[=[
    @tag Cleanup

    followPath
    ==========

    Visit each waypoint in order. Only the last one uses arrivalRadius.
    The mover travels in straight segments, including on jumps and drops.
    The status and label describe the route for your own animation or
    traversal logic. They don't trigger Humanoid actions.

        const route = PathUtil.getWaypoints(shopkeeper:GetPivot().Position, goal)
        if #route > 0 then
            bin.walk = PathUtil.followPath(shopkeeper, route, {
                onWaypointReached = function(waypoint, index)
                    print(index, waypoint.label)
                end,
            })
        end

    @param waypoints -- Keep this nonempty list unchanged during the move.
    @param params -- Same controls as moveTo. onWaypointReached runs before
        advancing to the next point and before the final onFinished.
    @return () -> () -- Cancels the rest of the route. Calling moveTo or
        followPath on the same instance also replaces the current route.
]=]
function PathUtil.followPath(instance: PVInstance, waypoints: {RWaypoint}, params: FollowPathParams?): () -> ()
    assert(#waypoints > 0, "[PathUtil.followPath] expected at least one waypoint")
    return startMove(instance, waypoints, params, if params then params.onWaypointReached else nil)
end

return PathUtil
