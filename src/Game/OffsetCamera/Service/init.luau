--!strict
--[[
    OffsetCamera (Server)
    =====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Publish a character's latest look direction. A player who joins later
    or streams the character back in gets the current pose with the model.
]]

const Network = require(script.Network)
const Players = game:GetService("Players")
const Service = {}
const nextUpdate: { [Player]: number } = {}
const INTERVAL = 1 / 12
const BURST = 3

--[=[
    @server

    onInit
    ======

    Accept only the sender's current character. The model can disappear in
    transit during a respawn. Allow a few updates to arrive together after a
    hitch. A reset clears the attribute even if the last update used the budget.
]=]
function Service.onInit()
    Players.PlayerRemoving:Connect(function(player)
        nextUpdate[player] = nil
    end)
    Network.Look.SetCallback(function(player: Player, character: Model?, pitch: number, yaw: number)
        if not character or character ~= player.Character or math.abs(pitch) > 900 or math.abs(yaw) > 1800 then
            return
        end
        const now = os.clock()
        const nextTime = math.max(nextUpdate[player] or now, now)
        if pitch == 0 and yaw == 0 then
            if character:GetAttribute("OffsetCameraLook") ~= nil then
                character:SetAttribute("OffsetCameraLook", nil)
            end
            return
        end
        if nextTime >= now + BURST * INTERVAL then
            return
        end
        const humanoid = character:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 then
            return
        end
        nextUpdate[player] = nextTime + INTERVAL
        character:SetAttribute("OffsetCameraLook", Vector2.new(math.rad(pitch / 10), math.rad(yaw / 10)))
    end)
end

return Service
