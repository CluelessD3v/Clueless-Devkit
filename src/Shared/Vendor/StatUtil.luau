--[[
    StatUtil (Shared)
    =================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/02

    Realm-local numeric stat registry with handles, wrappers, modifiers, and
    signed per-second ticking. Only rates that can currently change their value
    are scheduled; zero rates and rates resting at a bound remain dormant until
    an explicit mutation makes progress possible again.

    This utility is intentionally free of replication policy. Server systems can
    use it authoritatively; client systems can use it for local presentation
    stats such as Humanoid movement tuning.
]]

const RunService = game:GetService("RunService")

const CleanupUtil = require(script.Parent.Parent.Devkit.CleanupUtil)
const NamedSignal = require(script.Parent.Parent.Devkit.NamedSignal)

export type StatId = string

export type ModifierData = {
    add: number?,
    multiplier: number?,
    min: number?,
    max: number?,
    override: number?,
    priority: number?,
    duration: number?,
}

export type RegisterData = {
    value: number?,
    max: number?,
    rate: number?,
}

export type StatSnapshot = {
    baseValue: number,
    value: number,
    max: number,
    rate: number,
    modifiers: { [string]: ModifierData },
}

export type StatObserver = (snapshot: StatSnapshot, previousValue: number) -> ()

export type StatHandle = {
    target: Instance,
    statId: StatId,
    changed: NamedSignal.Signal<StatObserver>,
    get: () -> StatSnapshot,
    getValue: () -> number,
    observe: (callback: StatObserver) -> () -> (),
    set: (value: number) -> (),
    modify: (delta: number) -> (),
    setMax: (max: number) -> (),
    setRate: (rate: number) -> (),
    trySpend: (amount: number) -> boolean,
    setModifier: (modifierName: string, modifierData: ModifierData) -> () -> (),
    clearModifier: (modifierName: string) -> (),
    clearModifiers: () -> (),
    hasModifier: (modifierName: string) -> boolean,
    getModifiers: () -> { [string]: ModifierData },
    destroy: () -> (),
}

type RuntimeModifier = {
    add: number?,
    multiplier: number?,
    min: number?,
    max: number?,
    override: number?,
    priority: number?,
    duration: number?,
    token: number,
    clearThread: thread?,
}

type RuntimeStat = {
    baseValue: number,
    value: number,
    max: number,
    rate: number,
    modifiers: { [string]: RuntimeModifier },
    cleanupBin: { any },
    applyingBinding: boolean,
    writeValue: ((number) -> ())?,
}

type RActiveRateStat = {
    target: Instance,
    statId: StatId,
    data: RuntimeStat,
}

type ModifierSnapshotSource = ModifierData | RuntimeModifier

const DEFAULT_MAX = 100
const DEFAULT_RATE = 0
const TICK_RATE = 20
const BOUND_WRITE_EPSILON = 0.0001

const statChanged = NamedSignal.new() :: NamedSignal.Signal<(target: Instance, statId: StatId, value: number, max: number, previousValue: number, snapshot: StatSnapshot) -> ()>
const statDepleted = NamedSignal.new() :: NamedSignal.Signal<(target: Instance, statId: StatId) -> ()>
const modifierChanged = NamedSignal.new() :: NamedSignal.Signal<(target: Instance, statId: StatId, modifierName: string, modifier: ModifierData?) -> ()>

const statsByTarget = {} :: { [Instance]: { [StatId]: RuntimeStat } }
const destroyingConnections = {} :: { [Instance]: RBXScriptConnection }
const activeRateStats = {} :: { RActiveRateStat }
const activeRateIndexByStat = {} :: { [RuntimeStat]: number }

local heartbeatConnection: RBXScriptConnection? = nil
local modifierToken = 0
local unregisterAll: (target: Instance) -> ()

const StatUtil = {}

StatUtil.changed = statChanged
StatUtil.depleted = statDepleted
StatUtil.modifierChanged = modifierChanged

const function assertStatId(statId: StatId)
    assert(statId ~= "", "[StatUtil] statId cannot be empty")
end

const function assertModifierName(modifierName: string)
    assert(modifierName ~= "", "[StatUtil] modifierName cannot be empty")
end

const function assertNumber(value: number, caller: string)
    assert(type(value) == "number" and value == value, `[StatUtil] {caller} must be a number`)
end

const function assertFiniteNumber(value: number, caller: string)
    assertNumber(value, caller)
    assert(value > -math.huge and value < math.huge, `[StatUtil] {caller} must be finite`)
