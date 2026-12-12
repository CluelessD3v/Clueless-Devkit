--!strict

--[[
	FadeInFadeOut
	=============

	One-shot black-screen component for the initial load transition.
	Mount immediately on client start → dismount after server is ready.

	onMount  — covers the screen with a black Frame
	onDismount — fades BackgroundTransparency to 1 over FADE_DURATION, then destroys
]]

local Players           = game:GetService('Players')
local ReplicatedStorage = game:GetService('ReplicatedStorage')

local View        = require(ReplicatedStorage.Vendor.View)
const Tween       = require(ReplicatedStorage.Devkit.Tween)

local FADE_DURATION = 0.5

-- Held outside the component so cleanup() cannot destroy it before the tween finishes
local activeGui: ScreenGui? = nil

local FadeInFadeOut = View.new('FadeInFadeOut', {

	onMount = function(_self: View.BaseViewController)
		local gui        = Instance.new('ScreenGui')
		gui.Name         = 'FadeInFadeOut'
		gui.DisplayOrder = 999
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true

		local frame                    = Instance.new('Frame')
		frame.Name                     = 'Background'
		frame.Size                     = UDim2.fromScale(1, 1)
		frame.BackgroundColor3         = Color3.new(0, 0, 0)
		frame.BackgroundTransparency   = 0
		frame.BorderSizePixel          = 0
		frame.Parent                   = gui

		gui.Parent = Players.LocalPlayer:WaitForChild('PlayerGui')
		activeGui  = gui
	end,

	onDismount = function(_self: View.BaseViewController)
		local gui = activeGui
		activeGui = nil
		if not gui then return end

		local frame = gui:FindFirstChild('Background') :: Frame?
		if not frame then
			gui:Destroy()
			return
		end

		const tween = Tween.create(frame, { BackgroundTransparency = 1 }, { Time = FADE_DURATION })
		tween.Completed:Once(function()
			tween:Destroy()
			gui:Destroy()
		end)
		tween:Play()
	end,
}) :: View.ViewController<{ FADE_DURATION: number }>

FadeInFadeOut.FADE_DURATION = FADE_DURATION

return FadeInFadeOut
