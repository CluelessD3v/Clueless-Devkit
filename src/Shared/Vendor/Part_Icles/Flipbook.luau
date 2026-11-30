-- Flipbook  -  texture cycling for Part meshes, Beams, and ImageLabels.
-- Reads numbered Decal/Texture children from a Flipbooks folder, sorted by name.

local ContentProvider = game:GetService("ContentProvider")
local RangeMod = require(script.Parent.Range)
local MeshFlipbook = {}

-- Read + sort once at emit time, cache in data.CachedMeshTextures. Stray non-Decal/Texture children skipped.
function MeshFlipbook.GetSortedTextures(flipbookFolder: Folder): {string}
	local decalObjects = {}
	for _, child in pairs(flipbookFolder:GetChildren()) do
		if child:IsA("Decal") or child:IsA("Texture") then
			table.insert(decalObjects, child)
		end
	end
	if #decalObjects == 0 then return {} end

	table.sort(decalObjects, function(a, b)
		return (tonumber(a.Name) or 0) < (tonumber(b.Name) or 0)
	end)

	local textures = {}
	for _, obj in ipairs(decalObjects) do
		table.insert(textures, obj.Texture)
	end

	-- Preload textures so frame swaps are instant.
	if #textures > 0 then
		task.spawn(function()
			ContentProvider:PreloadAsync(textures)
		end)
	end

	return textures
end

-- Same as GetSortedTextures but Decal-only (Beam flipbook folders).
function MeshFlipbook.GetSortedBeamTextures(flipbookFolder: Folder): {string}
	local decalObjects = {}
	for _, child in pairs(flipbookFolder:GetChildren()) do
		if child:IsA("Decal") then
			table.insert(decalObjects, child)
		end
	end
	if #decalObjects == 0 then return {} end

	table.sort(decalObjects, function(a, b)
		return (tonumber(a.Name) or 0) < (tonumber(b.Name) or 0)
	end)

	local textures = {}
	for _, obj in ipairs(decalObjects) do
		table.insert(textures, obj.Texture)
	end

	if #textures > 0 then
		task.spawn(function()
			ContentProvider:PreloadAsync(textures)
		end)
	end

	return textures
end

-- One-time warn for SurfaceAppearance.ColorMap write fails (PluginSecurity in runtime).
local _surfaceColorMapWarned = false
local function _writeFrame(target, prop, value)
	local ok, err = pcall(function() target[prop] = value end)
	if not ok and prop == "ColorMap" and not _surfaceColorMapWarned then
		_surfaceColorMapWarned = true
		warn(("[Part-Icles] SurfaceAppearance flipbook ColorMap write failed (%s). " ..
			"ColorMap is PluginSecurity  -  SurfaceAppearance flipbooks only animate in plugin context. " ..
			"For runtime games, use Decal / Texture flipbooks instead."):format(tostring(err)))
	end
end

-- SurfaceAppearance writes to ColorMap; MeshPart writes to TextureID;
-- Decal/Texture/Beam write to Texture.
local function _texProp(target)
	if target and target:IsA("SurfaceAppearance") then return "ColorMap" end
	if target and target:IsA("MeshPart") then return "TextureID" end
	return "Texture"
end

-- Loop: cycle textures for lifetime. Frame index = pData._effectiveElapsed so Timescale,
-- FreezeTime, Pause, signed-reverse all affect playback. Wall-clock cap is the safety
-- exit; primary teardown is Heartbeat destroying the visual.
local function _loop(pData, particle, decals, target, lifetime)
	if #decals == 0 then return end

	local framerate = RangeMod.RandomValueFromRange(particle.FlipbookFramerate)
	-- Clamp to 0.1 so framerate=0 doesn't produce 1/0 = inf.
	if not framerate or framerate < 0.1 then framerate = 0.1 end
	local frameDelay = 1 / framerate
	local n = #decals
	local rev = particle.FlipbookReverse
	local startOffset = particle.FlipbookStartRandom and math.random(0, n - 1) or 0
	local startTime = os.clock()
	local prop = _texProp(target)

	task.spawn(function()
		local lastFrame = -1
		while os.clock() - startTime < lifetime * 4 do
			if not target or not target.Parent then return end
			if pData and (not pData.VisualPart or not pData.VisualPart.Parent) then return end
			local elapsed = (pData and pData._effectiveElapsed) or (os.clock() - startTime)
			local frameIndex = (math.floor(elapsed / frameDelay) + startOffset) % n + 1
			if rev then frameIndex = n - frameIndex + 1 end
			if frameIndex ~= lastFrame then
				_writeFrame(target, prop, decals[frameIndex])
				lastFrame = frameIndex
			end
			task.wait()
		end
	end)
end

-- OneShot: play textures once over lifetime, guarantee final frame shown before death.
-- Uses pData._effectiveElapsed for frame mapping (Timescale-aware, FreezeTime-aware).
local function _oneShot(pData, particle, decals, target, lifetime)
	if #decals == 0 then return end

	local n = #decals
	local rev = particle.FlipbookReverse
	local startOffset = particle.FlipbookStartRandom and math.random(0, n - 1) or 0
	local startTime = os.clock()
	local prop = _texProp(target)

	task.spawn(function()
		local lastFrame = -1
		while os.clock() - startTime < lifetime * 4 do
			if not target or not target.Parent then return end
			if pData and (not pData.VisualPart or not pData.VisualPart.Parent) then break end
			local elapsed = (pData and pData._effectiveElapsed) or (os.clock() - startTime)
			local frameIndex = math.min(math.floor(elapsed / lifetime * n) + 1, n)
			frameIndex = (frameIndex - 1 + startOffset) % n + 1
			if rev then frameIndex = n - frameIndex + 1 end
			if frameIndex ~= lastFrame then
				_writeFrame(target, prop, decals[frameIndex])
				lastFrame = frameIndex
			end
			task.wait()
		end
		if target and target.Parent then
			local finalFrame = (n - 1 + startOffset) % n + 1
			if rev then finalFrame = n - finalFrame + 1 end
			_writeFrame(target, prop, decals[finalFrame])
		end
	end)
end

-- Target is Decal (Texture) or SurfaceAppearance (ColorMap); _texProp picks the slot.
-- pData is required for Timescale/FreezeTime/Pause/reverse-Timescale-aware frame indexing;
-- nil pData falls back to wall-clock elapsed for backwards compat.
function MeshFlipbook.Flip(pData, particle, decals: {string}, target, lifetime)
	if not particle or not particle.FlipbookMode then return end

	if particle.FlipbookMode == Enum.ParticleFlipbookMode.Loop then
		_loop(pData, particle, decals, target, lifetime)
	elseif particle.FlipbookMode == Enum.ParticleFlipbookMode.OneShot then
		_oneShot(pData, particle, decals, target, lifetime)
	end
end

function MeshFlipbook.FlipBeam(pData, flipbookParticle, decals: {string}, beam, lifetime)
	if not flipbookParticle or not decals or not flipbookParticle.FlipbookMode then return end

	local mode = flipbookParticle.FlipbookMode
	if mode == Enum.ParticleFlipbookMode.Loop then
		_loop(pData, flipbookParticle, decals, beam, lifetime)
	elseif mode == Enum.ParticleFlipbookMode.OneShot then
		_oneShot(pData, flipbookParticle, decals, beam, lifetime)
	end
end

return MeshFlipbook
