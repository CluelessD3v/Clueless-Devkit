--[[
	Events  -  Part-Icles runtime; helper module (not a mixin).
	  - Compile cache for per-event Modules (clone-and-require, invalidates on Source change).
	  - ChainCtx (ChainId + Depth) propagation; per-event ChainDepthLimit + hard ceiling.
	  - Per-frame burst cap + once-per-second drop reporting.
	  - Payload builder, world-pos/CFrame helpers, Events.fire dispatcher.
	  - emitTargetInstance / _emitTransformed: EmitTarget + EmitMode → EnableEmit / EnableEmitAt.
	  - afterUpdate: per-frame OnHit raycast.

	Cross-file invariants:
	  - pData.Events is FROZEN at emit (EventsSchema.readEnabled snapshot); hot path never re-reads.
	  - pData.EventChainCtx propagates through _registerEmit + every event fire.
	  - Plugin teardown MUST call Events.cleanup() to release Module connections.
]]

local TypeRegistry = require(script.Parent.TypeRegistry)
local EventsCollision = require(script.Parent.EventsCollision)
local EventsPayload = require(script.Parent.EventsPayload)
local EventsSchema = require(script.Parent.EventsSchema)
local Pool = require(script.Parent.Pool)

local Events = {}

local MAX_EVENT_FIRES_PER_FRAME = 256
local DEFAULT_CHAIN_DEPTH_LIMIT = 4
local HARD_CHAIN_DEPTH_CEILING  = 32
local CONFIG_NAME = TypeRegistry.CONFIG_NAME
local EVENTS_FOLDER_NAME = "Events"

-- Per-Module compile cache; key = source ModuleScript. _invalidate clears entries.
local cache = {}

-- Per-frame burst state.
Events._frameCount = 0
Events._burstDropped = 0
Events._burstReportPending = false

local _depthDropPending = false
local _depthDropped = 0

-- Bumped by cleanup() so stale 1s-delay warn closures bail.
local _reportGeneration = 0

-- Warn-once sentinels for emit-mode mismatches.
local _unsupportedOriginWarned = {}
local _nilOriginWarned = {}

local _nextChainId = 0
local function nextChainId()
	_nextChainId += 1
	return _nextChainId
end

function Events.newChainCtx()
	return { ChainId = nextChainId(), Depth = 0 }
end

-- Shallow copy emitCtx + EmitIndex (1-based) for burst-loop clones.
function Events.withEmitIndex(emitCtx, i)
	if not emitCtx then return { EmitIndex = i } end
	local out = { EmitIndex = i }
	for k, v in pairs(emitCtx) do
		if k ~= "EmitIndex" then out[k] = v end
	end
	return out
end

-- Shallow copy + EmitIndex + EmitCount; required pair for EvenDistribution sampler.
function Events.withEmitIndexAndCount(emitCtx, i, n)
	if not emitCtx then return { EmitIndex = i, EmitCount = n } end
	local out = { EmitIndex = i, EmitCount = n }
	for k, v in pairs(emitCtx) do
		if k ~= "EmitIndex" and k ~= "EmitCount" then out[k] = v end
	end
	return out
end

-- Shallow copy + within-burst index (i/count) AND a per-emission EvenDistribution
-- rolling-cycle OFFSET (posIdx/posN, rotIdx/rotN, per property). The sampler keeps the
-- i/count even spread unchanged and ADDS the offset (gap/N step) on top, so each emission
-- shifts the whole pattern. posN/rotN are absolute cycle lengths (0 = no offset). Direction
-- (forward/reverse) is already baked into the supplied idx.
function Events.withEvenOffset(emitCtx, i, count, posIdx, posN, rotIdx, rotN)
	local out = { EmitIndex = i, EmitCount = count }
	if emitCtx then
		for k, v in pairs(emitCtx) do
			if k ~= "EmitIndex" and k ~= "EmitCount"
				and k ~= "EvenOffsetIdx_Pos" and k ~= "EvenOffsetN_Pos"
				and k ~= "EvenOffsetIdx_Rot" and k ~= "EvenOffsetN_Rot" then
				out[k] = v
			end
		end
	end
	if posN and posN > 0 then
		out.EvenOffsetIdx_Pos = posIdx
		out.EvenOffsetN_Pos = posN
	end
	if rotN and rotN > 0 then
		out.EvenOffsetIdx_Rot = rotIdx
		out.EvenOffsetN_Rot = rotN
	end
	return out
end

-- Strip origin-override fields when threading emitCtx into a chained sub-emit;
-- preserves ChainCtx + EmitIndex/EmitCount. Used by Events chain dispatches.
function Events.descendCtx(emitCtx)
	if not emitCtx then return nil end
	if emitCtx.EventOriginCF == nil and emitCtx.IgnoreLink == nil
		and emitCtx.UseFullOrigin == nil and emitCtx.EventOriginResolver == nil then
		return emitCtx
	end
	return {
		ChainCtx  = emitCtx.ChainCtx,
		EmitIndex = emitCtx.EmitIndex,
		EmitCount = emitCtx.EmitCount,
	}
end

-- Compile / cache

