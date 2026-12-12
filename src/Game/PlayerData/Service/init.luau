--!strict
--[[
    PlayerData (Server)
    ===================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    The wallet reads and writes the same coins that ProfileStore saves.
    Only send the starting balance to the owner. Another feature can
    add private fields to Template without exposing them here.
]]

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Devkit = require(ReplicatedStorage.Devkit)
const Template = require(script.Template)
const Network = require(script.Network)

export type RPlayerData = typeof(Template)
const profiles = Devkit.ProfileLoader.new({
    name = "PlayerData",
    template = Template,
    migrations = require(script.Migrations),
    mock = RunService:IsStudio(),
})

const Service = {
    load = profiles.load,
    unload = profiles.unload,
    getData = profiles.getData,
    getProfile = profiles.getProfile,
    reset = profiles.reset,
}

-- A request can beat the profile load or arrive much later. Remember
-- the first request until both sides are ready, then ignore duplicates.
const requests: { [Player]: "waiting" | "sent" } = {}

const function sendSnapshot(player: Player, data: RPlayerData)
    requests[player] = "sent"
    Network.Loaded.Fire(player, data.coins)
end

--[=[
    @server

    onInit
    ======

    Register once per server. A player who leaves mid-load never gets a
    hook or a cleanup bin, so forget their pending request here too.
]=]
function Service.onInit()
    Players.PlayerRemoving:Connect(function(player)
        requests[player] = nil
    end)
    Network.Request.SetCallback(function(player)
        if player.Parent ~= Players or requests[player] ~= nil then
            return
        end

        const data = profiles.getData(player)
        if data then
            sendSnapshot(player, data)
        else
            requests[player] = "waiting"
        end
    end)
end

--[=[
    @server

    onPlayerLoaded
    ==============

    Answer an early request now that the migrations have finished.
]=]
function Service.onPlayerLoaded(player: Player, data: RPlayerData)
    if requests[player] == "waiting" then
        sendSnapshot(player, data)
    end
end

return Service
