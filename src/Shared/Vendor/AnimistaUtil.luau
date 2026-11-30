--[[
    Animista (Shared)
    =================
    Author: Clueless_Dev (1761758398)
    Updated: 17/05/26

    So I tried to build a proper UI animation system — prefabs, recycling,
    the whole thing. Turns out Tweens in Roblox are not recyclable the way
    CSS transitions or anime.js keyframes are. You can't just re-target one;
    you make a new one every time. And honestly? That's fine. We're not
    composing complex timelines here... We're animating a property from A to B,
    maybe on a loop, and we do it constantly. The real problem isn't recycling,
    it's the overhead: the seven-argument `TweenInfo.new(...)` wall, the manual
    `:Play()`, 3 whole lines to get a tween going. The goal became: make every animation a single
    readable line with cleanup handled for you.

    Three types of animation exist and that's all you need:

      Springs  (`Animista.spring`)
        Sona's SpringInstance is already a one-liner — `spring.target` and
        you're done. The only thing it was missing is a delay. So `spring.target`
        here accepts a `SpringInfo` struct (from `springInfo.new`) that carries
        an optional `delayTime`. That's literally the only reason this wrapper
        exists around SpringInstance.

      Tweens  (`Animista.tween`)
        `TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0)`.
        Never again. Pass a plain table with only the fields you care about.
        Everything else defaults to something reasonable. `tween.target` plays
        it and hands back a cleanup. `tween.create` gives you the raw Tween if
        you need to drive it yourself (infinite repeats, manual Play/Pause).

      Numbers  (`Animista.tween.easeValue`)
        For when you want the eased value itself rather than a property on an
        instance. Heartbeat-driven, callback-per-frame, fires onCompleted when
        done. Reach for this when TweenService simply can't touch what you're
        animating.

    And then there's `onEvent` gluing all together. Connect a signal, pick an animation,
    done. Every new fire cancels the previous one so nothing ever fights itself.
    One line. One cleanup to drop in a bin (you're using bins/maids/troves... right?)
]]

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService        = game:GetService("RunService")
const TweenService      = game:GetService("TweenService")

const Devkit = require(ReplicatedStorage.Devkit)
const SpringInstance = Devkit.SpringInstance

export type Cleanup = () -> ()
export type PropertyTable = { [string]: any }
export type SpringInfo = {
    frequency: number,
    damping: number,
    delayTime: number?,
}
export type TInfo =
    TweenInfo
    | {
        Time: number?,
        EasingStyle: Enum.EasingStyle?,
        EasingDirection: Enum.EasingDirection?,
        RepeatCount: number?,
        Reverses: boolean?,
        DelayTime: number?,
    }

type SignalConnection = RBXScriptConnection | { Disconnect: (self: any) -> () }
type SignalLike = RBXScriptSignal | {
    Connect: (self: any, callback: (...any) -> ()) -> SignalConnection,
}
type AnimationFunction = (target: Instance, info: any, properties: PropertyTable) -> Cleanup

type SpringInfoApi = {
    new: (frequency: number, damping: number, delayTime: number?) -> SpringInfo,
}

type SpringApi = {
    target: (
        instance: Instance,
        infoOrFrequency: SpringInfo | number,
        dampingOrProperties: number | PropertyTable,
        properties: PropertyTable?
    ) -> Cleanup,
    recenter: (instance: Instance, frequency: number, damping: number) -> (),
    stop: (instance: Instance) -> (),
    wait: (instance: Instance, ...string) -> (),
}

type TweenApi = {
    target: (instance: Instance, info: TInfo?, propertyTable: PropertyTable) -> Cleanup,
    create: (instance: Instance, propertyTable: PropertyTable, info: TInfo?) -> Tween,
    createTween: (instance: Instance, propertyTable: PropertyTable, info: TInfo?) -> Tween,
    easeValue: (
        origin: number,
        goal: number,
        duration: number?,
        easingStyle: Enum.EasingStyle?,
        easingDirection: Enum.EasingDirection?,
        onChanged: (newValue: number, dt: number) -> ()?,
        onCompleted: (() -> ())?
    ) -> RBXScriptConnection,
}

type AnimistaApi = {
    onEvent: (
        event: SignalLike,
        target: Instance,
        animation: AnimationFunction,
        info: any,
        properties: PropertyTable,
        playNow: boolean?
    ) -> Cleanup,
    springInfo: SpringInfoApi,
    spring: SpringApi,
    tween: TweenApi,
}

const function noop() end

--[[
    createTween
    ===========
    Builds a Tween from a plain property table and an optional info table.
    `info` can be a real TweenInfo or a plain `{ Time, EasingStyle, ... }`
    table — any missing fields fall back to sensible defaults (0.1 s, Linear,
    InOut, no repeat, no reverse, no delay). Returns the unplayed Tween.

    Prefer `tween.target` when you just want it to play now with a cleanup
    handle. Use this when you need to hold the Tween and play it yourself
    (e.g. RepeatCount = math.huge).

    @param instance      : Instance
    @param propertyTable : PropertyTable -- { Property = targetValue }
    @param info          : TInfo?        -- TweenInfo or partial table; nil = all defaults
    @return              : Tween
]]
const function createTween(instance: Instance, propertyTable: PropertyTable, info: TInfo?): Tween
    const resolvedInfo = (info or {}) :: TInfo

    const tweenInfo = if typeof(resolvedInfo) == "TweenInfo" then resolvedInfo else TweenInfo.new(
        (resolvedInfo :: any).Time or 0.1,
        (resolvedInfo :: any).EasingStyle or Enum.EasingStyle.Linear,
        (resolvedInfo :: any).EasingDirection or Enum.EasingDirection.InOut,
        (resolvedInfo :: any).RepeatCount or 0,
        (resolvedInfo :: any).Reverses or false,
        (resolvedInfo :: any).DelayTime or 0
    )

    return TweenService:Create(instance, tweenInfo, propertyTable)
end

--[[
    targetTween
    ===========
    Plays a tween immediately and returns a cleanup that cancels and destroys
    it. The tween self-destructs on natural completion so you only need the
    cleanup if you want to interrupt it early (e.g. a new animation fired
    before this one finished).

    @param instance      : Instance
    @param info          : TInfo?        -- see createTween; nil = all defaults
    @param propertyTable : PropertyTable
    @return              : Cleanup       -- cancels and destroys the tween
]]
const function targetTween(instance: Instance, info: TInfo?, propertyTable: PropertyTable): Cleanup
    const tween = createTween(instance, propertyTable, info)
    const tweenState = {
        tween = tween :: Tween?,
        connection = nil :: RBXScriptConnection?,
    }

    tweenState.connection = tween.Completed:Once(function()
        tweenState.connection = nil
        tweenState.tween = nil
        tween:Destroy()
    end)
    tween:Play()

    return function()
        const connection = tweenState.connection
        if connection then
            connection:Disconnect()
            tweenState.connection = nil
        end

        const activeTween = tweenState.tween
        if not activeTween then return end
        tweenState.tween = nil
        activeTween:Cancel()
        activeTween:Destroy()
    end
end

--[[
    easeValue
    =========
    Eases a raw number from `origin` to `goal` over `duration` seconds and
    calls `onChanged(newValue, dt)` every Heartbeat. Fires `onCompleted` once
    when the easing finishes. Returns the Heartbeat connection so you can
    disconnect early if needed.

    This is the "numbers" flavour — useful when TweenService can't reach the
    thing you're animating (custom render pipelines, procedural offsets, etc.).
    If `duration` is 0 or negative, `onChanged(goal, 0)` and `onCompleted`
    fire immediately and a dead connection is returned.

    @param origin         : number
    @param goal           : number
    @param duration       : number?                             -- seconds; default 1
    @param easingStyle    : Enum.EasingStyle?                   -- default Linear
    @param easingDirection: Enum.EasingDirection?               -- default InOut
    @param onChanged      : ((newValue: number, dt: number) -> ())?
    @param onCompleted    : (() -> ())?
    @return               : RBXScriptConnection -- disconnect to stop early
]]
const function easeValue(
    origin: number,
    goal: number,
    duration: number?,
    easingStyle: Enum.EasingStyle?,
    easingDirection: Enum.EasingDirection?,
    onChanged: (newValue: number, dt: number) -> ()?,
    onCompleted: (() -> ())?
): RBXScriptConnection
    const resolvedDuration = duration or 1
    const style = easingStyle or Enum.EasingStyle.Linear
    const direction = easingDirection or Enum.EasingDirection.InOut
    const changed = onChanged or function() end
    const completed = onCompleted or function() end

    if resolvedDuration <= 0 then
        changed(goal, 0)
        completed()

        const connection = RunService.Heartbeat:Connect(function() end)
        connection:Disconnect()
        return connection
    end

    const easeState = {
        elapsed = 0,
        connection = nil :: RBXScriptConnection?,
    }

    easeState.connection = RunService.Heartbeat:Connect(function(dt: number)
        easeState.elapsed = math.min(easeState.elapsed + dt, resolvedDuration)

        const alpha = TweenService:GetValue(easeState.elapsed / resolvedDuration, style, direction)
        const value = origin + (goal - origin) * alpha

        changed(value, dt)

        if easeState.elapsed < resolvedDuration then return end
        const connection = easeState.connection
        if connection then
            connection:Disconnect()
        end
        completed()
    end)

    return easeState.connection :: RBXScriptConnection
end

const function newSpringInfo(frequency: number, damping: number, delayTime: number?): SpringInfo
    return {
        frequency = frequency,
        damping = damping,
        delayTime = delayTime,
    }
end

const function resolveSpringTargetArgs(
    infoOrFrequency: SpringInfo | number,
    dampingOrProperties: number | PropertyTable,
    properties: PropertyTable?
): (number, number, number, PropertyTable)
    if typeof(infoOrFrequency) == "number" then
        assert(typeof(dampingOrProperties) == "number", "[Animista] spring.target frequency signature requires damping")
        assert(properties ~= nil, "[Animista] spring.target frequency signature requires properties")
        return infoOrFrequency, dampingOrProperties :: number, 0, properties :: PropertyTable
    end

    const springInfo = infoOrFrequency :: SpringInfo
    return springInfo.frequency, springInfo.damping, springInfo.delayTime or 0, dampingOrProperties :: PropertyTable
end

--[[
    targetSpring
    ============
    Fires a spring toward the given properties and returns a cleanup. Accepts
    two call signatures:

      spring.target(instance, frequency, damping, properties)
      spring.target(instance, springInfo, properties)

    The `SpringInfo` form is the only way to pass a `delayTime` — when
    `delayTime > 0` the spring fires after that many seconds. The returned
    cleanup cancels the pending delay (if it hasn't fired yet); once the spring
    is live there is nothing to cancel and the cleanup is a no-op.

    @param instance            : Instance
    @param infoOrFrequency     : SpringInfo | number
    @param dampingOrProperties : number | PropertyTable
    @param properties          : PropertyTable? -- only when using raw frequency/damping
    @return                    : Cleanup
]]
const function targetSpring(
    instance: Instance,
    infoOrFrequency: SpringInfo | number,
    dampingOrProperties: number | PropertyTable,
    properties: PropertyTable?
): Cleanup
    const frequency, damping, delayTime, resolvedProperties = resolveSpringTargetArgs(infoOrFrequency, dampingOrProperties, properties)

    if delayTime <= 0 then
        SpringInstance.target(instance, frequency, damping, resolvedProperties)
        return noop
    end

    const delayState = { pending = true }
    const delayThread = task.delay(delayTime, function()
        delayState.pending = false
        SpringInstance.target(instance, frequency, damping, resolvedProperties)
    end)

    return function()
        if not delayState.pending then return end
        delayState.pending = false
        task.cancel(delayThread)
    end
end

const function connectSignal(trigger: SignalLike, callback: () -> ()): SignalConnection
    return (trigger :: any):Connect(callback)
end

--[[
    onEvent
    =======
    The glue function. Connects `event` and plays `animation(target, info,
    properties)` every time it fires. If a previous animation is still running
    when the event fires again, it is cancelled first — so you never get two
    animations fighting over the same instance.

    Set `playNow = true` to fire the animation immediately on connect in
    addition to the event-driven fires. The returned cleanup disconnects the
    event and cancels any in-flight animation; drop it into a bin and you're
    done.

    @param event      : SignalLike       -- any RBXScriptSignal or { Connect }
    @param target     : Instance         -- the instance being animated
    @param animation  : AnimationFunction -- e.g. Animista.spring.target or Animista.tween.target
    @param info       : any              -- SpringInfo, TInfo, frequency, etc. — forwarded as-is
    @param properties : PropertyTable    -- { Property = targetValue }
    @param playNow    : boolean?         -- if true, fire immediately on connect
    @return           : Cleanup
]]
const function onEvent(
    event: SignalLike,
    target: Instance,
    animation: AnimationFunction,
    info: any,
    properties: PropertyTable,
    playNow: boolean?
): Cleanup
    local animationCleanup: Cleanup? = nil

    const function playAnimation()
        if animationCleanup then
            animationCleanup()
        end

        animationCleanup = animation(target, info, properties)
    end

    const connection = connectSignal(event, playAnimation)
    if playNow then
        playAnimation()
    end

    return function()
        connection:Disconnect()
        if not animationCleanup then return end
        animationCleanup()
        animationCleanup = nil
    end
end

const Animista: AnimistaApi = {
    onEvent = onEvent,
    springInfo = {
        new = newSpringInfo,
    },
    spring = {
        target = targetSpring,
        recenter = SpringInstance.recenter,
        stop = SpringInstance.stop,
        wait = SpringInstance.wait,
    },
    tween = {
        target = targetTween,
        create = createTween,
        createTween = createTween,
        easeValue = easeValue,
    },
}

return Animista
