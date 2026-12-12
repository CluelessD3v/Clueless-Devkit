--!strict
--[[
    PointingBeam (Client)
    =====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    PointingBeam draws a trail of arrows from one point to another.
    Say you're teaching someone how to refuel their boat. First, point
    them to the nearest fuel can. Once they pick it up, point them back
    to the tank.

        const PointingBeam = Devkit.PointingBeam
        const stopSearching = PointingBeam.closest(player, fuelCans)

        -- When the player picks up a can:
        stopSearching()
        bin.refuel = PointingBeam.create(player, boat.FuelTank)

    Each call owns one beam. Empty the step's bin when the tank is full.
    If the server decides when a step ends, send that change through
    the feature's Zap events. The controller decides what to draw.
]]

const RunService = game:GetService("RunService")
const UserInputService = game:GetService("UserInputService")
const Workspace = game:GetService("Workspace")

const CleanupUtil = require(script.Parent.CleanupUtil)

export type BeamTarget = Player | BasePart | Model | Attachment | Vector3
export type BeamSource = BeamTarget | "Cursor" | "Center"
export type BeamParams = {
    width: number?,
    color: Color3?,
}

type Targets = { read [number]: BeamTarget }
type ResolveTarget = (from: Vector3) -> Vector3?
const PointingBeam = {}

const function checkPoint(point: BeamTarget)
    assert(typeof(point) == "Vector3" or (typeof(point) == "Instance" and (
        point:IsA("Player") or point:IsA("Model") or point:IsA("BasePart") or point:IsA("Attachment")
    )), "[PointingBeam] expected a player, model, part, attachment or Vector3")
end

--[=[
    @client
    @private

    position
    ========

    Streaming can take a part out of Workspace without destroying it.
    A player can also lose their character between lives. A missing
    position hides the beam until the endpoint is available again.
]=]
const function position(point: BeamTarget): Vector3?
    if typeof(point) == "Vector3" then
        return point
    end
    if point:IsA("Player") then
        const character = point.Character
        const root = if character then character:FindFirstChild("HumanoidRootPart") else nil
        if root and root:IsA("BasePart") and root:IsDescendantOf(Workspace) then
            return root.Position
        end
        return nil
    end
    if not point:IsDescendantOf(Workspace) then
        return nil
    end
    if point:IsA("Attachment") then
        return point.WorldPosition
    end
    if point:IsA("BasePart") then
        return point.Position
    end

    -- Items can have a separate interaction point inside the model.
    if point:HasTag("Item") then
        const root = point:FindFirstChild("Root", true)
        if root and root:IsA("BasePart") then
            return root.Position
        end
    end
    if point.PrimaryPart then
        return point.PrimaryPart.Position
    end
    if point:FindFirstChildWhichIsA("BasePart", true) then
        return point:GetPivot().Position
    end
    return nil
end

--[=[
    @client
    @private

    origin
    ======

    Resolve the current camera each frame. A cutscene can replace it
    while a hint is on screen. Start just beyond the near clipping plane,
    but measure distance from the camera so mouse movement can't switch targets.
]=]
const function origin(source: BeamSource): (Vector3?, Vector3?)
    if type(source) ~= "string" then
        return position(source), nil
    end
    const camera = Workspace.CurrentCamera
    if not camera then
        return nil, nil
    end
    const pixel = if source == "Cursor" then UserInputService:GetMouseLocation() else camera.ViewportSize / 2
    const ray = camera:ViewportPointToRay(pixel.X, pixel.Y, math.abs(camera.NearPlaneZ) + 0.05)
    return ray.Origin, camera.CFrame.Position
end