end

const function assertNonNegative(value: number, caller: string)
    assertFiniteNumber(value, caller)
    assert(value >= 0, `[StatUtil] {caller} must be non-negative`)
end

const function assertMax(value: number)
    assertNumber(value, "max")
    assert(value > 0, "[StatUtil] max must be greater than zero")
end

const function assertOptionalFiniteNumber(value: number?, caller: string)
    if value == nil then
        return
    end

    assertFiniteNumber(value, caller)
end

const function getStatMap(target: Instance): { [StatId]: RuntimeStat }?
    return statsByTarget[target]
end

const function requireStat(target: Instance, statId: StatId, caller: string): RuntimeStat
    assertStatId(statId)

    const statMap = getStatMap(target)
    assert(statMap, `[StatUtil] {caller}: "{target.Name}" has no registered stats`)

    const data = statMap[statId]
    assert(data, `[StatUtil] {caller}: "{target.Name}" has no {statId} stat`)

    return data
end

const function copyModifier(modifier: ModifierSnapshotSource): ModifierData
    return {
        add = modifier.add,
        multiplier = modifier.multiplier,
        min = modifier.min,
        max = modifier.max,
        override = modifier.override,
        priority = modifier.priority,
        duration = modifier.duration,
    }
end

const function snapshotModifiers(modifiers: { [string]: RuntimeModifier }): { [string]: ModifierData }
    const snapshot = {}

    for modifierName, modifier in modifiers do
        snapshot[modifierName] = copyModifier(modifier)
    end

    return snapshot
end

const function snapshotStat(data: RuntimeStat): StatSnapshot
    return {
        baseValue = data.baseValue,
        value = data.value,
        max = data.max,
        rate = data.rate,
        modifiers = snapshotModifiers(data.modifiers),
    }
end

const function fireChanged(target: Instance, statId: StatId, data: RuntimeStat, previousValue: number)
    statChanged:Fire(target, statId, data.value, data.max, previousValue, snapshotStat(data))
end

const function fireDepleted(target: Instance, statId: StatId)
    statDepleted:Fire(target, statId)
end

const function fireModifierChanged(target: Instance, statId: StatId, modifierName: string, modifier: ModifierData?)
    modifierChanged:Fire(target, statId, modifierName, modifier)
end

const function stopTickerIfIdle()
    if heartbeatConnection == nil then
        return
    end

    if #activeRateStats > 0 then
        return
    end

    heartbeatConnection:Disconnect()
    heartbeatConnection = nil
end

const function removeActiveRateStat(data: RuntimeStat)
    const index = activeRateIndexByStat[data]
    if not index then
        return
    end

    const lastIndex = #activeRateStats
    const lastEntry = activeRateStats[lastIndex]
    activeRateStats[index] = lastEntry
    table.remove(activeRateStats)
    activeRateIndexByStat[data] = nil
    if index ~= lastIndex then
        activeRateIndexByStat[lastEntry.data] = index
    end
end

local setBaseValue: (target: Instance, statId: StatId, data: RuntimeStat, value: number) -> ()

const function ensureTicker()
    if heartbeatConnection then
        return
    end

    local accumulatedSeconds = 0
    const tickSeconds = 1 / TICK_RATE

	heartbeatConnection = RunService.Heartbeat:Connect(function(dt: number)
        accumulatedSeconds += dt
        if accumulatedSeconds < tickSeconds then
            return
        end
        const stepSeconds = accumulatedSeconds
        accumulatedSeconds = 0

        local index = 1
		while index <= #activeRateStats do
            const entry = activeRateStats[index]
            const data = entry.data
            if not (data.rate > 0 and data.baseValue >= data.max)
                and not (data.rate < 0 and data.baseValue <= 0)
            then
                setBaseValue(entry.target, entry.statId, data, data.baseValue + data.rate * stepSeconds)
            end

            -- Changed/depleted observers may unregister this stat or set its
            -- rate to zero. Swap-removal puts another entry at this index, so
            -- process that replacement before advancing.
            if activeRateStats[index] == entry then
                index += 1
            end
		end

    end)
end

