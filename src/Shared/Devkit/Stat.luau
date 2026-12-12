--!strict
--[[
    Stat (Shared)
    =============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    A stat is a number several things can change independently. Say
    you're sprinting through mud. When you leave the mud, you want to
    keep sprinting. What speed should the mud script restore?

        const speed = Devkit.Stat.new(16)
        bin.speed = speed.destroy
        bin.movement = speed.value.Observe(applySpeed)

        const stopSprinting = speed.setModifier("Sprint", { multiplier = 1.5 })
        const leaveMud = speed.setModifier("Mud", { multiplier = 0.5 })

        leaveMud()      -- 12 to 24
        stopSprinting() -- 24 to 16

    The mud script only has to remove its own modifier. If you just want
    the number once, you can pass the same modifiers to Stat.calculate.
]]

const NamedSignal = require(script.Parent.NamedSignal)
const ObservableValue = require(script.Parent.ObservableValue)

export type StatModifierInfo = {
    read add: number?,
    read multiplier: number?,
    read min: number?,
    read max: number?,
    read override: number?,
    read priority: number?,
    read duration: number?,
}

type Modifiers = { [string]: StatModifierInfo }
type ValueListener = (current: number, previous: number?) -> ()
type ModifierListener = (current: StatModifierInfo?, previous: StatModifierInfo?) -> ()

type StatValue = {
    read Value: number,
    read Changed: NamedSignal.Signal<ValueListener>,
    read Observe: (callback: ValueListener, skip: boolean?) -> NamedSignal.Connection<ValueListener>,
}

export type IStat = {
    read value: StatValue,
    read getBase: () -> number,
    read setBase: (base: number) -> (),
    read setModifier: (name: string, info: StatModifierInfo) -> () -> (),
    read clearModifier: (name: string) -> (),
    read clearModifiers: () -> (),
    read hasModifier: (name: string) -> boolean,
    read getModifier: (name: string) -> StatModifierInfo?,
    read getModifiers: () -> Modifiers,
    read observeModifier: (name: string, callback: ModifierListener, skip: boolean?) -> NamedSignal.Connection<ModifierListener>,
    read destroy: () -> (),
}

const Stat = {}

--[=[
    calculate
    =========

    Add the bonuses to the base, then multiply by each factor. For
    example, Sharpness adds 20 before Strength multiplies 120 by 1.5.

        const damage = Devkit.Stat.calculate(100, {
            Sharpness = { add = 20 },
            Strength = { multiplier = 1.5 },
        }) -- 180

    The highest floor and lowest ceiling apply to the result, in that
    order. An override replaces it outright. Higher priority wins, then
    the first name alphabetically. A duration only matters to a live stat.
]=]
function Stat.calculate(base: number, modifiers: Modifiers): number
    assert(math.abs(base) < math.huge, "[Stat.calculate] base must be finite")
    local bonus, factor = 0, 1
    local floor, ceiling = -math.huge, math.huge
    local winner, priority = "", -math.huge
    local override: number? = nil

    for name, info in modifiers do
        assert(name ~= "", "[Stat.calculate] expected a modifier name")
        for field, value in info :: { [string]: number } do
            assert(math.abs(value) < math.huge, `[Stat.calculate] {name}.{field} must be finite`)
        end
        if info.min and info.max then
            assert(info.min <= info.max, `[Stat.calculate] {name}.min exceeds max`)
        end
        bonus += info.add or 0
        factor *= info.multiplier or 1
        floor = math.max(floor, info.min or -math.huge)
        ceiling = math.min(ceiling, info.max or math.huge)

        const rank = info.priority or 0
        if info.override ~= nil and (rank > priority or (rank == priority and name < winner)) then
            override = info.override
            winner, priority = name, rank
        end
    end

    const result = override or math.min(ceiling, math.max(floor, (base + bonus) * factor))
    assert(math.abs(result) < math.huge, "[Stat.calculate] result must be finite")
    return result
end

