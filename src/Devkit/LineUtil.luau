--!strict
--[[
    LineUtil (Shared)
    =================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Find points along a line, draw an arc, or plot a path between two positions.
    If you're moving a model, Tween.movePVInstanceAlongBezier handles playback.

    Halfway through a curve doesn't always mean halfway along it. To put a
    marker every 5 studs, measure the curve once, then reuse the path:

        const length, path = LineUtil.bezierLength(startPos, c1, c2, endPos)
        for distance = 0, length, 5 do
            const position = LineUtil.pointAtDistance(path, distance)
            placeMarker(position)
        end
]]

export type RBezierPath = {
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	distances: { number },
}

const LineUtil = {}

--[=[
	closestPointOnSegment
	=====================

	Find the spot on the segment nearest to point. If you'd have to extend
	the line to reach it, you get the nearer endpoint instead.
]=]
function LineUtil.closestPointOnSegment(point: Vector3, startPos: Vector3, endPos: Vector3): Vector3
	const delta = endPos - startPos
	const lengthSquared = delta:Dot(delta)
	if lengthSquared == 0 then return startPos end

	const t = (point - startPos):Dot(delta) / lengthSquared
	return startPos:Lerp(endPos, math.clamp(t, 0, 1))
end

--[=[
	distanceToSegment
	=================

	How far is a player from a stretch of road? Pass their position and
	the two ends of the road to get the shortest distance in studs.
]=]
function LineUtil.distanceToSegment(point: Vector3, startPos: Vector3, endPos: Vector3): number
	return (point - LineUtil.closestPointOnSegment(point, startPos, endPos)).Magnitude
end

--[=[
	quadraticBezier
	===============

	Bend the path from p0 to p2 toward a single control point, p1.
	At t = 0.5 you're halfway between p1 and the midpoint of the segment.

	@param t -- Use 0 for the start and 1 for the end.
]=]
function LineUtil.quadraticBezier(p0: Vector3, p1: Vector3, p2: Vector3, t: number): Vector3
	return p0:Lerp(p1, t):Lerp(p1:Lerp(p2, t), t)
end

