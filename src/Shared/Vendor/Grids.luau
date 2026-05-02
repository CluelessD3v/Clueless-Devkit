--!strict
export type Grid = {[number]: {[number]: Vector3}}

local Grids = {}

-- =================
-- GRID TRANSFORM FUNCTIONS
-- =================

local function isMatrix(t: {any}): boolean
	return type(t) == "table" and type(t[1]) == "table"
end

local function sampleFlat(points: {Vector3}, range: NumberRange?, seed: number?): {Vector3}
	local size = #points
	if size == 0 then return {} end
	local rng = Random.new(seed or os.clock())
	local sampleSize = range and rng:NextInteger(range.Min, range.Max) or size
	if sampleSize > size then sampleSize = size end  --\\ Quick return if max == #points
	
	--\\ We want to keep the original table intact
	--\\ So shuffle a clone instead
	local shuffledPoints = table.clone(points) 
	rng:Shuffle(shuffledPoints)

	local out = table.move(shuffledPoints, 1, sampleSize, 1, {})
	return out
end

local function sampleMatrix(grid: {{Vector3}}, range: NumberRange?, seed: number?): {Vector3}
	local rows = #grid; if rows == 0 then return {} end
	local cols = #grid[1]; if cols == 0 then return {} end
	local area = rows * cols

	local rng = Random.new(seed or os.clock())
	local sampleSize = range and rng:NextInteger(range.Min, range.Max) or area
	if sampleSize > area then sampleSize = area end
	if sampleSize <= 0 then return {} end

	--\\ copy over the rows and shuffle them. However we must do it manually
	--\\ because table.clone is shallow -_-
	local shuffledRows = {}
	for k = 1, area do shuffledRows[k] = k end
	rng:Shuffle(shuffledRows)

	-- take first sampleSize indices
	local out = table.move(shuffledRows, 1, sampleSize, 1, {}) 

	-- map indices -> values (row-major)
	for i = 1, sampleSize do
		local row = out[i] 
		--\\ Ignore type error, the old type solver can't refine matrix indexing   
		--\\ It thinks the row index is a vector when it's a number
		local x = ((row - 1) // cols) + 1
		local z = ((row - 1) %  cols) + 1
		out[i] = grid[x][z] 
	end

	return out :: {Vector3}
end

-- polymorphic: flat array OR 2-D matrix
function Grids.sample(container: {Vector3} | { {Vector3} }, range: NumberRange?, seed: number?): {Vector3}
	if isMatrix(container) then
		return sampleMatrix(container :: { {Vector3} }, range, seed)
	else
		return sampleFlat(container :: {Vector3}, range, seed)
	end
end


function Grids.flatten(matrix: { {Vector3} }): {Vector3}
	local out = {}
	for i = 1, #matrix do
		local row = matrix[i]
		for j = 1, #row do
			out[#out + 1] = row[j]
		end
	end
	return out
end

--[[
	radialStepFromRingCount
	========================
	Calculates the distance between each concentric ring (Δr) in a polar grid.
	
	If there's a donut hole (innerRadius > 0), it spreads the rings evenly between the
	inner and outer edges (inclusive). You’ll always get a ring touching both sides.
	
	If there’s no hole (innerRadius == 0), it skips the center and places the first ring
	after it, reaching out to the outer edge (exclusive).
	
	Example:
		radialStepFromRingCount(5, 100)           --> 20 studs per ring (center to edge)
		radialStepFromRingCount(5, 100, 20)       --> 20 studs per ring (between 20 and 100)
	
	Note:
		Passing too few rings auto-clamps to a safe minimum and issues a warning.
]]
function Grids.radialStepFromRingCount(ringCount: number, outerRadius: number, innerRadius: number?): number
	local outer = math.max(0, math.abs(outerRadius))
	local inner = math.max(0, innerRadius or 0)
	local width = math.max(0, outer - inner)
	if width == 0 then return 0 end

	local step
	if inner > 0 then
		-- inclusive: need at least 2 rings to touch both edges
		local n = math.max(2, math.floor(ringCount))
		if ringCount < 2 then
			warn(`radialStepFromRingCount: inclusive band needs >=2 rings (got {ringCount}), clamped to 2`)
		end
		step = width / (n - 1)
	else
		-- exclusive at center: >=1 ring
		local n = math.max(1, math.floor(ringCount))
		if ringCount < 1 then
			warn(`radialStepFromRingCount: exclusive band needs >=1 ring (got {ringCount}), clamped to 1`)
		end
		step = width / n
	end

	return step
end


-- =================
-- GRID CONSTRUCTORS
-- =================

--[[
	Grids.square
	============
	Builds sample points on a square/rectangular grid in the XZ plane around a center.

	What it does:
	- Lays out a grid across `area` (X by Z), centered at `at`.
	- Spacing between points is `cellSize` (studs). Smaller cellSize = more points.
	- Adds a small random wiggle (jitter) so it doesn’t look perfectly uniform.

	Key knobs:
	- at: center CFrame; its Right/Look define the grid plane.
	- area: Vector3 where X and Z are the full width/depth of the grid.
	- cellSize: spacing between grid points; nil defaults to 4.
	  • Like ring count logic: tighter spacing = more rows/cols.
	  • If cellSize ≥ area.X or area.Z, you’ll only get the edge points on that axis (both ends).
	- jitterAlpha: 0..1 randomness per cell (0 = neat, 1 = scruffy). Defaults to 0.
	- seed: Random seed for stable, repeatable jitter.

	Returns:
	- A 2D array (columns of rows): grid[col][row] = Vector3 point.

	Notes & edge cases:
	- Includes both edges along each axis (fenceposts): count ≈ floor(area.X / cellSize) + 1 by floor(area.Z / cellSize) + 1.
	- If area.X ≤ 0 or area.Z ≤ 0, a warning is issued.
	- Current origin is the area’s center; points iterate from top-left to bottom-right in local space.
	  (If you need a different anchor, expose an anchor option.)
]]
function Grids.square(at: CFrame, area: Vector3, cellSize: number?, jitterAlpha: number?, seed: number?): Grid
	local cellSize = if cellSize then math.abs(cellSize) else 4
	local jitterAlpha =  if jitterAlpha then math.clamp(jitterAlpha, 0, 1) else 0
	local seed = seed or 0
	local origin = at
	local RNG = Random.new(seed)
	
	if area.X <= 0 or area.Z <= 0 then
		warn("Non-positive area; size.X/Z must be > 0; got", area)
	end

	--\\ Preallocate exact capacity. 
	--\\ Loops include both endpoints, so add 1 per axis.
	local nx = math.floor(area.X / cellSize) + 1
	local nz = math.floor(area.Z / cellSize) + 1
	local grid = table.create(nx)

	--\\ TODO[Clueless][D14/M10/Y25]: This assumes the grid will always want to be started relative to the top left of the given area, which is not at all always the case might want to pass an anchor point value

	--\\ create the grid from the top left of the given area, this
	--\\ assumes the given `at` cframe is the center of the area.
	local halfX, halfZ = math.abs(area.X * 0.5), math.abs(area.Z * 0.5)
	for x = -halfX, halfX, cellSize do
		local col = table.create(nz)
		table.insert(grid, col)
		for z = -halfZ, halfZ, cellSize do
			--\\ jitter
			local jx = RNG:NextNumber(-0.5, 0.5) * cellSize * jitterAlpha
			local jz = RNG:NextNumber(-0.5, 0.5) * cellSize * jitterAlpha

			local px = x + jx
			local pz = z + jz
			local point = (origin * CFrame.new(px, 0, pz)).Position
			table.insert(col, point)
		end
	end

	return grid :: Grid
end




--[[
	Grids.polar 
	===========
	Builds sample points around a center in concentric rings.

	What it does:
	- Places rings from inner edge (donutHoleRadius) out to outer edge (radius).
	- Spreads points around each ring so the gap along the arc is about radialStep.
	- Adds small random wiggle (jitter) to each sector wedge point to avoid a perfect grid.

	Key knobs:
	- at: center CFrame; Right and Look set the plane.
	- outerRadius: outer edge of the band.
	- radialStep: spacing between rings; nil or >= radius = one ring.
	- innerRadius: inner gap; 0 means start at the center.
	- jitterAlpha: 0 to 1 amount of randomness; 0 is neat, 1 is scruffy.
	- seed: Random seed for stable results.
	- span: arc size in degrees; 360 makes a full circle.
	- rotation: centers the arc, in degrees, relative to at.LookVector.

	Returns:
	- Array of Vector3 positions on those rings.

	Edge cases:
	- radius <= 0, inner >= outer, or span <= 0 returns an empty list.

	Note: Think of the inner and outer radius as a donut. the Inner radius is the hole size, and the outer radius is the donut thickness
]]
function Grids.polar(
	at: CFrame,
	outerRadius: number,
	innerRadius: number?,
	ringLayers: number?,
	jitterAlpha: number?,
	span: number?,
	rotation: number?,
	seed: number?
): {Vector3}
	-- defaults
	local outerRadius = math.abs(outerRadius)
	local ringLayers = math.max(1, ringLayers or 1) 
	local innerRadius = math.max(innerRadius or 0, 0)
	local rng = Random.new(seed or 0)
	local jitterAlpha = math.clamp(jitterAlpha or 0.5, 0, 1)
	local span = span or 360
	local rotation = rotation or 0
	local radialStep = Grids.radialStepFromRingCount(ringLayers, outerRadius, innerRadius)
	-- quick outs
	if outerRadius <= 0 then
		return {}
	end
	if innerRadius >= outerRadius then
		-- fully holed out
		return {}
	end
	if span <= 0 then
		return {}
	end

	-- radians and angle gate
	local thetaRange = math.rad(math.min(span, 360))
	local thetaStart = math.rad(rotation) - 0.5 * thetaRange

	-- frame vectors (no manual decomposition)
	local origin = at.Position
	local right = at.RightVector
	local look = at.LookVector

	-- rough capacity estimate for prealloc
	local ringCount = math.floor((outerRadius - innerRadius) / radialStep) + 1
	local avgCirc = math.pi * (innerRadius + outerRadius)
	local avgSectors = math.max(1, math.floor((thetaRange * avgCirc / (2 * math.pi)) / radialStep + 0.5))
	local points = table.create(math.max(1, ringCount * avgSectors)) :: {Vector3}
	-- build rings
	for r = innerRadius, outerRadius, radialStep do
		-- choose sector count so arc length per point ≈ step
		local sectors = math.max(1, math.floor((thetaRange * r) / radialStep + 0.5))
		local sectorAngle = thetaRange / sectors
		for i = 0, sectors - 1 do
			-- jitter angle within the sector
			local thetaJ = (rng:NextNumber(-0.5, 0.5) * sectorAngle) * 1.2 * jitterAlpha -- ~±60% sector width
			local theta = thetaStart + i * sectorAngle + thetaJ

			-- jitter radius up to ~±half a ring step
			local rJ = (rng:NextNumber(-0.5, 0.5) * radialStep) * jitterAlpha
			local rj = math.clamp(r + rJ, innerRadius, outerRadius)

			-- world-space point
			local dir = right * math.cos(theta) + look * math.sin(theta)
			points[#points + 1] = origin + dir * rj
		end
	end

	return points
end

--[[
	getRandomPointAround
	====================

	Description:
		Builds a single random point around a center on the XZ plane inside a
		donut shaped band. The point is chosen with a roughly uniform density
		over the area, not clumped near the inner radius.

	Params:
		at           - world.space center of the sampling band.
		innerRadius  - Inner gap radius. Zero means from the center outward.
		OuterRadius  - Outer radius of the band. Must be greater than innerRadius.
		span         - Arc size in degrees. 360 samples anywhere around `at`.
		center       - Central angle of the arc in degrees, where 0 aims along +Z.

	Returns:
		Vector3 position around `at` within [innerRadius, OuterRadius] and
		within the angular slice defined by span and center. Returns `at` if
		the radii or span are invalid.


	Footnotes:
	====================
	- Uses squared interpolation for the radius so distribution is
	  approximately uniform over the area of the ring.
	- If OuterRadius <= 0, innerRadius >= OuterRadius, or span <= 0,
	  the function returns `at` without sampling.
]]
function Grids.getRandomPointAround(
	at: CFrame,
	OuterRadius: number,
	innerRadius: number,
	span: number?,
	center: number?
): Vector3
	-- defaults and guards
	local outerRadius = math.abs(OuterRadius or 0)
	local inner = math.max(innerRadius or 0, 0)
	local spanDeg = span or 360
	local centerDeg = center or 0

	local origin = at.Position
	if outerRadius <= 0 then
		return origin
	end
	if inner >= outerRadius then
		return origin
	end
	if spanDeg <= 0 then
		return origin
	end

	-- angle range in radians (relative to at.LookVector)
	local thetaRange = math.rad(math.min(spanDeg, 360))
	local thetaCenter = math.rad(centerDeg)
	local thetaMin = thetaCenter - 0.5 * thetaRange

	-- random angle within arc
	local uAngle = math.random()
	local theta = thetaMin + uAngle * thetaRange

	-- uniform area radius sampling
	local inner2 = inner * inner
	local outer2 = outerRadius * outerRadius
	local uRadius = math.random()
	local r = math.sqrt(inner2 + (outer2 - inner2) * uRadius)

	-- oriented offset in the at frame (Right + Look plane)
	local right = at.RightVector
	local look = at.LookVector
	local dir = right * math.cos(theta) + look * math.sin(theta)

	return origin + dir * r
end



return Grids
