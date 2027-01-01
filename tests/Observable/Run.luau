--!strict
--[[
    Observable checks (Shared)
    ==========================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Run in a Studio playtest. The suite uses its own objects, never the
    player's character. See tests/README.md for the standalone project.
]]

const Devkit = game:GetService("ReplicatedStorage").Devkit
const Observable = require(Devkit.Observable)
const Cleanup = require(Devkit.CleanupUtil)
const Stat = require(Devkit.Stat)
const View = require(Devkit.View)
const Reactive = Observable.Reactive
const Lifecycle = Observable.Lifecycle
type Scope = Observable.Scope

const function values()
    const hp = Observable.new(100)
    const seen: {number} = {}
    const sub = hp.Observe(function(current, previous)
        table.insert(seen, current)
        table.insert(seen, previous or -1)
    end)
    hp(80)
    hp.Value = 80
    hp(70, false)
    hp.Value = 60
    hp.FireIfSameValue = true
    hp(60)
    hp(50, false)
    assert(table.concat(seen, ",") == "100,-1,80,100,60,70,60,60", "notify or previous")
    assert(hp.Value == 50)
    sub:Disconnect()
    hp.Destroy()
    hp.Destroy()
    assert(not pcall(function() hp(10) end))

    const speed = Stat.new(16)
    speed.setModifier("Mud", { multiplier = 0.5 })
    const scope: Scope = {}
    local calls = 0
    scope.speed = Reactive.observeScoped(speed.value, function(_, current: number)
        calls += 1
        assert(current == 8)
    end)
    assert(calls == 1, "Stat's first subscription fired twice")
    Cleanup.empty(scope)
    speed.destroy()

    const frame = Instance.new("Frame")
    const view = View.new(frame)
    const states: {string} = {}
    scope.view = Reactive.observeScoped<<View.ViewState>>(view.state, function(_, current: View.ViewState)
        table.insert(states, current)
    end)
    view.open()
    view.close()
    assert(table.concat(states, ",") == "Closed,Opening,Open,Closing,Closed", "view phases")
    Cleanup.empty(scope)
    view.destroy()
    frame:Destroy()
end

const function failures()
    const owner: Scope = {}
    const value = Observable.new(1)
    local calls, cleaned = 0, 0
    const ok = pcall(function()
        owner.watch = Reactive.observeScoped(value, function(scope)
            calls += 1
            scope.close = function() cleaned += 1 end
            error("initial setup failed")
        end)
    end)
    value(2)
    assert(not ok and calls == 1 and cleaned == 1 and next(owner) == nil, "initial rollback")

    -- Initial delivery can change the source before the stop function
    -- has returned. The old callback must dispose of its late resources.
    owner.watch = Reactive.observeScoped(value, function(scope, current)
        calls += 1
        if current == 2 then
            value(3)
            scope.late = function() cleaned += 1 end
            return function() cleaned += 1 end
        end
    end)
    assert(calls == 3 and cleaned == 3, "self-replacement")
    Cleanup.empty(owner)
    value.Destroy()

    const source: Observable.ISource<number> = {
        get = function() error("cannot sample") end,
        changed = function()
            return function() cleaned += 1 end
        end,
    }
    assert(not pcall(function()
        owner.source = Reactive.observeSource(source, function() end)
    end))
    assert(cleaned == 4 and next(owner) == nil, "source rollback")
end

const function attributes()
    const model = Instance.new("Model")
    model:SetAttribute("Health", 80)
    local immediate, skipped = 0, 0
    const display = Reactive.attributeChanged(model, "Health", function(current, previous)
        assert(previous == 80)
        immediate += 1
        assert(current == (if immediate == 1 then 80 else 60))
    end)
    const flash = Reactive.attributeChanged(model, "Health", function(current, previous)
        assert(current == 60 and previous == 80)
        skipped += 1
    end, true)
    assert(immediate == 1 and skipped == 0, "initial timing")
    local exits = 0
    const stop = Reactive.observeAttribute(model, "Health", function(scope)
        assert(getmetatable(scope) == nil)
        return function() exits += 1 end
    end)
    model:SetAttribute("Health", 60)
    task.wait()
    assert(immediate == 2 and skipped == 1 and exits == 1)
    display:Disconnect()
    flash:Disconnect()
    stop()
    stop()
    model:SetAttribute("Health", 30)
    task.wait()
    assert(immediate == 2 and skipped == 1 and exits == 2)
    model:Destroy()