--[=[
    @client
    @private

    draw
    ====

    Keep both attachments on Terrain. Parenting them to a character
    would destroy part of the beam on respawn. One attachment owns
    the beam itself, so neither endpoint needs an invisible part.
]=]
const function draw(
    source: BeamSource,
    destination: BeamTarget | ResolveTarget,
    params: BeamParams?
): () -> ()
    assert(RunService:IsClient(), "[PointingBeam] draw beams from a controller")
    if type(source) == "string" then
        assert(source == "Cursor" or source == "Center", "[PointingBeam] expected Cursor or Center")
    else
        checkPoint(source)
    end

    const width = if params then params.width else nil
    const color = if params then params.color else nil
    assert(width == nil or (width > 0 and width < math.huge), "[PointingBeam] width must be positive and finite")
    assert(color == nil or typeof(color) == "Color3", "[PointingBeam] color must be a Color3")

    const beam = script.GuideBeam:Clone()
    if width then
        beam.TextureLength *= width / beam.Width0
        beam.Width0 = width
        beam.Width1 = width
    end
    if color then
        beam.Color = ColorSequence.new(color)
    end

    const start = Instance.new("Attachment")
    const finish = Instance.new("Attachment")
    start.Name = "GuideBeamStart"
    finish.Name = "GuideBeamEnd"
    start.Parent = Workspace.Terrain
    finish.Parent = Workspace.Terrain
    beam.Attachment0 = start
    beam.Attachment1 = finish
    beam.Enabled = false
    beam.Parent = start

    const bin: CleanupUtil.RCleanupBin = { start = start, finish = finish }
    const function stop()
        CleanupUtil.empty(bin)
    end

    if typeof(source) == "Instance" then
        bin.source = source.Destroying:Connect(stop)
    end
    if typeof(destination) == "Instance" then
        bin.destination = destination.Destroying:Connect(stop)
    end

    const function update()
        const from, cameraPosition = origin(source)
        if not from then
            beam.Enabled = false
            return
        end

        const to = if type(destination) == "function" then destination(cameraPosition or from) else position(destination)
        if not to then
            beam.Enabled = false
            return
        end
        start.WorldPosition = from
        finish.WorldPosition = to
        beam.Enabled = true
    end

    update()
    bin.render = RunService.PreRender:Connect(update)
    return stop
end

--[=[
    @client
    @tag Cleanup

    create
    ======

    Pass a player to follow their character across respawns, or use
    an attachment to point at a particular spot, like a fuel cap.

        bin.cap = PointingBeam.create("Cursor", boat.FuelCap, {
            color = Color3.fromRGB(255, 195, 75),
            width = 0.5,
        })

    "Cursor" follows the mouse. Use "Center" for a fixed crosshair.
    A Vector3 stays put. Width also scales the arrow spacing.

    @return () -> () -- Stops just this beam. Destroying either instance
        ends it too. Taking it out of Workspace only hides the beam.
]=]
function PointingBeam.create(source: BeamSource, target: BeamTarget, params: BeamParams?): () -> ()
    checkPoint(target)
    return draw(source, target, params)
end

--[=[
    @client
    @tag Cleanup

    closest
    =======

    Follow the nearest available target as the source or targets move.
    If the closest fuel can streams out, the next one takes its place.

        bin.guide = PointingBeam.closest(player, fuelCans)

    For "Center" and "Cursor", distance is measured from the camera.

    @param targets -- The beam reads the same list each frame. Add or
        remove entries in place. An empty list hides the beam.
    @return () -> () -- Stop the search when the objective ends, even
        if there are no targets left.
]=]
function PointingBeam.closest(source: BeamSource, targets: Targets, params: BeamParams?): () -> ()
    assert(type(targets) == "table", "[PointingBeam.closest] expected a list of targets")
    for _, target in targets do
        checkPoint(target)
    end

    -- Skip missing targets without sorting or changing the caller's list.
    const function nearest(from: Vector3): Vector3?
        local best = math.huge
        local closest: Vector3? = nil
        for _, target in targets do
            const candidate = position(target)
            if not candidate then
                continue
            end
            const delta = candidate - from
            const distance = delta:Dot(delta)
            if distance < best then
                best = distance
                closest = candidate
            end
        end
        return closest
    end

    return draw(source, nearest, params)
end

return PointingBeam
