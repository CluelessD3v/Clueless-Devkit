--!strict
--[[
    Resource (Shared)
    =================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    A resource is an amount you can spend and recover, like stamina.
    With five points per second, waiting two seconds buys you ten points.
    We only need to know how much you had and when you last spent it.

        const stamina = Devkit.Resource.new({ value = 50, max = 100, rate = 5 })
        bin.stamina = stamina.destroy

        if stamina.trySpend(20) then
            dash()
        end

    Use getValue() when you need the current amount. Reading it doesn't
    start a loop or change the time of the last spend.
]]

const NamedSignal = require(script.Parent.NamedSignal)

export type ResourceInfo = {
    max: number,
    value: number?,
    rate: number?,
}

export type IResource = {
    read depleted: NamedSignal.Signal<() -> ()>,
    read getValue: () -> number,
    read getMax: () -> number,
    read getRate: () -> number,
    read set: (amount: number) -> (),
    read modify: (delta: number) -> (),
    read setMax: (maximum: number, previous: number?) -> (),
    read setRate: (rate: number, previous: number?) -> (),
    read trySpend: (cost: number) -> boolean,
    read destroy: () -> (),
}

const Resource = {}

--[=[
    @tag Cleanup

    new
    ===

    A resource starts full unless you give it a value. Positive rates
    replenish it, negative rates drain it. Both are in units per second.

        bin.empty = stamina.depleted:Connect(stopSprinting)
        stamina.setRate(-10)

    A drain schedules one wake-up for when you'll run out. If you
    spend the last point first, depleted fires then instead.

    @param info -- Max must be finite and nonnegative. Rate defaults to zero.
    @return IResource -- Put resource.destroy in the owner's cleanup bin.
]=]
function Resource.new(info: ResourceInfo): IResource
    local maximum = info.max
    local amount = info.value or maximum
    local rate = info.rate or 0
    assert(maximum >= 0 and maximum < math.huge, "[Resource.new] invalid maximum")
    assert(math.abs(amount) < math.huge, "[Resource.new] value must be finite")
    assert(math.abs(rate) < math.huge, "[Resource.new] rate must be finite")
    amount = math.clamp(amount, 0, maximum)

    const depleted = NamedSignal.new() :: NamedSignal.Signal<() -> ()>
    local updatedAt = os.clock()
    local timer: thread? = nil
    local destroyed = false

    const function sample(now: number): number
        assert(not destroyed, "[Resource] resource was destroyed")
        return math.clamp(amount + (now - updatedAt) * rate, 0, maximum)
    end

    --[=[
        @private

        commit
        ======

        A drain can reach zero between frames, before its timer runs.
        Count that crossing even if the next write refills the resource.
        Update the clock and timer before a listener can spend again.
    ]=]
    const function commit(now: number, current: number, nextAmount: number)
        const expired = amount > 0 and current == 0
        if timer then
            task.cancel(timer)
            timer = nil
        end
        amount = math.clamp(nextAmount, 0, maximum)
        updatedAt = now
        if rate < 0 and amount > 0 then
            timer = task.delay(amount / -rate, function()
                timer = nil
                const timeNow = os.clock()
                commit(timeNow, sample(timeNow), 0)
            end)
        end

        if expired or (current > 0 and amount == 0) then
            depleted:Fire()
        end
    end

    commit(updatedAt, amount, amount)

    const function getValue(): number
        return sample(os.clock())
    end

    const function getMax(): number
        return maximum
    end

    const function getRate(): number
        return rate
    end

    const function set(nextAmount: number)
        assert(math.abs(nextAmount) < math.huge, "[Resource.set] value must be finite")
        const now = os.clock()
        commit(now, sample(now), nextAmount)
    end

    -- Use modify for gains and losses that can stop at either bound.
    const function modify(delta: number)
        assert(math.abs(delta) < math.huge, "[Resource.modify] delta must be finite")
        const now = os.clock()
        const current = sample(now)
        commit(now, current, current + delta)
    end

    --[=[
        setMax
        ======

        Raising the cap doesn't refill the resource. Lowering it discards
        any excess. If equipment changes the cap, you can wire it up once:

            bin.cap = maxStamina.value.Observe(stamina.setMax)
    ]=]
    const function setMax(nextMax: number, _previous: number?)
        assert(nextMax >= 0 and nextMax < math.huge, "[Resource.setMax] invalid maximum")
        const now = os.clock()
        const current = sample(now)
        maximum = nextMax
        commit(now, current, current)
    end

    --[=[
        setRate
        =======

        Settle the elapsed time at the old rate first. Equipping boots
        now won't grant you faster regeneration for the last ten seconds.

            bin.regen = regeneration.value.Observe(stamina.setRate)
    ]=]
    const function setRate(nextRate: number, _previous: number?)
        assert(math.abs(nextRate) < math.huge, "[Resource.setRate] rate must be finite")
        const now = os.clock()
        const current = sample(now)
        rate = nextRate
        commit(now, current, current)
    end

    --[=[
        trySpend
        ========

        Check and subtract the cost at the same instant. If you can't
        afford it, keep what you have and return false.

        @param cost -- A finite, nonnegative amount.
    ]=]
    const function trySpend(cost: number): boolean
        assert(cost >= 0 and cost < math.huge, "[Resource.trySpend] invalid cost")
        const now = os.clock()
        const current = sample(now)
        if current < cost then
            return false
        end
        commit(now, current, current - cost)
        return true
    end

    --[=[
        @tag Cleanup

        destroy
        =======

        Cancel a pending drain and disconnect depletion listeners.
        Calling destroy twice is safe.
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
        depleted:Destroy()
    end

    return table.freeze({
        depleted = depleted,
        getValue = getValue,
        getMax = getMax,
        getRate = getRate,
        set = set,
        modify = modify,
        setMax = setMax,
        setRate = setRate,
        trySpend = trySpend,
        destroy = destroy,
    })
end

return Resource
