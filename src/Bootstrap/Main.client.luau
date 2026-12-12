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

Devkit.bootstrap(Devkit.getFeatureModules(features, "Controller"), {})
