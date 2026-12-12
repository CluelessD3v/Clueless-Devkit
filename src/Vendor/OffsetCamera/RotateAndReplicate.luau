
local RunService = game:GetService("RunService")

local UpdateRemote = script.Parent.UpdateRemote
local ResetRemote = script.Parent.ResetRemote
local RotateTorso = require(script.Parent.RotateTorso)
local Spring = require(script.Parent.Spring)

--[[
	The bend is applied from PreSimulation below rather than from the spring's
	changed callback, and Spring.step is driven from there too.

	An upgraded R15 rig holds the bend in AnimationConstraint.Transform, which the
	Animator rewrites every frame, so the write has to land once per frame, every
	frame. The changed callback cannot promise that: it fires from inside a fixed
	1/120s accumulator, so a frame above 120fps advances no substep and fires it
	zero times, and it stops firing altogether once the spring settles. Under
	Motor6D neither mattered, because C1 persists until something changes it.

	Stepping from the applier also keeps integration and application in one
	ordered pass, instead of relying on the firing order of two connections.
]]
Spring.disconnect()

local Module = {}

function Module.getRootYaw(cameraCFrame: CFrame, rootPartCFrame: CFrame)
	local relativeCamera = rootPartCFrame:Inverse() * cameraCFrame
	local rcx, rcy, rcz = relativeCamera:ToOrientation()
	return -rcy
end

local order = -2^52
local function replicatePitch(pitch: number?, yaw: number?)
	if pitch and yaw then
		UpdateRemote:FireServer(order, pitch, yaw)
	else
		ResetRemote:FireServer(order)
	end
	order += 1
end

local function getYaws(camera: Camera, rootPart: Part, torso: BasePart, humanoid: Humanoid, data)
	local torsoYaw = Module.getRootYaw(camera.CFrame, rootPart:GetPivot())
	local clampedTorsoYaw = math.clamp(torsoYaw, data.minHeadYaw, data.maxHeadYaw)
	if
		torso:IsGrounded()
		or (humanoid.SeatPart and data.minHeadYaw ~= data.maxHeadYaw)
		or not data.rotateCharacterYawToFollowCamera
	then
		clampedTorsoYaw = clampedTorsoYaw - (torsoYaw - clampedTorsoYaw) * (data.maxHeadYaw - data.minHeadYaw) / (data.minHeadYaw + 2 * math.pi - data.maxHeadYaw)
	end
	
	return torsoYaw, clampedTorsoYaw
end

local spring
local applier

local function stopBending()
	if spring then
		spring.disconnect()
		spring = nil
	end

	if applier then
		applier:Disconnect()
		applier = nil
	end
end