-- Plugin context allows Source reads; play / non-plugin lacks PluginOrOpenCloud capability.
-- Play mode: skip clone+require (Source immutable anyway, direct require works).
local _isPluginContext = pcall(function() return (Instance.new("ModuleScript")).Source end)

function Events._compile(moduleScript)
	if not _isPluginContext then
		local ok, fn = pcall(require, moduleScript)
		if not ok then return nil, fn elseif type(fn) ~= "function" then return nil, "module must return function(payload)" end
		return fn, nil, nil
	end
	local clone = moduleScript:Clone()
	clone.Name = "_CompiledEventModule"
	clone.Archivable = false
	clone.Parent = moduleScript.Parent
	local ok, fn = pcall(require, clone)
	if not ok then
		clone:Destroy()
		return nil, fn
	end
	if type(fn) ~= "function" then
		clone:Destroy()
		return nil, "module must return function(payload)"
	end
	return fn, nil, clone
end

function Events._isCacheValid(cacheEntry, moduleScript)
	if not cacheEntry or not moduleScript or not moduleScript:IsA("ModuleScript") then return false end
	if moduleScript.Name ~= "Module" then return false end
	local eventCfg = cacheEntry.expectedEventCfg
	if not eventCfg or not eventCfg.Parent then return false end
	if eventCfg.Name ~= cacheEntry.expectedEventName then return false end
	if not eventCfg.Parent or eventCfg.Parent.Name ~= EVENTS_FOLDER_NAME then return false end
	return moduleScript.Parent == eventCfg
end

-- Single chokepoint to release signals + destroy clone + drop cache entry.
function Events._invalidate(moduleScript)
	local entry = cache[moduleScript]
	if not entry then return end
	if entry.sourceConn then entry.sourceConn:Disconnect(); entry.sourceConn = nil end
	if entry.ancestryConn then entry.ancestryConn:Disconnect(); entry.ancestryConn = nil end
	if entry.nameConn then entry.nameConn:Disconnect(); entry.nameConn = nil end
	if entry.compiledClone then
		pcall(function() entry.compiledClone:Destroy() end)
		entry.compiledClone = nil
	end
	cache[moduleScript] = nil
end

-- Get-or-compile; recompiles on dirty (Source changed) or tree-position mismatch.
function Events.compile(moduleScript)
	if not moduleScript or not moduleScript:IsA("ModuleScript") then return nil end
	local entry = cache[moduleScript]
	if entry and not entry.dirty and Events._isCacheValid(entry, moduleScript) then
		return entry.fn
	end
	-- Stale entry: invalidate first so signals don't double-fire on the new entry.
	if entry then Events._invalidate(moduleScript) end

	local fn, err, clone = Events._compile(moduleScript)
	if not fn then
		Events.reportScriptError(moduleScript, err)
		return nil
	end

	local eventCfg = moduleScript.Parent
	if not eventCfg or not eventCfg:IsA("Configuration") then
		clone:Destroy()
		return nil
	end

	local newEntry = {
		fn = fn,
		expectedEventCfg = eventCfg,
		expectedEventName = eventCfg.Name,
		dirty = false,
		compiledClone = clone,
	}
	-- Mark dirty on Source-change; recompile lazily on next fire. Play / non-plugin contexts
	-- lack the PluginOrOpenCloud capability and Source is immutable there anyway  -  skip.
	if _isPluginContext then
		newEntry.sourceConn = moduleScript:GetPropertyChangedSignal("Source"):Connect(function()
			if cache[moduleScript] then cache[moduleScript].dirty = true end
		end)
	end
	-- Module dragged out / destroyed → invalidate.
	newEntry.ancestryConn = moduleScript.AncestryChanged:Connect(function()
		if not Events._isCacheValid(cache[moduleScript], moduleScript) then
			Events._invalidate(moduleScript)
		end
	end)
	-- Snap user-renames back to "Module" so the cache-validity check doesn't
	-- treat every fire as stale and trigger a clone+require+destroy cycle.
	newEntry.nameConn = moduleScript:GetPropertyChangedSignal("Name"):Connect(function()
		if moduleScript.Name ~= "Module" then
			pcall(function() moduleScript.Name = "Module" end)
		end
	end)
	cache[moduleScript] = newEntry
	return fn
end

function Events.cleanup()
	-- Snapshot keys first; mutating during pairs() is undefined.
	local keys = {}
	for moduleScript in pairs(cache) do table.insert(keys, moduleScript) end
	for _, moduleScript in ipairs(keys) do Events._invalidate(moduleScript) end
	-- Bump report gen so in-flight task.delay warn closures bail.
	_reportGeneration += 1
	Events._frameCount = 0
	Events._burstDropped = 0
	Events._burstReportPending = false
	_depthDropped = 0
	_depthDropPending = false
	table.clear(_unsupportedOriginWarned)
	table.clear(_nilOriginWarned)
end

-- Burst cap + reporting

