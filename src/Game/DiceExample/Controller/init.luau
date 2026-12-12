--!strict
--[[
    DiceExample (Client)
    ====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Roll a die once when the client starts and print the server's reply.
]]

const Network = require(script.Network)
const Controller = {}

--[=[
    @client

    onInit
    ======

    Listen for results for the whole session, starting before the first roll.
]=]
function Controller.onInit()
    Network.Rolled.SetCallback(function(face: number)
        print(`[DiceExample] You rolled a {face}.`)
    end)
end

--[=[
    @client

    onReady
    =======

    By now every controller has had a chance to register its callbacks.
]=]
function Controller.onReady()
    Network.Roll.Fire()
end

return Controller
