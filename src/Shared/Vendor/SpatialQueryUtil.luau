--!strict
local Players = game:GetService("Players")

local SpatialQueryUtil = {}

function SpatialQueryUtil.sortByDistanceFromOrigin<T>(origin: Vector3, items: {T}, getPositionFn: (T) -> Vector3): {T}
	table.sort(items, function(a, b)
		local pa = getPositionFn(a)
		local pb = getPositionFn(b)

		local da = pa - origin
		local db = pb - origin

		local da2 = da.X * da.X + da.Y * da.Y + da.Z * da.Z
		local db2 = db.X * db.X + db.Y * db.Y + db.Z * db.Z

		return da2 < db2
	end)

	return items
end

function SpatialQueryUtil.getClosestToOrigin<T>(origin: Vector3, items: {T}, getPositionFn: (T) -> Vector3): T?
	if #items == 0 then
		return nil
	end
	return SpatialQueryUtil.sortByDistanceFromOrigin(origin, items, getPositionFn)[1]
end

local function isVisible(origin: Vector3, targetPos: Vector3, targetInstance: Instance, rayParams: RaycastParams): boolean
	local dir = targetPos - origin
	if dir.Magnitude == 0 then
		return true
	end

	local result = workspace:Raycast(origin, dir, rayParams)
	if not result then
		return false
	end

	local hit = result.Instance
	return hit == targetInstance or hit:IsDescendantOf(targetInstance)
end

local function getPVPosition(pv: PVInstance): Vector3
	return if pv:IsA("Model") then pv:GetPivot().Position else (pv :: BasePart).Position
end

type QueryShape = "box" | "sphere"

-- =================
-- BASE QUERIES
-- =================

