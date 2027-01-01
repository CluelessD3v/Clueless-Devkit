# A word on reactivity and observability

[Overview](../README.md) · [ObservableValue](../src/Devkit/ObservableValue.luau) · [ObservableUtil](../src/Devkit/ObservableUtil.luau)

We use observables quite a bit in the Devkit. If you've ever connected
a health bar to `Humanoid.HealthChanged`, you've already written
**reactive** code. Something changes in the game and the health bar
responds.

There's a little detail I particularly like about the way this works
in Roblox. Say you join a match halfway through and start spectating
Ada. You can read `Humanoid.Health` to find out how she's doing, then
listen to `HealthChanged` to keep up with her. Imagine having to wait
for someone to hit her before you could draw the bar.

An **observable** gives you those same two things for a value of
your own. You can read it now and subscribe to changes. In the Devkit,
`Observe` does both in one call.

## Opening the spectator panel

Let's give Ada 100 health and have her lose 20 before we open the
panel. We'd like to see 80 right away. We'd also like the bar to flash
whenever she loses health while we're watching.

You can run either example in a script with the Devkit installed.
We'll print what the panel would display so we can try it without
building any UI.

```lua
--!strict
const Devkit = game:GetService("ReplicatedStorage").Devkit
const ObservableValue = require(Devkit.ObservableValue)
const CleanupUtil = require(Devkit.CleanupUtil)

const health = ObservableValue.new(100)
const panel: CleanupUtil.RCleanupBin = {}

health.Value = 80

panel.label = health.Observe(function(current)
    print("Health", current)
end)

panel.flash = health.Changed:Connect(function(current, previous)
    if previous and current < previous then
        print("Flash")
    end
end)

health.Value = 65
health.Value = 90

CleanupUtil.empty(panel)
health.Value = 100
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

Here we own the health value, so we write to `health.Value`. Assigning
the same number twice skips the second notification by default.
Calling `health(50)` sets the value **silently**. The label keeps
showing the old number, and the next change reports 50 as its previous
value.

If the server already puts health in a character attribute, you can
use `ObservableUtil.attributeChanged` on the client. Roblox replicates
the attribute, so there's no need to keep a second copy. On the first
call this helper passes the current value for both arguments.

## Switching fighters

Now let's put a button on the panel that lets us spectate Ben.
Here's the fun part. **Who we're watching is itself a value we can
observe.**

We want to listen to Ada's health for exactly as long as we're
watching Ada. If we leave her listener connected, the next time she
gets hit we'll be looking at Ben's portrait with Ada's health.

`ObservableUtil.observeObservable` gives the callback a cleanup bin.
When we switch fighters it empties that bin before handing it back
to us for the next fighter. That's where we'll put the connection to
each fighter's health.

```lua
--!strict
const Devkit = game:GetService("ReplicatedStorage").Devkit
const ObservableValue = require(Devkit.ObservableValue)
const ObservableUtil = require(Devkit.ObservableUtil)

type Fighter = {
    name: string,
    health: ObservableValue.ObservableValue<number>,
}

const ada: Fighter = { name = "Ada", health = ObservableValue.new(80) }
const ben: Fighter = { name = "Ben", health = ObservableValue.new(50) }
const target = ObservableValue.new<<Fighter>>(ada)

const stop = ObservableUtil.observeObservable(target, function(bin, player)
    bin.label = player.health.Observe(function(current)
        print(player.name, current)
    end)
end)

ada.health.Value = 65
target.Value = ben
ada.health.Value = 40
ben.health.Value = 60

stop()
ben.health.Value = 75

target.Destroy()
ada.health.Destroy()
ben.health.Destroy()
```

You'll see `Ada 80`, `Ada 65`, `Ben 50` and `Ben 60`. Try commenting
out `target.Value = ben`. Now Ada's 40 shows up and we never hear
from Ben.

`stop()` disconnects us from both the target and the current fighter's
health. The fighters still own their health. We destroy the values at
the end here because our little script also happens to run the match.

### Who calls `stop` in a game?

If the panel is a [View](../src/Devkit/View.luau), start watching
inside `onOpen` and put `stop` in the bin it gives you. Closing
the panel ends the subscription. Putting it in `view.bin` would keep
it around until you destroyed the whole view.

What about the camera? We might let players hide the panel and
keep watching Ben. If we give our [state machine](state-machine.md)
a `Spectating` state, we can put the camera's subscription in
`state.add` when we enter it. The panel stops listening when we
hide the UI. The camera stops listening when we leave the state.

## When is another observable worth it?

Say we'd like the bar to turn red at 20% health. If the bar is the
only place that cares and everyone has 100 health, I'd just check
`current <= 20` in the label's observer.

Now give Ada a power-up that doubles her maximum health. At 30 out
of 100 she's fine. At 30 out of 200 she's down to 15%. Her health
hasn't changed, so our observer never runs.

We can observe health and maximum health separately and have both
observers call the same function to update the bar.

If the music and the camera also need to know when Ada's in trouble,
I'd give the fighter a single `isCritical` observable and update it
from that function. That's a **derived value**. We work it out from
other values, and everyone interested in the result gets to use
`isCritical.Observe` like any other observer.

Say we play a heartbeat while Ada's health is critical. Playing that
sound is a **side effect** of observing `isCritical`. We can start
the sound when the value becomes true and put a function to stop it
in the same kind of bin we used for Ben's health. Going from 15% to
14% updates the bar, but `isCritical` stays true. The heartbeat
keeps playing without restarting on every hit.

You'll find the same idea in [Stat](../src/Devkit/Stat.luau).
A fighter can be recovering speed from a hit while wading through
mud. The stat works out how fast the fighter can move. Movement code
subscribes to `speed.value.Observe` and gets the answer, mud and all.