-- Once-per-second summary; per-frame would flood Output at 60fps overflow.
function Events._reportBurst()
	Events._burstDropped += 1
	if not Events._burstReportPending then
		Events._burstReportPending = true
		local gen = _reportGeneration
		task.delay(1, function()
			if gen ~= _reportGeneration then return end
			if Events._burstDropped > 0 then
				warn(("[Part-Icles Events] dropped %d event fires this second."):format(Events._burstDropped))
			end
			Events._burstDropped = 0
			Events._burstReportPending = false
		end)
	end
end

function Events.reserveFrameFire()
	if Events._frameCount >= MAX_EVENT_FIRES_PER_FRAME then
		Events._reportBurst()
		return false
	end
	Events._frameCount += 1
	return true
end

-- Called once per Heartbeat to reset the per-frame counter.
function Events.tickFrame()
	Events._frameCount = 0
end

function Events.dropDepth(eventName)
	_depthDropped += 1
	if not _depthDropPending then
		_depthDropPending = true
		local gen = _reportGeneration
		task.delay(1, function()
			if gen ~= _reportGeneration then return end
			if _depthDropped > 0 then
				warn(("[Part-Icles Events] dropped %d event fire(s) this second (chain depth limit reached%s)."):format(
					_depthDropped, eventName and (" on " .. eventName) or ""))
			end
			_depthDropped = 0
			_depthDropPending = false
		end)
	end
end

function Events.reportScriptError(moduleScript, err)
	local path = moduleScript and moduleScript:GetFullName() or "<destroyed>"
	warn(("[Part-Icles Events] %s\n  %s"):format(path, tostring(err)))
end

-- World-position helpers (type-correct across Attachment/Model/Beam/PL/Screen).
function Events.getWorldCF(pData)
	local v = pData.VisualPart
	if not v or not v.Parent then return nil end
	if v:IsA("BasePart") then return v.CFrame end
	if v:IsA("Attachment") then return v.WorldCFrame end
	if v:IsA("Model") then return v:GetPivot() end
	if v:IsA("PointLight") then
		local p = v.Parent
		if p and p:IsA("BasePart") then return p.CFrame end
		if p and p:IsA("Attachment") then return p.WorldCFrame end
		return nil
	end
	if v:IsA("Beam") then
		local a0 = v.Attachment0
		if a0 then
			local a1 = v.Attachment1
			if a1 then return CFrame.new((a0.WorldPosition + a1.WorldPosition) * 0.5) end
			return CFrame.new(a0.WorldPosition)
		end
		return nil
	end
	return nil
end

function Events.getWorldPosition(pData)
	local cf = Events.getWorldCF(pData)
	return cf and cf.Position or nil
end

function Events.getSourceWorldCF(sourceItem)
	if not sourceItem or not sourceItem.Parent then return nil end
	if sourceItem:IsA("BasePart") then return sourceItem.CFrame end
	if sourceItem:IsA("Attachment") then return sourceItem.WorldCFrame end
	if sourceItem:IsA("Model") then return sourceItem:GetPivot() end
	if sourceItem:IsA("Beam") then
		local a0 = sourceItem.Attachment0
		if a0 then
			local a1 = sourceItem.Attachment1
			if a1 then return CFrame.new((a0.WorldPosition + a1.WorldPosition) * 0.5) end
			return CFrame.new(a0.WorldPosition)
		end
		return nil
	end
	if sourceItem:IsA("PointLight") then
		local p = sourceItem.Parent
		if p and p:IsA("BasePart") then return p.CFrame end
		if p and p:IsA("Attachment") then return p.WorldCFrame end
		return nil
	end
	return nil
end

-- ============================================================================
-- OnHit raycast filter
-- ============================================================================

-- Explicit table.insert because Lua's `{a, nil, b}` literal is sparse; would drop
-- whichever entry is nil and silently shift the rest, omitting later filters.
function Events.makeHitParams(pData)
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	local filter = {}
	if pData.VisualPart then table.insert(filter, pData.VisualPart) end
	if pData._sourceItem then table.insert(filter, pData._sourceItem) end
	if pData._sourceItem then
		local rt = pData._sourceItem:FindFirstChild("RenderTemplate")
		if rt then table.insert(filter, rt) end
		-- EmitParent ObjectValue: filter the picked anchor + its descendants so the
		-- first afterUpdate raycast doesn't fire OnHit on the user's emission anchor.
		local ep = pData._sourceItem:FindFirstChild("EmitParent")
		if ep and ep:IsA("ObjectValue") and ep.Value then
			table.insert(filter, ep.Value)
		end
	end
	-- Attachments self-hit on first ray without filtering parent BasePart.
	if pData.VisualPart and pData.VisualPart:IsA("Attachment") and pData.VisualPart.Parent then
		table.insert(filter, pData.VisualPart.Parent)
	end
	-- User-configured OnHit filters from the source's per-event cfg. Read once at
	-- emit time (not on heartbeat), so mid-session edits apply to the next emit
	-- cycle. Missing cfg / missing attrs / missing folder all read as "no filter".
	if pData._sourceItem then
		local cfg = EventsSchema.readEvent(pData._sourceItem, "OnHit")
		if cfg then
			local group = cfg:GetAttribute("CollisionGroup")
			if type(group) == "string" and group ~= "" then
				-- pcall guards against the user deleting the group in Studio's collision
				-- editor between cfg-write and this read; the raycast falls back to
				-- "no group" behavior instead of erroring out per particle.
				pcall(function() p.CollisionGroup = group end)
			end
			local excludeFolder = cfg:FindFirstChild("ExcludeList")
			if excludeFolder then
				for _, child in ipairs(excludeFolder:GetChildren()) do
					if child:IsA("ObjectValue") and child.Value then
						table.insert(filter, child.Value)
					end
				end
			end
		end
	end
	p.FilterDescendantsInstances = filter
	p.IgnoreWater = true
	return p
