# State machines

[Overview](../README.md) · [StateMachine.luau](../src/Devkit/StateMachine.luau) · [Complete combat controller](../tests/StateMachine/CombatController.luau) · [Choosing a constructor](#choosing-a-constructor)

We're quite fond of state machines in the Devkit. We use them for
character movement, enemy AI, round cycles and even the occasional
bit of UI.

If you've ever kept the current phase of a round in a variable called
`roundState`, you're already part of the way there. At any given moment
the round might be in the lobby, in progress or showing the results.
Each of those is a **state**. Going from one to another is a **transition**.

A state machine keeps track of one active state at a time and lets
you decide what happens when you move from one state to another.

In the Devkit you give [StateMachine](../src/Devkit/StateMachine.luau)
a function for each state. It calls that function once when you enter.
With `StateMachine.typed`, you can return another function to run
when you leave.

I took a fair bit of inspiration from the way Naughty Dog wrote
states in [GOOL] and [GOAL], and later in their [DC] state scripts.

What I liked was being able to find a behaviour by name and read
through the whole thing in one place. I wanted the Devkit version
to be just as approachable. If you know a bit of Luau, you should
be able to open a combat controller you've never seen before, scroll
down to `Attacking` and work out why swinging a sword slows you down
and when you get your speed back.

As it turns out, a table of functions gets us a surprisingly long way.
Which is fortunate, because I wasn't particularly keen on writing a
Lisp interpreter in Roblox.

[GOOL]: https://all-things-andy-gavin.com/2011/03/12/making-crash-bandicoot-gool-part-9/
[GOAL]: https://all-things-andy-gavin.com/goal-test/
[DC]: https://con.racket-lang.org/2013/

## Deciding what belongs in one machine

Let's write a combat controller. For now, our character can be doing
one of two things as far as combat is concerned.

- `Idle` means they're free to start an attack.
- `Attacking` means they're in the middle of a swing.

I say *as far as combat is concerned* because our character could be
sprinting across the map and still be `Idle` according to the combat
controller.

That's a useful way to decide where to draw the line. If a character
can run and attack at the same time, you might give movement its own
machine. Otherwise you can end up writing `RunningWhileAttacking`,
`JumpingWhileAttacking` and, presumably, a fair few more by the time
someone adds swimming.

## Run your first two states

We'll use `StateMachine.typed` so Luau can catch a misspelt state name
before we press Play. We'll also keep the character's speed in a table
so you can try this without setting up a rig.

In a place with the Devkit in `ReplicatedStorage`, add a Script to
`ServerScriptService`, paste in the following code and press Play.

```lua
--!strict
const StateMachine = require(game:GetService("ReplicatedStorage").Devkit.StateMachine)

type Context = { speed: number }
type Moves = {
    Idle: () -> (),
    Attacking: () -> (),
}

const states: StateMachine.States<Context, Moves> = {
    Idle = function() end,

    Attacking = function(ctx)
        const previous = ctx.speed
        ctx.speed = 0

        return function()
            ctx.speed = previous
        end
    end,
}

const character = { speed = 23 }
const combat = StateMachine.typed<<Context, Moves>>(character, states)

combat.start("Idle")
combat.enter("Attacking")
print(combat.current(), character.speed)  -- Attacking  0

combat.enter("Idle")
print(combat.current(), character.speed)  -- Idle  23

combat.destroy()
```

Try changing 23 to whatever you like. We get the right speed back
without ever telling `Idle` what a reasonable walking speed is.

We could have put `ctx.speed = 23` in `Idle`. That works right up until
somebody picks up a speed boost before attacking. And if someone stuns
us halfway through a swing, the next state won't even be `Idle`.

This is why the cleanup lives in `Attacking`. We want to restore the
speed whenever the swing ends, regardless of where we go next. The
returned function remembers the value of `previous` from that particular
swing. Even destroying the machine mid-swing runs the cleanup.

For this example the combat controller is the only thing changing
`speed`. If a boost can wear off *during* a swing, have the movement
system recalculate the speed when you release the character. Restoring
an old value could give them the boost back.

### Context and state arguments

`Context` describes the data we share between states. The `ctx` in
`Attacking` is the very same table we called `character` above.

`Moves` describes the arguments you can give each state. So far both
entries say `() -> ()` because the names alone tell us everything we
need to know. We'll give them a little more to do in a moment.

The annotation on `states` tells Luau what to expect inside each
function. We supply `<<Context, Moves>>` again when we create the
machine so Luau can check calls to `start` and `enter` as well.

## Adding a windup and recovery

So far we've had to tell the controller when to finish attacking.
It would be handy if we could just ask it to swing once and let
the weapon decide how long that takes.

Let's give the sword half a second to land a hit and allow another
fifth of a second before the player can swing again. We'll call that
second part `Recovering`. We'll also add `Stunned`, so we can try
interrupting the attack.

```text
Idle → Attacking → Recovering → Idle
           ↳ Stunned → Idle
```

These are the paths we'll take in the example. You decide which moves
are legal in your game. Luau checks the name and the arguments,
but it will quite happily let you request an attack while stunned.
If the player has to be idle to swing, check
`combat.current() == "Idle"` where you handle the attack request.

### What can I pass to each state?

Here's how the [combat controller](../tests/StateMachine/CombatController.luau)
describes our four moves.

```lua
type Attack = {
    damage: { amount: number, knockback: number },
    windup: number,
    recovery: number,
    onHit: (amount: number, knockback: number) -> (),
}

type Moves = {
    Idle: () -> (),
    Attacking: (attack: Attack) -> (),
    Recovering: (seconds: number) -> (),
    Stunned: (seconds: number, onReady: () -> ()) -> (),
}
```

`Attacking` needs the details of the swing. By the time we get to
`Recovering`, all we care about is how long we have to wait. For a stun
we'll also accept a function called `onReady`. The controller calls it
when the stun wears off, after we've returned to `Idle`.

Writing those arguments down once lets Luau catch a missing `onReady`
or a call like `combat.enter("Recovering", "soon")`. The same checks
apply when one state asks to enter another.

### Who cancels the hit?

We want to schedule a hit half a second from now, but only if we're
still swinging that sword when the time comes. Here's the new
`Attacking` function. We've kept the part that saves and restores our
speed.

```lua
Attacking = function(ctx, state, attack)
    const previous = ctx.speed
    ctx.speed = 0

    state.delay(attack.windup, function()
        attack.onHit(attack.damage.amount, attack.damage.knockback)
        state.enter("Recovering", attack.recovery)
    end)

    return function()
        ctx.speed = previous
    end
end,
```

The extra arguments we pass to `enter` arrive after `ctx` and `state`.
In this case there's just one, the `attack` table.

`state` is what we call a **scope**. We get a fresh one every time we
enter `Attacking`. It keeps track of the work that belongs to this swing.
For instance, `state.delay` schedules the hit and asks the machine to
cancel it if we leave before it lands.

You can do that with a regular `task.delay` too. Pass the thread it
returns to `state.add`. For a single timer either version works.
[The differences](#when-is-stateadd-enough) matter more when you keep
starting tasks in a state that lasts a long time.

### Try interrupting a swing

Stop the playtest. Copy the [complete controller](../tests/StateMachine/CombatController.luau)
into a ModuleScript named `CombatController` beside your Script in
`ServerScriptService`. The module creates the machine and calls
`start("Idle")` for us. Replace the contents of the example Script
with the following and press Play again.

```lua
--!strict
const create = require(script.Parent.CombatController)
const character = { speed = 23 }
const combat = create(character)

combat.changed:Connect(function(current, previous)
    print(previous, "->", current)
end)

combat.enter("Attacking", {
    damage = { amount = 15, knockback = 5 },
    windup = 0.5,
    recovery = 0.2,
    onHit = function(amount: number, knockback: number)
        print("Hit", amount, knockback)
    end,
})

task.wait(0.25)

combat.enter("Stunned", 2, function()
    print("Ready", character.speed)
end)

task.wait(3)
combat.destroy()
```

Here's what you should see in Output.

```text
Idle -> Attacking
Attacking -> Stunned
Stunned -> Idle
Ready 23
```

There's no hit. We left `Attacking` a quarter of a second into the
swing. The machine cancelled the timer and restored our speed to 23
**before** `Stunned` saved it and set it to zero again. If we got that
order backwards, the stun would happily restore our speed to zero
two seconds later.

Now change the first wait to a full second and run it again. This time
you should see `Hit 15 5`, followed by the transitions into `Recovering`
and back to `Idle` before the stun starts.

We're passing a function around locally so we can print the damage
without needing a target. In a networked game the server should check
whether the player can attack and supply the damage and hit logic itself.

## What if the hit itself causes a stun?

Suppose the other player parries the swing. The hit timer has already
fired, and `attack.onHit` calls `combat.enter("Stunned", ...)` on the
attacker. When it returns, we still have one line left to run.

```lua
state.enter("Recovering", attack.recovery)
```

This is where the distinction between `combat` and `state` comes in handy.
`combat.enter` can change the character's combat state for as long as the
machine is running. `state.enter` only works for the swing that gave us
that particular `state`. The parry ended the swing, so the request to
recover does nothing. The stun gets to run its course.

If you're about to change shared data after a wait or a callback,
check `state.isActive()` first. Checking the name alone can fool you.
By then the character might be halfway through a *different* swing.

## When is state.add enough?

If you already have a timer or a connection and want to stop it when
you leave a typed state, `state.add` is usually enough. Here's the
windup from `Attacking` using the ordinary task library.

```lua
const hit = task.delay(attack.windup, function()
    attack.onHit(attack.damage.amount, attack.damage.knockback)
    state.enter("Recovering", attack.recovery)
end)

state.add(hit)
```

You can also add a cleanup function, a [cleanup bin](../src/Devkit/CleanupUtil.luau)
or an instance. Only add an instance if you want it destroyed on exit.

The three helpers below are optional. Here's when I'd reach for each.

### How state.delay handles finished timers

One sword swing starts one timer. Now imagine holding down the attack
button to keep firing a bow. You stay in `Attacking` until you release
the button and start a new timer for each arrow.

With `state.add(task.delay(...))`, the state keeps a reference to every
thread until you release the button. `state.delay` drops each reference
as soon as the callback finishes.

### When does state.spawn register a thread?

Say the sword sets its target on fire. If the first damage tick happens
after a second, this works fine in a `Burning` handler whose context
includes `health`.

```lua
state.add(task.spawn(function()
    while true do
        task.wait(1)
        ctx.health -= 5
    end
end))
```

Move the damage above the wait and the first hit happens before
`state.add` receives the thread. If dealing damage can destroy the
machine, use `state.spawn` to register the thread before it starts.
For example, if `ctx.takeDamage` also handles death, you can write
the loop like this.

```lua
state.spawn(function()
    while state.isActive() do
        ctx.takeDamage(5)
        if not state.isActive() then
            return
        end
        task.wait(1)
    end
end)
```

The second check lets us return immediately if that hit killed the
character. Roblox can't interrupt the running callback halfway through
`takeDamage`.

### What happens to a waiting listener?

`state.add(signal:Connect(callback))` disconnects the listener on exit.
If the signal has already fired and the callback is waiting, disconnecting
won't stop that call from waking up. `state.on` tracks the connection
and the calls in progress so it can try to cancel them too.

### Timing the hit with an animation

Once you have a sword animation you can time the hit to
a marker in the animation. Add a loaded `track: AnimationTrack` to
`Attack` and replace the windup timer and the returned cleanup in
`Attacking` with the following. Make sure the track has a marker
named `Hit`. Otherwise the attack won't reach `Recovering` on its own.

```lua
const track = attack.track
state.on(track:GetMarkerReachedSignal("Hit"), function()
    attack.onHit(attack.damage.amount, attack.damage.knockback)
    state.enter("Recovering", attack.recovery)
end)

track:Play()

return function()
    track:Stop()
    ctx.speed = previous
end
```

The machine disconnects `state.on` listeners before calling your
cleanup. That's useful if you're listening to `track.Stopped` as well.
Stopping the track during cleanup won't call that listener again.

## Transition order and cleanup

### Starting and observing a typed machine

Call `machine.start(name, ...)` once. Until then, `machine.current()`
returns nil and `machine.enter` raises an error. Connect to
`machine.changed` before `start` to see the first transition. In the
combat example we connected afterwards, so the first line we saw was
the change from `Idle` to `Attacking`.

For each transition the machine does the following in order.

1. Update the current name and clean up the previous state.
2. Fire `changed(current, previous, ...)`. On the first call, `previous`
   is nil. The extra arguments are typed as `unknown` here because the
   signal covers every state. Tables are passed by reference.
3. Run the new state's function once.

A request made during setup waits until setup returns. That gives the
machine time to collect the cleanup function before it needs to call
it. Requests run in order. Two states that unconditionally request each
other can keep the machine busy forever.

### Repeating a state

Two consecutive requests for the same state count as one, even when
the arguments differ. Calling `enter("Stunned", ...)` a second time
won't extend a stun. If stuns can stack, keep an expiry time the active
stun can read.

### Waiting inside a state

The state function and its returned cleanup must finish without
yielding. You can wait inside a separate task or a callback passed to
`state.on`, `state.spawn` or `state.delay`. The waits in the example
Script run outside the state functions.

If setup or cleanup yields, the machine reports an error and tries to
cancel the thread. When a typed handler fails, it releases what you've
registered so far. It can't undo a change you made before registering
the cleanup for it.

### Leaving a state and destroying the machine

On exit the scope becomes inactive. The machine disconnects `state.on`
listeners, tries to cancel tasks started through the helpers, then
cleans up `state.add` registrations in order and runs the returned
cleanup. If you add a resource after exit it's cleaned up immediately.
Connecting a new listener through an expired scope raises an error.

Register each task separately. For instance, a `task.defer` inside
`state.spawn` starts another thread. Give it to
`state.add(task.defer(callback))` if it belongs to the same state.
Keep cleanup functions in nested bins free of errors. One failure can
prevent the remaining items in that bin from being cleaned up.

Call `machine.destroy()` when the character goes away. It discards
queued requests, disconnects `changed` and cleans up the active state.
Work you've already started in your own `changed` listener is yours
to stop. Repeated calls to `start` or `destroy` have no effect.

## Choosing a constructor

| What you're building | How to start | How the state changes |
| --- | --- | --- |
| A controller where different states take different arguments | `StateMachine.typed<<Context, Moves>>(ctx, states)` then `start("Idle")` | Call `enter(name, ...)` on the machine or the active scope. |
| A controller where you manage a cleanup bin yourself | `StateMachine.new("Idle", ctx, states)` then `start()` | Call `enterState(name)` on the machine. |
| A client following a state the server publishes | `StateMachine.wrapSource(source, ctx, states)` then `start()` | The source reports changes. The client has no `enterState`. |

With `new` and `wrapSource`, the handler receives the machine as
`self`. Read shared data from `self.context` and put resources in
`self.bin`. The machine empties the bin on exit.
A follower starts listening as soon as you call `wrapSource`, so call `start()` straight away.
An update that arrives first can already run a handler.

See the [Studio checks](../tests/README.md) for the cost of the two cleanup
styles in a small benchmark.

For something as simple as updating a label when an attribute changes,
I'd use [`Observable.Reactive.attributeChanged`](reactivity.md#where-does-the-number-come-from)
and skip the state machine altogether.
