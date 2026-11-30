--[[
    SpatialQueryUtil (Shared)
    =========================
    Author: Clueless_Dev (1761758398)
    Updated: 26/07/05

    Thin wrappers around Roblox spatial queries.

    The preferred API is:
    - `SpatialQueryUtil.queryParts(...)` for one-off queries.
    - `SpatialQueryUtil.newQuerier(overlapParams, raycastParams)` when several
      queries share filters.
    - `SpatialQueryUtil.newZone(...)` when callers want entered/exited signals
      between repeated queries.

    Older box/sphere builders and `SpatialQueryUtil.zone.box/sphere` remain as
    migration shims for existing call sites.
]]

const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

export type Size = number | Vector3
export type PositionResolver<T> = (item: T) -> Vector3

export type Querier = {
    parts: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { BasePart },
    models: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { Model },
    pvInstances: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { PVInstance },
    characters: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { Model },
    players: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { Player },
    humanoids: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { Humanoid },
}

export type Zone = {
    entered: RBXScriptSignal,
    exited: RBXScriptSignal,

    queryParts: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { BasePart },
    queryModels: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { Model },
    queryPVInstances: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { PVInstance },
    queryCharacters: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { Model },
    queryPlayers: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { Player },
    queryHumanoids: (at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?) -> { Humanoid },

    destroy: () -> (),
}

type LegacyBuilder = {
    overlap: (op: OverlapParams?) -> LegacyBuilder,
    raycast: (rp: RaycastParams?) -> LegacyBuilder,
    sort: (shouldSort: boolean?) -> LegacyBuilder,

    parts: () -> { BasePart },
    models: () -> { Model },
    pvInstances: () -> { PVInstance },
    characters: () -> { Model },
    players: () -> { Player },
    humanoids: () -> { Humanoid },
}

type LegacyZoneQueryType = "humanoids" | "players" | "pvInstances" | "characters" | "models" | "parts"
type LegacyZone = {
    entered: RBXScriptSignal,
    exited: RBXScriptSignal,

    overlap: (op: OverlapParams?) -> LegacyZone,
    raycast: (rp: RaycastParams?) -> LegacyZone,
    sort: (shouldSort: boolean?) -> LegacyZone,
    queryType: (kind: LegacyZoneQueryType) -> LegacyZone,
    silenceWarning: (toggle: boolean) -> LegacyZone,

    get: (at: CFrame, sizeOrRadius: Size) -> { any },
    destroy: () -> (),
}

const BASE_OVERLAP_PARAMS = OverlapParams.new()

const SpatialQueryUtil = {}

const function getSquaredDistance(left: Vector3, right: Vector3): number
    const delta = left - right

    return delta.X * delta.X + delta.Y * delta.Y + delta.Z * delta.Z
end

const function assertQueryInput(at: CFrame, sizeOrRadius: Size, caller: string)
    assert(typeof(at) == "CFrame", `[SpatialQueryUtil] {caller} at must be a CFrame`)

    const sizeType = typeof(sizeOrRadius)
    assert(
        sizeType == "number" or sizeType == "Vector3",
        `[SpatialQueryUtil] {caller} sizeOrRadius must be a number or Vector3`
    )

    if sizeType == "number" then
        assert((sizeOrRadius :: number) > 0, `[SpatialQueryUtil] {caller} radius must be positive`)
        return
    end

    const size = sizeOrRadius :: Vector3
    assert(
        size.X > 0 and size.Y > 0 and size.Z > 0,
        `[SpatialQueryUtil] {caller} size must be positive`
    )
end

const function isVisible(origin: Vector3, targetPosition: Vector3, targetInstance: Instance, raycastParams: RaycastParams): boolean
    const direction = targetPosition - origin
    if direction.Magnitude == 0 then
        return true
    end

    const result = Workspace:Raycast(origin, direction, raycastParams)
    if not result then
        return false
    end

    const hit = result.Instance

    return hit == targetInstance or hit:IsDescendantOf(targetInstance)
end

const function getPVInstancePosition(instance: PVInstance): Vector3
    return instance:GetPivot().Position
end