end

-- Payload builder. Thin wrapper; per-event field population lives in EventsPayload.build.
function Events.makePayload(particle, pData, eventName, emitCtx)
	return EventsPayload.build(pData, eventName, emitCtx, Events.getWorldCF(pData))
end

-- EmitMode + dispatch

-- Push OnHit spawn off the hit surface along its normal so the emitted particle's first
-- raycast doesn't immediately re-fire OnHit on the same surface.
local ONHIT_SPAWN_NORMAL_OFFSET = 0.1

-- Resolve origin CF for non-AtTarget modes (AtPosition / AtSource / AtCFrame).
-- OnEmit uses LIVE source position so EmitDelay-gapped emits track movement.
-- OnHit: offset along payload.HitNormal so spawn is just outside the surface.
function Events.resolveEmitModeCF(mode, payload, pData)
	if mode == "AtPosition" then
		if payload and payload._eventName == "OnEmit" then
			local cf = Events.getWorldCF(pData)
			if cf then return cf end
			-- Source destroyed mid-EmitDelay; fall back to last-frame CurrentPosition.
			if pData.CurrentPosition then return CFrame.new(pData.CurrentPosition) end
		end
		local pos = payload.HitPosition or payload.DeathPosition or payload.EmitPosition
		if pos and payload._eventName == "OnHit" and payload.HitNormal then
			pos = pos + payload.HitNormal * ONHIT_SPAWN_NORMAL_OFFSET
		end
		return pos and CFrame.new(pos) or nil
	elseif mode == "AtSource" then
		return Events.getSourceWorldCF(pData._sourceItem)
	elseif mode == "AtCFrame" then
		if payload and payload._eventName == "OnEmit" then
			local cf = Events.getWorldCF(pData)
			if cf then return cf end
		end
		local cf = payload and payload.WorldCFrame
		if cf and payload._eventName == "OnHit" and payload.HitNormal then
			cf = cf + payload.HitNormal * ONHIT_SPAWN_NORMAL_OFFSET
		end
		return cf or nil
	end
	return nil
end

function Events._supportsOriginOverride(target)
	return target:IsA("BasePart") or target:IsA("Attachment") or target:IsA("Model")
end

-- Build a holder BasePart with the standard isolated-emit-clone properties.
-- Used to host a cloned ParticleEmitter or Attachment when the source isn't itself a BasePart/Model.
local function _newHolderPart()
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.Transparency = 1
	p.Size = Vector3.new(0.001, 0.001, 0.001)
	p.Archivable = false
	return p
end

-- Anchor every BasePart descendant of a clone so it doesn't drift / fall in workspace.Terrain.
local function _anchorClone(root)
	if root:IsA("BasePart") then root.Anchored = true end
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("BasePart") then d.Anchored = true end
	end
end

-- Position the clone root at originCF. Model → :PivotTo (whole descendant tree);
-- BasePart → .CFrame; Attachment → .WorldCFrame (requires BasePart parent to be set first).
local function _positionClone(root, originCF)
	if root:IsA("Model") then
		root:PivotTo(originCF)
	elseif root:IsA("BasePart") then
		root.CFrame = originCF
	elseif root:IsA("Attachment") then
		root.WorldCFrame = originCF
	end
end

-- Shared persistent holder Part inside the live emit folder. Bare-Attachment EmitTarget
-- clones parent to this single BasePart and write .WorldCFrame directly  -  no per-fire
-- holder Part created. The holder is anchored at origin, invisible, untouched after creation.
local function _getAttachmentHolder(particle)
	local pooled = particle:GetFolder()
	local h = pooled:FindFirstChild("_AttachmentHolder")
	if h then return h end
	h = _newHolderPart()
	h.Name = "_AttachmentHolder"
	h.CFrame = CFrame.new()
	h.Parent = pooled
	return h
end

-- Pool integration helpers ---------------------------------------------------------------
-- Stamp the authored Enabled state on every PE/Trail descendant of a fresh clone. The pool
-- forces Enabled=false on release (so a returned clone doesn't keep emitting from the pool
-- folder) and restores from this attribute on acquire  -  preserves authored Enabled=true
-- behavior across pool cycles.
local function _stampAuthoredEnabled(root)
	local function visit(inst)
		if inst:IsA("ParticleEmitter") or inst:IsA("Trail") then
			pcall(function() inst:SetAttribute("_PartIcleAuthoredEnabled", inst.Enabled) end)
		end
	end
	visit(root)
	for _, d in ipairs(root:GetDescendants()) do visit(d) end
end

