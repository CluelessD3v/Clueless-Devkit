--!strict
--[[
    OffsetCamera (Client)
    =====================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Other players can see you look around even if they use the default
    camera. This feature never turns anyone's camera on.
]]

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")
const Devkit = require(game:GetService("ReplicatedStorage").Devkit)
const Network = require(script.Network)
const OffsetCamera = Devkit.OffsetCamera
const Observable = Devkit.Observable
const Controller = {}

const INTERVAL = 1 / 12
const session: Devkit.RCleanupBin = {}

const function watchPlayer(bin: Devkit.RCleanupBin, player: Player)
    if player == Players.LocalPlayer then
        return
    end
    Observable.Lifecycle.character(bin, player, function(characterBin, character)
        characterBin.reset = function()
            OffsetCamera.setLookAngles(character, nil)
        end
        Observable.Reactive.attributeChanged(characterBin, character, "OffsetCameraLook", function(angles)
            OffsetCamera.setLookAngles(character, angles)
        end)
    end)
end

--[=[
    @client

    onInit
    ======

    Watch current and future characters for the lifetime of the session.
    Forget the character's spring on respawn and the player's bin on leave.
]=]
function Controller.onInit()
    Observable.Lifecycle.player(session, watchPlayer)
end

--[=[
    @client

    onReady
    =======

    Send tenths of a degree at most twelve times a second. Holding still
    sends nothing. The server stores the last target, so finish with one
    neutral sample when the camera stops driving the character.
]=]
function Controller.onReady()
    local nextSend = 0
    local previous: Model?
    local lastPitch, lastYaw = 0, 0
    RunService.Heartbeat:Connect(function()
        const now = os.clock()
        if now < nextSend then
            return
        end
        nextSend = now + INTERVAL
        const character, angles = OffsetCamera.getLookAngles()
        if character ~= previous then
            if previous and previous == Players.LocalPlayer.Character and (lastPitch ~= 0 or lastYaw ~= 0) then
                Network.Look.Fire(previous, 0, 0)
            end
            previous = character
            lastPitch, lastYaw = 0, 0
        end
        if character and angles then
            const pitch = math.round(math.deg(angles.X) * 10)
            const yaw = math.round(math.deg(angles.Y) * 10)
            if pitch ~= lastPitch or yaw ~= lastYaw then
                Network.Look.Fire(character, pitch, yaw)
                lastPitch, lastYaw = pitch, yaw
            end
        end
    end)
end

return Controller
