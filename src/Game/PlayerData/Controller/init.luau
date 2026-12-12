--!strict
--[[
    PlayerData (Client)
    ===================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Tell the server we're listening. Only the fields in this reply
    reach the controllers. The profile itself stays on the server.
]]

const Network = require(script.Network)

export type RPlayerData = { coins: number }
const Controller = {}

--[=[
    @client

    request
    =======

    Bootstrap calls this once after initialization. Bind the reply
    before sending the request, even if the server has already loaded
    the profile.
]=]
function Controller.request(loaded: (data: RPlayerData) -> ())
    local disconnect: () -> ()
    disconnect = Network.Loaded.SetCallback(function(coins)
        disconnect()
        loaded({ coins = coins })
    end)
    Network.Request.Fire()
end

return Controller
