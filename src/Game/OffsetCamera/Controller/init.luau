--!strict
--[[
    OffsetCamera (Client)
    =====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Other players can see you look around even if they use the default
    camera. This feature never turns anyone's camera on.
]]

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")
const Devkit = require(game:GetService("ReplicatedStorage").Devkit)
const Network = require(script.Network)
const OffsetCamera = Devkit.OffsetCamera
const CleanupUtil = Devkit.CleanupUtil
const ObservableUtil = Devkit.ObservableUtil
const Controller = {}

const INTERVAL = 1 / 12
const bins: { [Player]: Devkit.RCleanupBin } = {}

const function watchPlayer(player: Player)
    if player == Players.LocalPlayer or player.Parent ~= Players then
        return
    end
    const bin: Devkit.RCleanupBin = {}
    bins[player] = bin
    const characterBin = CleanupUtil.nest(bin)
    bin.added, bin.removing = ObservableUtil.character(player, function(character)
        CleanupUtil.empty(characterBin)
        characterBin.look = ObservableUtil.attributeChanged(character, "OffsetCameraLook", function(angles)
            OffsetCamera.setLookAngles(character, angles)
        end)
        characterBin.reset = function()
            OffsetCamera.setLookAngles(character, nil)
        end
    end, function()
        CleanupUtil.empty(characterBin)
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
    ObservableUtil.player(watchPlayer, function(player)
        const bin = bins[player]
        if bin then
            CleanupUtil.empty(bin)
            bins[player] = nil
        end
    end)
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
