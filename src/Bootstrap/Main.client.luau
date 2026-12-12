--!strict
--[[
    Main (Client)
    =============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Wait for the whole feature tree. A controller can require a sibling
    that arrives later than the controller itself.
]]

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const Devkit = require(ReplicatedStorage:WaitForChild("Devkit"))

const features = ReplicatedStorage:WaitForChild("Game")
if features:GetAttribute("DescendantCount") == nil then
    features:GetAttributeChangedSignal("DescendantCount"):Wait()
end
const expected = features:GetAttribute("DescendantCount")
assert(type(expected) == "number", "[Bootstrap] Missing Game.DescendantCount")
while #features:GetDescendants() < expected do
    features.DescendantAdded:Wait()
end

-- The client copy only exists at runtime, after the server filters Game.
const feature = features:FindFirstChild("PlayerData")
const entry = if feature then feature:FindFirstChild("Controller") else nil
const loadController: (ModuleScript) -> { request: Devkit.ClientRequest<unknown> } = require
const request = if entry and entry:IsA("ModuleScript") and entry:GetAttribute("Enabled") ~= false
    then loadController(entry).request else nil
Devkit.bootstrap(Devkit.getFeatureModules(features, "Controller"), {}, request)
