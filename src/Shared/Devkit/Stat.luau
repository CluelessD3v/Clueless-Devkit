--!strict
--[[
    Stat (Shared)
    =============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    A stat is a number several things can change independently. Say
    getting hit slows you down and you recover two points of speed per
    second. What happens if you step in mud halfway through recovery?

        const speed = Devkit.Stat.new(16)
        bin.speed = speed.destroy
        bin.movement = speed.value.Observe(applySpeed)

        speed.setModifier("Bounds", { min = 0, max = 16 })
        speed.modify(-8)
        const stopRecovery = speed.setModifier("Recovery", { rate = 2 })
        const leaveMud = speed.setModifier("Mud", { multiplier = 0.5 })

    After two seconds the base is 12 and you're moving at 6. Call
    leaveMud() and you're back at 12. Call stopRecovery() and you keep
    the four points you recovered. You can remove the bounds the same
    way, or call speed.clearModifier("Bounds").
]]

const NamedSignal = require(script.Parent.NamedSignal)
const ObservableUtil = require(script.Parent.ObservableUtil)
const ObservableValue = require(script.Parent.ObservableValue)

export type StatModifierInfo = {
    read add: number?,
    read multiplier: number?,
    read rate: number?,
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
    read depleted: NamedSignal.Signal<() -> ()>,
    read modify: (delta: number) -> (),
    read trySpend: (cost: number) -> boolean,
    read getRate: () -> number,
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

const DISPLAY_INTERVAL = 1 / 30
const Stat = {}

--[=[
    @private

    combine
    =======

    Rates add together. Work out the total and the order of operations
    when a modifier changes so reading the stat doesn't walk the list.
]=]
const function combine(modifiers: Modifiers)
    local bonus, factor, rate = 0, 1, 0
    local floor, ceiling = -math.huge, math.huge
    local winner, priority = "", -math.huge
    local override: number? = nil

    for name, info in modifiers do
        assert(name ~= "", "[Stat] expected a modifier name")
        for field, value in info :: { [string]: number } do
            assert(math.abs(value) < math.huge, `[Stat] {name}.{field} must be finite`)
        end
        if info.min and info.max then
            assert(info.min <= info.max, `[Stat] {name}.min exceeds max`)
        end
        rate += info.rate or 0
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
    assert(math.abs(rate) < math.huge, "[Stat] combined rate must be finite")
    return {
        rate = rate,
        bonus = bonus,
        factor = factor,
        floor = math.min(floor, ceiling),
        ceiling = ceiling,
        override = override,
    }
end

const function effective(base: number, rules: typeof(combine({}))): number
    const result = rules.override or math.clamp((base + rules.bonus) * rules.factor, rules.floor, rules.ceiling)
    assert(math.abs(result) < math.huge, "[Stat] result must be finite")
    return result
end

--[=[
    calculate
    =========

    Add the bonuses to the base, then multiply by each factor. For
    example, Sharpness adds 20 before Strength multiplies 120 by 1.5.

        const damage = Devkit.Stat.calculate(100, {
            Sharpness = { add = 20 },
            Strength = { multiplier = 1.5 },
        }) -- 180

    Bounds limit both the starting balance and the result. The highest
    floor and lowest ceiling win. If they conflict, the ceiling wins.
    An override replaces the result outright. Higher priority wins, then
    the first name alphabetically. A preview doesn't advance time.
]=]
function Stat.calculate(base: number, modifiers: Modifiers): number
    assert(math.abs(base) < math.huge, "[Stat.calculate] base must be finite")
    const rules = combine(modifiers)
    return effective(math.clamp(base, rules.floor, rules.ceiling), rules)
end

--[=[
    @tag Cleanup

    new
    ===

    Start with a number. Add bounds, a rate or a temporary effect when
    you need one. Use getBase() for the balance and value.Value for the
    result after bonuses, multipliers and overrides.

        const stamina = Devkit.Stat.new(50)
        bin.stamina = stamina.destroy
        stamina.setModifier("Bounds", { min = 0, max = 100 })
        bin.empty = stamina.depleted:Connect(stopSprinting)
        bin.sprint = stamina.setModifier("Sprint", { rate = -5 })

    A stat has no bounds by default. Depleted fires when the base crosses
    from positive to zero or below. A stun that overrides your speed to
    zero doesn't spend any stamina.

    @return IStat -- Put stat.destroy in the owner's cleanup bin.
]=]
function Stat.new(base: number): IStat
    assert(math.abs(base) < math.huge, "[Stat.new] base must be finite")
    local modifiers: Modifiers = {}
    local rules = combine(modifiers)
    const value = ObservableValue.new(base)
    const depleted = NamedSignal.new() :: NamedSignal.Signal<() -> ()>
    const watchers: { [string]: ObservableValue.ObservableValue<StatModifierInfo?> } = {}
    const deadlines: { [string]: number } = {}
    local updatedAt = os.clock()
    local expiresAt = math.huge
    local timer: thread? = nil
    local destroyed = false
    local observing = false

    const function sample(now: number): number
        return math.clamp(base + (now - updatedAt) * rules.rate, rules.floor, rules.ceiling)
    end

    const function nextExpiry(): number
        local earliest = math.huge
        for _, deadline in deadlines do
            earliest = math.min(earliest, deadline)
        end
        return earliest
    end

    --[=[
        @private

        settle
        ======

        A timer can run late. If a three-second poison wore off between
        frames, charge exactly three seconds, then use the remaining
        effects for the time since it wore off.
    ]=]
    const function settle(now: number): boolean
        local emptied = false
        while expiresAt <= now do
            const current = sample(expiresAt)
            for name, deadline in deadlines do
                if deadline == expiresAt then
                    deadlines[name] = nil
                    modifiers[name] = nil
                end
            end
            updatedAt = expiresAt
            expiresAt = nextExpiry()
            rules = combine(modifiers)
            const nextBase = math.clamp(current, rules.floor, rules.ceiling)
            emptied = emptied or (base > 0 and nextBase <= 0)
            base = nextBase
        end
        const current = sample(now)
        emptied = emptied or (base > 0 and current <= 0)
        updatedAt, base = now, current
        return emptied
    end

    local wake: () -> ()

    --[=[
        @private

        schedule
        ========

        One timer handles the next expiry or zero crossing. A displayed
        stat also needs intermediate values while it's moving. The clock
        determines the amount; the refresh interval only affects display.
    ]=]
    const function schedule()
        if timer then
            task.cancel(timer)
            timer = nil
        end
        const now = os.clock()
        local delay = expiresAt - now
        if rules.rate < 0 and base > 0 and rules.floor <= 0 then
            delay = math.min(delay, base / -rules.rate - (now - updatedAt))
        end
        const moving = (rules.rate > 0 and base < rules.ceiling)
            or (rules.rate < 0 and base > rules.floor)
        if observing and moving and not rules.override and rules.factor ~= 0 then
            delay = math.min(delay, DISPLAY_INTERVAL)
        end
        if delay < math.huge then
            timer = task.delay(math.max(delay, 0), wake)
        end
    end

    const function publish(emptied: boolean, changedModifiers: boolean)
        schedule()

        value.Value = effective(base, rules)
        if changedModifiers then
            for name, watcher in watchers do
                watcher.Value = modifiers[name]
            end
        end
        if emptied and not destroyed then
            depleted:Fire()
        end
    end

    wake = function()
        timer = nil
        const now = os.clock()
        const expired = now >= expiresAt
        publish(settle(now), expired)
    end

    NamedSignal.onActivity(value.Changed, function(active: boolean)
        if destroyed then
            return
        end
        observing = active
        if active then
            -- Start the first listener at the balance when it connected.
            value(effective(sample(os.clock()), rules))
        end
        schedule()
    end)

    -- A read can beat a scheduled expiry to the same frame.
    const function sync(): number
        assert(not destroyed, "[Stat] stat was destroyed")
        const now = os.clock()
        if now >= expiresAt then
            publish(settle(now), true)
            assert(not destroyed, "[Stat] stat was destroyed during expiry")
            return os.clock()
        end
        return now
    end

    const function getBase(): number
        return sample(sync())
    end

    const function observe(callback: ValueListener, skip: boolean?)
        assert(type(callback) == "function", "[Stat.Observe] expected a callback")
        assert(skip == nil or type(skip) == "boolean", "[Stat.Observe] skip must be a boolean")
        return ObservableUtil.observableChanged({
            Value = effective(getBase(), rules),
            Changed = value.Changed,
        }, callback, skip)
    end

    const result = table.freeze(setmetatable({
        Observe = observe,
        Changed = value.Changed,
    }, {
        __index = function(_, key: string): number?
            if key == "Value" then
                return effective(getBase(), rules)
            end
            return nil
        end,
    })) :: StatValue

    const function getRate(): number
        sync()
        return rules.rate
    end

    const function write(now: number, amount: number)
        const nextBase = math.clamp(amount, rules.floor, rules.ceiling)
        effective(nextBase, rules)
        const emptied = settle(now)
        const spentLast = base > 0 and nextBase <= 0
        base = nextBase
        publish(emptied or spentLast, false)
    end

    -- Set the balance without removing any modifiers.
    const function setBase(amount: number)
        assert(math.abs(amount) < math.huge, "[Stat.setBase] base must be finite")
        write(sync(), amount)
    end

    -- Use modify when a gain or loss can stop at either bound.
    const function modify(delta: number)
        assert(math.abs(delta) < math.huge, "[Stat.modify] delta must be finite")
        const now = sync()
        write(now, sample(now) + delta)
    end

    --[=[
        trySpend
        ========

        Spend from the base. If you have 50 points and a ×2 bonus, spending
        30 leaves 20 on the balance and 40 on display. The bonus can't pay
        for a second purchase.

        @return boolean -- False if the cost would take you below zero
            or below a higher minimum. A failed spend leaves the balance alone.
    ]=]
    const function trySpend(cost: number): boolean
        assert(cost >= 0 and cost < math.huge, "[Stat.trySpend] invalid cost")
        const now = sync()
        const remaining = sample(now) - cost
        if remaining < math.max(0, rules.floor) then
            return false
        end
        write(now, remaining)
        return true
    end

    --[=[
        @private

        replace
        =======

        Settle time under the old rules before installing the new ones.
        Check the replacement first so a bad refresh can't cancel a timer.
    ]=]
    const function replace(now: number, name: string, info: StatModifierInfo?)
        const nextModifiers = table.clone(modifiers)
        nextModifiers[name] = info
        const nextRules = combine(nextModifiers)
        const nextBase = math.clamp(sample(now), nextRules.floor, nextRules.ceiling)
        effective(nextBase, nextRules)

        const emptied = settle(now)
        const capped = base > 0 and nextBase <= 0
        modifiers, rules, base = nextModifiers, nextRules, nextBase
        deadlines[name] = if info and info.duration then now + info.duration else nil
        expiresAt = nextExpiry()
        publish(emptied or capped, true)
    end

    --[=[
        @tag Cleanup

        setModifier
        ===========

        One name can affect several things. Here poison slows you down
        and drains four points of base speed a second. If you're already
        recovering two per second, you'll lose two per second instead.

            bin.poison = speed.setModifier("Poison", {
                multiplier = 0.8,
                rate = -4,
                duration = 10,
            })

        A second poison replaces the first and restarts its timer.
        Bounds clamp the balance immediately. Removing a cap doesn't
        refund the excess.

        @param info -- Copied on assignment. Duration is in seconds.
        @return () -> () -- Removes only this version, even if the name is reused.
    ]=]
    const function setModifier(name: string, info: StatModifierInfo): () -> ()
        assert(not info.duration or info.duration > 0, "[Stat.setModifier] duration must be positive")
        const installed = table.freeze(table.clone(info))
        replace(sync(), name, installed)
        return function()
            if modifiers[name] ~= installed then
                return
            end
            const now = sync()
            if modifiers[name] == installed then
                replace(now, name, nil)
            end
        end
    end

    -- Missing modifiers are fine. The timer might have removed one first.
    const function clearModifier(name: string)
        if modifiers[name] then
            const now = sync()
            if modifiers[name] then
                replace(now, name, nil)
            end
        end
    end

    --[=[
        clearModifiers
        ==============

        Keep the balance earned so far and remove all effects in one step.
        Listeners won't see a different speed for every modifier removed.
    ]=]
    const function clearModifiers()
        if not next(modifiers) then
            return
        end
        const emptied = settle(os.clock())
        table.clear(modifiers)
        table.clear(deadlines)
        expiresAt = math.huge
        rules = combine(modifiers)
        publish(emptied, true)
    end

    const function hasModifier(name: string): boolean
        sync()
        return modifiers[name] ~= nil
    end

    const function getModifier(name: string): StatModifierInfo?
        sync()
        return modifiers[name]
    end

    -- The entries are frozen. Editing the returned list won't affect the stat.
    const function getModifiers(): Modifiers
        sync()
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
        sync()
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
        if timer then
            task.cancel(timer)
            timer = nil
        end
        table.clear(deadlines)
        table.clear(modifiers)
        for _, watcher in watchers do
            watcher.Destroy()
        end
        table.clear(watchers)
        value.Destroy()
        depleted:Destroy()
    end

    return table.freeze({
        value = result,
        depleted = depleted,
        modify = modify,
        trySpend = trySpend,
        getRate = getRate,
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