-- Restore Enabled from the stamped attribute after Pool.acquire returns a cached clone.
-- Missing attribute → defaults to false (safer than true; no runaway emission).
local function _restoreAuthoredEnabled(root)
	local function visit(inst)
		if inst:IsA("ParticleEmitter") or inst:IsA("Trail") then
			local v = inst:GetAttribute("_PartIcleAuthoredEnabled")
			pcall(function() inst.Enabled = v == true end)
		end
	end
	visit(root)
	for _, d in ipairs(root:GetDescendants()) do visit(d) end
end

-- Disable every PE/Trail descendant before releasing the clone. Prevents the pool folder
-- from showing live emission. PoolHide.hide also handles Trail.Enabled for the Part/Model
-- kinds via its own snapshot; this is additive and idempotent.
local function _killEmittersForRelease(root)
	local function visit(inst)
		if inst:IsA("ParticleEmitter") or inst:IsA("Trail") then
			pcall(function() inst.Enabled = false end)
		end
	end
	visit(root)
	for _, d in ipairs(root:GetDescendants()) do visit(d) end
end

-- Map an EmitTarget instance to the PoolHide kind that matches its _buildEmitClone wrapper.
-- Folder + PE both route to BasePart-style hiding because their wrappers ARE BaseParts
-- (Model wrapper for Folder, holder Part for PE).
local function _kindFor(target)
	if target:IsA("BasePart") then return "Part" end
	if target:IsA("Model") then return "Model" end
	if target:IsA("Folder") then return "Model" end
	if target:IsA("Attachment") then return "Attachment" end
	if target:IsA("ParticleEmitter") then return "Part" end
	return "Part"
end

-- Sum the worst-case emit window over every PE / Trail in the clone. emitDelay+emitDuration
-- covers spawn span; Lifetime.Max covers the visual tail after the last spawn. 2s floor.
local function _computeCloneLifetime(root)
	local maxWindow = 2
	local function visit(inst)
		if inst:IsA("ParticleEmitter") then
			local emitDelay = tonumber(inst:GetAttribute("EmitDelay")) or 0
			local emitDuration = tonumber(inst:GetAttribute("EmitDuration")) or 0
			local lifeMax = 2
			pcall(function() lifeMax = math.max(lifeMax, inst.Lifetime.Max) end)
			local total = emitDelay + emitDuration + lifeMax + 0.5
			if total > maxWindow then maxWindow = total end
		elseif inst:IsA("Trail") then
			local emitDuration = tonumber(inst:GetAttribute("EmitDuration")) or 0
			local lifeT = 2
			pcall(function() lifeT = math.max(lifeT, inst.Lifetime) end)
			local total = emitDuration + lifeT + 0.5
			if total > maxWindow then maxWindow = total end
		end
	end
	visit(root)
	for _, d in ipairs(root:GetDescendants()) do visit(d) end
	-- Ceiling: pathological authored Lifetimes (e.g. 1e6) would otherwise hold the clone in
	-- the live folder until session end. Spawned particles continue independently of the holder.
	if maxWindow > 600 then maxWindow = 600 end
	return maxWindow
end

-- Build the clone root for a given EmitTarget. One holder per fire  -  regardless of how many
-- PE/Trail/Attachment descendants the target has. AbsoluteEmit on the returned root walks
-- the cloned subtree itself, firing every descendant emitter.
--
-- target type → wrapper:
--   BasePart    → clone:Clone() (positions via .CFrame; descendants follow as siblings)
--   Model       → clone:Clone() (positions via :PivotTo; affects all descendant BaseParts)
--   Folder      → Model wrapper containing cloned Folder (Folder lacks CFrame; Model:PivotTo
--                 affects descendant BaseParts inside the cloned Folder)
--   Attachment  → holder Part containing cloned Attachment (Attachment needs BasePart parent)
--   ParticleEmitter → holder Part containing cloned PE (PE needs BasePart/Attachment parent)
local function _buildEmitClone(target)
	local root
	if target:IsA("BasePart") then
		root = target:Clone()
		root.Archivable = false
	elseif target:IsA("Model") then
		-- Trusts source Model.WorldPivot as the authored anchor. If user authored WorldPivot
		-- offset from their BaseParts, the prefab fires offset by design  -  Model is user-authored,
		-- only the Folder branch (synthetic wrapper) stamps WorldPivot itself.
		root = target:Clone()
		root.Archivable = false
	elseif target:IsA("Folder") then
		local wrapper = Instance.new("Model")
		wrapper.Archivable = false
		local folderClone = target:Clone()
		folderClone.Archivable = false
		folderClone.Parent = wrapper
		-- Pivot wrapper at the first cloned BasePart's authored POSITION (not full CFrame) so
		-- PivotTo(originCF) lands that anchor at originCF without picking up the BasePart's
		-- authored rotation. AtCFrame mode applies originCF's rotation directly; AtPosition
		-- preserves the prefab's authored sibling layout. Skip ForgeConverter's synthetic
		-- anchor stubs (`_isAnchor` attribute)  -  they sit at origin and would shift the
		-- pivot away from authored emitter offsets when picked first by descendant order.
		for _, d in ipairs(folderClone:GetDescendants()) do
			if d:IsA("BasePart") and not d:GetAttribute("_isAnchor") then
				wrapper.WorldPivot = CFrame.new(d.Position)
				break
			end
		end
		root = wrapper
	elseif target:IsA("Attachment") then
		-- No per-fire holder Part. Caller parents the clone to the shared _AttachmentHolder
		-- inside the live folder and writes .WorldCFrame directly.
		root = target:Clone()
	elseif target:IsA("ParticleEmitter") then
		local holder = _newHolderPart()
		-- Inherit source parent BasePart's Size so PE.Shape="Box" emission preserves authored area.
		-- Holder.Transparency stays 1 (from _newHolderPart)  -  invisible regardless of size.
		if target.Parent and target.Parent:IsA("BasePart") then
			pcall(function() holder.Size = target.Parent.Size end)
		end
		local peClone = target:Clone()
		peClone.Parent = holder
		root = holder
	end
	if root then
		_stampAuthoredEnabled(root)
		-- Stamp `_PartIcleEmit` so init.luau's workspace sweep catches the clone at Deactivate
		-- even if the user reparented it out of the live folder mid-emit. Mirror of the same
		-- attribute Pool.acquireOrClone stamps on regular-emit clones (Pool.luau:216).
		pcall(function() root:SetAttribute("_PartIcleEmit", true) end)
	end
	return root