const function refreshRateRegistration(target: Instance, statId: StatId, data: RuntimeStat)
    const canRateChangeValue = (data.rate > 0 and data.baseValue < data.max)
        or (data.rate < 0 and data.baseValue > 0)
    if not canRateChangeValue then
        removeActiveRateStat(data)
        stopTickerIfIdle()
        return
    end

    if not activeRateIndexByStat[data] then
        const entry = {
            target = target,
            statId = statId,
            data = data,
        }
        activeRateIndexByStat[data] = #activeRateStats + 1
        table.insert(activeRateStats, entry)
    end
    ensureTicker()
end

const function bindDestroyingCleanup(target: Instance)
    if destroyingConnections[target] then
        return
    end

    destroyingConnections[target] = target.Destroying:Connect(function()
        unregisterAll(target)
    end)
end

const function unbindDestroyingCleanup(target: Instance)
    if statsByTarget[target] then
        return
    end

    const connection = destroyingConnections[target]
    if not connection then
        return
    end

    connection:Disconnect()
    destroyingConnections[target] = nil
end

const function normalizeData(data: RegisterData?, defaultValue: number?, defaultMax: number?): RuntimeStat
    const max = if data and data.max ~= nil then data.max else defaultMax or DEFAULT_MAX
    assertMax(max)

    local baseValue = max
    if data and data.value ~= nil then
        baseValue = data.value
    elseif defaultValue ~= nil then
        baseValue = defaultValue
    end

    assertFiniteNumber(baseValue, "value")

    const rate = if data and data.rate ~= nil then data.rate else DEFAULT_RATE
    assertFiniteNumber(rate, "rate")

    return {
        baseValue = math.clamp(baseValue, 0, max),
        value = math.clamp(baseValue, 0, max),
        max = max,
        rate = rate,
        modifiers = {},
        cleanupBin = {},
        applyingBinding = false,
        writeValue = nil,
    }
end

const function normalizedModifier(modifierData: ModifierData): RuntimeModifier
    assertOptionalFiniteNumber(modifierData.add, "modifier.add")
    assertOptionalFiniteNumber(modifierData.multiplier, "modifier.multiplier")
    assertOptionalFiniteNumber(modifierData.min, "modifier.min")
    assertOptionalFiniteNumber(modifierData.max, "modifier.max")
    assertOptionalFiniteNumber(modifierData.override, "modifier.override")
    assertOptionalFiniteNumber(modifierData.priority, "modifier.priority")
    assertOptionalFiniteNumber(modifierData.duration, "modifier.duration")

    if modifierData.min ~= nil and modifierData.max ~= nil then
        assert(
            modifierData.min <= modifierData.max,
            "[StatUtil] modifier.min cannot be greater than modifier.max"
        )
    end

    if modifierData.duration ~= nil then
        assert(modifierData.duration > 0, "[StatUtil] modifier.duration must be greater than zero")
    end

    modifierToken += 1

    return {
        add = modifierData.add,
        multiplier = modifierData.multiplier,
        min = modifierData.min,
        max = modifierData.max,
        override = modifierData.override,
        priority = modifierData.priority,
        duration = modifierData.duration,
        token = modifierToken,
        clearThread = nil,
    }
end

const function computeModifiedValue(data: RuntimeStat, excludeName: string?): number
    local additive = 0
    local multiplier = 1
    local minimum: number? = nil
    local maximum: number? = nil
    local overrideValue: number? = nil
    local overridePriority = -math.huge

    for name, modifier in data.modifiers do
        if name == excludeName then
            continue
        end

        if modifier.add ~= nil then
            additive += modifier.add
        end

        if modifier.multiplier ~= nil then
            multiplier *= modifier.multiplier
        end

        if modifier.min ~= nil then
            minimum = if minimum == nil then modifier.min else math.max(minimum, modifier.min)
        end

        if modifier.max ~= nil then
            maximum = if maximum == nil then modifier.max else math.min(maximum, modifier.max)
        end

        if modifier.override ~= nil then
            const priority = if modifier.priority ~= nil then modifier.priority else 0
            if overrideValue == nil or priority >= overridePriority then
                overrideValue = modifier.override
                overridePriority = priority
            end
        end
    end

    local value = (data.baseValue + additive) * multiplier
    if minimum ~= nil then
        value = math.max(value, minimum)
    end

    if maximum ~= nil then
        value = math.min(value, maximum)
    end

    if overrideValue ~= nil then
        value = overrideValue
    end

    return math.clamp(value, 0, data.max)
end

const function writeBoundValue(data: RuntimeStat)
    const writeValue = data.writeValue
    if not writeValue then
        return
    end

    data.applyingBinding = true
    const ok, result = pcall(writeValue, data.value)
    data.applyingBinding = false
    assert(ok, result)
