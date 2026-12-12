--!strict
--[[
    OffsetCamera (Client)
    =====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Zoom in over your character's shoulder. Turn the camera a little and
    the head follows. Keep turning and the waist and feet catch up.

        const camera = Devkit.OffsetCamera
        camera.settings.offsets = {
            [0.5] = CFrame.identity,
            [3] = CFrame.new(1.75, 0, 0),
            [12.5] = CFrame.new(0, 2, 0),
        }
        camera.enable()
        bin.camera = camera.disable

    Set mirrorOffsets to switch shoulders. Set bendToFollowCamera to false
    to keep the framing without the turn. If another controller steers the
    character, set managesCharacterFacing to false. You can change these
    while the camera is running.

    Adapted from Offset Camera and Vyn's PlayerModule patch.
    https://devforum.roblox.com/t/3177209
]]

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")
const StarterPlayer = game:GetService("StarterPlayer")
const VRService = game:GetService("VRService")

const Pose = require(script.Pose)
const settings = require(script.Settings)
const ZoomOffsets = require(script.ZoomOffsets)

export type ROffsetCameraSettings = typeof(settings)

const OffsetCamera = {
    settings = settings,
    setLookAngles = Pose.setLookAngles,
}

local revision = 0
local detach: (() -> ())?
local character: Model?
local lookAngles: Vector2?
local steered: Humanoid?
local autoRotate = true

const function releaseFacing()
    if steered then
        steered.AutoRotate = autoRotate
        steered = nil
    end
end

const function clearPose()
    if character then
        Pose.setLookAngles(character, nil)
        character = nil
        lookAngles = nil
    end
end

--[=[
    @private

    follow
    ======

    Spectating another player should never steer their body or send their
    pose as yours. Give AutoRotate back on a seat, cutscene or subject change.
]=]
const function follow(camera: Camera, humanoid: Humanoid?)
    const model = Players.LocalPlayer.Character
    const root = humanoid and humanoid.RootPart
    if not model or not humanoid or humanoid.Parent ~= model or not root or humanoid.Health <= 0
        or humanoid:GetState() == Enum.HumanoidStateType.Swimming or humanoid.PlatformStand then
        releaseFacing()
        clearPose()
        return
    end

    const pitch, facing = camera.CFrame:ToOrientation()
    const _, relativeYaw = root.CFrame:ToObjectSpace(camera.CFrame):ToOrientation()
    const yaw = -relativeYaw
    const low, high = settings.minHeadYaw, settings.maxHeadYaw
    local turn = math.clamp(yaw, low, high)
    const steer = settings.managesCharacterFacing and settings.rotateCharacterYawToFollowCamera
        and not root:IsGrounded() and not humanoid.SeatPart
    if steered ~= humanoid or not steer then
        releaseFacing()
    end
    if steer then
        if not steered then
            steered = humanoid
            autoRotate = humanoid.AutoRotate
        end
        humanoid.AutoRotate = false
        if humanoid.MoveDirection.Magnitude > 0 then
            root:PivotTo(CFrame.fromOrientation(0, facing + yaw * 0.9, 0) + root.Position)
        elseif yaw <= low or yaw >= high then
            root:PivotTo(CFrame.fromOrientation(0, facing + turn * 0.9999, 0) + root.Position)
        end
    elseif high - low < 2 * math.pi then
        -- Looking behind a seated character brings the head back toward centre.
        turn -= (yaw - turn) * (high - low) / (2 * math.pi - (high - low))
    end

    if character ~= model or not settings.bendToFollowCamera then
        clearPose()
    end
    if settings.bendToFollowCamera then
        character = model
        lookAngles = Vector2.new(pitch, turn)
        Pose.setLookAngles(model, lookAngles)
    end
end

const function getHumanoid(subject: Instance?): Humanoid?
    if subject and subject:IsA("Humanoid") then
        return subject
    elseif subject and subject:IsA("VehicleSeat") then
        return subject.Occupant
    elseif subject and subject:IsA("SkateboardPlatform") then
        return subject.ControllingHumanoid
    end
    return nil
