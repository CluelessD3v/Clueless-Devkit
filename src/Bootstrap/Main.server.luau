--!strict
--[[
    Main (Server)
    =============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Start the services in place so a relative require still works after
    startup. Only the copy of Game ever leaves ServerStorage.
]]

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ServerStorage = game:GetService("ServerStorage")
const Devkit = require(ReplicatedStorage.Devkit)

const source = ServerStorage.Game
assert(not ReplicatedStorage:FindFirstChild("Game"), "[Bootstrap] ReplicatedStorage.Game is reserved for the client copy")
const services = Devkit.getFeatureModules(source, "Service")

-- Take the snapshot before any service can add runtime state. Strip private
-- branches while the copy is unparented, even if the service is disabled.
const clientGame = source:Clone()
for _, child in clientGame:GetDescendants() do
    if child.Name == "Service" then
        -- Zap creates the remotes when the service requires its Network.
        -- Skip its client too, or the client could wait for them forever.
        const feature = child.Parent
        if feature and feature:IsA("Folder") and child:GetAttribute("Enabled") == false then
            const controller = feature:FindFirstChild("Controller")
            if controller and child:FindFirstChild("Network") and controller:FindFirstChild("Network") then
                controller:SetAttribute("Enabled", false)
            end
        end
        child:Destroy()
    elseif child:IsA("BaseScript") then
        error(`[Bootstrap] {child:GetFullName()} must be a ModuleScript`)
    end
end
clientGame:SetAttribute("DescendantCount", #clientGame:GetDescendants())

const feature = source:FindFirstChild("PlayerData")
const entry = if feature then feature:FindFirstChild("Service") else nil
const loadService: (ModuleScript) -> Devkit.IPlayerLoader<unknown> = require
const loader = if entry and entry:IsA("ModuleScript") and entry:GetAttribute("Enabled") ~= false
    then loadService(entry) else nil
Devkit.bootstrap(services, {}, loader)
clientGame.Parent = ReplicatedStorage
