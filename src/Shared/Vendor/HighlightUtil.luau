--[[
	HighlightUtil - Unified client/server highlight system
	
	Automatically provides the correct API based on context:
	- Server: Replicates highlight commands to clients
	- Client: Creates, renders, and animates highlights

	The server side is what makes this more than Instance.new: a Highlight the
	server creates replicates to everyone, so showing one to a subset of players
	means telling those clients to make it themselves.

	Handles StreamingEnabled by queuing highlight requests for instances
	that haven't streamed in yet, then applying when they become available.

	Handles the Roblox quirk where highlights don't render over transparent
	parts without a Humanoid present.
]]

local RunService = game:GetService("RunService")
local ReplicatedEvent = require(script.Parent.Relay)

-- =================
-- SHARED TYPES
-- =================

local events = {
	apply = ReplicatedEvent.new("HighlightUtil_Apply"),
	animate = ReplicatedEvent.new("HighlightUtil_Animate"),
	remove = ReplicatedEvent.new("HighlightUtil_Remove"),
	clearAll = ReplicatedEvent.new("HighlightUtil_Clear"),
}


export type HighlightProperties = {
	name: string?,
	fillColor: Color3?,
	outlineColor: Color3?,
	fillTransparency: number?,
	outlineTransparency: number?,
	depthMode: Enum.HighlightDepthMode?,
}

-- =================
-- SHARED CONFIG & PREFABS
-- =================

local Config = {
	DEFAULT_HIGHLIGHT_NAME = "Highlight",
	ANIMATION_FREQUENCY = 0.75,
	ANIMATION_MIN_TRANSPARENCY = 0.5,
	ANIMATION_MAX_TRANSPARENCY = 0.75,
	PENDING_TTL = 360, -- seconds before pending highlights expire
	PENDING_CLEANUP_INTERVAL = 72,
	HUMANOID_PART_FILTERS = {
		function(part: BasePart): boolean
			return part.Transparency == 1
		end,
		function(part: BasePart): boolean
			return part.Transparency == 0
		end,
		function(part: BasePart): boolean
			return part.Name == "Root"
		end,
	}
}


-- =================
-- CLIENT STATE
-- =================
local HighlightsFolder: Folder

-- One record per highlighted target, keyed by the target itself.
--
-- Keying by target rather than searching by Adornee is what lets removal know
-- what this module put there. `insertedHumanoid` is the transparent-part
-- workaround's Humanoid and only ever that one — a target that arrived with a
-- Humanoid of its own must keep it, which is not something an Adornee lookup
-- could tell us.
type ActiveHighlight = {
	highlight: Highlight,
	insertedHumanoid: Humanoid?,
	animated: boolean,
	-- Fires when the target is destroyed or streams out, so a record never
	-- outlives the thing it describes.
	cleanup: RBXScriptConnection,
}
local activeHighlights: {[PVInstance]: ActiveHighlight} = {}

-- Pending highlights for instances that haven't streamed in yet
type PendingHighlight = {
	action: "apply" | "animate",
	properties: HighlightProperties?,
	cleanup: RBXScriptConnection,
	timestamp: number,
}
local pendingHighlights: {[Instance]: PendingHighlight} = {}

if RunService:IsClient() then
	HighlightsFolder = workspace:FindFirstChild("Highlights") :: Folder or Instance.new("Folder")
	HighlightsFolder.Name = "Highlights"
	HighlightsFolder.Parent = workspace

	-- Anything left in here is from a previous life of this folder; highlights
	-- are made on demand now and none should survive a rejoin.
	for _, child in HighlightsFolder:GetChildren() do
		child:Destroy()
	end
end


-- =================
-- CLIENT HELPERS
-- =================

--[[
	Tears down whatever this module put on a target. A no-op for a target that
	was never highlighted.

	The inserted Humanoid is destroyed only when this module inserted it and it
	is still parented where it was put. That check is the whole point of the
	record: destroying whatever Humanoid the target happens to have takes out
	the real one on any rig that came with its own, which leaves the rig limp.
]]
local function releaseHighlight(target: PVInstance)
	local record = activeHighlights[target]
	if not record then
		return
	end

	activeHighlights[target] = nil
	record.cleanup:Disconnect()
	record.highlight:Destroy()

	local humanoid = record.insertedHumanoid
	if humanoid then
		humanoid:Destroy()
	end
end