end

--[=[
    @private

    attach
    ======

    Keep Roblox's controller in charge of input, Follow, zoom and occlusion.
    Its previous camera position must stay in world space. Apply the shoulder
    offset after the native update so it won't turn a stationary Follow camera.

    The PlayerModule controller is private to Roblox. Keep all its untyped
    method access here and restore the exact object we changed on teardown.
]=]
const function attach(cameras: any): () -> ()
    const update = cameras.Update
    const useVehicle = cameras.ShouldUseVehicleCamera
    local controller: any = nil
    local restore: (() -> ())?
    local up = Vector3.yAxis

    const function useClassic(self: any): boolean
        const current = workspace.CurrentCamera
        if current and current.CameraType == Enum.CameraType.Custom and not VRService.VREnabled then
            return false
        end
        return useVehicle(self)
    end

    const function bind(active: any)
        const getPosition = active.GetSubjectPosition
        const calculateLook = active.CalculateNewLookCFrameFromArg
        const function subjectPosition(self: any): Vector3?
            const subject = workspace.CurrentCamera.CameraSubject
            const humanoid = getHumanoid(subject)
            const name = settings.subjectName
            const seated = subject and subject:IsA("VehicleSeat")
            const parent = if humanoid and not (seated and settings.centerOnVehicle) then humanoid.Parent else subject
            const target = if name and parent then parent:FindFirstChild(name, true) else nil
            if target and target:IsA("Attachment") then
                up = target.WorldCFrame.UpVector
                return target.WorldPosition
            elseif target and target:IsA("BasePart") then
                up = target.CFrame.UpVector
                return target.Position
            end
            const part = if subject and subject:IsA("BasePart") then subject else humanoid and humanoid.RootPart
            up = if part then part.CFrame.UpVector else Vector3.yAxis
            return getPosition(self)
        end

        const function look(self: any, supplied: Vector3?, input: Vector2): CFrame
            const direction = supplied or self:GetCameraLookVector()
            const pitch = math.asin(math.clamp(direction.Y, -1, 1))
            const vertical = math.clamp(input.Y * settings.verticalSensitivity,
                pitch - settings.maxHeadPitch, pitch - settings.minHeadPitch)
            local horizontal = input.X * settings.horizontalSensitivity
            const camera = workspace.CurrentCamera
            const subject = camera.CameraSubject
            const humanoid = getHumanoid(subject)
            const seated = humanoid and humanoid.Sit
            const restrict = if seated then settings.restrictCameraByTorsoYawWhenSitting
                else settings.restrictCameraByTorsoYawWhenStanding
            if restrict and humanoid then
                const part = humanoid.SeatPart or humanoid.RootPart
                if part then
                    const _, yaw = part.CFrame:ToObjectSpace(camera.CFrame):ToOrientation()
                    horizontal = math.clamp(horizontal - yaw, settings.minHeadYaw, settings.maxHeadYaw) + yaw
                end
            end
            return calculateLook(self, supplied, Vector2.new(horizontal, vertical))
        end

        active.GetSubjectPosition = subjectPosition
        active.CalculateNewLookCFrameFromArg = look
        restore = function()
            if active.GetSubjectPosition == subjectPosition then
                active.GetSubjectPosition = getPosition
            end
            if active.CalculateNewLookCFrameFromArg == look then
                active.CalculateNewLookCFrameFromArg = calculateLook
            end
        end
    end

    const function cameraUpdate(self: any, ...: any)
        const camera = workspace.CurrentCamera
        const active = self.activeCameraController
        const supported = camera and camera.CameraType == Enum.CameraType.Custom and not VRService.VREnabled
            and active and active.GetCameraToggleOffset and active.CalculateNewLookCFrameFromArg
        const nextController = if supported then active else nil
        if controller ~= nextController then
            if restore then
                restore()
                restore = nil
            end
            controller = nextController
            if controller then
                bind(controller)
            end
        end

        update(self, ...)
        if not controller or not camera or not camera.CameraSubject then
            clearPose()
            releaseFacing()
            return
        end
        const distance = (camera.CFrame.Position - camera.Focus.Position).Magnitude
        camera.CFrame = ZoomOffsets.apply(camera.CFrame, distance, up)
        follow(camera, getHumanoid(camera.CameraSubject))
    end

    const wasDriving = useVehicle(cameras)
    cameras.ShouldUseVehicleCamera = useClassic
    cameras.Update = cameraUpdate
    if wasDriving then
        cameras:ActivateCameraController()
    end

    return function()
        if restore then
            restore()
        end
        if cameras.Update == cameraUpdate then
            cameras.Update = update
        end
        if cameras.ShouldUseVehicleCamera == useClassic then
            cameras.ShouldUseVehicleCamera = useVehicle
            if useVehicle(cameras) then
                cameras:ActivateCameraController()
            end
        end
        clearPose()
        releaseFacing()
    end
