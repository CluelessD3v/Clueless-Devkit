--!strict
--[[
    V1 (Server)
    ===========
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Unversioned saves called the wallet "cash". Keep an existing
    coin balance, even if it's zero. Reconcile fills in missing defaults
    after the upgrade.
]]

const function migrate(data: { [string]: any })
    if data.coins == nil then
        data.coins = data.cash
    end
    data.cash = nil
end

return migrate
