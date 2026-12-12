--!strict
--[[
    OffsetCamera settings (Client)
    ==============================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Distances are in studs. Angles are in radians. Each client has its own
    settings, including the way it divides a turn between the waist and neck.
]]

const player = game:GetService("Players").LocalPlayer
const firstPerson = if player then player.CameraMinZoomDistance else 0.5

return {
    subjectName = nil :: string?,
    centerOnVehicle = false,
    subjectRotationConvergence = {
        [firstPerson] = 1,
        [12.5] = 0,
    } :: { [number]: number },

    offsets = {
        [firstPerson] = CFrame.identity,
        [3] = CFrame.new(1.75, 0, 0),
    } :: { [number]: CFrame },
    mirrorOffsets = false,
    horizontalSensitivity = 1,
    verticalSensitivity = 1,

    bendToFollowCamera = true,
    bendSpeed = 10,
    rotateCharacterYawToFollowCamera = true,
    managesCharacterFacing = true,
    restrictCameraByTorsoYawWhenStanding = false,
    restrictCameraByTorsoYawWhenSitting = false,

    maxHeadPitch = math.rad(80),
    minHeadPitch = math.rad(-80),
    maxTorsoPitchPercent = 0.625,
    minTorsoPitchPercent = 0.5,
    torsoPitchWeight = 3,

    maxHeadYaw = math.rad(90),
    minHeadYaw = math.rad(-90),
    maxTorsoYawPercent = 0.5,
    minTorsoYawPercent = 0.5,
    torsoYawWeight = 1,
}