end

--[=[
    @client

    getLookAngles
    =============

    The local camera's target before smoothing, in radians. Returns nil
    for both values while the camera isn't posing the local character.
]=]
function OffsetCamera.getLookAngles(): (Model?, Vector2?)
    return character, lookAngles
end

function OffsetCamera.isEnabled(): boolean
    return detach ~= nil
end

--[=[
    @client
    @yields

    enable
    ======

    Call from your controller once the player can look around. Loading the
    Devkit alone doesn't wait for PlayerModule or install a camera override.
    The current player scripts expose CameraModule under StarterPlayer.
    Older projects need a PlayerModule that returns the running camera.
]=]
function OffsetCamera.enable()
    assert(RunService:IsClient(), "[OffsetCamera] Only a client can enable the camera")
    if detach then
        return
    end
    const requested = revision
    assert(settings.minHeadPitch <= 0 and settings.maxHeadPitch >= 0
        and settings.minHeadYaw <= 0 and settings.maxHeadYaw >= 0 and settings.bendSpeed > 0,
        "[OffsetCamera] Angle limits must include zero and bendSpeed must be positive")
    const starterModule = StarterPlayer:FindFirstChild("PlayerModule")
    const playerScripts = Players.LocalPlayer:FindFirstChild("PlayerScripts")
    const playerModule = starterModule or (playerScripts and playerScripts:FindFirstChild("PlayerModule"))
        or StarterPlayer:WaitForChild("PlayerModule", 5)
    assert(playerModule and playerModule:IsA("ModuleScript"), "[OffsetCamera] PlayerModule didn't load")
    const module = playerModule:WaitForChild("CameraModule", 5)
    assert(module and module:IsA("ModuleScript"), "[OffsetCamera] PlayerModule has no CameraModule")
    local cameras: any = require(module)
    if not starterModule and type(cameras) == "table" and not cameras.Update then
        const legacy: any = require(playerModule)
        if type(legacy.GetCameras) == "function" then
            cameras = legacy:GetCameras()
        end
    end
    assert(type(cameras) == "table" and type(cameras.Update) == "function"
        and type(cameras.ShouldUseVehicleCamera) == "function" and type(cameras.ActivateCameraController) == "function",
        "[OffsetCamera] This PlayerModule must return its running CameraModule instance")
    -- A controller can close while require is yielding.
    if requested == revision and not detach then
        detach = attach(cameras)
    end
end

--[=[
    @client
    @tag Cleanup

    disable
    =======

    Restore Roblox's camera methods and the character's original AutoRotate.
    The neck and waist ease back to the playing animation.
]=]
function OffsetCamera.disable()
    revision += 1
    if detach then
        detach()
        detach = nil
    end
end

function OffsetCamera.toggle()
    if detach then
        OffsetCamera.disable()
    else
        OffsetCamera.enable()
    end
end

return OffsetCamera