local function needsHumanoid(pvInstance: PVInstance): boolean
	if pvInstance:FindFirstChildOfClass("Humanoid") then
		return false
	end

	local function shouldFilterPart(part: BasePart): boolean
		for _, filterFunc in Config.HUMANOID_PART_FILTERS do
			if filterFunc(part) then
				return true
			end
		end
		return false
	end

	if pvInstance:IsA("BasePart") then
		if shouldFilterPart(pvInstance) then
			return false
		end
		return pvInstance.Transparency > 0 and pvInstance.Transparency < 1
	end

	if pvInstance:IsA("Model") then
		for _, descendant in pvInstance:GetChildren() do
			if descendant:IsA("BasePart") then
				if shouldFilterPart(descendant) then
					continue
				end
				if descendant.Transparency > 0 and descendant.Transparency < 1 then
					return true
				end
			end
		end
	end

	return false
end

-- =================
-- PENDING QUEUE MANAGEMENT
-- =================

local function clearPending(target: Instance)
	local pending = pendingHighlights[target]
	if pending then
		pending.cleanup:Disconnect()
		pendingHighlights[target] = nil
	end
end

local function queuePending(target: Instance, action: "apply" | "animate", properties: HighlightProperties?)
	clearPending(target)

	local cleanup = target.Destroying:Connect(function()
		pendingHighlights[target] = nil
	end)

	pendingHighlights[target] = {
		action = action,
		properties = properties,
		cleanup = cleanup,
		timestamp = os.clock(),
	}
end


local function createHighlight(target: PVInstance): ActiveHighlight
	local highlight = Instance.new("Highlight")
	highlight.Name = Config.DEFAULT_HIGHLIGHT_NAME
	highlight.Adornee = target

	local insertedHumanoid: Humanoid? = nil
	if needsHumanoid(target) then
		local humanoid = Instance.new("Humanoid")
		humanoid.Parent = target
		insertedHumanoid = humanoid
	end

	local record: ActiveHighlight = {
		highlight = highlight,
		insertedHumanoid = insertedHumanoid,
		animated = false,
		cleanup = target.Destroying:Connect(function()
			releaseHighlight(target)
		end),
	}
	activeHighlights[target] = record

	-- Into the folder rather than the target, so nothing is injected into
	-- gameplay models.
	highlight.Parent = HighlightsFolder

	return record
end

--[[
	Puts a highlight on a target, or updates the one already there.

	Properties are merged rather than reset, so re-applying with a partial table
	changes only what it names. That is what lets a caller recolour a highlight
	mid-flash without restating every field.

	@return The target's record, for callers that need to keep working with it.
]]
local function applyHighlight(target: PVInstance, highlightProperties: HighlightProperties?): ActiveHighlight
	local record = activeHighlights[target] or createHighlight(target)
	local highlight = record.highlight

	if highlightProperties then
		if highlightProperties.name then
			highlight.Name = highlightProperties.name
		end
		if highlightProperties.fillColor then
			highlight.FillColor = highlightProperties.fillColor
		end
		if highlightProperties.outlineColor then
			highlight.OutlineColor = highlightProperties.outlineColor
		end
		if highlightProperties.fillTransparency then
			highlight.FillTransparency = highlightProperties.fillTransparency
		end
		if highlightProperties.outlineTransparency then
			highlight.OutlineTransparency = highlightProperties.outlineTransparency
		end
		if highlightProperties.depthMode then
			highlight.DepthMode = highlightProperties.depthMode
		end
	end

	return record
end


local prefabs = {
	neutral = {
		name = "NeutralHighlight",
		fillColor = Color3.fromRGB(255, 191, 0),
		outlineColor = Color3.fromRGB(255, 191, 0),
		fillTransparency = 0.65,
	},
	valid = {
		name = "ValidHighlight",
		fillColor = Color3.fromRGB(0, 255, 0),
		outlineColor = Color3.fromRGB(128, 255, 1),
		fillTransparency = 0.65
	},
	invalid = {
		name = "InvalidHighlight",
		fillColor = Color3.fromRGB(255, 40, 40),
		outlineColor = Color3.fromRGB(255, 128, 0),
		fillTransparency = 0.65
	}
} :: {[string]: HighlightProperties}

local HighlightUtil = {}
HighlightUtil.prefabs = prefabs
HighlightUtil.events = events


-- On the client, returns the managed Highlight for caller-owned animation.
-- Server calls only dispatch the request and cannot return a client instance.
function HighlightUtil.applyHighlight(target: PVInstance, properties: HighlightProperties?, players: {Player}?): Highlight?
	if RunService:IsServer() then
		if players then
			events.apply:FireSome(players, target, properties)
		else
			events.apply:Fire(target, properties)
		end
	else
		return applyHighlight(target, properties).highlight
	end
end

