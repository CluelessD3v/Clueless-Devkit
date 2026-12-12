--!strict
--[[
    ZoomOffsets (Client)
    ====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    OffsetCamera's zoom curve, adapted from the original module.
    Changes to a key take effect on the next frame.
]]

const settings = require(script.Parent.Settings)
const TAU = math.pi * 2
const ZoomOffsets = {}

--[=[
    @private

    offsetAt
    ========

    The tangent at each end of a segment depends on its neighbour. Find the
    four keys in place so editing an offset doesn't require rebuilding a cache
    or sorting a new table every frame. Only roll affects the camera's rotation.
]=]
const function offsetAt(zoom: number): (Vector3, number)
    const offsets = settings.offsets
    local a, b, c, d = -math.huge, -math.huge, math.huge, math.huge
    for distance in offsets do
        if distance <= zoom then
            if distance > b then
                a, b = b, distance
            elseif distance > a then
                a = distance
            end
        elseif distance < c then
            c, d = distance, c
        elseif distance < d then
            d = distance
        end
    end

    const left, right = offsets[b], offsets[c]
    if not left or not right or b == zoom then
        const point = left or right or CFrame.identity
        const _, _, roll = point:ToOrientation()
        return point.Position, roll
    end

    const span = c - b
    const t = (zoom - b) / span
    const blend = t * t * (3 - 2 * t)
    const k1 = 0.25 * span * t * (1 - t) ^ 2
    const k2 = 0.25 * span * t * t * (t - 1)
    const p, q = left.Position, right.Position
    const _, _, start = left:ToOrientation()
    const _, _, finish = right:ToOrientation()
    const delta = (finish - start + math.pi) % TAU - math.pi
    const slope = (q - p) / span
    const spin = delta / span
    local before, after = slope, slope
    local spinBefore, spinAfter = spin, spin
    if offsets[a] then
        const _, _, roll = offsets[a]:ToOrientation()
        before = (p - offsets[a].Position) / (b - a)
        spinBefore = ((start - roll + math.pi) % TAU - math.pi) / (b - a)
    end
    if offsets[d] then
        const _, _, roll = offsets[d]:ToOrientation()
        after = (offsets[d].Position - q) / (d - c)
        spinAfter = ((roll - finish + math.pi) % TAU - math.pi) / (d - c)
    end

    return p:Lerp(q, blend) + (before + slope) * k1 + (slope + after) * k2,
        start + blend * delta + (spinBefore + spin) * k1 + (spin + spinAfter) * k2
end

--[=[
    @client

    apply
    =====

    Use the distance Roblox settled on after occlusion. Walking up to a wall
    should bring the shoulder back toward the centre as you zoom in.
]=]
function ZoomOffsets.apply(view: CFrame, zoom: number, subjectUp: Vector3): CFrame
    const weights = settings.subjectRotationConvergence
    local lower, upper = -math.huge, math.huge
    for distance in weights do
        if distance <= zoom then
            lower = math.max(distance, lower)
        else
            upper = math.min(distance, upper)
        end
    end
    local weight = weights[lower] or weights[upper] or 0
    if weights[lower] and weights[upper] then
        weight = math.lerp(weights[lower], weights[upper], (zoom - lower) / (upper - lower))
    end

    const up = Vector3.yAxis:Lerp(subjectUp, weight)
    const centered = if view.LookVector:Cross(up).Magnitude > 1e-4
        then CFrame.lookAlong(view.Position, view.LookVector, up)
        else view
    const position, roll = offsetAt(zoom)
    const side = if settings.mirrorOffsets then -1 else 1
    return centered * CFrame.new(side * position.X, position.Y, position.Z) * CFrame.Angles(0, 0, side * roll)
end

return ZoomOffsets