--[=[
    @tag Shared

    sortByDistanceFromOrigin
    ========================

    Sorts arbitrary items by distance from an origin. `sortByClosest = false`
    sorts farthest-first; nil defaults to closest-first for direct utility use.
]=]
function SpatialQueryUtil.sortByDistanceFromOrigin<T>(
    origin: Vector3,
    items: { T },
    getPosition: PositionResolver<T>,
    sortByClosest: boolean?
): { T }
    assert(typeof(origin) == "Vector3", "[SpatialQueryUtil] sortByDistanceFromOrigin origin must be a Vector3")
    assert(type(items) == "table", "[SpatialQueryUtil] sortByDistanceFromOrigin items must be a table")
    assert(type(getPosition) == "function", "[SpatialQueryUtil] sortByDistanceFromOrigin getPosition must be a function")

    const closestFirst = if sortByClosest == nil then true else sortByClosest

    table.sort(items, function(left: T, right: T): boolean
        const leftDistance = getSquaredDistance(origin, getPosition(left))
        const rightDistance = getSquaredDistance(origin, getPosition(right))

        return if closestFirst then leftDistance < rightDistance else leftDistance > rightDistance
    end)

    return items
end

--[=[
    @tag Shared

    getClosestToOrigin
    ==================

    Returns the nearest item by the supplied position resolver.
]=]
function SpatialQueryUtil.getClosestToOrigin<T>(
    origin: Vector3,
    items: { T },
    getPosition: PositionResolver<T>
): T?
    assert(type(items) == "table", "[SpatialQueryUtil] getClosestToOrigin items must be a table")

    if #items == 0 then
        return nil
    end

    return SpatialQueryUtil.sortByDistanceFromOrigin(origin, items, getPosition, true)[1]
end