function HighlightUtil.animateHighlight(target: PVInstance, properties: HighlightProperties?, players: {Player}?)
	if RunService:IsServer() then
		if players then
			events.animate:FireSome(players, target, properties)
		else
			events.animate:Fire(target, properties)
		end
	else
		applyHighlight(target, properties).animated = true
	end
end

function HighlightUtil.removeHighlight(target: PVInstance, players: {Player}?)
	if RunService:IsServer() then
		if players then
			events.remove:FireSome(players, target)
		else
			events.remove:Fire(target)
		end
	else
		-- A Highlight is accepted as well as a target, so a caller holding the
		-- instance does not have to remember what it adorns.
		local targetInstance = if target:IsA("Highlight")
			then (target :: Highlight).Adornee
			else target
		if targetInstance then
			releaseHighlight(targetInstance :: PVInstance)
		end
	end
end


function HighlightUtil.clearAllHighlights(players: {Player}?)
	if RunService:IsServer() then
		if players then
			events.clearAll:FireSome(players)
		else
			events.clearAll:Fire()
		end
	else
		for activeTarget in activeHighlights do
			releaseHighlight(activeTarget)
		end

		-- Clear all pending
		for _, pending in pendingHighlights do
			pending.cleanup:Disconnect()
		end
		table.clear(pendingHighlights)
	end
end

--! Aspecky: I think pending highlights is trying to solve a problem
--! that will rarely happen at the cost of, what could be, a substancial
--! amount of resources, it's listening to every descendant at all times.
--! What if the instance never gets streamed as well?
--! KISS says to just remove the pending feature.

-- =================
-- CLIENT INITIALIZATION
-- =================
if RunService:IsClient() then

	-- =================
	-- STREAMING HANDLERS
	-- =================

	--\\TODO[CLUELESS] THIS IS NOISYT, IT GETS CALLED FOR EVERY INSTANCE STREAMED
	--\\ WE SHOULD DISCONNECT THIS ONCE PENDINGS ARE DONE IF ANY
	local function tryApplyPending(instance: Instance)
		local pending = pendingHighlights[instance]
		if not pending then return end

		pending.cleanup:Disconnect()
		pendingHighlights[instance] = nil

		if not instance:IsA("PVInstance") then return end

		if pending.action == "apply" then
			HighlightUtil.applyHighlight(instance, pending.properties)
		elseif pending.action == "animate" then
			HighlightUtil.animateHighlight(instance, pending.properties)
		end
	end

	workspace.DescendantAdded:Connect(tryApplyPending)

	-- TTL cleanup for edge cases
	task.spawn(function()
		while true do
			task.wait(Config.PENDING_CLEANUP_INTERVAL)
			local now = os.clock()
			for instance, pending in pendingHighlights do
				if now - pending.timestamp > Config.PENDING_TTL then
					pending.cleanup:Disconnect()
					pendingHighlights[instance] = nil
				end
			end
		end
	end)

	-- =================
	-- CLIENT NETWORK LISTENERS
	-- =================

	events.apply:Connect(function(target: PVInstance?, properties: HighlightProperties?)
		if not target then return end

		if target:IsDescendantOf(workspace) then
			HighlightUtil.applyHighlight(target, properties)
		else
			queuePending(target, "apply", properties)
		end
	end)

	events.animate:Connect(function(target: PVInstance?, properties: HighlightProperties?)
		if not target then return end

		if target:IsDescendantOf(workspace) then
			HighlightUtil.animateHighlight(target, properties)
		else
			queuePending(target, "animate", properties)
		end
	end)

	events.remove:Connect(function(target: PVInstance?)
		if not target then return end

		clearPending(target)
		HighlightUtil.removeHighlight(target)
	end)

	events.clearAll:Connect(function()
		HighlightUtil.clearAllHighlights()
	end)

	-- =================
	-- CLIENT ANIMATION LOOP
	-- =================

	const ANIMATION_INTERVAL = 1 / 25
	local animationElapsed = 0

	-- This connection lasts for the client session, like the network listeners above.
	RunService.PreRender:Connect(function(dt: number)
		animationElapsed += dt
		while animationElapsed >= ANIMATION_INTERVAL do
			animationElapsed -= ANIMATION_INTERVAL
			if next(activeHighlights) == nil then
				continue
			end

			const alpha = math.sin(tick() * math.pi * Config.ANIMATION_FREQUENCY)
			const transparency = math.map(
				alpha,
				-1, 1,
				Config.ANIMATION_MIN_TRANSPARENCY,
				Config.ANIMATION_MAX_TRANSPARENCY
			)

			for _, record in activeHighlights do
				if record.animated then
					record.highlight.FillTransparency = transparency
				end
			end
		end
	end)
end

return HighlightUtil