end

const function recomputeAndPublish(target: Instance, statId: StatId, data: RuntimeStat, forceChanged: boolean?)
    const previousValue = data.value
    data.value = computeModifiedValue(data)

    if data.value ~= previousValue then
        writeBoundValue(data)
    end

    if data.value ~= previousValue or forceChanged then
        fireChanged(target, statId, data, previousValue)

        if data.value <= 0 and previousValue > 0 then
            fireDepleted(target, statId)
        end
    end
end

setBaseValue = function(target: Instance, statId: StatId, data: RuntimeStat, value: number)
    assertFiniteNumber(value, "value")
    data.baseValue = math.clamp(value, 0, data.max)
    recomputeAndPublish(target, statId, data)
    -- A rate sleeps at either bound. Explicit spending/restoration wakes it
    -- again here without requiring callers to toggle the configured rate.
    refreshRateRegistration(target, statId, data)
end

const function isBoundWriteEcho(data: RuntimeStat, value: number): boolean
    return data.applyingBinding or math.abs(value - data.value) <= BOUND_WRITE_EPSILON
end

const function cancelModifierThread(modifier: RuntimeModifier)
    const clearThread = modifier.clearThread
    if not clearThread then
        return
    end

    task.cancel(clearThread)
    modifier.clearThread = nil
end

const function clearRuntime(data: RuntimeStat)
    for _, modifier in data.modifiers do
        cancelModifierThread(modifier)
    end

    table.clear(data.modifiers)
    CleanupUtil.empty(data.cleanupBin)

    const writeValue = data.writeValue
    if writeValue then
        data.applyingBinding = true
        const ok, result = pcall(writeValue, data.baseValue)
        data.applyingBinding = false
        assert(ok, result)
    end
end

local createHandle: (target: Instance, statId: StatId) -> StatHandle

--[=[
    @tag Shared
    @tag Cleanup

    register
    ========

    Registers a numeric stat on `target` in the current realm. The target owns
    lookup and Destroying cleanup; services that need broader ownership should
    keep their own handles and call `destroy`.

    @param target -- Instance that owns lookup and automatic Destroying cleanup.
    @param statId -- Stable id for this target's stat.
    @param data -- Optional base value, max, and signed per-second rate.
    @return StatHandle -- Frozen handle; `destroy` unregisters the stat.

    @error "DuplicateStat" -- Raised when the same target/statId pair already exists.
]=]
function StatUtil.register(target: Instance, statId: StatId, data: RegisterData?): StatHandle
    assertStatId(statId)

    const statMap = statsByTarget[target] or {}
    assert(not statMap[statId], `[StatUtil] {target.Name}.{statId} is already registered`)

    statMap[statId] = normalizeData(data, nil, DEFAULT_MAX)
    statsByTarget[target] = statMap
    bindDestroyingCleanup(target)
    refreshRateRegistration(target, statId, statMap[statId])

    return createHandle(target, statId)
end

--[=[
    @tag Shared
    @tag Cleanup

    wrapProperty
    ============

    Registers a stat on `target` and writes the effective value into one numeric
    property. External writes to that property become the new base value while
    active modifiers remain layered above it.

    @param target -- Instance that owns the stat and numeric property binding.
    @param propertyName -- Numeric property to read, observe, and write.
    @param statId -- Stable id for this target's stat.
    @param data -- Optional initial base value, max, and tick rate.
    @return StatHandle -- Frozen handle; `destroy` unregisters and restores the base value.

    @error "NonNumericProperty" -- Raised when the property is not numeric.
]=]
function StatUtil.wrapProperty(
    target: Instance,
    propertyName: string,
    statId: StatId,
    data: RegisterData?
): StatHandle
    assertStatId(statId)
    assert(propertyName ~= "", "[StatUtil] propertyName cannot be empty")

    const targetProperties = target :: any
    const currentValue = targetProperties[propertyName] :: number
    assertFiniteNumber(currentValue, `{target.Name}.{propertyName}`)

    const handle = StatUtil.register(target, statId, {
        value = if data and data.value ~= nil then data.value else currentValue,
        max = if data and data.max ~= nil then data.max else math.huge,
        rate = if data and data.rate ~= nil then data.rate else DEFAULT_RATE,
    })
    const runtime = requireStat(target, statId, "wrapProperty")

    runtime.writeValue = function(value: number)
        targetProperties[propertyName] = value
    end

    table.insert(runtime.cleanupBin, target:GetPropertyChangedSignal(propertyName):Connect(function()
        const newValue = targetProperties[propertyName] :: number
        assertFiniteNumber(newValue, `{target.Name}.{propertyName}`)

        if isBoundWriteEcho(runtime, newValue) then
            return
        end

        setBaseValue(target, statId, runtime, newValue)
    end))

    table.insert(runtime.cleanupBin, target.Destroying:Connect(function()
        if StatUtil.hasStat(target, statId) then
            StatUtil.unregister(target, statId)
        end
    end))

    writeBoundValue(runtime)

    return handle
