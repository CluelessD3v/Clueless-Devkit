local module = {}

--[[
 	WYSIWYG, a simple ragdoll module
]]

local ragdolled: {[Instance]: true} = {}

local function ragdoll(character: Model, disableWalkspeedAndJumpHeight: true?)
	(character.Humanoid).PlatformStand = true
	
	for i,v in pairs(character:GetDescendants()) do
		if v:IsA("Motor6D") then
			local ballSocketConstraint = Instance.new("BallSocketConstraint")
			local attachment0 = Instance.new("Attachment")
			local attachment1 = Instance.new("Attachment")
			attachment0.Parent = v.Part0
			attachment1.Parent = v.Part1

			ballSocketConstraint.Parent = v.Parent
			ballSocketConstraint.Attachment0 = attachment0
			ballSocketConstraint.Attachment1 = attachment1

			attachment0.CFrame = v.C0
			attachment1.CFrame = v.C1

			-- messing with the properties of a ballsocketconstraint I found these properties efficient for my game, you could try yourself
			ballSocketConstraint.MaxFrictionTorque = 50
			ballSocketConstraint.LimitsEnabled = true
			ballSocketConstraint.TwistLimitsEnabled = true
			
			if disableWalkspeedAndJumpHeight then
				character.Humanoid.WalkSpeed = 0
				character.Humanoid.JumpHeight = 0
			end
			
			v.Enabled = false
		end
	end
	ragdolled[character] = true
	character.Humanoid.RequiresNeck = false
end

local function unRagdoll(character, walkspeed: number?, jumpHeight: number?)
	for i,v in pairs(character:GetDescendants()) do
		if v:IsA("BallSocketConstraint") then
			v:Destroy()
		elseif v:IsA("Motor6D") then
			v.Enabled = true
		end
	end
	ragdolled[character] = false
	character.Humanoid.PlatformStand = false
	character.Humanoid.RequiresNeck = true
	character.Humanoid.WalkSpeed = walkspeed or character.Humanoid.WalkSpeed
	character.Humanoid.JumpHeight = jumpHeight or character.Humanoid.JumpHeight
end

local function isRagdolled(character)
	return ragdolled[character]
end

return {
	ragdoll = ragdoll,
	unRagdoll = unRagdoll,
	isRagdolled = isRagdolled
}