const function baseQueryParts(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { BasePart }
    assertQueryInput(at, sizeOrRadius, "queryParts")

    const origin = at.Position
    local parts: { BasePart }

    if typeof(sizeOrRadius) == "number" then
        parts = Workspace:GetPartBoundsInRadius(origin, sizeOrRadius :: number, overlapParams or BASE_OVERLAP_PARAMS)
    else
        parts = Workspace:GetPartBoundsInBox(at, sizeOrRadius :: Vector3, overlapParams or BASE_OVERLAP_PARAMS)
    end

    if raycastParams then
        const visible = table.create(#parts) :: { BasePart }
        for _, part in parts do
            const position = part:GetPivot().Position
            if isVisible(origin, position, part, raycastParams) then
                table.insert(visible, part)
            end
        end
        parts = visible
    end

    if sortByClosest ~= nil then
        SpatialQueryUtil.sortByDistanceFromOrigin(origin, parts, function(part: BasePart): Vector3
            return part:GetPivot().Position
        end, sortByClosest)
    end

    return parts
end

const function baseQueryModels(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { Model }
    const parts = baseQueryParts(at, sizeOrRadius, overlapParams, raycastParams, nil)
    const seen = {} :: { [Model]: true }
    const out = {} :: { Model }

    for _, part in parts do
        const model = part:FindFirstAncestorOfClass("Model")
        if model and not seen[model] then
            seen[model] = true
            table.insert(out, model)
        end
    end

    if sortByClosest ~= nil then
        SpatialQueryUtil.sortByDistanceFromOrigin(at.Position, out, getPVInstancePosition, sortByClosest)
    end

    return out
end

const function baseQueryPVInstances(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { PVInstance }
    const parts = baseQueryParts(at, sizeOrRadius, overlapParams, raycastParams, nil)
    const seen = {} :: { [PVInstance]: true }
    const out = {} :: { PVInstance }

    for _, part in parts do
        const model = part:FindFirstAncestorOfClass("Model")
        const target: PVInstance = if model then model else part

        if seen[target] then
            continue
        end

        seen[target] = true
        table.insert(out, target)
    end

    if sortByClosest ~= nil then
        SpatialQueryUtil.sortByDistanceFromOrigin(at.Position, out, getPVInstancePosition, sortByClosest)
    end

    return out
end

const function baseQueryCharacters(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { Model }
    const models = baseQueryModels(at, sizeOrRadius, overlapParams, raycastParams, nil)
    const seenPlayers = {} :: { [Player]: true }
    const out = {} :: { Model }

    for _, model in models do
        const player = Players:GetPlayerFromCharacter(model)
        if player and not seenPlayers[player] then
            seenPlayers[player] = true
            table.insert(out, model)
        end
    end

    if sortByClosest ~= nil then
        SpatialQueryUtil.sortByDistanceFromOrigin(at.Position, out, getPVInstancePosition, sortByClosest)
    end

    return out
end

const function baseQueryPlayers(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { Player }
    const characters = baseQueryCharacters(at, sizeOrRadius, overlapParams, raycastParams, nil)
    const out = {} :: { Player }

    for _, character in characters do
        const player = Players:GetPlayerFromCharacter(character)
        if player then
            table.insert(out, player)
        end
    end

    if sortByClosest ~= nil then
        SpatialQueryUtil.sortByDistanceFromOrigin(at.Position, out, function(player: Player): Vector3
            const character = player.Character

            return if character then character:GetPivot().Position else at.Position
        end, sortByClosest)
    end

    return out
end

const function baseQueryHumanoids(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { Humanoid }
    const models = baseQueryModels(at, sizeOrRadius, overlapParams, raycastParams, nil)
    const out = {} :: { Humanoid }

    for _, model in models do
        const humanoid = model:FindFirstChildWhichIsA("Humanoid")
        if humanoid then
            table.insert(out, humanoid)
        end
    end

    if sortByClosest ~= nil then
        SpatialQueryUtil.sortByDistanceFromOrigin(at.Position, out, function(humanoid: Humanoid): Vector3
            const model = humanoid.Parent

            return if model and model:IsA("PVInstance") then model:GetPivot().Position else at.Position
        end, sortByClosest)
    end

    return out
end

--[=[
    @tag Shared

    queryParts
    ==========

    Returns BaseParts inside either a box (`Vector3`) or sphere (`number`).
    Passing `sortByClosest` opts into closest or farthest ordering; nil leaves
    Roblox's native result order untouched.
]=]
function SpatialQueryUtil.queryParts(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { BasePart }
    return baseQueryParts(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
end

function SpatialQueryUtil.queryModels(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { Model }
    return baseQueryModels(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
end

function SpatialQueryUtil.queryPVInstances(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { PVInstance }
    return baseQueryPVInstances(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
end

function SpatialQueryUtil.queryCharacters(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { Model }
    return baseQueryCharacters(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
end

function SpatialQueryUtil.queryPlayers(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { Player }
    return baseQueryPlayers(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
end

function SpatialQueryUtil.queryHumanoids(
    at: CFrame,
    sizeOrRadius: Size,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    sortByClosest: boolean?
): { Humanoid }
    return baseQueryHumanoids(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
end

--[=[
    @tag Shared

    newQuerier
    ==========

    Captures shared overlap/raycast params once and lets callers provide only
    the moving query transform and size each time.
]=]
function SpatialQueryUtil.newQuerier(overlapParams: OverlapParams?, raycastParams: RaycastParams?): Querier
    const querier = {} :: Querier

    function querier.parts(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { BasePart }
        return baseQueryParts(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
    end

    function querier.models(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { Model }
        return baseQueryModels(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
    end

    function querier.pvInstances(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { PVInstance }
        return baseQueryPVInstances(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
    end

    function querier.characters(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { Model }
        return baseQueryCharacters(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
    end

    function querier.players(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { Player }
        return baseQueryPlayers(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
    end

    function querier.humanoids(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { Humanoid }
        return baseQueryHumanoids(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest)
    end

    return querier
end

const function fillZoneResults<T>(
    zone: Zone,
    results: { T },
    currentSet: { [any]: true },
    previousSet: { [any]: true },
    detected: { any },
    enteredEvent: BindableEvent,
    exitedEvent: BindableEvent
): { T }
    table.clear(currentSet)
    table.clear(detected)

    for index = 1, #results do
        const item = results[index]
        detected[index] = item
        currentSet[item] = true
    end

    for item in currentSet do
        if not previousSet[item] then
            enteredEvent:Fire(item, detected, currentSet, previousSet)
        end
    end

    for item in previousSet do
        if not currentSet[item] then
            exitedEvent:Fire(item, detected, currentSet, previousSet)
        end
    end

    return detected :: any
end

--[=[
    @tag Shared
    @tag Cleanup

    newZone
    =======

    Creates a reusable query tracker. Each query method updates the same
    entered/exited state, so a zone should track one logical query stream.

    `defaultSortByClosest` can set a zone-wide sort mode. Passing a sort value
    to an individual query overrides that default.
]=]
function SpatialQueryUtil.newZone(
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    defaultSortByClosest: boolean?
): Zone
    local currentSet = {} :: { [any]: true }
    local previousSet = {} :: { [any]: true }
    const detected = {} :: { any }
    local destroyed = false

    const enteredEvent = Instance.new("BindableEvent")
    const exitedEvent = Instance.new("BindableEvent")
    const zone = {
        entered = enteredEvent.Event,
        exited = exitedEvent.Event,
    } :: Zone

    const function sortMode(sortByClosest: boolean?): boolean?
        return if sortByClosest ~= nil then sortByClosest else defaultSortByClosest
    end

    const function run<T>(results: { T }): { T }
        if destroyed then
            return detected :: any
        end

        const out = fillZoneResults(zone, results, currentSet, previousSet, detected, enteredEvent, exitedEvent)
        previousSet, currentSet = currentSet, previousSet

        return out
    end

    function zone.queryParts(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { BasePart }
        return run(baseQueryParts(at, sizeOrRadius, overlapParams, raycastParams, sortMode(sortByClosest)))
    end

    function zone.queryModels(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { Model }
        return run(baseQueryModels(at, sizeOrRadius, overlapParams, raycastParams, sortMode(sortByClosest)))
    end

    function zone.queryPVInstances(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { PVInstance }
        return run(baseQueryPVInstances(at, sizeOrRadius, overlapParams, raycastParams, sortMode(sortByClosest)))
    end

    function zone.queryCharacters(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { Model }
        return run(baseQueryCharacters(at, sizeOrRadius, overlapParams, raycastParams, sortMode(sortByClosest)))
    end

    function zone.queryPlayers(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { Player }
        return run(baseQueryPlayers(at, sizeOrRadius, overlapParams, raycastParams, sortMode(sortByClosest)))
    end

    function zone.queryHumanoids(at: CFrame, sizeOrRadius: Size, sortByClosest: boolean?): { Humanoid }
        return run(baseQueryHumanoids(at, sizeOrRadius, overlapParams, raycastParams, sortMode(sortByClosest)))
    end

    function zone.destroy()
        if destroyed then
            return
        end

        destroyed = true
        table.clear(currentSet)
        table.clear(previousSet)
        table.clear(detected)
        enteredEvent:Destroy()
        exitedEvent:Destroy()
    end

    return zone
end

const function legacySortMode(shouldSort: boolean?): boolean?
    if shouldSort == nil or shouldSort == true then
        return true
    end

    return nil
end

const function newLegacyBuilder(at: CFrame, sizeOrRadius: Size): LegacyBuilder
    local overlapParams: OverlapParams? = nil
    local raycastParams: RaycastParams? = nil
    local shouldSort: boolean? = true
    const builder = {} :: LegacyBuilder

    function builder.overlap(newOverlapParams: OverlapParams?): LegacyBuilder
        overlapParams = newOverlapParams

        return builder
    end

    function builder.raycast(newRaycastParams: RaycastParams?): LegacyBuilder
        raycastParams = newRaycastParams

        return builder
    end

    function builder.sort(newShouldSort: boolean?): LegacyBuilder
        shouldSort = if newShouldSort == nil then true else newShouldSort

        return builder
    end

    function builder.parts(): { BasePart }
        return baseQueryParts(at, sizeOrRadius, overlapParams, raycastParams, legacySortMode(shouldSort))
    end

    function builder.models(): { Model }
        return baseQueryModels(at, sizeOrRadius, overlapParams, raycastParams, legacySortMode(shouldSort))
    end

    function builder.pvInstances(): { PVInstance }
        return baseQueryPVInstances(at, sizeOrRadius, overlapParams, raycastParams, legacySortMode(shouldSort))
    end

    function builder.characters(): { Model }
        return baseQueryCharacters(at, sizeOrRadius, overlapParams, raycastParams, legacySortMode(shouldSort))
    end

    function builder.players(): { Player }
        return baseQueryPlayers(at, sizeOrRadius, overlapParams, raycastParams, legacySortMode(shouldSort))
    end

    function builder.humanoids(): { Humanoid }
        return baseQueryHumanoids(at, sizeOrRadius, overlapParams, raycastParams, legacySortMode(shouldSort))
    end

    return builder
end

const function newLegacyZone(): LegacyZone
    local overlapParams: OverlapParams? = nil
    local raycastParams: RaycastParams? = nil
    local shouldSort: boolean? = true
    local queryType: LegacyZoneQueryType = "pvInstances"
    local silenceWarning = false
    local destroyed = false
    local currentSet = {} :: { [any]: true }
    local previousSet = {} :: { [any]: true }
    const detected = {} :: { any }
    const enteredEvent = Instance.new("BindableEvent")
    const exitedEvent = Instance.new("BindableEvent")
    const zone = {
        entered = enteredEvent.Event,
        exited = exitedEvent.Event,
    } :: LegacyZone

    const function run(at: CFrame, sizeOrRadius: Size): { any }
        if destroyed then
            return detected
        end

        if not overlapParams and not silenceWarning then
            warn("[SpatialQueryUtil] zone.get called without OverlapParams; pass overlap params when possible")
        end

        const sortByClosest = legacySortMode(shouldSort)
        local results: { any }

        if queryType == "parts" then
            results = baseQueryParts(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest) :: any
        elseif queryType == "models" then
            results = baseQueryModels(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest) :: any
        elseif queryType == "characters" then
            results = baseQueryCharacters(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest) :: any
        elseif queryType == "players" then
            results = baseQueryPlayers(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest) :: any
        elseif queryType == "humanoids" then
            results = baseQueryHumanoids(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest) :: any
        else
            results = baseQueryPVInstances(at, sizeOrRadius, overlapParams, raycastParams, sortByClosest) :: any
        end

        const out = fillZoneResults(zone :: any, results, currentSet, previousSet, detected, enteredEvent, exitedEvent)
        previousSet, currentSet = currentSet, previousSet

        return out :: any
    end

    function zone.overlap(newOverlapParams: OverlapParams?): LegacyZone
        overlapParams = newOverlapParams

        return zone
    end

    function zone.raycast(newRaycastParams: RaycastParams?): LegacyZone
        raycastParams = newRaycastParams

        return zone
    end

    function zone.sort(newShouldSort: boolean?): LegacyZone
        shouldSort = if newShouldSort == nil then true else newShouldSort

        return zone
    end

    function zone.queryType(newQueryType: LegacyZoneQueryType): LegacyZone
        queryType = newQueryType

        return zone
    end

    function zone.silenceWarning(toggle: boolean): LegacyZone
        assert(type(toggle) == "boolean", "[SpatialQueryUtil] silenceWarning toggle must be a boolean")
        silenceWarning = toggle

        return zone
    end

    function zone.get(at: CFrame, sizeOrRadius: Size): { any }
        return run(at, sizeOrRadius)
    end

    function zone.destroy()
        if destroyed then
            return
        end

        destroyed = true
        table.clear(currentSet)
        table.clear(previousSet)
        table.clear(detected)
        enteredEvent:Destroy()
        exitedEvent:Destroy()
    end

    return zone
end

-- Preferred public names.
SpatialQueryUtil.queryPart = SpatialQueryUtil.queryParts
SpatialQueryUtil.queryModel = SpatialQueryUtil.queryModels
SpatialQueryUtil.queryPVInstance = SpatialQueryUtil.queryPVInstances
SpatialQueryUtil.queryCharacter = SpatialQueryUtil.queryCharacters
SpatialQueryUtil.queryPlayer = SpatialQueryUtil.queryPlayers
SpatialQueryUtil.queryHumanoid = SpatialQueryUtil.queryHumanoids

-- Existing box/sphere one-off API. These preserve the old `shouldSort`
-- contract where nil/true means closest-first and false means unsorted.
function SpatialQueryUtil.queryPartsInBox(
    at: CFrame,
    size: Vector3,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { BasePart }
    return baseQueryParts(at, size, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryPartsInSphere(
    at: CFrame,
    radius: number,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { BasePart }
    return baseQueryParts(at, radius, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryModelsInBox(
    at: CFrame,
    size: Vector3,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { Model }
    return baseQueryModels(at, size, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryModelsInSphere(
    at: CFrame,
    radius: number,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { Model }
    return baseQueryModels(at, radius, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryPVInstancesInBox(
    at: CFrame,
    size: Vector3,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { PVInstance }
    return baseQueryPVInstances(at, size, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryPVInstancesInSphere(
    at: CFrame,
    radius: number,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { PVInstance }
    return baseQueryPVInstances(at, radius, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryCharactersInBox(
    at: CFrame,
    size: Vector3,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { Model }
    return baseQueryCharacters(at, size, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryCharactersInSphere(
    at: CFrame,
    radius: number,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { Model }
    return baseQueryCharacters(at, radius, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryPlayersInBox(
    at: CFrame,
    size: Vector3,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { Player }
    return baseQueryPlayers(at, size, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryPlayersInSphere(
    at: CFrame,
    radius: number,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { Player }
    return baseQueryPlayers(at, radius, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryHumanoidsInBox(
    at: CFrame,
    size: Vector3,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { Humanoid }
    return baseQueryHumanoids(at, size, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.queryHumanoidsInSphere(
    at: CFrame,
    radius: number,
    overlapParams: OverlapParams?,
    raycastParams: RaycastParams?,
    shouldSort: boolean?
): { Humanoid }
    return baseQueryHumanoids(at, radius, overlapParams, raycastParams, legacySortMode(shouldSort))
end

function SpatialQueryUtil.box(at: CFrame, size: Vector3): LegacyBuilder
    return newLegacyBuilder(at, size)
end

function SpatialQueryUtil.sphere(at: CFrame, radius: number): LegacyBuilder
    return newLegacyBuilder(at, radius)
end

SpatialQueryUtil.zone = {
    box = function(): LegacyZone
        return newLegacyZone()
    end,
    sphere = function(): LegacyZone
        return newLegacyZone()
    end,
}

return SpatialQueryUtil