--[=[
	cubicBezier
	===========

	Use two handles when you want to choose how the curve leaves p0 and
	approaches p3. The first handle is p1, the second is p2.

	@param t -- Goes from 0 to 1. Equal steps in t can cover different distances.
]=]
function LineUtil.cubicBezier(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	const u = 1 - t
	return p0 * (u * u * u)
		+ p1 * (3 * u * u * t)
		+ p2 * (3 * u * t * t)
		+ p3 * (t * t * t)
end

--[=[
	bezierTangentAt
	===============

	Which way is the curve heading at t? The derivative points that way.
	Check its magnitude before taking .Unit. A handle sitting on its
	endpoint, for example, gives you a zero tangent there.
]=]
function LineUtil.bezierTangentAt(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	const u = 1 - t
	return (p1 - p0) * (3 * u * u)
		+ (p2 - p1) * (6 * u * t)
		+ (p3 - p2) * (3 * t * t)
end

--[=[
	controlsFromStartEnd
	====================

	Place a handle at each end, slide both inward, then add bowOffset to
	both. If the handles go up 20 studs, the middle of the curve goes up 15.

	@param handleFrac -- At 0.25, each handle starts a quarter of the way in.
]=]
function LineUtil.controlsFromStartEnd(p0: Vector3, p3: Vector3, bowOffset: Vector3, handleFrac: number): (Vector3, Vector3)
	const delta = p3 - p0
	if delta.Magnitude <= 1e-6 then return p0, p3 end

	const handle = delta * handleFrac
	return p0 + handle + bowOffset, p3 - handle + bowOffset
end

--[=[
	bezierLength
	============

	Split a cubic curve into short straight segments and add up their
	lengths. More segments give you a closer estimate on tight bends.

	@param segments -- Defaults to 64. Use a positive whole number.
	@return number -- Approximate length in studs.
	@return RBezierPath -- Keep this for pointAtDistance. Measure again if you move a handle.
]=]
function LineUtil.bezierLength(
	p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, segments: number?
): (number, RBezierPath)
	const count = segments or 64
	assert(count >= 1 and count % 1 == 0, "[LineUtil.bezierLength] segments must be a positive integer")

	const distances: { number } = table.create(count + 1, 0)
	local previous = p0
	local length = 0
	for i = 1, count do
		const position = LineUtil.cubicBezier(p0, p1, p2, p3, i / count)
		length += (position - previous).Magnitude
		distances[i + 1] = length
		previous = position
	end

	return length, { p0 = p0, p1 = p1, p2 = p2, p3 = p3, distances = distances }
end

--[=[
	pointAtDistance
	===============

	Find the two samples on either side of the requested distance, then
	use them to estimate t. The point itself lies on the cubic curve.

	@param distance -- Studs from the start. Stops at either endpoint.
	@return Vector3 -- Position on the path returned by bezierLength.
	@return number -- Pass this t to bezierTangentAt to get the direction there.
]=]
function LineUtil.pointAtDistance(path: RBezierPath, distance: number): (Vector3, number)
	const distances = path.distances
	if distance <= 0 then return path.p0, 0 end
	if distance >= distances[#distances] then return path.p3, 1 end

	local low = 1
	local high = #distances
	while high - low > 1 do
		const middle = (low + high) // 2
		if distances[middle] < distance then
			low = middle
		else
			high = middle
		end
	end

	const fraction = (distance - distances[low]) / (distances[high] - distances[low])
	const t = (low - 1 + fraction) / (#distances - 1)
	return LineUtil.cubicBezier(path.p0, path.p1, path.p2, path.p3, t), t
end

--[=[
	makeZigZagPolyline
	==================

	Walk from startPos to endPos, alternating sides at each interior point.
	The plane only affects the sideways offset, so an uphill path still
	climbs evenly. If the line is perpendicular to the plane, we use X.

	@param segments -- A positive whole number. Four segments give you five points.
	@param amplitude -- Distance from the center line in studs.
]=]
function LineUtil.makeZigZagPolyline(
	startPos: Vector3,
	endPos: Vector3,
	segments: number,
	amplitude: number,
	plane: "xy" | "xz"
): { Vector3 }
	assert(segments >= 1 and segments % 1 == 0, "[LineUtil.makeZigZagPolyline] segments must be a positive integer")
	assert(plane == "xy" or plane == "xz", "[LineUtil.makeZigZagPolyline] plane must be xy or xz")

	const delta = endPos - startPos
	if delta.Magnitude == 0 then return table.create(segments + 1, startPos) end

	const perpendicular = if plane == "xz"
		then Vector3.new(-delta.Z, 0, delta.X)
		else Vector3.new(-delta.Y, delta.X, 0)
	const side = if perpendicular.Magnitude > 0 then perpendicular.Unit else Vector3.xAxis
	const points = table.create(segments + 1, startPos)
	for i = 1, segments - 1 do
		const offset = if i % 2 == 1 then amplitude else -amplitude
		points[i + 1] = startPos:Lerp(endPos, i / segments) + side * offset
	end
	points[segments + 1] = endPos
	return points
end

--[=[
	plotSineBetweenPoints
	=====================

	Plot a wave between two fixed points. Pass Vector3.yAxis as the normal
	to make it sway sideways. If the normal runs along the line, we pick
	a perpendicular direction for you.

	A wave can end mid-swing. By default we subtract the drift along the
	line, then scale the offsets together if any exceed the amplitude.
	Use the envelope to ease the wave in and out instead.

	@param amplitude -- Maximum offset from the line in studs.
	@param wavelength -- Studs along the line per cycle. Must be positive.
	@param sampleCount -- Number of interior points. Both endpoints are included separately.
]=]
function LineUtil.plotSineBetweenPoints(
	va: Vector3,
	vb: Vector3,
	amplitude: number,
	wavelength: number,
	normalVector: Vector3,
	sampleCount: number,
	useEnvelope: boolean?
): { Vector3 }
	assert(wavelength > 0, "[LineUtil.plotSineBetweenPoints] wavelength must be positive")
	assert(sampleCount >= 0 and sampleCount % 1 == 0, "[LineUtil.plotSineBetweenPoints] sampleCount must be a nonnegative integer")
	if sampleCount == 0 then return { va, vb } end

	const delta = vb - va
	const length = delta.Magnitude
	if length == 0 then return table.create(sampleCount + 2, va) end

	const direction = delta / length
	local axis = normalVector:Cross(direction)
	if axis.Magnitude <= 1e-6 then
		const normal = if math.abs(direction.Y) < 0.99 then Vector3.yAxis else Vector3.xAxis
		axis = normal:Cross(direction)
	end
	axis = axis.Unit

	const phase = 2 * math.pi * length / wavelength
	const drift = math.sin(phase)
	const offsets = table.create(sampleCount, 0)
	local peak = 1
	for i = 1, sampleCount do
		const t = i / (sampleCount + 1)
		const wave = math.sin(phase * t)
		const offset = if useEnvelope then wave * math.sin(math.pi * t) else wave - t * drift
		offsets[i] = offset
		peak = math.max(peak, math.abs(offset))
	end

	const points = table.create(sampleCount + 2, va)
	const scale = axis * (amplitude / peak)
	for i, offset in offsets do
		points[i + 1] = va:Lerp(vb, i / (sampleCount + 1)) + scale * offset
	end
	points[sampleCount + 2] = vb
	return points
end

return LineUtil
