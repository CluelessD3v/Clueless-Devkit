--[[
	Lightning/Rig  -  bolt Model + rig-buffer construction and pool acquire.
	Split from Lightning/init (500-line cap). Owns the weak-keyed Rigs map so
	buffers survive pool release/acquire cycles and gc with the model.
]]

local Pool = require(script.Parent.Parent.Pool)
local BoltGen = require(script.Parent.BoltGen)

local MAX_BOLT_PARTS = 64
local FAR_CFRAME = CFrame.new(1e9, 1e9, 1e9)

local Rig = {}

Rig.MAX_BOLT_PARTS = MAX_BOLT_PARTS

-- Weak-keyed by bolt Model.
Rig.Rigs = setmetatable({}, { __mode = "k" })

-- One segment part cloned from the RT. copyBare strips Transformed children (nested
-- source Part-Icles fire once per BOLT via NestedEmit.walk, never per segment).
-- Returns the first Decal/Texture child too: Transform hides RT decals (Transparency=1),
-- so writeVisuals must drive them alongside the part.
local function buildSegment(rt)
	local seg = Pool.copyBare(rt)
	seg.Anchored = true
	seg.CanCollide = false
	seg.CanQuery = false
	seg.CanTouch = false
	seg.Massless = true
	seg.Locked = true
	seg.Archivable = false
	seg.Transparency = 0
	local decal = seg:FindFirstChildWhichIsA("Decal") or seg:FindFirstChildWhichIsA("Texture")
	return seg, decal
end

-- Rig layout sizes for the range MAXIMUMS; each bolt rolls its own values within
-- them and parks unused slots at FAR_CFRAME.
function Rig.layoutFor(data)
	return BoltGen.layout(data.SegmentCount.Max, data.ForkDepth.Max, data.ForkChance.Max, MAX_BOLT_PARTS)
end

-- Fresh bolt Model + rig with every buffer pre-sized. Called on pool miss or when
-- the defensive rig check fails on a pool hit.
function Rig.buildRig(data)
	local partCount, mainSegs, forkSegs, forkSlots = Rig.layoutFor(data)
	local model = Instance.new("Model")
	model.Name = "LightningBolt"
	model.Archivable = false
	-- Consumed by EmitPointLight: nested lights fan out per segment on bolt Models.
	model:SetAttribute("_lightningBolt", true)
	local rig = {
		partCount = partCount, mainSegs = mainSegs,
		forkSegs = forkSegs, forkSlots = forkSlots,
		parts = table.create(partCount),
		rollCFs = table.create(partCount),
		writeCFs = table.create(partCount),
		segLen = table.create(partCount),
		revealDist = table.create(partCount),
		revealOrder = table.create(partCount),
		widthScale = table.create(partCount),
		decals = table.create(partCount),
		slotDepth = table.create(math.max(forkSlots, 1)),
		ptBuf = table.create(mainSegs + 1),
		basePtBuf = table.create(mainSegs + 1),
		forkPtBuf = table.create(forkSegs + 1),
		forkAnchorPos = {}, forkAnchorDir = {}, forkAnchorReveal = {},
		forkAnchorSlot = {}, forkAnchorPtIdx = {},
		-- Per-slot fork retention for scroll-mode re-anchoring (BoltGen.applyScrollForks).
		forkOriginIdx = {}, forkParentSlot = {}, forkParentPtIdx = {},
		forkLen = {}, forkU = {}, forkV = {}, forkSeedU = {}, forkSeedV = {},
		forkLocalPts = {}, forkWorldPts = {},
		-- Skip-write caches (BoltGen.diffLive / planSizes).
		prevLive = table.create(partCount),
		lastWrittenLen = table.create(partCount),
		sizeWriteIdx = table.create(partCount),
		newlyLiveIdx = table.create(partCount),
		-- Per-part spatial Gradient sample, recomputed each roll (arc positions move).
		gradColor = table.create(partCount),
	}
	for slot = 1, forkSlots do
		rig.forkLocalPts[slot] = table.create(forkSegs + 1)
		rig.forkWorldPts[slot] = table.create(forkSegs + 1)
		rig.forkOriginIdx[slot] = 0
		rig.forkParentSlot[slot] = 0
	end
	-- Slot depth is fixed at build: first half depth 1, remainder depth 2. Width per
	-- part is a build-time constant (main = 1, forks scale by ForkLengthScale^depth).
	local depth1Slots = forkSlots > 0 and math.max(1, math.ceil(forkSlots / 2)) or 0
	for slot = 1, forkSlots do
		rig.slotDepth[slot] = slot <= depth1Slots and 1 or 2
	end
	-- Fork WIDTH decouples from ForkLengthScale with a floor: at small length scales
	-- length-coupled widths shrink forks to invisible hairlines (0.4² x 0.15-stud
	-- thickness = 0.024 studs).
	local lenScale = math.max(0.45, data.ForkLengthScale and data.ForkLengthScale.Max or 0.4)
	for i = 1, partCount do
		local seg, decal = buildSegment(data.RenderTemplate)
		seg.Name = "Seg" .. i
		seg.CFrame = FAR_CFRAME
		seg.Parent = model
		rig.parts[i] = seg
		rig.decals[i] = decal
		rig.rollCFs[i] = FAR_CFRAME
		rig.writeCFs[i] = FAR_CFRAME
		rig.segLen[i] = 0.05
		rig.revealDist[i] = math.huge
		rig.revealOrder[i] = i
		rig.prevLive[i] = false
		-- Sentinel: first planSizes write is unconditional per part.
		rig.lastWrittenLen[i] = -1
		if i <= mainSegs then
			rig.widthScale[i] = 1
		else
			local slot = math.floor((i - mainSegs - 1) / forkSegs) + 1
			rig.widthScale[i] = lenScale ^ (rig.slotDepth[slot] or 1)
		end
	end
	Rig.Rigs[model] = rig
	return model, rig
end

-- Pool acquire with defensive rig re-check: a foreign / externally-mutilated model
-- or a layout change that slipped past the _PoolGen flush rebuilds fresh.
function Rig.acquireBolt(data)
	local expected = Rig.layoutFor(data)
	if data.Pool ~= false then
		local model = Pool.acquire(data.RenderTemplate, "Lightning")
		if model then
			local rig = Rig.Rigs[model]
			if rig and rig.partCount == expected and rig.parts[1] and rig.parts[1].Parent == model then
				model:SetAttribute("_PartIcleEmit", true)
				return model, rig
			end
			pcall(function() model:Destroy() end)
		end
	end
	local model, rig = Rig.buildRig(data)
	model:SetAttribute("_PartIcleEmit", true)
	return model, rig
end

return Rig