end

-- depthLimit owned by source event's cfg; target's own cap re-checks at its own fire.
-- Origin-override path for a Transformed Part-Icle item. Uses the engine's EnableEmitAt
-- so the firing particle's session tracks the emit, instead of spawning an independent
-- clone session  -  applies only when EmitTarget IS a Transformed item directly.
function Events._emitTransformed(particle, target, mode, payload, pData, chainCtx, depthLimit)
	chainCtx = chainCtx or Events.newChainCtx()
	depthLimit = depthLimit or DEFAULT_CHAIN_DEPTH_LIMIT
	local nextDepth = chainCtx.Depth + 1
	-- `>=` so limit=1 means "no nested emits" (drops first nested at nextDepth=1).
	if nextDepth >= depthLimit then
		Events.dropDepth(payload and payload._eventName)
		return
	end
	local subCtx = { ChainId = chainCtx.ChainId, Depth = nextDepth }
	-- EventDriven floors the target's explicit EmitCount=0 to one burst
	-- (Lifecycle.EnableEmit) — an event fire is an explicit demand.
	local subEmitCtx = { ChainCtx = subCtx, EventDriven = true }

	if mode == "AtTarget" then
		particle:EnableEmit(target, nil, subEmitCtx)
		return
	end

	if not Events._supportsOriginOverride(target) then
		local key = tostring(mode) .. ":" .. target.ClassName
		if not _unsupportedOriginWarned[key] then
			_unsupportedOriginWarned[key] = true
			warn(("[Part-Icles Events] transformed %s target requires EmitMode=AtTarget"):format(target.ClassName))
		end
		return
	end

	local originCF = Events.resolveEmitModeCF(mode, payload, pData)
	if not originCF then
		local key = tostring(mode) .. ":" .. tostring(payload and payload._eventName)
		if not _nilOriginWarned[key] then
			_nilOriginWarned[key] = true
			warn(("[Part-Icles Events] EmitMode %q has no resolvable origin (payload position nil)"):format(tostring(mode)))
		end
		return
	end
	if not particle.EnableEmitAt then
		warn("[Part-Icles Events] EnableEmitAt missing on particle; skipped origin-override emit")
		return
	end
	-- Resolver re-runs at spawn time (after target's EmitDelay) so OnEmit AtPosition tracks live.
	local function originResolver()
		return Events.resolveEmitModeCF(mode, payload, pData) or originCF
	end
	local useFullOrigin = (mode == "AtCFrame")
	particle:EnableEmitAt(target, originCF, {
		IgnoreLink = true,
		ChainCtx = subCtx,
		OriginResolver = originResolver,
		UseFullOrigin = useFullOrigin,
		EventDriven = true,
	})
end

-- EmitTarget dispatcher. Single-shot for native fan-out: clone the outermost container ONCE,
-- position it, AbsoluteEmit on the clone. AbsoluteEmit recurses through the cloned subtree
-- and fires every PE/Trail descendant from its correct relative position (layout preserved
-- automatically via the parent transform  -  no per-child offset math needed).
--
-- Path selection:
--   • mode == AtTarget or nil, or target is Trail   → AbsoluteEmit on original (no clone, no override)
--   • target IS Transformed (a Part-Icle item)      → _emitTransformed (engine session path)
--   • everything else (native container, PE, etc.)  → clone outermost, position, fire, destroy
function Events.emitTargetInstance(particle, target, mode, payload, pData, chainCtx, depthLimit)
	if not target or not target.Parent then return end

	if mode == nil or mode == "AtTarget" or target:IsA("Trail") then
		if target:GetAttribute("Transformed") then
			Events._emitTransformed(particle, target, mode, payload, pData, chainCtx, depthLimit)
		else
			pcall(function() particle:AbsoluteEmit(target, false, { ChainCtx = chainCtx }) end)
		end
		return
	end

	if target:GetAttribute("Transformed") then
		Events._emitTransformed(particle, target, mode, payload, pData, chainCtx, depthLimit)
		return
	end

	local originCF = Events.resolveEmitModeCF(mode, payload, pData)
	if not originCF then
		pcall(function() particle:AbsoluteEmit(target, false, { ChainCtx = chainCtx }) end)
		return
	end

	-- Pool acquire (cached clone) → fall back to fresh _buildEmitClone on miss.
	local kind = _kindFor(target)
	local cloneRoot = Pool.acquire(target, kind)
	local isFreshClone = false
	if not cloneRoot then
		cloneRoot = _buildEmitClone(target)
		if not cloneRoot then
			pcall(function() particle:AbsoluteEmit(target, false, { ChainCtx = chainCtx }) end)
			return
		end
		isFreshClone = true
	end
	-- Restore authored Enabled state on cached clones (release forced it false to silence
	-- the pool folder). Fresh clones already have authored Enabled from :Clone().
	-- restoreTrails also undoes PoolHide's Trail Lifetime=0 park — without it,
	-- reused clones' Trails emit nothing (zero-lifetime segments).
	if not isFreshClone then
		_restoreAuthoredEnabled(cloneRoot)
		Pool.restoreTrails(cloneRoot, kind)
	end

	if cloneRoot:IsA("Attachment") then
		-- Parent FIRST: WorldCFrame setter relies on parent BasePart's CFrame for the
		-- inverse-transform math. Setting WorldCFrame on an unparented Attachment is a no-op
		-- (or fall-through to local CFrame, depending on engine state).
		cloneRoot.Parent = _getAttachmentHolder(particle)
		cloneRoot.WorldCFrame = originCF
	else
		_anchorClone(cloneRoot)
		_positionClone(cloneRoot, originCF)
		cloneRoot.Parent = particle:GetFolder()
		-- Re-pivot after parenting: PivotTo before Parent set is allowed but Studio renderer
		-- occasionally caches stale pre-parent pose for one frame. Re-applying is cheap insurance.
		_positionClone(cloneRoot, originCF)
	end

	-- Delegate to AbsoluteEmitAt with SkipClone so transformed Part-Icles nested
	-- inside the cloneRoot pick up per-node origin override (Pass 1's
	-- `originCF * anchor:ToObjectSpace(node.CFrame)` math). Caller owns cloneRoot
	-- lifecycle (pool acquire/release below); SkipClone short-circuits the clone +
	-- destroy block inside AbsoluteEmitAt. Per-mode option defaults mirror the
	-- prior manual positioning behavior (AtPosition = position-only, AtCFrame =
	-- full pose; both detach authored Link per the event-spawn convention).
	local emitOptions = {
		ChainCtx      = chainCtx,
		UseFullOrigin = (mode == "AtCFrame"),
		IgnoreLink    = (mode == "AtPosition" or mode == "AtCFrame"),
		SkipClone     = true,
	}
	pcall(function() particle:AbsoluteEmitAt(cloneRoot, originCF, emitOptions) end)

	-- Release back to pool after the worst-case emit window. Kill in-flight emission first
	-- so the cached clone is silent in the pool folder until next acquire.
	local lifetime = _computeCloneLifetime(cloneRoot)
	task.delay(lifetime, function()
		if not cloneRoot.Parent then return end
		_killEmittersForRelease(cloneRoot)
		Pool.release(cloneRoot, target, kind, nil)
	end)
end

-- Fire dispatcher

function Events.fire(particle, pData, eventName, chainCtx, payload)
	chainCtx = chainCtx or Events.newChainCtx()
	local cfg = pData.Events and pData.Events[eventName]
	-- Enabled gate first; disabled events don't burn depth budget or warn.
	if not cfg or not cfg.Enabled then return end

	-- Two depth checks: fire-side (this event) and _emitTransformed-side (downstream fan-out).
	local depthLimit = math.clamp(math.floor(tonumber(cfg.ChainDepthLimit) or DEFAULT_CHAIN_DEPTH_LIMIT), 1, HARD_CHAIN_DEPTH_CEILING)
	if chainCtx.Depth >= depthLimit then
		Events.dropDepth(eventName)
		return
	end

	-- Nothing wired → no dispatch.
	if not cfg.EmitTarget and not cfg.Module then return end

	-- Backfill payload first so payload.X writes below don't nil-index.
	if not payload then
		payload = Events.makePayload(particle, pData, eventName, nil)
	end
	payload._eventName = payload._eventName or eventName

	-- Burst cap after config check.
	if not Events.reserveFrameFire() then return end

	payload.Source = payload.Source or pData._sourceItem
	payload.Particle = payload.Particle or pData.VisualPart
	payload.RenderTemplate = payload.RenderTemplate or payload.Particle

	-- Inject helpers only when Module runs (avoid closure alloc for EmitTarget-only events).
	if cfg.Module then
		payload.Emit = function(target, mode)
			Events.emitTargetInstance(particle, target, mode or cfg.EmitMode, payload, pData, chainCtx, depthLimit)
		end
		payload.Kill = function()
			if particle._killParticle then
				particle:_killParticle(pData, { fireOnDeath = false })
			end
		end
		-- Setters auto-flip the matching skip flag so per-frame graph writes don't clobber the override.
		EventsPayload.attachSkipSetters(payload, pData)
		payload.SetColor = function(color) EventsPayload.applyColor(pData, color) end
		payload.SetTransparency = function(amount) EventsPayload.applyTransparency(pData, amount) end
		payload.Teleport = function(cf) EventsPayload.applyTeleport(pData, cf) end
		EventsPayload.attachAdvancedSetters(payload, pData)
		payload.SetSpeedMultiplier = function(scalar)
			if type(scalar) == "number" then pData.SpeedMultiplier = scalar end
		end
		-- New total LifeTime in seconds. Clamped to 0.001 to avoid div-by-zero in
		-- the real_i (currentTime - StartTime) / LifeTime computation.
		payload.SetLifetime = function(seconds)
			if type(seconds) == "number" then pData.LifeTime = math.max(0.001, seconds) end
		end
	end

	-- Active-particle cap: skip cfg.EmitTarget when at cap, but always run Module.
	local capHit = #particle.ActiveEmits + (particle._lingerVisualCount or 0) >= (particle.MAX_ACTIVE_PARTICLES or 1000)
	if capHit and cfg.EmitTarget and not Events._capSkipWarned then
		Events._capSkipWarned = true
		warn("[Part-Icles Events] active-particle cap reached; event EmitTargets are being skipped")
	end

	if cfg.EmitTarget and not capHit then
		Events.emitTargetInstance(particle, cfg.EmitTarget, cfg.EmitMode, payload, pData, chainCtx, depthLimit)
	end

	if cfg.Module then
		local fn = Events.compile(cfg.Module)
		if fn then
			task.spawn(function()
				local ok, err = xpcall(fn, debug.traceback, payload)
				if not ok then Events.reportScriptError(cfg.Module, err) end
			end)
		end
	end
end

-- OnHit per-frame hook

-- Min displacement for a raycast; filters ReapplyLink / Orientation jitter.
local HIT_MIN_DIST = 0.05

-- Per-frame OnHit raycast. _hitFired stays sticky on Stop / re-arms on clean miss.
-- Reverse Timescale suppresses OnHit but updates LastHitCheckPos so forward resume gets a fresh segment.
function Events.afterUpdate(particle, pData, isDead, currentTime)
	if not pData.Events or not pData.Events.OnHit then return end
	-- Rig types (Rocks, Lightning Seek) fire OnHit from their OWN sim and set
	-- _ownsOnHit (their PDataBuilders). Their Model pivots MOVE (live bbox center /
	-- per-roll WorldPivot), so the generic segment raycast + Collision actions here
	-- would snap-teleport the whole rig to the centroid hit and Kill it.
	if pData._ownsOnHit then return end
	if pData._lastEffectiveDt and pData._lastEffectiveDt < 0 then
		pData.LastHitCheckPos = Events.getWorldPosition(pData)
		pData.LastHitCheckTime = currentTime
		return
	end
	local newPos = Events.getWorldPosition(pData)
	if not newPos then return end
	if not pData.LastHitCheckPos then
		pData.LastHitCheckPos = newPos
		pData.LastHitCheckTime = currentTime
		return
	end

	-- HitCheckInterval throttle; LastHitCheckPos pins so segment grows during skip window.
	local interval = pData.Events.OnHit.HitCheckInterval or 0
	if interval > 0 then
		local lastT = pData.LastHitCheckTime or 0
		if currentTime - lastT < interval then return end
	end

	local prevPos = pData.LastHitCheckPos
	local prevTime = pData.LastHitCheckTime or currentTime
	local segmentDT = currentTime - prevTime
	if segmentDT <= 0 then segmentDT = 1/60 end
	local dir = newPos - prevPos
	if dir.Magnitude > HIT_MIN_DIST then
		local hit = workspace:Raycast(prevPos, dir, pData.HitParams)
		if hit then
			if not pData._hitFired then
				local payload = Events.makePayload(particle, pData, "OnHit", nil)
				payload.HitInstance = hit.Instance
				payload.Other = hit.Instance
				payload.HitPosition = hit.Position
				payload.HitNormal = hit.Normal
				Events.fire(particle, pData, "OnHit", pData.EventChainCtx, payload)

				-- "snap" → helper updated LastHitCheckPos, caller returns. "off" → caller continues.
				if EventsCollision.handle(particle, pData, hit, dir, segmentDT) == "snap" then return end
			end
		else
			-- Clean miss → particle has cleared the previous surface. Re-arm so the next
			-- surface contact can fire OnHit again (Off-mode per-collision behavior).
			-- Stop mode keeps `_hitFired` sticky via `_collisionStopped` so a link-moved
			-- frozen particle doesn't re-fire after being explicitly halted.
			if not pData._collisionStopped then
				pData._hitFired = false
			end
		end
		pData.LastHitCheckPos = newPos
		pData.LastHitCheckTime = currentTime
	end
end

return Events
