--[[
	NestedEmit - source-walk dispatcher for nested transformed Part-Icles.

	Walks SOURCE RenderTemplate (never clones nested-source subtrees). Each
	transformed leaf fires via particle:EnableEmit with link=clonedRoot, which
	EmitPart's link branch consumes for both initial spawn pose and per-frame
	tracking. parentAlive cancels nested closures on parent pData reclaim.
]]

local Pool = require(script.Parent.Pool)

local NestedEmit = {}

-- Walk source RT, fire each Transformed leaf. onNode(srcNode) optional pre-emit
-- hook (EmitModel uses for _parentScaleMap registration). _parentCloneMap forwards
-- Pool's source-to-clone map so nested Trail/Beam can rebind Attachment0/1.
function NestedEmit.walk(particle, sourceRT, clonedRoot, parentAlive, emitCtx, onNode)
	local parentCloneMap = Pool._cloneMaps and Pool._cloneMaps[clonedRoot]
	local function visit(node)
		if node:GetAttribute("Transformed") then
			if onNode then onNode(node) end
			local descCtx = {}
			if emitCtx then
				descCtx.ChainCtx  = emitCtx.ChainCtx
				descCtx.EmitIndex = emitCtx.EmitIndex
				descCtx.EmitCount = emitCtx.EmitCount
				-- Forward the ghost play token so nested particles belong to the same play
				-- (PlayHandle:Disable / SetTimescale / GetParticles reach them too).
				descCtx._playToken = emitCtx._playToken
			end
			descCtx._parentAlive = parentAlive
			descCtx._parentCloneMap = parentCloneMap
			particle:EnableEmit(node, clonedRoot, descCtx)
			return
		end
		for _, child in node:GetChildren() do visit(child) end
	end
	visit(sourceRT)
end

-- Like walk, but FORWARDS an inherited parent-scale chain node to every transformed child,
-- so a nested Part/Attachment propagates its Model ancestor's scale to deeper particles
-- (Parts add no factor — they pass the SAME node down; Models build their own chained node
-- instead, see EmitModel). Tracks stamped source keys on pData._scaleMapKeys for cleanup.
-- Plain walk when inheritedScale is nil (top-level emitter, nothing to forward).
function NestedEmit.walkWithScale(particle, sourceRT, clonedRoot, parentAlive, emitCtx, inheritedScale, pData)
	if not inheritedScale then
		NestedEmit.walk(particle, sourceRT, clonedRoot, parentAlive, emitCtx)
		return
	end
	particle._parentScaleMap = particle._parentScaleMap or {}
	local keys = {}
	NestedEmit.walk(particle, sourceRT, clonedRoot, parentAlive, emitCtx, function(node)
		particle._parentScaleMap[node] = inheritedScale
		keys[#keys + 1] = node
	end)
	pData._scaleMapKeys = keys
end

return NestedEmit
