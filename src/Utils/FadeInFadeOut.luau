--!strict
--[[
    FadeInFadeOut (Client)
    ======================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Call open() to cover the screen while the game loads. Call close()
    when the player can see the world. Opening during the fade restores
    the same black frame and stops the previous fade.
]]

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const View = require(ReplicatedStorage.Devkit.View)
const Tween = require(ReplicatedStorage.Devkit.Tween)

const FADE_DURATION = 0.5
const gui = Instance.new("ScreenGui")
gui.Name = "FadeInFadeOut"
gui.DisplayOrder = 999
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.None

const frame = Instance.new("Frame")
frame.Name = "Background"
frame.Size = UDim2.fromScale(1, 1)
frame.BackgroundColor3 = Color3.new(0, 0, 0)
frame.BorderSizePixel = 0
frame.Parent = gui

const FadeInFadeOut = View.new(gui, {
    onOpen = function()
        frame.BackgroundTransparency = 0
        gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
    end,
    onClose = function(bin)
        const fade = Tween.create(frame, { BackgroundTransparency = 1 }, { Time = FADE_DURATION })
        bin.fade = fade
        fade:Play()
        fade.Completed:Wait()
        gui.Parent = nil
    end,
}) :: View.IView & { FADE_DURATION: number }

FadeInFadeOut.FADE_DURATION = FADE_DURATION
FadeInFadeOut.bin.gui = gui

return FadeInFadeOut
