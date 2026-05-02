--!strict
local RunService = game:GetService("RunService")

--[[
	LineUtil
	=======
	
	A catch all module to hold line and bezier related functions
]]


local LineUtil = {}

--[[
	cubic
	=====
	**Description**
	Evaluates a cubic Bezier curve at parameter `t`, returning a world-space point.

	**Params**
	- [p0] [Vector3] -- start point
	- [p1] [Vector3] -- first control point
	- [p2] [Vector3] -- second control point
	- [p3] [Vector3] -- end point
	- [t] [number] -- curve parameter in range [0, 1]

	**Returns**
	- [position] [Vector3] -- evaluated position on the curve at `t`
]]
function LineUtil.cubicBezier(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local u = 1 - t
	local tt = t * t
	local uu = u * u
	local uuu = uu * u
	local ttt = tt * t

	return (p0 * uuu)
		+ (p1 * (3 * uu * t))
		+ (p2 * (3 * u * tt))
		+ (p3 * ttt)
end

--[[
	lookAhead
	=========
	**Description**
	Returns the tangent (first derivative) of a cubic Bezier curve at parameter `t`.

	This is typically used to orient an object to face along the curve by using
	the returned vector as a forward direction.

	**Params**
	- [p0] [Vector3] -- start point
	- [p1] [Vector3] -- first control point
	- [p2] [Vector3] -- second control point
	- [p3] [Vector3] -- end point
	- [t] [number] -- curve parameter in range [0, 1]

	**Returns**
	- [tangent] [Vector3] -- tangent direction at `t` (not normalized)
]]
function LineUtil.BezierTangentAt(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local u = 1 - t
	return (p1 - p0) * (3 * u * u)
		+ (p2 - p1) * (6 * u * t)
		+ (p3 - p2) * (3 * t * t)
end

--[[
	movePVInstanceAlongBezier
	=========================
	**Description**
	Moves a PVInstance (Part or Model) along a cubic Bezier curve over `duration` seconds.

	This implementation is non-physics based: it anchors the moved part for the duration
	of the motion and updates its transform every Heartbeat.

	**Behavior**
	- If `pvInstance` is a Model, it requires a PrimaryPart
	- Anchors the moved part while animating to avoid fighting physics
	- Orients to face along the curve using the Bezier tangent
	- Restores the original Anchored state when complete
	- Returns a cleanup function that can be used to stop early and restore state

	**Params**
	- [pvInstance] [Part | Model] -- instance to move (Models must have PrimaryPart)
	- [p0] [Vector3] -- start point
	- [p1] [Vector3] -- first control point
	- [p2] [Vector3] -- second control point
	- [p3] [Vector3] -- end point
	- [duration] [number] -- travel time in seconds

	**Returns**
	- [cleanup] [() -> ()] -- stops movement early and restores original Anchored state
	
	**Example**
	```lua
		local model = workspace.YourModel
		local startPos = model:GetPivot().Position
		local endPos = startPos + Vector3.new(0, 0, 80)
		local bow = Vector3.new(0, 20, 0) -- curves upward
		local c1, c2 = controlsFromStartEnd(startPos, endPos, bow, 0.25)
		moveModelAlongBezier(model, startPos, c1, c2, endPos, 2.0)
	```
]]
function LineUtil.movePVInstanceAlongBezier(
	pvInstance: Part | Model,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	duration: number,
	onCompleted:(() -> ())?
): () -> ()
	if pvInstance:IsA("Model") then
		assert(pvInstance.PrimaryPart, "Model needs a PrimaryPart")
	end
	local onCompleted = onCompleted or function() end
	
	local thread: thread? = nil
	local pvInstanceToMove = (if pvInstance:IsA("Model") then pvInstance.PrimaryPart else pvInstance) :: Part

	-- If the model is unanchored, CFraming it every frame will fight physics.
	-- For pure “move it along a path” visuals, anchoring during the move is the least cursed option.
	local wasAnchored = pvInstanceToMove.Anchored
	pvInstanceToMove.Anchored = true

	local elapsed = 0
	local conn: RBXScriptConnection? = nil

	conn = RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		local t = math.clamp(elapsed / math.max(duration, 1e-6), 0, 1)

		local pos = LineUtil.cubicBezier(p0, p1, p2, p3, t)
		local tan = LineUtil.BezierTangentAt(p0, p1, p2, p3, t)

		local forward = if tan.Magnitude > 1e-6 then tan.Unit else (p3 - p0).Unit
		local cf = CFrame.lookAt(pos, pos + forward)

		pvInstanceToMove:PivotTo(cf)

		if t >= 1 then
			if conn then
				conn:Disconnect()
			end
			thread = task.defer(function()
				onCompleted()
			end)
			pvInstanceToMove.Anchored = wasAnchored
		end
	end)

	return function()
		pvInstanceToMove.Anchored = wasAnchored
		if thread then
			task.cancel(thread)
		end
		if conn then
			conn:Disconnect()
		end
	end
end


--[[
	controlsFromStartEnd
	====================
	**Description**
	Generates cubic Bezier control points (`p1`, `p2`) when you only know the start
	(`p0`) and end (`p3`) positions.

	The control points are placed along the straight line from start to end using
	`handleFrac` as a distance scale, then both are shifted by `bowOffset` to
	introduce curvature.

	**Behavior**
	- If `p0` and `p3` are effectively the same point, returns `(p0, p3)`
	- `handleFrac` is multiplied by the start-to-end distance to determine handle length
	- `bowOffset` is applied equally to both control points, in whatever direction you provide

	**Params**
	- [p0] [Vector3] -- start point
	- [p3] [Vector3] -- end point
	- [bowOffset] [Vector3] -- world-space offset applied to both control points
	- [handleFrac] [number] -- fraction of the start-to-end distance used for handle length

	**Returns**
	- [p1] [Vector3] -- first control point
	- [p2] [Vector3] -- second control point
	
	**Example**
	```lua
		local model = workspace.YourModel
		local startPos = model:GetPivot().Position
		local endPos = startPos + Vector3.new(0, 0, 80)
		local bow = Vector3.new(0, 20, 0) -- curves upward
		local c1, c2 = controlsFromStartEnd(startPos, endPos, bow, 0.25)
		moveModelAlongBezier(model, startPos, c1, c2, endPos, 2.0)
	```
]]
function LineUtil.controlsFromStartEnd(p0: Vector3, p3: Vector3, bowOffset: Vector3, handleFrac: number): (Vector3, Vector3)
	local dir = (p3 - p0)
	local dist = dir.Magnitude
	if dist <= 1e-6 then
		return p0, p3
	end

	local unit = dir / dist
	local handle = dist * handleFrac -- e.g. 0.25

	local p1 = p0 + unit * handle + bowOffset
	local p2 = p3 - unit * handle + bowOffset
	return p1, p2
end

--[[
	makeZigZagPolyline
	================
	**Description**
	Builds a zig zag polyline from `startPos` to `endPos` by generating a list of
	points that alternate left and right in a chosen plane.

	This returns points you can follow as straight segments, or you can smooth
	each segment with Beziers if you want it less sharp.

	**Behavior**
	- Always includes `startPos` as the first point and `endPos` as the last point
	- Generates `segments - 1` interior points that alternate offset direction
	- Zig zag offsets are applied in the requested plane:
	  - "xz": sideways on the ground (ignores Y)
	  - "xy": up and down on a vertical plane (ignores Z)

	**Params**
	- [startPos] [Vector3] -- starting position
	- [endPos] [Vector3] -- ending position
	- [segments] [number] -- number of segments (must be >= 1)
	- [amplitude] [number] -- zig zag width in studs (>= 0 recommended)
	- [plane] ["xy" | "xz"] -- plane the zig zag lives in

	**Returns**
	- [points] [{Vector3}] -- ordered points forming the zig zag path
]]
function LineUtil.makeZigZagPolyline(
	startPos: Vector3,
	endPos: Vector3,
	segments: number,
	amplitude: number,
	plane: "xy" | "xz"
): { Vector3 }
	assert(segments >= 1, "segments must be >= 1")
	assert(plane == "xy" or plane == "xz", `plane must be "xy" or "xz", got {plane}`)

	local delta = endPos - startPos

	local flatDelta = if plane == "xz"
		then Vector3.new(delta.X, 0, delta.Z)
		else Vector3.new(delta.X, delta.Y, 0)

	local flatDist = flatDelta.Magnitude
	if flatDist <= 1e-6 then
		return { startPos, endPos }
	end

	local dir = flatDelta / flatDist
	local side = if plane == "xz"
		then Vector3.new(-dir.Z, 0, dir.X)
		else Vector3.new(-dir.Y, dir.X, 0)

	local step = flatDist / segments
	local points: { Vector3 } = table.create(segments + 1)
	points[1] = startPos

	for i = 2, segments - 1 do
		local along = startPos + dir * (step * i)
		local sign = if (i % 2) == 1 then 1 else -1
		points[i] = along + side * (amplitude * sign)
	end

	points[#points + 1] = endPos
	return points
end



--[[
	plotSineBetweenPoints
	======================
	**Description**
	Builds a set of sampled points for a sine wave path between `va` and `vb`.

	The sine oscillation is applied perpendicular to the travel direction, within
	the plane defined by `normalVector`. Points are sampled uniformly along the
	straight segment from `va` to `vb` (the wave is continuous, sampling only
	controls how many points you get back).

	**Behavior**
	- Returns `sampleCount + 2` points (endpoints always included)
	- If `sampleCount` is 0, returns `{ va, vb }`
	- Uses `normalVector` to define the wave plane
	- If `useEnvelope` is true:
	  - Applies a Hann-ish envelope so amplitude fades to 0 at both ends
	- If `useEnvelope` is false/nil:
	  - Uses a pinned-end correction so the wave is 0 at both ends without fading

	**Params**
	- [va] [Vector3] -- start position
	- [vb] [Vector3] -- end position
	- [amplitude] [number] -- wave amplitude in studs
	- [wavelength] [number] -- wavelength in studs (smaller = higher frequency)
	- [normalVector] [Vector3] -- plane normal used to derive the wave axis
	- [sampleCount] [number] -- number of interior samples (total points = sampleCount + 2)
	- [useEnvelope] [boolean?] -- if true uses envelope, else uses pinned-end correction

	**Returns**
	- [points] [{Vector3}] -- sampled points along the sine path

	**Example**
	```luau
	-- Sideways wave on ground (XZ plane)
	local pointsSideways = plotSineBetweenPoints(
		A,
		B,
		6,
		12,
		Vector3.yAxis,
		30,
		true
	)

	-- Vertical wave (up/down relative to travel direction)
	local dir = (B - A).Unit
	local normalVertical = dir:Cross(Vector3.yAxis)

	local pointsVertical = plotSineBetweenPoints(
		A,
		B,
		6,
		12,
		normalVertical,
		30,
		false
	)
	```
]]
local TAU = math.pi * 2
function LineUtil.plotSineBetweenPoints(
	va: Vector3,
	vb: Vector3,
	amplitude: number,
	wavelength: number,
	normalVector: Vector3,
	sampleCount: number,
	useEnvelope: boolean?
): { Vector3 }
	local d = vb - va
	local dist = d.Magnitude
	if dist <= 1e-6 then
		return { va }
	end

	local dir = d / dist
	local n = if normalVector.Magnitude > 1e-6 then normalVector.Unit else Vector3.yAxis

	-- Wave axis inside the plane, perpendicular to travel direction
	local axis = n:Cross(dir)
	local axisMag = axis.Magnitude
	if axisMag <= 1e-6 then
		local fallbackNormal = if math.abs(dir.Y) < 0.99 then Vector3.yAxis else Vector3.xAxis
		axis = fallbackNormal:Cross(dir)
		axisMag = axis.Magnitude
		if axisMag <= 1e-6 then
			return { va, vb }
		end
	end
	axis = axis / axisMag

	local w = math.max(1e-6, wavelength)
	local omega = TAU / w

	local interior = math.max(0, math.floor(sampleCount))
	local total = interior + 2
	local points: { Vector3 } = table.create(total)

	local doEnvelope = useEnvelope == true
	local endSin = if doEnvelope then 0 else math.sin(omega * dist)

	for i = 0, total - 1 do
		local t = i / (total - 1)
		local s = dist * t

		local base = va + dir * s

		local wave: number
		if doEnvelope then
			-- Hann-ish envelope: 0 at ends, 1 at middle
			local envelope = math.sin(math.pi * t)
			wave = math.sin(omega * s) * envelope
		else
			-- Pinned endpoints: forces wave(0)=wave(dist)=0 while keeping wavelength
			wave = math.sin(omega * s) - (t * endSin)
		end

		points[i + 1] = base + axis * (amplitude * wave)
	end

	return points
end


return LineUtil