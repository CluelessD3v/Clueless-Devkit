--!strict
--[[
    Pose (Client)
    =============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    OffsetCamera's waist and neck rotations. The local camera and other
    players' characters use the same spring and the same angle limits.
]]

const RunService = game:GetService("RunService")
const Spring = require(script.Parent.Parent.SonaSpringUtil)
const settings = require(script.Parent.Settings)
const HALF_PI = math.pi / 2

type PoseState = {
    spring: Spring.Spring<Vector3>,
    restore: (() -> ())?,
    root: Motor6D?,
    hipHeight: number?,
}

const poses: { [Model]: PoseState } = {}
local applier: RBXScriptConnection?
const Pose = {}

const function waistAngle(angle: number, min: number, max: number, low: number, high: number, weight: number): number
    const limit = if angle < 0 then min else max
    const share = if angle < 0 then low else high
    return if angle == 0 or math.abs(limit) < 1e-4 then 0 else limit * share * (angle / limit) ^ weight
end

--[=[
    @private

    applyR6
    =======

    R6 has no waist. Turning the root also turns the legs, so move both hip
    pivots to the middle of the torso and counter-rotate them. Save the rig's
    actual rest offsets. A scaled or custom character may have different ones.
]=]
const function applyR6(
    character: Model, humanoid: Humanoid, pose: PoseState,
    waistPitch: number, waistYaw: number, neckPitch: number, neckYaw: number
)
    const torso = character:FindFirstChild("Torso")
    const rootPart = humanoid.RootPart
    const root = rootPart and rootPart:FindFirstChild("RootJoint")
    const left = torso and torso:FindFirstChild("Left Hip")
    const right = torso and torso:FindFirstChild("Right Hip")
    const neck = torso and torso:FindFirstChild("Neck")
    -- CharacterAdded can fire before all the parts have replicated.
    if not (torso and torso:IsA("BasePart") and root and root:IsA("Motor6D")
        and left and left:IsA("Motor6D") and right and right:IsA("Motor6D")
        and neck and neck:IsA("Motor6D")) then
        return
    end

    if pose.root ~= root then
        if pose.restore then
            pose.restore()
        end
        const height, rootC1, neckC1 = humanoid.HipHeight, root.C1, neck.C1
        const leftC0, leftC1, rightC0, rightC1 = left.C0, left.C1, right.C0, right.C1
        pose.root = root
        pose.hipHeight = height
        pose.restore = function()
            humanoid.HipHeight = height
            root.C1, neck.C1 = rootC1, neckC1
            left.C0, left.C1 = leftC0, leftC1
            right.C0, right.C1 = rightC0, rightC1
        end
    end

    humanoid.HipHeight = (pose.hipHeight or 0) + (math.cos(waistPitch) - 1) * torso.Size.Y / 2
    root.C1 = CFrame.fromOrientation(waistPitch - HALF_PI, math.pi, waistYaw) + root.C1.Position
    const hipX = if waistYaw == 0 then 1 else 0
    left.C0 = left.C0.Rotation + Vector3.new(-hipX, -1, 0)
    right.C0 = right.C0.Rotation + Vector3.new(hipX, -1, 0)
    left.C1 = CFrame.fromOrientation(0, -waistYaw - HALF_PI, -waistPitch) + Vector3.new(0.5 - hipX, 1, 0)
    right.C1 = CFrame.fromOrientation(0, -waistYaw + HALF_PI, waistPitch) + Vector3.new(hipX - 0.5, 1, 0)
    neck.C1 = CFrame.fromOrientation(neckPitch - HALF_PI, neckYaw - math.pi, 0) + neck.C1.Position
end

--[=[
    @private

    apply
    =====

    Apply once after the Animator has evaluated, even when the spring has
    settled. A throttled frame still contains our previous offset, so skip it.
    The original bend rotated C1. Invert that rotation to apply it to Transform.
]=]
const function apply(character: Model, humanoid: Humanoid, pose: PoseState, angles: Vector3)
    const pitch, yaw = angles.X, angles.Y
    const waistPitch = waistAngle(pitch, settings.minHeadPitch, settings.maxHeadPitch,
        settings.minTorsoPitchPercent, settings.maxTorsoPitchPercent, settings.torsoPitchWeight)
    const waistYaw = waistAngle(yaw, settings.minHeadYaw, settings.maxHeadYaw,
        settings.minTorsoYawPercent, settings.maxTorsoYawPercent, settings.torsoYawWeight)
    const neckPitch, neckYaw = pitch - waistPitch, yaw - waistYaw

    if humanoid.RigType == Enum.HumanoidRigType.R6 then
        applyR6(character, humanoid, pose, waistPitch, waistYaw, neckPitch, neckYaw)
        return
    end

    const animator = humanoid:FindFirstChildOfClass("Animator")
    if not animator or animator.EvaluationThrottled then
        return
    end
    const torso = character:FindFirstChild("UpperTorso")
    const head = character:FindFirstChild("Head")
    const waist = torso and torso:FindFirstChild("Waist")
    const neck = head and head:FindFirstChild("Neck")
    if waist and (waist:IsA("AnimationConstraint") or waist:IsA("Motor6D")) then
        waist.Transform = CFrame.fromEulerAnglesXYZ(-waistPitch, waistYaw, 0):Inverse() * waist.Transform
    end
    if neck and (neck:IsA("AnimationConstraint") or neck:IsA("Motor6D")) then
        neck.Transform = CFrame.fromOrientation(-neckPitch, neckYaw, 0):Inverse() * neck.Transform
    end
end

const function step(dt: number)
    for character, pose in poses do
        const humanoid = character:FindFirstChildOfClass("Humanoid")
        const spring = pose.spring
        spring.frequency = settings.bendSpeed
        const angles = Spring.update(spring, math.min(dt, 0.25))
        if not character.Parent or not humanoid or humanoid.Health <= 0
            or (spring.target == Vector3.zero and spring.sleeping) then
            if pose.restore then
                pose.restore()
            end
            poses[character] = nil
        else
            apply(character, humanoid, pose, angles)
        end
    end
    if not next(poses) and applier then
        applier:Disconnect()
        applier = nil
    end
end

--[=[
    @client
    @tag Cleanup

    setLookAngles
    =============

    Pass the pitch and yaw in radians relative to the character. Positive
    pitch looks up and positive yaw looks right. Pass nil to ease back to
    the animation. The last resting pose releases the simulation connection.
]=]
function Pose.setLookAngles(character: Model, angles: Vector2?)
    if angles then
        assert(math.abs(angles.X) < math.huge and math.abs(angles.Y) < math.huge,
            "[OffsetCamera] Expected finite pitch and yaw")
    end
    const target = if angles then Vector3.new(
        math.clamp(angles.X, settings.minHeadPitch, settings.maxHeadPitch),
        math.clamp(angles.Y, settings.minHeadYaw, settings.maxHeadYaw), 0
    ) else Vector3.zero
    const pose = poses[character]
    if pose then
        pose.spring.target = target
    elseif target ~= Vector3.zero then
        const spring = Spring.new(Vector3.zero, settings.bendSpeed, 1, nil :: any)
        -- This spring belongs to PreSimulation. Leave the shared runner alone.
        spring.disconnect()
        spring.target = target
        poses[character] = { spring = spring }
        if not applier then
            applier = RunService.PreSimulation:Connect(step)
        end
    end
end

return Pose