local function baseQueryParts(shape: QueryShape, at: CFrame, sizeOrRadius: any, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {BasePart}
	local parts: {BasePart}
	local origin = at.Position
	local doSort = if shouldSort == nil then true else shouldSort

	if shape == "box" then
		parts = workspace:GetPartBoundsInBox(at, sizeOrRadius :: Vector3, op)
	else
		parts = workspace:GetPartBoundsInRadius(origin, sizeOrRadius :: number, op or OverlapParams.new())
	end

	if rp then
		local visible = table.create(#parts)
		for _, part in parts do
			local pos = part:GetPivot().Position
			if isVisible(origin, pos, part, rp) then
				table.insert(visible, part)
			end
		end
		parts = visible
	end

	if doSort then
		SpatialQueryUtil.sortByDistanceFromOrigin(origin, parts, function(part)
			return part:GetPivot().Position
		end)
	end

	return parts
end

local function baseQueryPVInstances(shape: QueryShape, at: CFrame, sizeOrRadius: any, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {PVInstance}
	local parts = baseQueryParts(shape, at, sizeOrRadius, op, rp, false)
	local doSort = if shouldSort == nil then true else shouldSort

	local seen: {[PVInstance]: true} = {}
	local out: {PVInstance} = {}
	local origin = at.Position

	for _, part in parts do
		local model = part:FindFirstAncestorOfClass("Model")
		local target: PVInstance = model or part
		if not seen[target] then
			seen[target] = true
			table.insert(out, target)
		end
	end

	if doSort then
		SpatialQueryUtil.sortByDistanceFromOrigin(origin, out, getPVPosition)
	end

	return out
end

local function baseQueryPlayers(shape: QueryShape, at: CFrame, sizeOrRadius: any, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {Player}
	local insts = baseQueryPVInstances(shape, at, sizeOrRadius, op, rp, false)
	local doSort = if shouldSort == nil then true else shouldSort

	local seenPlayers: {[Player]: true} = {}
	local out: {Player} = {}
	local origin = at.Position

	for _, inst in insts do
		if inst:IsA("Model") then
			local player = Players:GetPlayerFromCharacter(inst)
			if player and not seenPlayers[player] then
				seenPlayers[player] = true
				table.insert(out, player)
			end
		end
	end

	if doSort then
		SpatialQueryUtil.sortByDistanceFromOrigin(origin, out, function(player)
			local character = player.Character
			return if character then character:GetPivot().Position else origin
		end)
	end

	return out
end

local function baseQueryHumanoids(shape: QueryShape, at: CFrame, sizeOrRadius: any, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {Humanoid}
	local insts = baseQueryPVInstances(shape, at, sizeOrRadius, op, rp, false)
	local doSort = if shouldSort == nil then true else shouldSort

	local out: {Humanoid} = {}
	local origin = at.Position

	for _, inst in insts do
		local model = if inst:IsA("Model") then inst else inst:FindFirstAncestorOfClass("Model")
		if model then
			local hum = model:FindFirstChildWhichIsA("Humanoid")
			if hum then
				table.insert(out, hum)
			end
		end
	end

	if doSort then
		SpatialQueryUtil.sortByDistanceFromOrigin(origin, out, function(hum)
			return (hum.Parent :: Model):GetPivot().Position
		end)
	end

	return out
end

-- =================
-- PUBLIC QUERY API
-- =================

function SpatialQueryUtil.queryPartsInBox(at: CFrame, size: Vector3, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {BasePart}
	return baseQueryParts("box", at, size, op, rp, shouldSort)
end

function SpatialQueryUtil.queryPartsInSphere(at: CFrame, radius: number, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {BasePart}
	return baseQueryParts("sphere", at, radius, op, rp, shouldSort)
end

function SpatialQueryUtil.queryPVInstancesInBox(at: CFrame, size: Vector3, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {PVInstance}
	return baseQueryPVInstances("box", at, size, op, rp, shouldSort)
end

function SpatialQueryUtil.queryPVInstancesInSphere(at: CFrame, radius: number, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {PVInstance}
	return baseQueryPVInstances("sphere", at, radius, op, rp, shouldSort)
end

function SpatialQueryUtil.queryPlayersInBox(at: CFrame, size: Vector3, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {Player}
	return baseQueryPlayers("box", at, size, op, rp, shouldSort)
end

function SpatialQueryUtil.queryPlayersInSphere(at: CFrame, radius: number, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {Player}
	return baseQueryPlayers("sphere", at, radius, op, rp, shouldSort)
end

function SpatialQueryUtil.queryHumanoidsInBox(at: CFrame, size: Vector3, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {Humanoid}
	return baseQueryHumanoids("box", at, size, op, rp, shouldSort)
end

function SpatialQueryUtil.queryHumanoidsInSphere(at: CFrame, radius: number, op: OverlapParams?, rp: RaycastParams?, shouldSort: boolean?): {Humanoid}
	return baseQueryHumanoids("sphere", at, radius, op, rp, shouldSort)
end

-- =================
-- BUILDER API
-- =================

type Builder = {
	overlap: (op: OverlapParams?) -> Builder,
	raycast: (rp: RaycastParams?) -> Builder,
	sort: (shouldSort: boolean?) -> Builder,

	parts: () -> {BasePart},
	pvInstances: () -> {PVInstance},
	players: () -> {Player},
	humanoids: () -> {Humanoid},
}

local function newBuilder(shape: QueryShape, atCFrame: CFrame, sizeOrRadius: any): Builder
	local op: OverlapParams? = nil
	local rp: RaycastParams? = nil
	local shouldSort = true

	local builder = {} :: Builder

	builder.overlap = function(newOp: OverlapParams?): Builder
		op = newOp
		return builder
	end

	builder.raycast = function(newRp: RaycastParams?): Builder
		rp = newRp
		return builder
	end

	builder.sort = function(newShouldSort: boolean?): Builder
		shouldSort = if newShouldSort == nil then true else newShouldSort
		return builder
	end

	builder.parts = function()
		return baseQueryParts(shape, atCFrame, sizeOrRadius, op, rp, shouldSort)
	end

	builder.pvInstances = function()
		return baseQueryPVInstances(shape, atCFrame, sizeOrRadius, op, rp, shouldSort)
	end

	builder.players = function()
		return baseQueryPlayers(shape, atCFrame, sizeOrRadius, op, rp, shouldSort)
	end

	builder.humanoids = function()
		return baseQueryHumanoids(shape, atCFrame, sizeOrRadius, op, rp, shouldSort)
	end

	return builder
end

function SpatialQueryUtil.box(atCFrame: CFrame, size: Vector3): Builder
	return newBuilder("box", atCFrame, size)
end

function SpatialQueryUtil.sphere(atCFrame: CFrame, radius: number): Builder
	return newBuilder("sphere", atCFrame, radius)
end

-- =================
-- ZONE API
-- =================

type ZoneQueryType = "humanoids" | "players" | "pvInstances" | "parts"

type Zone<T, V> = {
	entered: RBXScriptSignal,

	overlap: (op: OverlapParams?) -> Zone<T, V>,
	raycast: (rp: RaycastParams?) -> Zone<T, V>,
	sort: (shouldSort: boolean?) -> Zone<T, V>,
	queryType: (kind: ZoneQueryType) -> Zone<T, V>,	
	silenceWarning: (toggle: boolean) -> Zone<T, V>,
	exited: RBXScriptSignal,

	get: (at: CFrame, sizeOrRadius: V) -> {T},
	destroy: () -> (),
}

export type SphereZone<T> = Zone<T, number>

export type BoxZone<T> = Zone<T, Vector3>


local function newZone(shape: QueryShape): Zone<any, any>
	local op: OverlapParams? = nil
	local rp: RaycastParams? = nil
	local shouldSort = true
	local kind: ZoneQueryType = "pvInstances"

	local currentSet: {[any]: true} = {}
	local previousSet: {[any]: true} = {}
	local detected: {any} = {}

	local enteredBE = Instance.new("BindableEvent")
	local exitedBE = Instance.new("BindableEvent")
	local silenceWarn = false
	local destroyed = false

	local zone = {
		entered = enteredBE.Event,
		exited = exitedBE.Event,
	}

	function zone.overlap(newOp: OverlapParams?): Zone<any, any>
		op = newOp
		return (zone :: any)
	end

	function zone.raycast(newRp: RaycastParams?): Zone<any, any>
		rp = newRp
		return (zone :: any)
	end

	function zone.sort(newShouldSort): Zone<any, any>
		shouldSort = if newShouldSort == nil then true else newShouldSort
		return (zone :: any)
	end

	function zone.queryType(newKind: ZoneQueryType): Zone<any, any>
		kind = newKind
		return (zone :: any)
	end

	function zone.silenceWarning(toggle: boolean)
		silenceWarn = toggle
		return (zone :: any)
	end

	local function runQuery(at: CFrame, sizeOrRadius: any): {any}
		local builder = newBuilder(shape, at, sizeOrRadius)
		builder.overlap(op)
		builder.raycast(rp)
		builder.sort(shouldSort)

		if kind == "parts" then
			return builder.parts()
		elseif kind == "players" then
			return builder.players()
		elseif kind == "humanoids" then
			return builder.humanoids()
		else
			return builder.pvInstances()
		end
	end

	function zone.get(at: CFrame, sizeOrRadius: any): {any}
		if not op and not silenceWarn then
			warn('HEY YOURE NOT PASSING AN OVERLAP OR RAYCAST PARAMETER TO YOUR ZONE, YOU SHOULD!')	
		end

		if destroyed then
			return detected
		end

		table.clear(currentSet)

		local results = runQuery(at, sizeOrRadius)

		table.clear(detected)
		for i = 1, #results do
			local item = results[i]
			detected[i] = item
			currentSet[item] = true
		end

		for item in currentSet do
			if not previousSet[item] then
				enteredBE:Fire(item, detected, currentSet, previousSet)
			end
		end

		for item in previousSet do
			if not currentSet[item] then
				exitedBE:Fire(item, detected, currentSet, previousSet)
			end
		end

		previousSet, currentSet = currentSet, previousSet

		return detected
	end

	function zone.destroy()
		if destroyed then
			return
		end
		destroyed = true

		table.clear(currentSet)
		table.clear(previousSet)
		table.clear(detected)

		enteredBE:Destroy()
		exitedBE:Destroy()
	end

	return zone :: Zone<any, any>
end

SpatialQueryUtil.zone = {
	box = function()
		return newZone("box") :: BoxZone<any>
	end, 
	sphere = function()
		return newZone("sphere") :: SphereZone<any>
	end,
}

return SpatialQueryUtil