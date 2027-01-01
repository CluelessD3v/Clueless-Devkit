# A word on reactivity and observability

[Overview](../README.md) · [Observable](../src/Devkit/Observable) · [Migrating existing code](#migrating-existing-code)

We use observables quite a bit in the Devkit. If you've ever connected
a health bar to `Humanoid.HealthChanged`, you've already written
**reactive** code. Something changes in the game and the health bar
responds.

Say two players, Ada and Ben, are halfway through a match when you
join as a spectator. You open the panel and choose to watch Ada.
How much health does she have left?

You can read `Humanoid.Health` to draw her bar right away, then listen
to `HealthChanged` to keep it up to date. Imagine having to wait for
Ben to land a hit before you could draw the bar.

An **observable** gives you those same two things for a value of
your own. You can read it now and subscribe to changes. In the Devkit,
`Observe` does both in one call.

## Opening the spectator panel

Let's give Ada 100 health and have her lose 20 before we open the
panel. We'd like to see 80 right away. We'd also like the bar to flash
whenever she loses health while we're watching.

You can run each `--!strict` example in a separate script with the
Devkit installed.
We'll print what the panel would display so we can try it without
building any UI.

```lua
--!strict
const Devkit = game:GetService("ReplicatedStorage").Devkit
const Observable = require(Devkit.Observable)
const CleanupUtil = require(Devkit.CleanupUtil)

const health = Observable.new(100)
const panel: CleanupUtil.RCleanupBin = {}

health(80)

panel.label = health.Observe(function(current)
    print("Health", current)
end)

panel.flash = health.Changed:Connect(function(current, previous)
    if previous and current < previous then
        print("Flash")
    end
end)

health(65)
health(90)

CleanupUtil.empty(panel)
health(100)
health.Destroy()
```

The output looks like this.

```text
Health 80
Health 65
Flash
Health 90
```

`Observe` calls the label's function with `80, nil` as soon as we
connect. The flash listens to `Changed`, so the first pair it sees
is `65, 80`. Passing `true` as the second argument to `Observe` also
skips the initial call for that listener.

When Ada heals, the label updates and we skip the flash.
Emptying the panel's [cleanup bin](../src/Devkit/CleanupUtil.luau)
disconnects both listeners. Ada can heal all the way back to 100
without us hearing about it.

We could just as easily have put the flash inside the label's
observer. Checking `previous` before comparing the numbers takes care
of that first call. I split them up here because there's a useful
distinction between **what's true now** and **what just happened**.

Suppose we want to show a hit marker even when Ada's shield absorbs
the entire hit. Her health tells us absolutely nothing about that hit.
The combat controller can fire a [NamedSignal](../src/Devkit/NamedSignal)
when it registers one. Anyone listening at the time can show the
marker. Someone who starts spectating a minute later still gets the
right health without replaying the fight.

### Where does the number come from?

We made up Ada's health here, so we get to write to it. `health(65)`
and `health.Value = 65` do the same thing. Writing 65 again leaves
the panel alone unless you set `health.FireIfSameValue = true`.

If you already have a `Health` attribute on the character, you can
observe it directly. Say we want to keep the panel open even when
Ada dies and respawns. We have a `Player` called `ada` and a cleanup
bin called `panel` for this opening of the spectator panel.

```lua
Observable.Lifecycle.character(panel, ada, function(bin, character)
    Observable.Reactive.attributeChanged(bin, character, "Health", function(hp)
        print("Health", hp)
    end)
end)
```

The first argument to both helpers is the bin that owns the
subscription. We want to hear about respawns for as long as the
panel is open. We only want to hear about this character's health
for as long as Ada's using the character.

`Lifecycle.character` gives us that second bin. It empties it when
the character goes away and gives us a fresh one on respawn. You'll
find the same arrangement in the [camera controller](../src/Game/OffsetCamera/Controller/init.luau)
for following another player's look direction.

Roblox replicates the server's attribute. A value you create with
`Observable.new` stays local to the side that created it.

## Switching fighters

Now let's put a button on the panel that lets us spectate Ben.
Here's the fun part. **Who we're watching is itself a value we can
observe.**

We want to listen to Ada's health for exactly as long as we're
watching Ada. If we leave her listener connected, the next time she
gets hit we'll be looking at Ben's portrait with Ada's health.

Let's go back to our little match. This time we'll give each fighter
a name and their own health. `observeScoped` gives us a bin for the
current fighter, much like the one we got for Ada's character.

```lua
--!strict
const Devkit = game:GetService("ReplicatedStorage").Devkit
const Observable = require(Devkit.Observable)
const CleanupUtil = require(Devkit.CleanupUtil)

type Fighter = {
    name: string,
    health: Observable.ObservableValue<number>,
}

const ada: Fighter = { name = "Ada", health = Observable.new(80) }
const ben: Fighter = { name = "Ben", health = Observable.new(50) }
const target = Observable.new<<Fighter>>(ada)

const panel: CleanupUtil.RCleanupBin = {}
Observable.Reactive.observeScoped(panel, target, function(bin, player)
    bin.label = player.health.Observe(function(current)
        print(player.name, current)
    end)
end)

ada.health(65)
target(ben)
ada.health(40)
ben.health(60)

CleanupUtil.empty(panel)
ben.health(75)

target.Destroy()
ada.health.Destroy()
ben.health.Destroy()
```

You'll see `Ada 80`, `Ada 65`, `Ben 50` and `Ben 60`. Try commenting
out `target(ben)`. Now Ada's 40 shows up and we never hear from Ben.

Emptying `panel` disconnects us from both the target and the current
fighter's health. The fighters still own their health. We destroy
the values at the end because our script also happens to run the match.

### Which bin do I use in a game?

If the panel is a [View](../src/Devkit/View.luau), pass the bin
from `onOpen` to `observeScoped`. Closing the panel ends the
subscription. Passing `view.bin` would keep it around until you
destroyed the whole view.

What about the camera? We might let players hide the panel and
keep watching Ben. If our [state machine](state-machine.md) has a
`Spectating` state, we can give the camera its own bin and return
a function that empties it on exit. The panel stops listening when
we hide the UI. The camera stops listening when we leave the state.

## When is another observable worth it?

Say we'd like the bar to turn red at 20% health. If the bar is the
only place that cares and everyone has 100 health, I'd just check
`current <= 20` in the label's observer.

Now give Ada a power-up that doubles her maximum health. At 30 out
of 100 she's fine. At 30 out of 200 she's down to 15%. Her health
hasn't changed, so our observer never runs.

We could have both observers call the same function to update the
bar. But I'd quite like to play a heartbeat while she's in trouble,
and the music might want to know about it too.

It turns out we already have everything we need to give that
condition an observer of its own.

```lua
--!strict
const Devkit = game:GetService("ReplicatedStorage").Devkit
const Observable = require(Devkit.Observable)
const CleanupUtil = require(Devkit.CleanupUtil)

const health = Observable.new(30)
const maxHealth = Observable.new(100)
const critical = Observable.new(false)
const panel: CleanupUtil.RCleanupBin = {}

do
    const function update()
        critical(health.Value > 0 and health.Value <= maxHealth.Value * 0.2)
    end

    panel.health = health.Observe(update)
    panel.maxHealth = maxHealth.Observe(update, true)
end

-- Play a heartbeat for as long as the warning is visible.
Observable.Reactive.observeScoped(panel, critical, function(bin, active)
    if active then
        print("Start heartbeat")
        bin.stop = function()
            print("Stop heartbeat")
        end
    end
end)

maxHealth(200)
health(28)
health(50)

CleanupUtil.empty(panel)
critical.Destroy()
maxHealth.Destroy()
health.Destroy()
```

You should hear about the heartbeat exactly twice. Doubling the
maximum starts it. Losing another two points leaves it playing.
Healing to 50 stops it. Try taking out `health(50)`. Closing the
panel still stops the heartbeat.

`critical` is a **derived value**. We work it out from health and
maximum health. The first `Observe` runs `update` straight away, so
we can skip the second initial call. The `do` block simply keeps
`update` local to the two observers that use it.

Playing the heartbeat is a **side effect**. There's no special
API for that. We use a bin here because the sound needs to stop
when the warning goes away. For a label you can just set the text
inside `Observe` and call it a day.

You'll find the same idea in [Stat](../src/Devkit/Stat.luau).
A fighter can be recovering speed from a hit while wading through
mud. The stat works out how fast the fighter can move. Movement code
subscribes to `speed.value.Observe` and gets the answer, mud and all.

## Choosing an observer

| What you're following | Where to start |
| --- | --- |
| A local value you own | [`Observable.new`](../src/Devkit/Observable/Value.luau) |
| Players, characters, appearances, humanoids, teams, tags, children or descendants | [`Observable.Lifecycle`](../src/Devkit/Observable/Lifecycle.luau) |
| A property, attribute, ValueObject or external source | [`Observable.Reactive`](../src/Devkit/Observable/Reactive.luau) |
| Player touches, clicks or waiting for a signal | [`Observable.Util`](../src/Devkit/Observable/Util.luau) |

A function that just displays a value can take an
`Observable.IReadable<number>`. That gives it `Value` and `Observe`
whether you pass in a health observable or a stat's result.
`ISource<T>` is for adapters that already expose `get` and `changed`.

`Reactive.attributeChanged` and the other `*Changed` helpers deliver
the current value in both slots on the first call. Pass `true` last
to skip it. With `value.Observe` the first previous value is `nil`.
Store the connection from `value.Observe` yourself.

`Reactive.observeScoped`, `observeAttribute`, `observeValue` and
`observeSource` start immediately. They give you a new bin on each
delivery. Like the lifecycle callbacks, their setup can yield.
Replacing the item or emptying the owner cancels suspended setup.
Put independent threads, timers and connections you start yourself
in the supplied bin. Keep cleanup short. If a cleanup function
raises an error, it can interrupt the rest of that bin's cleanup.

## Migrating existing code

**Check callable writes before upgrading.** The old import paths
still work, but `health(50)` now notifies listeners. Use
`health(50, false)` when you deliberately need a silent write.
The next change uses 50 as the previous value. Until then, the
label and anything derived from health can still show the old result.

| Previous code | With `Devkit.Observable` |
| --- | --- |
| `ObservableValue.new(100)` | `Observable.new(100)` |
| `bin.hp = ObservableUtil.attributeChanged(model, "HP", draw)` | `Observable.Reactive.attributeChanged(bin, model, "HP", draw)` |
| `bin.stop = ObservableUtil.observeObservable(target, show)` | `Observable.Reactive.observeScoped(bin, target, show)` |
| `ObservableUtil.character(player, added, removed)` | `Observable.Lifecycle.character(bin, player, setup)` |

Move the work from `removed` into the bin that `setup` receives.
If just one subscription needs to stop early, give it a child bin
with `CleanupUtil.nest` and empty that bin when you're done.

The old `ObservableUtil.observe*` functions still return a stop
function. They now give each delivery a fresh bin too. Keep any
state you want to share between deliveries outside that bin.