local springedCharacter
function Module.setCharacterAngles(OffsetCamera, camera: Camera, character: Model, newPitch: number?)
	local data = OffsetCamera.settings

	springedCharacter = character

	if RotateTorso.isR6(character) then
		local rootPart, torso, humanoid, root, left, right, neck = RotateTorso.getComponentsR6(character)
		if not rootPart or not torso or not humanoid or not root or not left or not right or not neck then
			return
		end

		local torsoYaw, clampedTorsoYaw = getYaws(camera, rootPart, torso, humanoid, data)

		replicatePitch(newPitch, clampedTorsoYaw)

		if not newPitch then
			if spring then
				spring.target = Vector3.zero
			end
		else
			local target = Vector3.new(newPitch, clampedTorsoYaw)

			if not spring then
				local intialPitch, initialYaw = RotateTorso.getRotationR6(root)
				spring = Spring.new(Vector3.new(intialPitch, initialYaw), data.bendSpeed, 1)

				applier = RunService.PreSimulation:Connect(function(dt)
					Spring.step(dt)

					local currentSpring = spring
					if not currentSpring then
						return
					end

					local rootPart, torso, humanoid, root, left, right, neck = RotateTorso.getComponentsR6(springedCharacter)
					if not rootPart or not torso or not humanoid or not root or not left or not right or not neck then
						stopBending()
						return
					end

					local pitch = currentSpring.position.X
					local yaw = currentSpring.position.Y

					if
						currentSpring.target == Vector3.zero
						and math.abs(pitch) < 1e-4 and math.abs(yaw) < 1e-4
						and currentSpring.velocity.Magnitude < 1e-4
					then
						RotateTorso.rotateR6(0, 0, 0, 0, rootPart, humanoid, torso, root, left, right, neck)
						stopBending()
						return
					end

					local neckPitch, waistPitch = RotateTorso.splitAngles(pitch, data.minHeadPitch, data.maxHeadPitch, data.minTorsoPitchPercent, data.maxTorsoPitchPercent, data.torsoPitchWeight)
					local neckYaw, waistYaw = RotateTorso.splitAngles(yaw, data.minHeadYaw, data.maxHeadYaw, data.minTorsoYawPercent, data.maxTorsoYawPercent, data.torsoYawWeight)
					RotateTorso.rotateR6(waistPitch, waistYaw, neckPitch, neckYaw, rootPart, humanoid, torso, root, left, right, neck)
				end)
			end

			spring.target = target
		end

	elseif RotateTorso.isR15(character) then
		local rootPart, torso, humanoid, animator, waist, neck = RotateTorso.getComponentsR15(character)
		if not rootPart or not torso or not humanoid or not animator or not waist or not neck then
			return
		end

		local torsoYaw, clampedTorsoYaw = getYaws(camera, rootPart, torso, humanoid, data)
		replicatePitch(newPitch, clampedTorsoYaw)

		if not newPitch then
			if spring then
				spring.target = Vector3.zero
			end
		else
			local target = Vector3.new(newPitch, clampedTorsoYaw)

			if not spring then
				local intialPitch, initialYaw = RotateTorso.getRotationR15(waist, neck)
				spring = Spring.new(Vector3.new(intialPitch, initialYaw), data.bendSpeed, 1)

				applier = RunService.PreSimulation:Connect(function(dt)
					Spring.step(dt)

					local currentSpring = spring
					if not currentSpring then
						return
					end

					local rootPart, torso, humanoid, animator, waist, neck = RotateTorso.getComponentsR15(springedCharacter)
					if not rootPart or not torso or not humanoid or not animator or not waist or not neck then
						stopBending()
						return
					end

					local pitch = currentSpring.position.X
					local yaw = currentSpring.position.Y

					if
						currentSpring.target == Vector3.zero
						and math.abs(pitch) < 1e-4 and math.abs(yaw) < 1e-4
						and currentSpring.velocity.Magnitude < 1e-4
					then
						RotateTorso.rotateR15(0, 0, 0, 0, waist, neck)
						stopBending()
						return
					end

					--? Nothing to multiply into while the Animator is skipping
					--? evaluations -- Transform still holds the pose it left behind,
					--? and bending that again every frame would compound.
					if animator.EvaluationThrottled then
						return
					end

					local neckPitch, waistPitch = RotateTorso.splitAngles(pitch, data.minHeadPitch, data.maxHeadPitch, data.minTorsoPitchPercent, data.maxTorsoPitchPercent, data.torsoPitchWeight)
					local neckYaw, waistYaw = RotateTorso.splitAngles(yaw, data.minHeadYaw, data.maxHeadYaw, data.minTorsoYawPercent, data.maxTorsoYawPercent, data.torsoYawWeight)
					RotateTorso.rotateR15(waistPitch, waistYaw, neckPitch, neckYaw, waist, neck)
				end)
			end

			spring.target = target
		end
	end
end

local resetHipHeight = 0
function Module.resetHumanoidStuff(OffsetCamera, lastHumanoid: Humanoid)
	assert(lastHumanoid)

	if lastHumanoid.Parent == nil then
		return
	end

	local camera = workspace.CurrentCamera
	local character = lastHumanoid.Parent
	if character and character:IsA("Model") and camera then
		Module.setCharacterAngles(OffsetCamera, camera, character, nil)

		local rootPart = character:FindFirstChild("HumanoidRootPart")
		if
			OffsetCamera.settings.managesCharacterFacing
			and rootPart
			and rootPart:IsA("Part")
			and not rootPart:IsGrounded()
			and not lastHumanoid.SeatPart
		then
			local cx, cy, cz = camera.CFrame:ToOrientation()
			rootPart:PivotTo(CFrame.fromOrientation(0, cy, 0) + rootPart.Position)
		end
	end
	lastHumanoid.HipHeight = resetHipHeight
	if OffsetCamera.settings.managesCharacterFacing then
		lastHumanoid.AutoRotate = true
	end
end

function Module.setHumanoidStuff(OffsetCamera, newHumanoid: Humanoid)
	resetHipHeight = newHumanoid.HipHeight
end

return Module
