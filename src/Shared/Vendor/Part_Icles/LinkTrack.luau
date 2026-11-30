--[[
	LinkTrack Mixin  -  per-frame link transform reapply for Part / Model / Attachment.
	Runs every Heartbeat (outside the step gate) so linked particles track their link every frame.
	`pData._localWorldCF` is the link-relative composed CFrame stashed by UpdatePart/Model/Attachment.
	Attachment composes in actualParent-local space, mirroring getAttachmentLinkCF in Update.luau.
]]

local Constants = require(script.Parent.PartConstants)

return function(Particle)

-- Per-frame link-CFrame writer. Composes `pData._localWorldCF` against the live link
-- target and writes the result to `pData.VisualPart` so linked particles track their
-- link every Heartbeat. No-op when pData.Link is nil or destroyed.
function Particle:ReapplyLink(pData)
	local link = pData.Link
	if not link then return end
	-- Detect mid-flight link destruction: drop pData.Link so the next frame
	-- falls back to free-flying physics instead of freezing on the link's
	-- last CFrame (and avoiding a Model:GetPivot throw on a destroyed model
	-- with no PrimaryPart).
	if not link.Parent then
		pData.Link = nil
		return
	end
	local lcf = pData._localWorldCF
	if not lcf then return end
	if not pData.VisualPart or not pData.VisualPart.Parent then return end
	local t = pData.Type
	if t ~= "Part" and t ~= "Model" and t ~= "Attachment" then return end

	if t == "Attachment" then
		local visualParent = pData.VisualPart.Parent
		if not visualParent then return end
		-- RigidLocal: per-frame parent CFrame stays frozen at the emit-time snapshot
		-- (world space). Live link motion is intentionally ignored.
		local linkWorldCF = (pData.LinkMode == "RigidLocal")
			and (pData._rigidLocalParentCF or CFrame.new())
			or Constants.resolveLinkCFrame(link)
		local convCF = visualParent:IsA("BasePart") and visualParent.CFrame or CFrame.new()
		local linkLocalCF = convCF:ToObjectSpace(linkWorldCF)
		local parentCF_now
		if pData.LinkMode == "Follow" or pData.LinkMode == "Pivot" then
			parentCF_now = CFrame.new(linkLocalCF.Position)
		else
			parentCF_now = linkLocalCF
		end
		pData.VisualPart.CFrame = parentCF_now * lcf
		return
	end

	-- RigidLocal: read the at-emit snapshot, not the live link. lcf composes against
	-- the frozen frame so the particle behaves like Weld-then-released.
	local linkCF = (pData.LinkMode == "RigidLocal")
		and (pData._rigidLocalParentCF or CFrame.new())
		or Constants.resolveLinkCFrame(link)
	local linkPos = linkCF.Position

	local lm = pData.LinkMode
	local newCF
	if lm == "WeldWithoutRotation" then
		-- Offset rotates with link, mesh rotation stays independent.
		local worldOffset = linkCF:VectorToWorldSpace(lcf.Position)
		local rotOnly = lcf - lcf.Position
		newCF = CFrame.new(linkPos + worldOffset) * rotOnly
	elseif lm == "Follow" or lm == "Pivot" then
		newCF = CFrame.new(linkPos) * lcf
	else -- Weld
		newCF = linkCF * lcf
	end

	if t == "Model" then
		pData.VisualPart:PivotTo(newCF)
	else
		pData.VisualPart.CFrame = newCF
	end
end

end