end

--[=[
    @tag Shared
    @tag Attribute
    @tag Cleanup

    wrapAttribute
    =============

    Registers a stat on `target` and writes the effective value into one numeric
    attribute. External attribute writes become the new base value while active
    modifiers remain layered above it.

    @param target -- Instance that owns the stat and numeric attribute binding.
    @param attributeName -- Numeric attribute to read, observe, and write.
    @param statId -- Stable id for this target's stat.
    @param data -- Must include `value` when the attribute is absent.
    @return StatHandle -- Frozen handle; `destroy` unregisters and restores the base value.

    @error "MissingInitialValue" -- Raised when no numeric attribute or initial value exists.
]=]
function StatUtil.wrapAttribute(
    target: Instance,
    attributeName: string,
    statId: StatId,
    data: RegisterData?
): StatHandle
    assertStatId(statId)
    assert(attributeName ~= "", "[StatUtil] attributeName cannot be empty")

    const currentValue = target:GetAttribute(attributeName)
    local defaultValue: number? = nil
    if currentValue ~= nil then
        assert(type(currentValue) == "number", `[StatUtil] {target.Name}.{attributeName} must be numeric`)
        defaultValue = currentValue :: number
    end

    assert(
        defaultValue ~= nil or data and data.value ~= nil,
        `[StatUtil] wrapAttribute requires a numeric {target.Name}.{attributeName} attribute or initial data`
    )

    const handle = StatUtil.register(target, statId, {
        value = if data and data.value ~= nil then data.value else defaultValue,
        max = if data and data.max ~= nil then data.max else math.huge,
        rate = if data and data.rate ~= nil then data.rate else DEFAULT_RATE,
    })
    const runtime = requireStat(target, statId, "wrapAttribute")

    runtime.writeValue = function(value: number)
        target:SetAttribute(attributeName, value)
    end

    table.insert(runtime.cleanupBin, target:GetAttributeChangedSignal(attributeName):Connect(function()
        const newValue = target:GetAttribute(attributeName)
        assert(type(newValue) == "number", `[StatUtil] {target.Name}.{attributeName} must stay numeric`)

        if isBoundWriteEcho(runtime, newValue :: number) then
            return
        end

        setBaseValue(target, statId, runtime, newValue :: number)
    end))

    table.insert(runtime.cleanupBin, target.Destroying:Connect(function()
        if StatUtil.hasStat(target, statId) then
            StatUtil.unregister(target, statId)
        end
    end))

    writeBoundValue(runtime)

    return handle
end

--[=[
    @tag Shared
    @tag ValueObject
    @tag Cleanup

    wrapValue
    =========

    Registers a stat on a numeric ValueObject and writes the effective value back
    to `Value`. External Value writes become the new base value while active
    modifiers remain layered above it.

    @param valueObject -- ValueObject that owns the stat and Value binding.
    @param statId -- Stable id for this ValueObject's stat.
    @param data -- Optional initial base value, max, and tick rate.
    @return StatHandle -- Frozen handle; `destroy` unregisters and restores the base value.

    @error "NonNumericValue" -- Raised when Value is not numeric.
]=]
function StatUtil.wrapValue(
    valueObject: ValueBase,
    statId: StatId,
    data: RegisterData?
): StatHandle
    assertStatId(statId)

    const valueProperties = valueObject :: any
    const currentValue = valueProperties.Value :: number
    assertFiniteNumber(currentValue, `{valueObject.Name}.Value`)

    const handle = StatUtil.register(valueObject, statId, {
        value = if data and data.value ~= nil then data.value else currentValue,
        max = if data and data.max ~= nil then data.max else math.huge,
        rate = if data and data.rate ~= nil then data.rate else DEFAULT_RATE,
    })
    const runtime = requireStat(valueObject, statId, "wrapValue")

    runtime.writeValue = function(value: number)
        valueProperties.Value = value
    end

    table.insert(runtime.cleanupBin, valueObject:GetPropertyChangedSignal("Value"):Connect(function()
        const newValue = valueProperties.Value :: number
        assertFiniteNumber(newValue, `{valueObject.Name}.Value`)

        if isBoundWriteEcho(runtime, newValue) then
            return
        end

        setBaseValue(valueObject, statId, runtime, newValue)
    end))

    table.insert(runtime.cleanupBin, valueObject.Destroying:Connect(function()
        if StatUtil.hasStat(valueObject, statId) then
            StatUtil.unregister(valueObject, statId)
        end
    end))

    writeBoundValue(runtime)

    return handle
