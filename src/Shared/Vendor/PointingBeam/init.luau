--[[
	PointingBeam - Unified client/server guide beam system

	Automatically provides the correct API based on context:
	- Server: Replicates beam commands to clients, tracks active beams for late joiners
	- Client: Manages beam creation, rendering, and pending queue for StreamingEnabled

	Handles StreamingEnabled by queuing beam requests for instances that haven't
	streamed in yet, then applying when they become available. Late-joining clients
	fire a ready event and receive active beams via ReplicatedEvent.

	createBeam(source, target) supports multiple simultaneous beams from the same
	source — each (source, target) pair is independent. Use removeBeamTo(source, target)
	for targeted removal; removeBeam(source) removes all beams from that source.
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Relays           = require(ReplicatedStorage.Relays)
local replicateRelay   = Relays.pointingBeam.replicate
local clientReadyRelay = Relays.pointingBeam.clientReady

local module = {}

type BeamData = {
	beam: Beam,
	attachedPart: Part,
	targetAttachment: Attachment,
	renderStepped: RBXScriptConnection,
	targets: { PVInstance }?,
	currentTarget: PVInstance?,
}

type CursorBeamData = {
	beam: Beam,
	originPart: Part,
	targetAttachment: Attachment,
	renderStepped: RBXScriptConnection,
}

export type BeamOptions = {
	width: number?,
	color: Color3?,
	cursorMode: boolean?,
}

-- Single-slot beam storage (used by createBeamToClosest)
local playerBeams: { [Player]: BeamData } = {}
module.playerBeams = playerBeams

local instanceBeams: { [PVInstance]: BeamData } = {}
module.instanceBeams = instanceBeams

-- Cursor beam storage
local cursorBeams: { [Player]: CursorBeamData } = {}
module.cursorBeams = cursorBeams

-- Multi-target beam storage: source can point to multiple targets simultaneously
local playerMultiBeams: { [Player]: { [PVInstance]: BeamData } } = {}
module.playerMultiBeams = playerMultiBeams

local instanceMultiBeams: { [PVInstance]: { [PVInstance]: BeamData } } = {}
module.instanceMultiBeams = instanceMultiBeams

-- =================
-- CONFIG
-- =================

local Config = {
	PENDING_TTL = 360,
	PENDING_CLEANUP_INTERVAL = 72,
}

local OriginalBeamWidth = 1
local OriginalTextureLength = 1

if RunService:IsClient() then
	local TemplateBeam = script:WaitForChild("GuideBeam") :: Beam
	OriginalBeamWidth = TemplateBeam.Width0
	OriginalTextureLength = TemplateBeam.TextureLength
end

-- =================
-- SERVER STATE (tracks active beams for late joiners)
-- =================

type ActivePlayerBeam = {
	target: PVInstance?,
	targets: { PVInstance }?,
	options: BeamOptions?,
}

type ActiveInstanceBeam = {
	source: PVInstance,
	target: PVInstance?,
	targets: { PVInstance }?,
	players: { Player }?,
	options: BeamOptions?,
}

type ActiveCursorBeam = {
	target: PVInstance?,
	targets: { PVInstance }?,
	options: BeamOptions?,
}

type ActiveMultiInstanceEntry = {
	options: BeamOptions?,
	players: { Player }?,
}

local activePlayerBeams: { [Player]: ActivePlayerBeam } = {}
local activeInstanceBeams: { [PVInstance]: ActiveInstanceBeam } = {}
local activeCursorBeams: { [Player]: ActiveCursorBeam } = {}
local activeMultiPlayerBeams: { [Player]: { [PVInstance]: BeamOptions? } } = {}
local activeMultiInstanceBeams: { [PVInstance]: { [PVInstance]: ActiveMultiInstanceEntry } } = {}

-- =================
-- PENDING QUEUE (CLIENT ONLY)
-- =================

type PendingPlayerBeam = {
	target: PVInstance,
	cleanup: RBXScriptConnection,
	timestamp: number,
	options: BeamOptions?,
}

type PendingInstanceBeam = {
	source: PVInstance,
	target: PVInstance?,
	targets: { PVInstance }?,
	cleanupSource: RBXScriptConnection?,
	cleanupTarget: RBXScriptConnection?,
	cleanupTargets: { RBXScriptConnection }?,
	timestamp: number,
	options: BeamOptions?,
}

local pendingPlayerBeams: { [Player]: PendingPlayerBeam } = {}
local pendingInstanceBeams: { [PVInstance]: PendingInstanceBeam } = {}

local function clearPendingPlayer(player: Player)
	local pending = pendingPlayerBeams[player]
	if pending then
		pending.cleanup:Disconnect()
		pendingPlayerBeams[player] = nil
	end
end

local function clearPendingInstance(source: PVInstance)
	local pending = pendingInstanceBeams[source]
	if pending then
		if pending.cleanupSource then
			pending.cleanupSource:Disconnect()
		end
		if pending.cleanupTarget then
			pending.cleanupTarget:Disconnect()
		end
		if pending.cleanupTargets then
			for _, conn in pending.cleanupTargets do
				conn:Disconnect()
			end
		end
		pendingInstanceBeams[source] = nil
	end
end

local function queuePendingPlayer(player: Player, target: PVInstance, options: BeamOptions?)
	clearPendingPlayer(player)

	local cleanup = target.Destroying:Connect(function()
		pendingPlayerBeams[player] = nil
	end)

	pendingPlayerBeams[player] = {
		target = target,
		cleanup = cleanup,
		timestamp = os.clock(),
		options = options,
	}
end

local function queuePendingInstance(source: PVInstance, target: PVInstance, options: BeamOptions?)
	clearPendingInstance(source)

	local cleanupSource: RBXScriptConnection? = nil
	local cleanupTarget: RBXScriptConnection? = nil

	local function onDestroyed()
		pendingInstanceBeams[source] = nil
	end

	cleanupSource = source.Destroying:Connect(onDestroyed)
	if source ~= target then
		cleanupTarget = target.Destroying:Connect(onDestroyed)
	end

	pendingInstanceBeams[source] = {
		source = source,
		target = target,
		cleanupSource = cleanupSource,
		cleanupTarget = cleanupTarget,
		timestamp = os.clock(),
		options = options,
	}
end

local function queuePendingInstanceMultiTarget(source: PVInstance, targets: { PVInstance }, options: BeamOptions?)
	clearPendingInstance(source)

	local cleanupTargets: { RBXScriptConnection } = {}

	local function onDestroyed()
		pendingInstanceBeams[source] = nil
	end

	local cleanupSource = source.Destroying:Connect(onDestroyed)

	for _, target in targets do
		if target ~= source then
			table.insert(cleanupTargets, target.Destroying:Connect(onDestroyed))
		end
	end

	pendingInstanceBeams[source] = {
		source = source,
		targets = targets,
		cleanupSource = cleanupSource,
		cleanupTargets = cleanupTargets,
		timestamp = os.clock(),
		options = options,
	}
end

-- =================
-- SHARED HELPERS
-- =================

local function getFollowPartFromPV(source: PVInstance): BasePart
	if source:IsA("Model") then
		local model = source :: Model
		local primary = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
		assert(primary, "Source model has no primary or base part")
		return primary
	end
	return source :: BasePart
end

local function makeTargetAttachmentFromPV(target: PVInstance): Attachment
	local targetAttachment = Instance.new("Attachment")
	targetAttachment.Name = "BeamTargetAttachment"

	if target:IsA("Model") then
		local model = target :: Model
		local primary = model.PrimaryPart
		if primary then
			targetAttachment.Parent = primary
		else
			targetAttachment.WorldCFrame = model:GetPivot()
			targetAttachment.Parent = target
		end
	else
		targetAttachment.Parent = target :: BasePart
	end

	targetAttachment.Position = Vector3.zero
	return targetAttachment
end

local function cleanupBeamData(beamData: BeamData)
	if beamData.beam then
		beamData.beam:Destroy()
	end
	if beamData.attachedPart then
		beamData.attachedPart:Destroy()
	end
	if beamData.targetAttachment and beamData.targetAttachment.Parent then
		beamData.targetAttachment:Destroy()
	end
	if beamData.renderStepped then
		beamData.renderStepped:Disconnect()
	end
end

local function cleanupCursorBeamData(beamData: CursorBeamData)
	if beamData.beam then
		beamData.beam:Destroy()
	end
	if beamData.originPart then
		beamData.originPart:Destroy()
	end
	if beamData.targetAttachment and beamData.targetAttachment.Parent then
		beamData.targetAttachment:Destroy()
	end
	if beamData.renderStepped then
		beamData.renderStepped:Disconnect()
	end
end

local function applyBeamOptions(beam: Beam, options: BeamOptions?)
	if not options then
		return
	end
	if options.width then
		local scale = options.width / OriginalBeamWidth
		beam.Width0 = options.width
		beam.Width1 = options.width
		beam.TextureLength = OriginalTextureLength * scale
	end
	if options.color then
		beam.Color = ColorSequence.new(options.color)
	end
end

local function getClosestTarget(sourcePosition: Vector3, targets: { PVInstance }): PVInstance?
	local closest: PVInstance? = nil
	local closestDist = math.huge

	for _, target in targets do
		if not target:IsDescendantOf(workspace) then
			continue
		end

		local targetPos: Vector3
		if target:IsA("Model") then
			targetPos = target:GetPivot().Position
		elseif target:IsA("Attachment") then
			targetPos = target.WorldPosition
		else
			targetPos = (target :: BasePart).Position
		end

		local dist = (targetPos - sourcePosition).Magnitude
		if dist < closestDist then
			closestDist = dist
			closest = target
		end
	end

	return closest
end

local function moveAttachmentToTarget(attachment: Attachment, target: PVInstance)
	print(`[PointingBeam] moveAttachmentToTarget: target={target.Name}, class={target.ClassName}`)

	if target:IsA("Model") then
		if target:HasTag("Item") then
			local root = target:FindFirstChild("Root", true) :: BasePart?
			if root then
				attachment.Parent = root
				print(`[PointingBeam] Attached to Item root: {root.Name}`)
			else
				warn(`[PointingBeam] Item model {target.Name} has no Root part`)
			end
		else
			local primary = target.PrimaryPart or target:FindFirstChildWhichIsA("BasePart")
			if primary then
				attachment.Parent = primary
				print(`[PointingBeam] Attached to model primary/part: {primary.Name}`)
			else
				warn(`[PointingBeam] Model {target.Name} has no PrimaryPart or BasePart`)
			end
		end
	elseif target:IsA("BasePart") then
		attachment.Parent = target
		print(`[PointingBeam] Attached directly to BasePart: {target.Name}`)
	elseif target:IsA("Attachment") then
		local parent = target.Parent :: BasePart?
		if parent and parent:IsA("BasePart") then
			attachment.Parent = parent
			attachment.Position = target.Position
			print(`[PointingBeam] Attached to Attachment's parent: {parent.Name}`)
			return
		else
			warn(`[PointingBeam] Attachment target {target.Name} has invalid parent`)
		end
	else
		warn(`[PointingBeam] Unknown target type: {target.ClassName}`)
	end
	attachment.Position = Vector3.zero
end

-- =================
-- INTERNAL: SINGLE-SLOT PLAYER BEAM (createBeamToClosest)
-- =================

local function createPlayerBeamInternal(player: Player, target: PVInstance, options: BeamOptions?)
	if not target then
		return
	end

	if not target:IsDescendantOf(workspace) then
		queuePendingPlayer(player, target, options)
		return
	end

	local character = player.Character
	if not character then
		task.spawn(function()
			character = player.CharacterAdded:Wait()
			createPlayerBeamInternal(player, target, options)
		end)
		return
	end

	local HRP = character:FindFirstChild("HumanoidRootPart") :: Part?
	if not HRP then
		task.spawn(function()
			HRP = character:WaitForChild("HumanoidRootPart", 10) :: Part?
			if HRP then
				createPlayerBeamInternal(player, target, options)
			end
		end)
		return
	end

	local existingBeam = playerBeams[player]
	if existingBeam then
		cleanupBeamData(existingBeam)
		playerBeams[player] = nil
	end
	clearPendingPlayer(player)

	local beamInstance = script.GuideBeam:Clone() :: Beam
	local attachedPart = script.DummyPart:Clone()
	attachedPart.Parent = workspace

	applyBeamOptions(beamInstance, options)

	local targetAttachment = Instance.new("Attachment")
	targetAttachment.Name = "BeamTargetAttachment"

	if target:IsA("Model") then
		if target:HasTag("Item") then
			local root = target:FindFirstChild("Root", true) :: BasePart?
			if root then
				targetAttachment.Parent = root
			end
		else
			local primary = target.PrimaryPart or target:FindFirstChildWhichIsA("BasePart")
			assert(primary, "Target model has no primary or base part")
			targetAttachment.Parent = primary
			targetAttachment.Position = Vector3.zero
		end
	else
		targetAttachment.Parent = target
		targetAttachment.Position = Vector3.zero
	end

	beamInstance.Attachment0 = attachedPart.Attachment
	beamInstance.Attachment1 = targetAttachment
	beamInstance.Name = "GuideBeam"
	beamInstance.Parent = attachedPart

	local loop = RunService.RenderStepped:Connect(function()
		attachedPart.Position = HRP.Position
	end)

	playerBeams[player] = {
		beam = beamInstance,
		attachedPart = attachedPart,
		targetAttachment = targetAttachment,
		renderStepped = loop,
	}
end

local function removePlayerBeamInternal(player: Player)
	clearPendingPlayer(player)

	local beamData = playerBeams[player]
	if not beamData then
		return
	end

	cleanupBeamData(beamData)
	playerBeams[player] = nil
end

-- =================
-- INTERNAL: SINGLE-SLOT INSTANCE BEAM (createBeamToClosest)
-- =================

local function createInstanceBeamInternal(source: PVInstance, target: PVInstance, options: BeamOptions?)
	local sourceReady = source:IsDescendantOf(workspace)
	local targetReady = target:IsDescendantOf(workspace)

	if not sourceReady or not targetReady then
		queuePendingInstance(source, target, options)
		return
	end

	local existingBeam = instanceBeams[source]
	if existingBeam then
		cleanupBeamData(existingBeam)
		instanceBeams[source] = nil
	end
	clearPendingInstance(source)

	local followPart = getFollowPartFromPV(source)

	local beamInstance = script.GuideBeam:Clone() :: Beam
	local attachedPart = script.DummyPart:Clone()
	attachedPart.Parent = workspace

	applyBeamOptions(beamInstance, options)

	local targetAttachment = makeTargetAttachmentFromPV(target)

	beamInstance.Attachment0 = attachedPart.Attachment
	beamInstance.Attachment1 = targetAttachment
	beamInstance.Name = "GuideBeam"
	beamInstance.Parent = attachedPart

	local loop = RunService.RenderStepped:Connect(function()
		attachedPart.Position = followPart.Position
	end)

	instanceBeams[source] = {
		beam = beamInstance,
		attachedPart = attachedPart,
		targetAttachment = targetAttachment,
		renderStepped = loop,
	}
end

local function removeInstanceBeamInternal(source: PVInstance)
	clearPendingInstance(source)

	local beamData = instanceBeams[source]
	if not beamData then
		return
	end

	cleanupBeamData(beamData)
	instanceBeams[source] = nil
end

-- =================
-- INTERNAL: MULTI-TARGET PLAYER BEAM (createBeam)
-- =================

local function createPlayerMultiBeamInternal(player: Player, target: PVInstance, options: BeamOptions?)
	if not target:IsDescendantOf(workspace) then
		return
	end

	local character = player.Character
	if not character then
		task.spawn(function()
			character = player.CharacterAdded:Wait()
			createPlayerMultiBeamInternal(player, target, options)
		end)
		return
	end

	local HRP = character:FindFirstChild("HumanoidRootPart") :: Part?
	if not HRP then
		task.spawn(function()
			HRP = character:WaitForChild("HumanoidRootPart", 10) :: Part?
			if HRP then
				createPlayerMultiBeamInternal(player, target, options)
			end
		end)
		return
	end

	if not playerMultiBeams[player] then
		playerMultiBeams[player] = {}
	end

	local existing = playerMultiBeams[player][target]
	if existing then
		cleanupBeamData(existing)
	end

	local beamInstance = script.GuideBeam:Clone() :: Beam
	local attachedPart = script.DummyPart:Clone()
	attachedPart.Parent = workspace

	applyBeamOptions(beamInstance, options)

	local targetAttachment = makeTargetAttachmentFromPV(target)

	beamInstance.Attachment0 = attachedPart.Attachment
	beamInstance.Attachment1 = targetAttachment
	beamInstance.Name = "GuideBeam"
	beamInstance.Parent = attachedPart

	local humanoidRootPart = HRP :: Part
	local loop = RunService.RenderStepped:Connect(function()
		attachedPart.Position = humanoidRootPart.Position
	end)

	playerMultiBeams[player][target] = {
		beam = beamInstance,
		attachedPart = attachedPart,
		targetAttachment = targetAttachment,
		renderStepped = loop,
	}
end

local function removePlayerMultiBeamInternal(player: Player, target: PVInstance?)
	local sub = playerMultiBeams[player]
	if not sub then return end

	if target then
		local beamData = sub[target]
		if beamData then
			cleanupBeamData(beamData)
			sub[target] = nil
		end
	else
		for _, beamData in sub do
			cleanupBeamData(beamData)
		end
		playerMultiBeams[player] = nil
	end
end

-- =================
-- INTERNAL: MULTI-TARGET INSTANCE BEAM (createBeam)
-- =================

local function createInstanceMultiBeamInternal(source: PVInstance, target: PVInstance, options: BeamOptions?)
	if not source:IsDescendantOf(workspace) or not target:IsDescendantOf(workspace) then
		return
	end

	if not instanceMultiBeams[source] then
		instanceMultiBeams[source] = {}
	end

	local existing = instanceMultiBeams[source][target]
	if existing then
		cleanupBeamData(existing)
	end

	local followPart = getFollowPartFromPV(source)

	local beamInstance = script.GuideBeam:Clone() :: Beam
	local attachedPart = script.DummyPart:Clone()
	attachedPart.Parent = workspace

	applyBeamOptions(beamInstance, options)

	local targetAttachment = makeTargetAttachmentFromPV(target)

	beamInstance.Attachment0 = attachedPart.Attachment
	beamInstance.Attachment1 = targetAttachment
	beamInstance.Name = "GuideBeam"
	beamInstance.Parent = attachedPart

	local loop = RunService.RenderStepped:Connect(function()
		attachedPart.Position = followPart.Position
	end)

	instanceMultiBeams[source][target] = {
		beam = beamInstance,
		attachedPart = attachedPart,
		targetAttachment = targetAttachment,
		renderStepped = loop,
	}
end

local function removeInstanceMultiBeamInternal(source: PVInstance, target: PVInstance?)
	local sub = instanceMultiBeams[source]
	if not sub then return end

	if target then
		local beamData = sub[target]
		if beamData then
			cleanupBeamData(beamData)
			sub[target] = nil
		end
	else
		for _, beamData in sub do
			cleanupBeamData(beamData)
		end
		instanceMultiBeams[source] = nil
	end
end

-- =================
-- INTERNAL: CURSOR BEAM CREATION (CLIENT ONLY)
-- =================

local function createCursorBeamInternal(player: Player, target: PVInstance, options: BeamOptions?)
	if not RunService:IsClient() then
		return
	end

	if not target:IsDescendantOf(workspace) then
		task.spawn(function()
			local maxWait = 30
			local startTime = os.clock()
			while os.clock() - startTime < maxWait do
				if target:IsDescendantOf(workspace) then
					createCursorBeamInternal(player, target, options)
					return
				end
				task.wait(0.5)
			end
			warn("[PointingBeam] Cursor beam target did not stream in")
		end)
		return
	end

	local existingBeam = cursorBeams[player]
	if existingBeam then
		cleanupCursorBeamData(existingBeam)
		cursorBeams[player] = nil
	end

	local camera = workspace.CurrentCamera
	local mouse = player:GetMouse()

	local originPart = script.DummyPart:Clone()
	originPart.Name = "CursorBeamOrigin"
	originPart.Anchored = true
	originPart.CanCollide = false
	originPart.Parent = workspace

	local beamInstance = script.GuideBeam:Clone() :: Beam
	applyBeamOptions(beamInstance, options)

	local targetAttachment = makeTargetAttachmentFromPV(target)

	beamInstance.Attachment0 = originPart.Attachment
	beamInstance.Attachment1 = targetAttachment
	beamInstance.Name = "CursorGuideBeam"
	beamInstance.Parent = originPart

	local loop = RunService.RenderStepped:Connect(function()
		local viewportSize = camera.ViewportSize
		local centerX = viewportSize.X / 2
		local centerY = viewportSize.Y / 2

		local unitRay = camera:ViewportPointToRay(centerX, centerY)

		local CURSOR_DEPTH = 0.05
		local worldPos = unitRay.Origin + unitRay.Direction * CURSOR_DEPTH

		originPart.Position = worldPos
	end)

	cursorBeams[player] = {
		beam = beamInstance,
		originPart = originPart,
		targetAttachment = targetAttachment,
		renderStepped = loop,
	}
end

local function removeCursorBeamInternal(player: Player)
	local beamData = cursorBeams[player]
	if not beamData then
		return
	end

	cleanupCursorBeamData(beamData)
	cursorBeams[player] = nil
end

local function createCursorBeamToClosestInternal(player: Player, targets: { PVInstance }, options: BeamOptions?)
	if not RunService:IsClient() then
		return
	end

	local validTargets: { PVInstance } = {}
	for _, target in targets do
		if target then
			table.insert(validTargets, target)
		end
	end

	print(`[PointingBeam] createCursorBeamToClosestInternal: {#targets} raw targets, {#validTargets} valid targets`)

	if #validTargets == 0 then
		warn("[PointingBeam] createCursorBeamToClosestInternal: No valid targets provided (all nil or not streamed)")
		return
	end

	local camera = workspace.CurrentCamera

	local initialTarget = getClosestTarget(camera.CFrame.Position, validTargets)
	print(`[PointingBeam] Initial closest target: {initialTarget and initialTarget.Name or "nil"}`)

	if not initialTarget then
		task.spawn(function()
			local maxWait = 30
			local startTime = os.clock()
			while os.clock() - startTime < maxWait do
				local foundTarget = getClosestTarget(camera.CFrame.Position, validTargets)
				if foundTarget then
					print(`[PointingBeam] Target streamed in after wait: {foundTarget.Name}`)
					createCursorBeamToClosestInternal(player, validTargets, options)
					return
				end
				task.wait(0.5)
			end
			warn("[PointingBeam] Cursor beam targets did not stream in after 30s wait")
		end)
		return
	end

	local existingBeam = cursorBeams[player]
	if existingBeam then
		cleanupCursorBeamData(existingBeam)
		cursorBeams[player] = nil
	end

	local originPart = script.DummyPart:Clone()
	originPart.Name = "CursorBeamOrigin"
	originPart.Anchored = true
	originPart.CanCollide = false
	originPart.Parent = workspace

	local beamInstance = script.GuideBeam:Clone() :: Beam
	applyBeamOptions(beamInstance, options)

	local targetAttachment = Instance.new("Attachment")
	targetAttachment.Name = "CursorBeamTargetAttachment"

	local currentTarget = initialTarget
	moveAttachmentToTarget(targetAttachment, currentTarget)

	beamInstance.Attachment0 = originPart.Attachment
	beamInstance.Attachment1 = targetAttachment
	beamInstance.Name = "CursorGuideBeam"
	beamInstance.Parent = originPart

	local loop = RunService.RenderStepped:Connect(function()
		local viewportSize = camera.ViewportSize
		local centerX = viewportSize.X / 2
		local centerY = viewportSize.Y / 2

		local unitRay = camera:ViewportPointToRay(centerX, centerY)
		local CURSOR_DEPTH = 0.05
		local worldPos = unitRay.Origin + unitRay.Direction * CURSOR_DEPTH
		originPart.Position = worldPos

		local newClosest = getClosestTarget(camera.CFrame.Position, validTargets)
		if newClosest and newClosest ~= currentTarget then
			currentTarget = newClosest
			moveAttachmentToTarget(targetAttachment, currentTarget :: PVInstance)
		end
	end)

	cursorBeams[player] = {
		beam = beamInstance,
		originPart = originPart,
		targetAttachment = targetAttachment,
		renderStepped = loop,
	}

	print(`[PointingBeam] Cursor beam to closest created successfully`)
end

-- =================
-- PUBLIC API
-- =================

--[[
	createBeam
	==========
	Creates a guide beam from source to target. Multiple beams from the same
	source are supported — each (source, target) pair is independent and stored
	separately. Calling again with the same (source, target) replaces that beam.

	Use removeBeamTo(source, target) to remove one beam, or removeBeam(source)
	to remove all beams from a source.

	@param source  : Player | PVInstance -- beam origin
	@param target  : PVInstance          -- beam destination
	@param options : BeamOptions?
	@param players : {Player}?           -- PVInstance source only; omit to broadcast
]]
function module.createBeam(source: Player | PVInstance, target: PVInstance, options: BeamOptions?, players: { Player }?)
	if source:IsA("Player") then
		local player = source :: Player
		local isCursorMode = options and options.cursorMode

		if RunService:IsServer() then
			if isCursorMode then
				activeCursorBeams[player] = { target = target, options = options }
				replicateRelay:FireSome({ player }, "createCursor", target, options)
			else
				if not activeMultiPlayerBeams[player] then
					activeMultiPlayerBeams[player] = {}
				end
				activeMultiPlayerBeams[player][target] = options
				replicateRelay:FireSome({ player }, "createPlayerMulti", target, options)
			end
			return
		end

		if isCursorMode then
			createCursorBeamInternal(player, target, options)
		else
			createPlayerMultiBeamInternal(player, target, options)
		end
	else
		local src = source :: PVInstance

		if RunService:IsServer() then
			if not activeMultiInstanceBeams[src] then
				activeMultiInstanceBeams[src] = {}
			end
			activeMultiInstanceBeams[src][target] = { options = options, players = players }

			if players and #players > 0 then
				replicateRelay:FireSome(players, "createInstanceMulti", src, target, options)
			else
				replicateRelay:Fire("createInstanceMulti", src, target, options)
			end
			return
		end

		createInstanceMultiBeamInternal(src, target, options)
	end
end

--[[
	removeBeam
	==========
	Removes ALL beams from the given source (multi-beams, closest beam, cursor
	beam). For removing a single specific beam use removeBeamTo instead.

	@param source  : Player | PVInstance
	@param players : {Player}? -- PVInstance source only; omit to broadcast
]]
function module.removeBeam(source: Player | PVInstance, players: { Player }?)
	if source:IsA("Player") then
		local player = source :: Player

		if RunService:IsServer() then
			local hadCursorBeam = activeCursorBeams[player] ~= nil
			activePlayerBeams[player] = nil
			activeMultiPlayerBeams[player] = nil
			activeCursorBeams[player] = nil

			if hadCursorBeam then
				replicateRelay:FireSome({ player }, "removeCursor")
			else
				replicateRelay:FireSome({ player }, "removePlayer")
			end
			return
		end

		removePlayerMultiBeamInternal(player, nil)
		if cursorBeams[player] then
			removeCursorBeamInternal(player)
		else
			removePlayerBeamInternal(player)
		end
	else
		local src = source :: PVInstance

		if RunService:IsServer() then
			activeInstanceBeams[src] = nil
			activeMultiInstanceBeams[src] = nil

			if players and #players > 0 then
				replicateRelay:FireSome(players, "removeInstance", src)
			else
				replicateRelay:Fire("removeInstance", src)
			end
			return
		end

		removeInstanceMultiBeamInternal(src, nil)
		removeInstanceBeamInternal(src)
	end
end

--[[
	removeBeamTo
	============
	Removes the specific source→target beam without affecting any other beams
	from the same source.

	@param source  : Player | PVInstance
	@param target  : PVInstance
	@param players : {Player}? -- PVInstance source only; omit to broadcast
]]
function module.removeBeamTo(source: Player | PVInstance, target: PVInstance, players: { Player }?)
	if source:IsA("Player") then
		local player = source :: Player

		if RunService:IsServer() then
			local multiBeams = activeMultiPlayerBeams[player]
			if multiBeams then
				multiBeams[target] = nil
			end
			replicateRelay:FireSome({ player }, "removePlayerMulti", target)
			return
		end

		removePlayerMultiBeamInternal(player, target)
	else
		local src = source :: PVInstance

		if RunService:IsServer() then
			local multiBeams = activeMultiInstanceBeams[src]
			if multiBeams then
				local entry = multiBeams[target]
				local targetPlayers = entry and entry.players
				multiBeams[target] = nil

				if targetPlayers and #targetPlayers > 0 then
					replicateRelay:FireSome(targetPlayers, "removeInstanceMulti", src, target)
				else
					replicateRelay:Fire("removeInstanceMulti", src, target)
				end
			end
			return
		end

		removeInstanceMultiBeamInternal(src, target)
	end
end

--[[
	createBeamToClosest
	====================
	Creates a single dynamic beam that always points to whichever target in the
	array is closest to the source. Stored in a separate single-slot — not
	affected by createBeam / removeBeamTo.

	@param source  : Player | PVInstance
	@param targets : {PVInstance}
	@param options : BeamOptions?
	@param players : {Player}?
]]
function module.createBeamToClosest(source: Player | PVInstance, targets: { PVInstance }, options: BeamOptions?, players: { Player }?)
	print(`[PointingBeam] createBeamToClosest called with {#targets} targets`)

	if #targets == 0 then
		warn("[PointingBeam] createBeamToClosest: No targets provided!")
		return
	end

	if source:IsA("Player") then
		local player = source :: Player
		local isCursorMode = options and options.cursorMode
		print(`[PointingBeam] Source is Player: {player.Name}, cursorMode: {isCursorMode or false}`)

		if RunService:IsServer() then
			if isCursorMode then
				print(`[PointingBeam] Server: Firing createCursorClosest to client`)
				activeCursorBeams[player] = { target = targets[1], targets = targets, options = options }
				replicateRelay:FireSome({ player }, "createCursorClosest", targets, options)
			else
				print(`[PointingBeam] Server: Firing createPlayerClosest to client`)
				activePlayerBeams[player] = { targets = targets, options = options }
				replicateRelay:FireSome({ player }, "createPlayerClosest", targets, options)
			end
			return
		end

		if isCursorMode then
			print(`[PointingBeam] Client: Creating cursor beam to closest`)
			createCursorBeamToClosestInternal(player, targets, options)
			return
		end

		print(`[PointingBeam] Client: Processing createBeamToClosest`)

		local character = player.Character
		if not character then
			print(`[PointingBeam] No character, waiting for CharacterAdded`)
			task.spawn(function()
				character = player.CharacterAdded:Wait()
				module.createBeamToClosest(player, targets, options)
			end)
			return
		end

		local HRP = character:FindFirstChild("HumanoidRootPart") :: Part?
		if not HRP then
			print(`[PointingBeam] No HRP, waiting for it`)
			task.spawn(function()
				HRP = character:WaitForChild("HumanoidRootPart", 10) :: Part?
				if HRP then
					module.createBeamToClosest(player, targets, options)
				end
			end)
			return
		end

		print(`[PointingBeam] HRP found at {HRP.Position}`)

		local existingBeam = playerBeams[player]
		if existingBeam then
			print(`[PointingBeam] Cleaning up existing beam`)
			cleanupBeamData(existingBeam)
			playerBeams[player] = nil
		end
		clearPendingPlayer(player)

		local humanoidRootPart = HRP :: Part

		local currentTarget = getClosestTarget(humanoidRootPart.Position, targets)
		print(`[PointingBeam] getClosestTarget returned: {currentTarget and currentTarget.Name or "nil"}`)

		if not currentTarget then
			print(`[PointingBeam] No targets streamed in, starting wait loop`)
			task.spawn(function()
				local maxWait = 30
				local startTime = os.clock()

				while os.clock() - startTime < maxWait do
					for _, target in targets do
						if target:IsDescendantOf(workspace) then
							print(`[PointingBeam] Target {target.Name} streamed in, retrying`)
							module.createBeamToClosest(player, targets, options)
							return
						end
					end
					task.wait(0.5)
				end
				warn("[PointingBeam] Timed out waiting for targets to stream in")
			end)
			return
		end

		print(`[PointingBeam] Creating beam to target: {currentTarget.Name}`)

		local beamInstance = script.GuideBeam:Clone() :: Beam
		local attachedPart = script.DummyPart:Clone()
		attachedPart.Parent = workspace

		applyBeamOptions(beamInstance, options)

		local targetAttachment = Instance.new("Attachment")
		targetAttachment.Name = "BeamTargetAttachment"

		moveAttachmentToTarget(targetAttachment, currentTarget :: PVInstance)

		beamInstance.Attachment0 = attachedPart.Attachment
		beamInstance.Attachment1 = targetAttachment
		beamInstance.Name = "GuideBeam"
		beamInstance.Parent = attachedPart

		print(`[PointingBeam] Beam created! attachedPart at {attachedPart.Position}, targetAttachment parent: {targetAttachment.Parent and targetAttachment.Parent.Name or "nil"}`)

		local loop = RunService.RenderStepped:Connect(function()
			attachedPart.Position = humanoidRootPart.Position

			local newClosest = getClosestTarget(humanoidRootPart.Position, targets)
			if newClosest and newClosest ~= currentTarget then
				currentTarget = newClosest
				moveAttachmentToTarget(targetAttachment, currentTarget :: PVInstance)
			end
		end)

		playerBeams[player] = {
			beam = beamInstance,
			attachedPart = attachedPart,
			targetAttachment = targetAttachment,
			renderStepped = loop,
			targets = targets,
			currentTarget = currentTarget,
		}
		print(`[PointingBeam] Player beam stored successfully`)
		return
	end

	local src = source :: PVInstance

	if RunService:IsServer() then
		activeInstanceBeams[src] = {
			source = src,
			targets = targets,
			players = players,
			options = options,
		}

		if players and #players > 0 then
			replicateRelay:FireSome(players, "createClosest", src, targets, options)
		else
			replicateRelay:Fire("createClosest", src, targets, options)
		end
		return
	end

	local sourceReady = src:IsDescendantOf(workspace)
	if not sourceReady then
		queuePendingInstanceMultiTarget(src, targets, options)
		return
	end

	local existingBeam = instanceBeams[src]
	if existingBeam then
		cleanupBeamData(existingBeam)
		instanceBeams[src] = nil
	end
	clearPendingInstance(src)

	local followPart = getFollowPartFromPV(src)

	local beamInstance = script.GuideBeam:Clone() :: Beam
	local attachedPart = script.DummyPart:Clone()
	attachedPart.Parent = workspace

	applyBeamOptions(beamInstance, options)

	local targetAttachment = Instance.new("Attachment")
	targetAttachment.Name = "BeamTargetAttachment"

	local currentTarget = getClosestTarget(followPart.Position, targets)
	if currentTarget then
		moveAttachmentToTarget(targetAttachment, currentTarget)
	end

	beamInstance.Attachment0 = attachedPart.Attachment
	beamInstance.Attachment1 = targetAttachment
	beamInstance.Name = "GuideBeam"
	beamInstance.Parent = attachedPart

	local loop = RunService.RenderStepped:Connect(function()
		attachedPart.Position = followPart.Position

		local newClosest = getClosestTarget(followPart.Position, targets)
		if newClosest and newClosest ~= currentTarget then
			currentTarget = newClosest
			moveAttachmentToTarget(targetAttachment, currentTarget :: PVInstance)
		end
	end)

	instanceBeams[src] = {
		beam = beamInstance,
		attachedPart = attachedPart,
		targetAttachment = targetAttachment,
		renderStepped = loop,
		targets = targets,
		currentTarget = currentTarget,
	}
end

--[[
	createCursorBeam / removeCursorBeam
	====================================
	Cursor-mode beams that originate from the player's screen-space cursor.
]]
function module.createCursorBeam(player: Player, target: PVInstance, options: BeamOptions?)
	if RunService:IsServer() then
		activeCursorBeams[player] = { target = target, options = options }
		replicateRelay:FireSome({ player }, "createCursor", target, options)
		return
	end

	createCursorBeamInternal(player, target, options)
end

function module.removeCursorBeam(player: Player)
	if RunService:IsServer() then
		activeCursorBeams[player] = nil
		replicateRelay:FireSome({ player }, "removeCursor")
		return
	end

	removeCursorBeamInternal(player)
end

--[[
	replicateToPlayer
	=================
	Replicates all currently active beams to a specific player.
	Called when a client signals it is ready via the clientReady event.
]]
function module.replicateToPlayer(player: Player)
	if not RunService:IsServer() then
		return
	end

	-- Single-slot closest beam for this player
	local playerBeam = activePlayerBeams[player]
	if playerBeam then
		if playerBeam.targets then
			replicateRelay:FireSome({ player }, "createPlayerClosest", playerBeam.targets, playerBeam.options)
		elseif playerBeam.target then
			replicateRelay:FireSome({ player }, "createPlayer", playerBeam.target, playerBeam.options)
		end
	end

	-- Multi-target beams for this player
	local multiPBeams = activeMultiPlayerBeams[player]
	if multiPBeams then
		for target, options in multiPBeams do
			replicateRelay:FireSome({ player }, "createPlayerMulti", target, options)
		end
	end

	-- Single-slot closest instance beams
	for _, data in activeInstanceBeams do
		local shouldReplicate = false

		if data.players == nil then
			shouldReplicate = true
		else
			for _, p in data.players do
				if p == player then
					shouldReplicate = true
					break
				end
			end
		end

		if shouldReplicate then
			if data.targets then
				replicateRelay:FireSome({ player }, "createClosest", data.source, data.targets, data.options)
			elseif data.target then
				replicateRelay:FireSome({ player }, "createInstance", data.source, data.target, data.options)
			end
		end
	end

	-- Multi-target instance beams
	for source, targetMap in activeMultiInstanceBeams do
		for target, entry in targetMap do
			local shouldReplicate = false
			if not entry.players then
				shouldReplicate = true
			else
				for _, p in entry.players do
					if p == player then
						shouldReplicate = true
						break
					end
				end
			end
			if shouldReplicate then
				replicateRelay:FireSome({ player }, "createInstanceMulti", source, target, entry.options)
			end
		end
	end

	-- Cursor beam
	local cursorBeam = activeCursorBeams[player]
	if cursorBeam then
		if cursorBeam.targets then
			replicateRelay:FireSome({ player }, "createCursorClosest", cursorBeam.targets, cursorBeam.options)
		elseif cursorBeam.target then
			replicateRelay:FireSome({ player }, "createCursor", cursorBeam.target, cursorBeam.options)
		end
	end
end

-- =================
-- SERVER HOOKS
-- =================

if RunService:IsServer() then
	clientReadyRelay:Connect(function(sender: Player?)
		if sender then
			module.replicateToPlayer(sender)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		activePlayerBeams[player] = nil
		activeMultiPlayerBeams[player] = nil
		activeCursorBeams[player] = nil
	end)
end

-- =================
-- STREAMING HANDLERS (CLIENT ONLY)
-- =================

if RunService:IsClient() then
	local function tryApplyPendingBeams(instance: Instance)
		for player, pending in pendingPlayerBeams do
			if pending.target == instance then
				if pending.target:IsDescendantOf(workspace) then
					pending.cleanup:Disconnect()
					pendingPlayerBeams[player] = nil
					createPlayerBeamInternal(player, pending.target, pending.options)
				end
			end
		end

		for source, pending in pendingInstanceBeams do
			local isRelevant = pending.source == instance or pending.target == instance

			if not isRelevant and pending.targets then
				for _, target in pending.targets do
					if target == instance then
						isRelevant = true
						break
					end
				end
			end

			if isRelevant then
				local sourceReady = pending.source:IsDescendantOf(workspace)

				if sourceReady then
					if pending.targets then
						if pending.cleanupSource then
							pending.cleanupSource:Disconnect()
						end
						if pending.cleanupTargets then
							for _, conn in pending.cleanupTargets do
								conn:Disconnect()
							end
						end
						pendingInstanceBeams[source] = nil
						module.createBeamToClosest(pending.source, pending.targets, pending.options)
					elseif pending.target and pending.target:IsDescendantOf(workspace) then
						if pending.cleanupSource then
							pending.cleanupSource:Disconnect()
						end
						if pending.cleanupTarget then
							pending.cleanupTarget:Disconnect()
						end
						pendingInstanceBeams[source] = nil
						createInstanceBeamInternal(pending.source, pending.target, pending.options)
					end
				end
			end
		end
	end

	workspace.DescendantAdded:Connect(tryApplyPendingBeams)

	-- TTL cleanup
	task.spawn(function()
		while true do
			task.wait(Config.PENDING_CLEANUP_INTERVAL)
			local now = os.clock()

			for player, pending in pendingPlayerBeams do
				if now - pending.timestamp > Config.PENDING_TTL then
					pending.cleanup:Disconnect()
					pendingPlayerBeams[player] = nil
				end
			end

			for source, pending in pendingInstanceBeams do
				if now - pending.timestamp > Config.PENDING_TTL then
					if pending.cleanupSource then
						pending.cleanupSource:Disconnect()
					end
					if pending.cleanupTarget then
						pending.cleanupTarget:Disconnect()
					end
					if pending.cleanupTargets then
						for _, conn in pending.cleanupTargets do
							conn:Disconnect()
						end
					end
					pendingInstanceBeams[source] = nil
				end
			end
		end
	end)

	-- =================
	-- CLIENT NETWORK HOOK
	-- =================
	local localPlayer = Players.LocalPlayer

	replicateRelay:Connect(function(action: string, arg1: any, arg2: any, arg3: any)
		print(`[PointingBeam] Client received action: {action}`)

		if action == "createPlayer" then
			local target = arg1 :: PVInstance?
			local options = arg2 :: BeamOptions?
			print(`[PointingBeam] createPlayer target: {target and target.Name or "nil"}`)
			if target then
				createPlayerBeamInternal(localPlayer :: Player, target, options)
			end

		elseif action == "createPlayerClosest" then
			local targets = arg1 :: { PVInstance }?
			local options = arg2 :: BeamOptions?
			print(`[PointingBeam] createPlayerClosest targets: {targets and #targets or 0}`)
			if targets then
				for i, t in targets do
					print(`[PointingBeam]   target[{i}]: {t and t.Name or "nil"}, inWorkspace: {t and t:IsDescendantOf(workspace) or false}`)
				end
				module.createBeamToClosest(localPlayer :: Player, targets, options)
			end

		elseif action == "removePlayer" then
			removePlayerMultiBeamInternal(localPlayer :: Player, nil)
			removePlayerBeamInternal(localPlayer :: Player)

		elseif action == "createInstance" then
			local source = arg1 :: PVInstance?
			local target = arg2 :: PVInstance?
			local options = arg3 :: BeamOptions?
			if source and target then
				createInstanceBeamInternal(source, target, options)
			end

		elseif action == "createClosest" then
			local source = arg1 :: PVInstance?
			local targets = arg2 :: { PVInstance }?
			local options = arg3 :: BeamOptions?
			if source and targets then
				module.createBeamToClosest(source, targets, options)
			end

		elseif action == "removeInstance" then
			local source = arg1 :: PVInstance?
			if source then
				removeInstanceMultiBeamInternal(source, nil)
				removeInstanceBeamInternal(source)
			end

		elseif action == "createCursor" then
			local target = arg1 :: PVInstance?
			local options = arg2 :: BeamOptions?
			print(`[PointingBeam] createCursor target: {target and target.Name or "nil"}`)
			if target then
				createCursorBeamInternal(localPlayer :: Player, target, options)
			end

		elseif action == "createCursorClosest" then
			local targets = arg1 :: { PVInstance }?
			local options = arg2 :: BeamOptions?
			print(`[PointingBeam] createCursorClosest received, targets table: {targets and "exists" or "nil"}`)
			if targets then
				local count = 0
				for i, t in targets do
					count += 1
					print(`[PointingBeam]   target[{i}]: {t and t.Name or "NIL"}, class: {t and t.ClassName or "N/A"}`)
				end
				print(`[PointingBeam]   Total targets iterated: {count}, #targets: {#targets}`)
				if count > 0 then
					createCursorBeamToClosestInternal(localPlayer :: Player, targets, options)
				else
					warn("[PointingBeam] createCursorClosest: all targets were nil")
				end
			end

		elseif action == "removeCursor" then
			removeCursorBeamInternal(localPlayer :: Player)

		elseif action == "createPlayerMulti" then
			local target = arg1 :: PVInstance?
			local options = arg2 :: BeamOptions?
			if target then
				createPlayerMultiBeamInternal(localPlayer :: Player, target, options)
			end

		elseif action == "removePlayerMulti" then
			local target = arg1 :: PVInstance?
			removePlayerMultiBeamInternal(localPlayer :: Player, target)

		elseif action == "createInstanceMulti" then
			local source = arg1 :: PVInstance?
			local target = arg2 :: PVInstance?
			local options = arg3 :: BeamOptions?
			if source and target then
				createInstanceMultiBeamInternal(source, target, options)
			end

		elseif action == "removeInstanceMulti" then
			local source = arg1 :: PVInstance?
			local target = arg2 :: PVInstance?
			if source then
				removeInstanceMultiBeamInternal(source, target)
			end
		end
	end)

	-- Signal to server that client is ready to receive beams
	clientReadyRelay:Fire()
end


return module
