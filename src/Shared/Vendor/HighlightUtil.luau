--!strict
--[[
	HighlightUtil - Unified client/server highlight system
	
	Automatically provides the correct API based on context:
	- Server: Replicates highlight commands to clients
	- Client: Manages highlight pool, rendering, and animation
	
	Handles StreamingEnabled by queuing highlight requests for instances
	that haven't streamed in yet, then applying when they become available.
	
	Handles the Roblox quirk where highlights don't render over transparent
	parts without a Humanoid present.
]]

local RunService = game:GetService("RunService")
local ReplicatedEvent = require(script.Parent.ReplicatedEvent)
local UpdateEvery = require(script.Parent.UpdateEvery)

-- =================
-- SHARED TYPES
-- =================

local events = {
	apply = ReplicatedEvent.new("HighlightUtil_Apply", true),
	animate = ReplicatedEvent.new("HighlightUtil_Animate", true),
	remove = ReplicatedEvent.new("HighlightUtil_Remove", true),
	clearAll = ReplicatedEvent.new("HighlightUtil_Clear", true),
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
	REQUIRED_HIGHLIGHT_COUNT = 64,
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
local animatedHighlights: {Highlight} = {}
local HighlightsFolder: Folder
local HighlightPool: {Highlight} = {}
-- Pending highlights for instances that haven't streamed in yet
type PendingHighlight = {
	action: "apply" | "animate",
	properties: HighlightProperties?,
	cleanup: RBXScriptConnection,
	timestamp: number,
}
local pendingHighlights: {[Instance]: PendingHighlight} = {}

--\\ Initialize Highlight Pool in the client
if RunService:IsClient() then
	HighlightsFolder = workspace:FindFirstChild("Highlights") :: Folder or Instance.new("Folder")
	HighlightsFolder.Name = "Highlights"
	HighlightsFolder.Parent = workspace
	
	for _, child in HighlightsFolder:GetChildren() do
		if child:IsA("Highlight") then
			table.insert(HighlightPool, child)
		else
			child:Destroy()
		end
	end

	local currentCount = #HighlightPool
	for i = currentCount + 1, Config.REQUIRED_HIGHLIGHT_COUNT do
		local highlight = Instance.new("Highlight")
		highlight.Name = Config.DEFAULT_HIGHLIGHT_NAME
		highlight.Adornee = nil
		highlight.Parent = HighlightsFolder
		table.insert(HighlightPool, highlight)
	end
end


-- =================
-- CLIENT HELPERS
-- =================

local function findHighlightByTarget(target: PVInstance): Highlight?
	for _, highlight in HighlightPool do
		if highlight.Adornee == target then
			return highlight
		end
	end
	return nil
end

local function findAvailableHighlight(): Highlight?
	for _, highlight in HighlightPool do
		if highlight.Adornee == nil then
			return highlight
		end
	end
	return nil
end

local function resetHighlightProperties(highlight: Highlight)
	highlight.Adornee = nil
	highlight.Name = Config.DEFAULT_HIGHLIGHT_NAME
	highlight:ResetPropertyToDefault('Archivable')
	highlight:ResetPropertyToDefault('DepthMode')
	highlight:ResetPropertyToDefault('Enabled')
	highlight:ResetPropertyToDefault('FillColor')
	highlight:ResetPropertyToDefault('FillTransparency')
	highlight:ResetPropertyToDefault('OutlineTransparency')
	highlight:ResetPropertyToDefault('OutlineColor')
end

local function removeFromAnimationList(highlight: Highlight)
	local index = table.find(animatedHighlights, highlight)
	if index then
		table.remove(animatedHighlights, index)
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


local function applyHighlight(target: PVInstance, highlightProperties: HighlightProperties?): Highlight?
	local highlight = findHighlightByTarget(target) or findAvailableHighlight()

	if not highlight then
		warn("[HighlightUtil] All highlights are in use!")
		return nil
	end

	if highlight.Adornee ~= target then
		resetHighlightProperties(highlight)
	end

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

	highlight.Adornee = target

	if needsHumanoid(target) then
		Instance.new("Humanoid", target)
	end

	return highlight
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


function HighlightUtil.applyHighlight(target: PVInstance, properties: HighlightProperties?, players: {Player}?)
	if RunService:IsServer() then
		if players then
			events.apply:FireSome(players, target, properties)
		else
			events.apply:Fire(target, properties)
		end
	else
		applyHighlight(target, properties)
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
		local highlight = applyHighlight(target, properties)
		if not highlight then
			return
		end

		removeFromAnimationList(highlight)
		table.insert(animatedHighlights, highlight)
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
		local targetInstance = nil
		local highlight = nil
		if target:IsA("Highlight") then
			targetInstance = target.Adornee
			highlight = target
		elseif target:IsA("PVInstance") then
			highlight = findHighlightByTarget(target)
			if highlight then
				targetInstance = highlight.Adornee
			end
		end

		if highlight then
			removeFromAnimationList(highlight)
			resetHighlightProperties(highlight)
			highlight.Name = Config.DEFAULT_HIGHLIGHT_NAME
		end

		if targetInstance and targetInstance:IsA('Model') then
			local humanoid = targetInstance:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid:Destroy()
			end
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
		for _, highlight in HighlightPool do
			highlight.Adornee = nil
			highlight.Name = Config.DEFAULT_HIGHLIGHT_NAME
			resetHighlightProperties(highlight)
		end
		table.clear(animatedHighlights)

		-- Clear all pending
		for _, pending in pendingHighlights do
			pending.cleanup:Disconnect()
		end
		table.clear(pendingHighlights)
	end
end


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

	UpdateEvery(25).hertz("PreRender", function(_dt)
		if #animatedHighlights == 0 then
			return
		end

		local alpha = math.sin(tick() * math.pi * Config.ANIMATION_FREQUENCY)
		local transparency = math.map(
			alpha,
			-1, 1,
			Config.ANIMATION_MIN_TRANSPARENCY,
			Config.ANIMATION_MAX_TRANSPARENCY
		)

		for i = #animatedHighlights, 1, -1 do
			local highlight = animatedHighlights[i]
			if highlight.Adornee then
				highlight.FillTransparency = transparency
			else
				table.remove(animatedHighlights, i)
			end
		end
	end)
end

return HighlightUtil