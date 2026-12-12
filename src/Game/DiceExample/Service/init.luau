--!strict
--[[
    DiceExample (Server)
    ====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    The client asks for a roll. Only the server picks the face.
]]

const Network = require(script.Network)
const random = Random.new()
const Service = {}

--[=[
    @server
    @tag Authoritative

    onInit
    ======

    Listen for the whole server session. Reply to the player who asked
    so a second player rolling a die won't change your result.
]=]
function Service.onInit()
    Network.Roll.SetCallback(function(player: Player)
        Network.Rolled.Fire(player, random:NextInteger(1, 6))
    end)
end

return Service