end

--[=[
    @tag Shared
    @tag Cleanup

    unregister
    ==========

    Removes one stat from a target, cancels modifier timers, disconnects wrapper
    observers, and restores bound properties/attributes/ValueObjects to their
    base value.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to remove.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.unregister(target: Instance, statId: StatId)
    requireStat(target, statId, "unregister")

    const statMap = statsByTarget[target]
    assert(statMap, `[StatUtil] unregister: "{target.Name}" has no registered stats`)

    const data = statMap[statId]
    removeActiveRateStat(data)
    statMap[statId] = nil

    if next(statMap) == nil then
        statsByTarget[target] = nil
    end

    clearRuntime(data)
    unbindDestroyingCleanup(target)
    stopTickerIfIdle()
end

--[=[
    @tag Shared
    @tag Cleanup

    unregisterAll
    =============

    Removes every stat owned by a target. Each stat is cleaned through
    `unregister`, so wrapper restoration and modifier timer cleanup still run.

    @param target -- Instance whose stats should be removed.
]=]
unregisterAll = function(target: Instance)
    const statMap = statsByTarget[target]
    if not statMap then
        return
    end

    const statIds = {}
    for statId in statMap do
        table.insert(statIds, statId)
    end

    for _, statId in statIds do
        if StatUtil.hasStat(target, statId) then
            StatUtil.unregister(target, statId)
        end
    end
end

StatUtil.unregisterAll = unregisterAll

--[=[
    @tag Shared

    hasStat
    =======

    Returns whether a target owns a stat id in this realm.

    @param target -- Instance to inspect.
    @param statId -- Stat id to check.
]=]
function StatUtil.hasStat(target: Instance, statId: StatId): boolean
    assertStatId(statId)

    const statMap = getStatMap(target)
    return statMap ~= nil and statMap[statId] ~= nil
end

--[=[
    @tag Shared

    get
    ===

    Returns a copy of the current stat snapshot so callers cannot mutate the
    runtime table directly.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to read.
    @return StatSnapshot -- Copy of base value, effective value, max, rate, and modifiers.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.get(target: Instance, statId: StatId): StatSnapshot
    return snapshotStat(requireStat(target, statId, "get"))
end

--[=[
    @tag Shared

    getValue
    ========

    Returns the effective value after modifiers and clamping.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to read.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.getValue(target: Instance, statId: StatId): number
    return requireStat(target, statId, "getValue").value
end

--[=[
    @tag Shared

    getValueExcluding
    =================

    The effective value with one named modifier left out, as if it were not
    installed. For a modifier that scales a stat off what the rest of the stat
    says: reading the value back with its own scale in it would feed the
    modifier its own output.

    @param modifierName -- A name with no modifier installed is fine; the
        answer is then the plain effective value.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.getValueExcluding(target: Instance, statId: StatId, modifierName: string): number
    assertModifierName(modifierName)

    return computeModifiedValue(requireStat(target, statId, "getValueExcluding"), modifierName)
end

--[=[
    @tag Shared
    @tag Cleanup

    observe
    =======

    Observes one target/statId pair and returns a cleanup function. The callback
    receives the current snapshot immediately, then fires again whenever the
    effective value changes.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to observe.
    @param callback -- Receives snapshot and previous effective value.
    @return () -> () -- Idempotent cleanup for the filtered changed connection.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.observe(
    target: Instance,
    statId: StatId,
    callback: StatObserver
): () -> ()
    const data = requireStat(target, statId, "observe")

    const connection = statChanged:Connect(function(
        changedTarget: Instance,
        changedStatId: StatId,
        _value: number,
        _max: number,
        previousValue: number,
        snapshot: StatSnapshot
    )
        if changedTarget ~= target or changedStatId ~= statId then
            return
        end

        callback(snapshot, previousValue)
    end)

    callback(snapshotStat(data), data.value)

    return function()
        connection:Disconnect()
    end
end

--[=[
    @tag Shared

    set
    ===

    Sets the base stat value. Modifiers remain layered on top.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to mutate.
    @param value -- New base value before modifiers.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.set(target: Instance, statId: StatId, value: number)
    const data = requireStat(target, statId, "set")
    setBaseValue(target, statId, data, value)
end

--[=[
    @tag Shared

    modify
    ======

    Adds a signed delta to the base stat value.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to mutate.
    @param delta -- Signed base value delta.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.modify(target: Instance, statId: StatId, delta: number)
    assertFiniteNumber(delta, "delta")

    const data = requireStat(target, statId, "modify")
    setBaseValue(target, statId, data, data.baseValue + delta)
end

--[=[
    @tag Shared

    setMax
    ======

    Sets the absolute clamp for the stat and clamps the base value into range.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to mutate.
    @param max -- New positive maximum value.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.setMax(target: Instance, statId: StatId, max: number)
    assertMax(max)

    const data = requireStat(target, statId, "setMax")
    if data.max == max then
        return
    end

    data.max = max
    data.baseValue = math.clamp(data.baseValue, 0, max)
    recomputeAndPublish(target, statId, data, true)
    refreshRateRegistration(target, statId, data)
end

--[=[
    @tag Shared

    setRate
    =======

    Sets the signed per-second base value rate. Positive values regenerate and
    negative values drain.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to mutate.
    @param rate -- Signed base value change per second.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.setRate(target: Instance, statId: StatId, rate: number)
    assertFiniteNumber(rate, "rate")

    const data = requireStat(target, statId, "setRate")
    if data.rate == rate then
        return
    end
    data.rate = rate
    refreshRateRegistration(target, statId, data)
end

--[=[
    @tag Shared

    trySpend
    ========

    Attempts to subtract from the base stat without overdrawing the effective
    value.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to spend from.
    @param amount -- Non-negative amount to subtract.
    @return boolean -- True when the spend succeeds.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.trySpend(target: Instance, statId: StatId, amount: number): boolean
    assertNonNegative(amount, "amount")

    const data = requireStat(target, statId, "trySpend")
    if data.value < amount then
        return false
    end

    setBaseValue(target, statId, data, data.baseValue - amount)
    return true
end

--[=[
    @tag Shared
    @tag Cleanup

    setModifier
    ===========

    Sets or replaces a named modifier. The returned cleanup only clears this
    exact modifier version, so stale cleanups cannot remove a newer modifier
    with the same name.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to modify.
    @param modifierName -- Stable id for this modifier layer.
    @param modifierData -- Modifier values to layer over the base stat.
    @return () -> () -- Idempotent cleanup for the installed modifier version.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.setModifier(
    target: Instance,
    statId: StatId,
    modifierName: string,
    modifierData: ModifierData
): () -> ()
    assertModifierName(modifierName)

    const data = requireStat(target, statId, "setModifier")
    const previousModifier = data.modifiers[modifierName]
    if previousModifier then
        cancelModifierThread(previousModifier)
    end

    const modifier = normalizedModifier(modifierData)
    data.modifiers[modifierName] = modifier

    if modifier.duration ~= nil then
        const installedToken = modifier.token
        modifier.clearThread = task.delay(modifier.duration, function()
            const statMap = statsByTarget[target]
            const activeData = if statMap then statMap[statId] else nil
            const activeModifier = if activeData then activeData.modifiers[modifierName] else nil
            if activeModifier and activeModifier.token == installedToken then
                activeModifier.clearThread = nil
                StatUtil.clearModifier(target, statId, modifierName)
            end
        end)
    end

    fireModifierChanged(target, statId, modifierName, copyModifier(modifier))
    recomputeAndPublish(target, statId, data)

    const cleanupToken = modifier.token
    return function()
        const statMap = statsByTarget[target]
        const activeData = if statMap then statMap[statId] else nil
        const activeModifier = if activeData then activeData.modifiers[modifierName] else nil
        if activeModifier and activeModifier.token == cleanupToken then
            StatUtil.clearModifier(target, statId, modifierName)
        end
    end
end

--[=[
    @tag Shared

    clearModifier
    =============

    Clears a named modifier. Missing modifiers are treated as an idempotent
    no-op for cleanup ergonomics.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to mutate.
    @param modifierName -- Modifier id to clear.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.clearModifier(target: Instance, statId: StatId, modifierName: string)
    assertModifierName(modifierName)

    const data = requireStat(target, statId, "clearModifier")
    const modifier = data.modifiers[modifierName]
    if not modifier then
        return
    end

    cancelModifierThread(modifier)
    data.modifiers[modifierName] = nil
    fireModifierChanged(target, statId, modifierName, nil)
    recomputeAndPublish(target, statId, data)
end

--[=[
    @tag Shared

    clearModifiers
    ==============

    Clears every modifier on a stat.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id whose modifiers should be cleared.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.clearModifiers(target: Instance, statId: StatId)
    const data = requireStat(target, statId, "clearModifiers")
    const modifierNames = {}

    for modifierName in data.modifiers do
        table.insert(modifierNames, modifierName)
    end

    for _, modifierName in modifierNames do
        StatUtil.clearModifier(target, statId, modifierName)
    end
end

--[=[
    @tag Shared

    hasModifier
    ===========

    Returns whether a stat currently has the named modifier.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to inspect.
    @param modifierName -- Modifier id to check.
    @return boolean -- True when the modifier is currently active.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.hasModifier(target: Instance, statId: StatId, modifierName: string): boolean
    assertModifierName(modifierName)

    const data = requireStat(target, statId, "hasModifier")
    return data.modifiers[modifierName] ~= nil
end

--[=[
    @tag Shared

    getModifiers
    ============

    Returns a copy of all active modifier data.

    @param target -- Instance that owns the stat.
    @param statId -- Stat id to inspect.
    @return { [string]: ModifierData } -- Copy of active modifiers keyed by modifier id.

    @error "MissingStat" -- Raised when the target/statId pair is not registered.
]=]
function StatUtil.getModifiers(target: Instance, statId: StatId): { [string]: ModifierData }
    return snapshotModifiers(requireStat(target, statId, "getModifiers").modifiers)
end

createHandle = function(target: Instance, statId: StatId): StatHandle
    const changed = NamedSignal.new() :: NamedSignal.Signal<StatObserver>
    const runtime = requireStat(target, statId, "createHandle")
    table.insert(runtime.cleanupBin, StatUtil.observe(target, statId, function(snapshot: StatSnapshot, previousValue: number)
        changed:Fire(snapshot, previousValue)
    end))
    table.insert(runtime.cleanupBin, function()
        changed:Destroy()
    end)

    const handle = {
        target = target,
        statId = statId,
        changed = changed,
    } :: StatHandle

    function handle.get(): StatSnapshot
        return StatUtil.get(target, statId)
    end

    function handle.getValue(): number
        return StatUtil.getValue(target, statId)
    end

    function handle.observe(callback: StatObserver): () -> ()
        const connection = changed:Connect(callback)
        const snapshot = StatUtil.get(target, statId)
        callback(snapshot, snapshot.value)

        return function()
            connection:Disconnect()
        end
    end

    function handle.set(value: number)
        StatUtil.set(target, statId, value)
    end

    function handle.modify(delta: number)
        StatUtil.modify(target, statId, delta)
    end

    function handle.setMax(max: number)
        StatUtil.setMax(target, statId, max)
    end

    function handle.setRate(rate: number)
        StatUtil.setRate(target, statId, rate)
    end

    function handle.trySpend(amount: number): boolean
        return StatUtil.trySpend(target, statId, amount)
    end

    function handle.setModifier(modifierName: string, modifierData: ModifierData): () -> ()
        return StatUtil.setModifier(target, statId, modifierName, modifierData)
    end

    function handle.clearModifier(modifierName: string)
        if StatUtil.hasStat(target, statId) then
            StatUtil.clearModifier(target, statId, modifierName)
        end
    end

    function handle.clearModifiers()
        if StatUtil.hasStat(target, statId) then
            StatUtil.clearModifiers(target, statId)
        end
    end

    function handle.hasModifier(modifierName: string): boolean
        if not StatUtil.hasStat(target, statId) then
            return false
        end

        return StatUtil.hasModifier(target, statId, modifierName)
    end

    function handle.getModifiers(): { [string]: ModifierData }
        if not StatUtil.hasStat(target, statId) then
            return {}
        end

        return StatUtil.getModifiers(target, statId)
    end

    function handle.destroy()
        if StatUtil.hasStat(target, statId) then
            StatUtil.unregister(target, statId)
        end
    end

    return table.freeze(handle)
end

return StatUtil
