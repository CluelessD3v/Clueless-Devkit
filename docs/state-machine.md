# State machines

[Overview](../README.md) · [StateMachine.luau](../src/Devkit/StateMachine.luau) · [Combat controller](../tests/StateMachine/CombatController.luau)

Say you're halfway through swinging a sword when someone stuns you. A
moment later, your sword deals 15 damage anyway.

The stun worked. You can't move. Trouble is, the `task.delay` you started
when you swung the sword is still waiting to deal damage.

You could teach the stun how to cancel a sword swing. What happens when
you add a bow? Or when the player puts the sword away halfway through the
swing?

[StateMachine](../src/Devkit/StateMachine.luau) lets you put the code
that cancels the swing right beside the code that starts it. Then it
doesn't matter *why* you stopped attacking.

## Try interrupting a swing

Let's use the [combat controller](../tests/StateMachine/CombatController.luau) from
the [test project](../tests/README.md#run-in-studio). It keeps the
character's speed in a table and lets us decide what to do when a hit
lands. That means we can try this in the server command bar without
setting up a character or making any animations.

```lua
const create = require(game.ServerStorage.Tests.CombatController)
const ctx = { speed = 16 }
const machine = create(ctx)

machine.enter("Attacking", {
    damage = { amount = 15, knockback = 5 },
    windup = 0.5,
    recovery = 0.2,

    onHit = function(amount: number, knockback: number)
        print("Hit", amount, knockback)
    end,
})

task.wait(0.25)

machine.enter("Stunned", 2, function()
    print("Ready", ctx.speed)
end)

task.wait(3)
machine.destroy()
```

You should see `Ready 16` after the stun wears off. No `Hit 15 5`.

Try changing the first wait to a full second. This time the hit lands
before the stun, so you should see both messages. Let's have a look at
what made the difference.

## Who cancels the hit?

Here's the part of the controller that runs when we enter `Attacking`.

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

`ctx` is the table we passed to `create`. Every state sees the same
table. `attack` is the one we passed to `enter` for this particular
swing.

We call `state` a **scope**. It keeps track of everything we ask the
machine to clean up for this swing. By using `state.delay` we've asked
it to cancel the timer if we leave `Attacking` before the hit lands.

What about the character's speed? We set it to zero. How does the
machine know what to put it back to?

It doesn't. That's what the function at the bottom is for. We saved the
old speed in `previous`, and the machine calls the function we returned
when we leave `Attacking`.

The order matters here. The attack restores our speed to 16 **before**
the stun saves it and sets it to zero again. Otherwise the stun would
happily restore our speed to zero two seconds later.

## What can I pass to each state?

We gave `Attacking` a table, but we gave `Stunned` a number and a
function. I'd like Luau to catch it if I mix those up. Here's the top of
`CombatController.luau`.

```lua
const StateMachine = require(game:GetService("ReplicatedStorage").Devkit.StateMachine)

type Context = { speed: number }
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

Read `Stunned` as “give me a duration in seconds and a function to call
when the character can move again.” The `()` after the arrow means
there's nothing to return to the caller of `enter`.

`Moves` is a type. You don't have to write a second set of functions to
go with it. Luau uses it to check the arguments to `machine.start`,
`machine.enter` and `state.enter`.

```lua
machine.enter("Idle")              -- OK
machine.enter("Recovering", 0.2)   -- OK
machine.enter("Idle", 0.2)         -- Idle takes no extra arguments
machine.enter("Stunned", 2)        -- Where's onReady?
```

Those checks happen while you're writing the code. If a player asks the
server to attack, the server still needs to check the request and choose
the damage. We can pass `onHit` here because the controller and the code
calling it run on the same side of the network.

## Putting the controller together

Let's put the attack into the table with the other three states. The
annotation on `states` gives Luau enough information to fill in the
parameters of each function. Try typing `attack.` inside `Attacking`. You
should see `damage`, `windup`, `recovery` and `onHit`.

```lua
const states: StateMachine.States<Context, Moves> = {
    Idle = function() end,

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

    Recovering = function(_, state, seconds)
        state.delay(seconds, function()
            state.enter("Idle")
        end)
    end,

    Stunned = function(ctx, state, seconds, onReady)
        const previous = ctx.speed
        ctx.speed = 0

        state.delay(seconds, function()
            state.enter("Idle")
            onReady()
        end)

        return function()
            ctx.speed = previous
        end
    end,
}

const function create(ctx: Context)
    const machine = StateMachine.typed<<Context, Moves>>(ctx, states)
    machine.start("Idle")
    return machine
end

return create
```

Why write `Context` and `Moves` twice? The first pair tells Luau what
to expect as we write the functions. The `<<Context, Moves>>` in
`create` tells Luau which arguments to allow when we call `start` or
`enter`. It can't reliably infer that from the finished table.

`Idle` has an empty function because there's nothing to start when we get
there. `Recovering` has a timer, but it doesn't return a cleanup
function. The machine already knows how to cancel that timer.

## What if the hit itself causes a stun?

Imagine the other player parries our swing. The timer has already fired
and we're halfway through running this code.

```lua
attack.onHit(attack.damage.amount, attack.damage.knockback)
state.enter("Recovering", attack.recovery)
```

Suppose `onHit` puts us in `Stunned`. When it returns, the next line
still runs. So why don't we go straight into `Recovering` and skip the
stun?

Remember that `state` belongs to one swing. Once that swing ends,
`state.enter` ignores further requests. That's why we use `state.enter`
here. Calling `machine.enter` would let the old attack change the
character's state again.

That protection only applies to calls through `state`. If you're about to
write to `ctx` after a wait or a callback that might have ended the
attack, check `state.isActive()` first. Checking the name alone can fool
you. The character could already be halfway through a *different* swing.

## What else stops when I leave?

Say you now have an animation with a marker named `Hit`. You'd probably
prefer to move the marker in the animation editor whenever you change the
swing, instead of adjusting `windup` by hand.

Add `track: AnimationTrack` to `Attack` and pass in the loaded track. You
can then replace the timer and the return function in `Attacking` with
the following.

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

The machine disconnects listeners you set up with `state.on` before it
runs your cleanup. That's particularly handy if you're also listening to
`track.Stopped`. Stopping the track during cleanup won't call that
listener again.

Make sure the marker actually exists. Without it, this version stays in
`Attacking` until something else changes the state.

### Can I use task.wait?

You can wait inside a callback you pass to `state.spawn`, `state.delay`
or `state.on`. The state function itself has to finish so the machine can
collect its cleanup and move on to the next request. The cleanup function
has to finish without waiting too.

If either yields, the machine reports an error and tries to cancel the
thread. If a typed state fails to start, the machine cleans up what
you've registered so far. It can't restore a speed you changed if the
function failed before returning its cleanup.

A plain `task.delay`, `task.defer`, `task.spawn` or `:Connect()` creates
work the machine can't see, even inside a callback it started for you.
Use the helpers each time you start work. If another library hands you a
connection, thread, instance, cleanup function or bin, you can give it to
`state.add`. Only hand over an instance if you want it destroyed on exit.

On exit the machine marks the scope inactive, disconnects its listeners
and tries to cancel its pending tasks. It then cleans up the things you
added in order, including the function you returned. If you pass a bin to
`state.add`, keep its cleanup functions short and make sure they don't
throw. An error can prevent `CleanupUtil` from reaching the other items
in that bin.

A resource you add after leaving gets cleaned up immediately. Trying to
connect a new listener through an expired scope raises an error.

A running thread may have to yield before Roblox can cancel it. Keep
loops interruptible, and take care if two callbacks can write to the same
data. The machine processes state changes in order, but two callbacks can
still overwrite each other's changes.

## A few details that matter in a game

**Can I extend a stun by calling `enter("Stunned", ...)` again?** No. Two
consecutive requests for the same state count as one, even if you change
the arguments. If stuns can stack, keep the expiry time somewhere the
active stun can read it.

**When does the next function run?** If you request another state while
the current state function is still setting up, the machine lets that
function finish first. It then handles the requests in order. Watch out
for two functions that immediately send you back to each other. They'll
keep the machine busy forever.

**How do I watch the state change?** Connect to `machine.changed` before
`start` if you want to see the first change. The signal fires after the
old cleanup and before the new state function runs.

Your listener gets the current name, the previous name and any extra
arguments. The previous name is nil the first time. The extra arguments
are typed as `unknown` because the same listener hears about every state.
If you pass a table, the listener and the state function see the same
table, so be careful about editing it.

**When do I call `start` and `destroy`?** Start the machine once you've
connected your listeners. Until then, `machine.current()` returns nil
and `machine.enter` raises an error.

Call `machine.destroy()` when the character goes away. It clears pending
requests, disconnects `changed` and cleans up the active state. Any work
you've already started in your own `changed` listener is yours to stop.
Calling `start` or `destroy` a second time has no effect.

## Do I need the typed version?

If you already use `StateMachine.new`, you can keep using
`machine.enterState(name)` and putting connections and tasks in
`self.bin`. The machine empties that bin when you leave the state. That
cost less per transition in [our Studio tests](../tests/README.md).

If the server decides when a round starts and your client just needs to
show the countdown, use `StateMachine.wrapSource`. It reads the current
state and listens for changes. The client gets the same cleanup bin
without needing a way to start a round itself.