--[=[
    @tag Cleanup

    new
    ===

    Start with a base value. Read `stat.value.Value` for the result, or
    use `stat.value.Observe(callback)` to follow it as modifiers come and go.
    Changing the base keeps all the modifiers in place.

    @return IStat -- Put stat.destroy in the owner's cleanup bin.
]=]
function Stat.new(base: number): IStat
    local modifiers: Modifiers = {}
    const value = ObservableValue.new(Stat.calculate(base, modifiers))
    const watchers: { [string]: ObservableValue.ObservableValue<StatModifierInfo?> } = {}
    const timers: { [string]: thread } = {}
    local destroyed = false

    -- Only expose the result. Writing it directly would bypass the modifiers.
    const result = table.freeze(setmetatable({
        Observe = value.Observe,
        Changed = value.Changed,
    }, {
        __index = function(_, key: string): number?
            if key == "Value" then
                return value.Value
            end
            return nil
        end,
    })) :: StatValue

    const function getBase(): number
        return base
    end

    const function setBase(nextBase: number)
        assert(not destroyed, "[Stat.setBase] stat was destroyed")
        const nextValue = Stat.calculate(nextBase, modifiers)
        base = nextBase
        value.Value = nextValue
    end

    --[=[
        @private

        replace
        =======

        Check the new calculation before canceling the old timer. A failed
        replacement shouldn't leave a three-second stun on you forever.
    ]=]
    const function replace(name: string, info: StatModifierInfo?)
        const nextModifiers = table.clone(modifiers)
        nextModifiers[name] = info
        const nextValue = Stat.calculate(base, nextModifiers)

        if timers[name] then
            task.cancel(timers[name])
            timers[name] = nil
        end
        modifiers = nextModifiers
        if info and info.duration then
            timers[name] = task.delay(info.duration, function()
                timers[name] = nil
                replace(name, nil)
            end)
        end

        value.Value = nextValue
        -- A value listener may have replaced this modifier again.
        const watcher = watchers[name]
        if watcher and modifiers[name] == info then
            watcher.Value = info
        end
    end

    --[=[
        @tag Cleanup

        setModifier
        ===========

        Give each source a name. Reusing it replaces the modifier and
        restarts its timer, so a second stun refreshes the first.

            bin.stun = speed.setModifier("Stun", {
                override = 0,
                priority = 100,
                duration = 3,
            })

        @param info -- Copied on assignment. Duration is in seconds.
        @return () -> () -- Removes only this version, even if the name is reused.
    ]=]
    const function setModifier(name: string, info: StatModifierInfo): () -> ()
        assert(not destroyed, "[Stat.setModifier] stat was destroyed")
        assert(not info.duration or info.duration > 0, "[Stat.setModifier] duration must be positive")
        const installed = table.freeze(table.clone(info))
        replace(name, installed)
        return function()
            if modifiers[name] == installed then
                replace(name, nil)
            end
        end
    end

    -- Missing modifiers are fine. The timer might have removed one first.
    const function clearModifier(name: string)
        if modifiers[name] then
            replace(name, nil)
        end
    end

    --[=[
        clearModifiers
        ==============

        Return to the base in one step. Listeners won't see a different
        speed for every modifier you removed.
    ]=]
    const function clearModifiers()
        if not next(modifiers) then
            return
        end
        const previous = modifiers
        modifiers = {}
        for _, timer in timers do
            task.cancel(timer)
        end
        table.clear(timers)
        value.Value = base
        for name in previous do
            const watcher = watchers[name]
            if watcher and not modifiers[name] then
                watcher.Value = nil
            end
        end
    end

    const function hasModifier(name: string): boolean
        return modifiers[name] ~= nil
    end

    const function getModifier(name: string): StatModifierInfo?
        return modifiers[name]
    end

    -- The entries are frozen. Editing the returned list won't affect the stat.
    const function getModifiers(): Modifiers
        return table.clone(modifiers)
    end

    --[=[
        @tag Cleanup
        @yields

        observeModifier
        ===============

        If you leave the mud while stunned, your speed is still zero.
        Watch the modifier itself to know when to hide the mud icon.

            bin.mud = speed.observeModifier("Mud", function(modifier)
                mudIcon.Visible = modifier ~= nil
            end)

        @param skip -- Pass true to skip the initial call.
        @return Connection -- Disconnect it when the icon goes away.
    ]=]
    const function observeModifier(name: string, callback: ModifierListener, skip: boolean?)
        assert(not destroyed, "[Stat.observeModifier] stat was destroyed")
        assert(name ~= "", "[Stat.observeModifier] expected a modifier name")
        const watcher = watchers[name] or ObservableValue.new(modifiers[name] :: StatModifierInfo?)
        watchers[name] = watcher
        return watcher.Observe(callback, skip)
    end

    --[=[
        @tag Cleanup

        destroy
        =======

        Stop all timers and disconnect listeners without firing a final
        change. Cleanup functions you've handed out are safe to call later.
    ]=]
    const function destroy()
        if destroyed then
            return
        end
        destroyed = true
        for _, timer in timers do
            task.cancel(timer)
        end
        table.clear(timers)
        table.clear(modifiers)
        for _, watcher in watchers do
            watcher.Destroy()
        end
        table.clear(watchers)
        value.Destroy()
    end

    return table.freeze({
        value = result,
        getBase = getBase,
        setBase = setBase,
        setModifier = setModifier,
        clearModifier = clearModifier,
        clearModifiers = clearModifiers,
        hasModifier = hasModifier,
        getModifier = getModifier,
        getModifiers = getModifiers,
        observeModifier = observeModifier,
        destroy = destroy,
    })
end

return Stat