end

-- A dead spectator target closes the panel during its first health
-- callback. The assignment finishes after close() has already run.
const function interruptedPanel()
    const frame = Instance.new("Frame")
    const target = Instance.new("Folder")
    target:SetAttribute("HP", 0)
    local calls = 0
    local panel: View.IView
    const params: View.ViewParams = {
        onOpen = function(scope)
            scope.health = Reactive.attributeChanged(target, "HP", function(hp)
                calls += 1
                if hp == 0 then
                    panel.close()
                end
            end)
        end,
    }
    panel = View.new(frame, params)
    for _ = 1, 500 do
        panel.open()
    end
    target:SetAttribute("HP", 20)
    task.wait()
    assert(calls == 500 and panel.state.Value == "Closed", "late health connection")
    panel.destroy()
    frame:Destroy()
    target:Destroy()
end

const function scheduler()
    const owner: Scope = {}
    const target = Observable.new(0)
    local stale, cleaned, started = 0, 0, 0
    owner.watch = Reactive.observeScoped(target, function(scope, current: number)
        started += 1
        scope.finish = function() cleaned += 1 end
        task.wait()
        stale += 1
    end)
    for i = 1, 100 do
        target(i)
    end
    Cleanup.empty(owner)
    task.wait()
    task.wait()
    assert(stale == 0 and cleaned == 101 and started == 101, "suspended setup")

    const seen: {number} = {}
    owner.watch = Reactive.observeScoped(target, function(scope, current: number)
        table.insert(seen, current)
        scope.finish = function()
            if current == 100 then
                target(102)
            end
        end
    end)
    target(101)
    assert(seen[#seen] == 102, "nested cleanup lost the newest value")
    Cleanup.empty(owner)
    target.Destroy()

    -- A scoped setup can be cancelled while a nested initial callback
    -- is suspended. Its connection must already belong to the scope.
    local disconnected = 0
    const nested: Observable.ISource<number> = {
        get = function() return 1 end,
        changed = function()
            return function() disconnected += 1 end
        end,
    }
    const toggled = Observable.new(true)
    owner.watch = Reactive.observeScoped(toggled, function(scope)
        scope.nested = Reactive.sourceChanged(nested, function()
            task.wait()
            stale += 1
        end)
    end)
    toggled(false)
    Cleanup.empty(owner)
    toggled.Destroy()
    task.wait()
    assert(disconnected == 2 and stale == 0, "nested setup leaked")

    -- A resumed callback can replace itself, then yield a second time.
    -- Only the new callback should get to finish.
    const phase = Observable.new(0)
    const gate = Instance.new("BindableEvent")
    local removed, finished = 0, 0
    owner.phase = Reactive.observeScoped(phase, function(scope, n)
        scope.close = function() removed += 1 end
        if n == 0 then
            task.wait()
            phase(1)
            scope.late = function() removed += 1 end
            gate.Event:Wait()
            stale += 1
        end
        return function() finished += 1 end
    end)
    task.wait()
    task.wait()
    gate:Fire()
    task.wait()
    Cleanup.empty(owner)
    gate:Destroy()
    phase.Destroy()
    assert(stale == 0 and removed == 3 and finished == 1, "resumed setup replaced itself")

    const current = Observable.new(1)
    local last, exits = 0, 0
    owner.watch = Reactive.observeScoped(current, function(scope, n: number)
        last = n
        scope.close = function()
            if n == 1 then
                task.wait()
            end
            exits += 1
        end
    end)
    current(2)
    current(3)
    task.wait()
    task.wait()
    Cleanup.empty(owner)
    assert(last == 3 and exits == 2, "stale setup after yielding cleanup")
    current.Destroy()

    const signal = Instance.new("BindableEvent")
    task.defer(function() signal:Fire(true) end)
    assert(Observable.Util.yieldUntilSignalFires(signal.Event, 1) == true)
    task.defer(function()
        signal:Fire(true)
        signal:Fire(false, "second")
    end)
    const pair = table.pack(Observable.Util.yieldUntilSignalFires(signal.Event, 1, false))
    assert(pair.n == 2 and pair[1] == false and pair[2] == "second", "signal filter")
    task.defer(function() signal:Fire(nil) end)
    assert(table.pack(Observable.Util.yieldUntilSignalFires(signal.Event, 1)).n == 1)
    assert(table.pack(Observable.Util.yieldUntilSignalFires(signal.Event, 0)).n == 0)
    signal:Destroy()

    const object = Instance.new("IntValue")
    const history: {number} = {}
    owner.object = Reactive.valueChanged(object, function(current: number, previous: number)
        table.insert(history, previous)
        if current == 1 then
            task.wait()
        end
    end)
    object.Value = 1
    object.Value = 2
    task.wait()
    task.wait()
    assert(table.concat(history, ",") == "0,0,1", "overlapping listeners")
    Cleanup.empty(owner)
    object:Destroy()
    return stale
end

const function weapons()
    const owner: Scope = {}
    const weapons = { Observable.new(0), Observable.new(0) }
    const equipped = Observable.new(1)
    local draws = 0
    owner.watch = Reactive.observeScoped(equipped, function(scope, slot: number)
        scope.ammo = weapons[slot].Observe(function()
            draws += 1
        end)
    end)
    for i = 1, 1000 do
        const slot = i % 2 + 1
        equipped(slot)
        weapons[3 - slot](i)
        weapons[slot](i)
    end
    Cleanup.empty(owner)
    assert(draws == 2001, "a previous weapon updated the display")
    for _, ammo in weapons do
        ammo.Destroy()
    end
    equipped.Destroy()
end

const function characters()
    const owner: Scope = {}
    -- Simulate the player's two signals without respawning a real player.
    const added = Instance.new("BindableEvent")
    const removing = Instance.new("BindableEvent")
    const player = {
        Character = nil :: Model?,
        CharacterAdded = added.Event,
        CharacterRemoving = removing.Event,
    }
    local live, opened, closed, updates = 0, 0, 0, 0
    owner.character = Lifecycle.character(player :: any, function(scope, character)
        opened += 1
        live += 1
        assert(getmetatable(scope) == nil)
        const hp = Reactive.attributeChanged(character, "Health", function()
            updates += 1
        end)
        scope.health = hp
        return function()
            assert(not hp.Connected, "destructor ran before disconnection")
            live -= 1
            closed += 1
        end
    end)
    for _ = 1, 100 do
        const character = Instance.new("Model")
        player.Character = character
        added:Fire(character)
        task.wait()
        removing:Fire(character)
        player.Character = nil
        task.wait()
        character:SetAttribute("Health", 1)
        character:Destroy()
    end
    Cleanup.empty(owner)
    added:Destroy()
    removing:Destroy()
    assert(opened == 100 and closed == 100 and live == 0 and updates == 100, "character removal")
    return closed
end

const function stress()
    const value = Observable.new(0)
    local calls = 0
    const sub = value.Observe(function(current, previous)
        assert(previous == current - 1)
        calls += 1
    end, true)
    const start = os.clock()
    for i = 1, 100000 do
        value(i)
        value(i)
    end
    const seconds = os.clock() - start
    assert(calls == 100000, "dispatch count")
    sub:Disconnect()

    local closed, destructors = 0, 0
    const weak: {[number]: {number}} = setmetatable({}, { __mode = "v" }) :: any
    const function cycle(i: number)
        const owner: Scope = {}
        const payload = { i }
        weak[i] = payload
        owner.watch = Reactive.observeScoped(value, function(scope)
            scope.close = function()
                assert(payload[1] == i)
                closed += 1
            end
            return function()
                assert(next(scope) == nil, "resources outlived scope")
                destructors += 1
            end
        end)
        value(i)
        Cleanup.empty(owner)
        Cleanup.empty(owner)
    end
    for i = 1, 10000 do
        cycle(i)
        if i % 500 == 0 then
            task.wait()
        end
    end
    value(0)
    assert(closed == 20000 and destructors == 20000 and calls == 100000, "leaked subscriptions")
    const function remaining()
        -- Keep the publisher alive across samples so destroying it can't
        -- hide a retained subscription.
        assert(value.Value == 0)
        local count = 0
        for _ in weak do
            count += 1
        end
        return count
    end
    return { calls = calls, seconds = seconds, closed = closed, destructors = destructors, remaining = remaining, destroy = value.Destroy }
end

return function()
    values()
    failures()
    attributes()
    interruptedPanel()
    weapons()
    const stale = scheduler()
    const removed = characters()
    const stats = stress()
    return { stale = stale, removed = removed, stats = stats }
end
