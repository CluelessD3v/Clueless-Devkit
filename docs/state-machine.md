# State machines

A sword swing has a windup. If a stun interrupts the swing, the hit should
never land. If the stun ends, the character should get their old speed back.
Those two rules are a good reason to give each visit to a state its own
lifetime.

Here's the whole call site for the [combat controller](../tests/StateMachine/CombatController.luau).
The example uses a plain table for movement so you can run it without a rig.

```lua
const create = require(script.Parent.CombatController)
const ctx = {speed = 16}
const machine = create(ctx)

machine.enter("Attacking", {
    damage = {amount = 15, knockback = 5},
    windup = 0.3,
    recovery = 0.2,
    onHit = function(amount: number, knockback: number)
        print("Hit", amount, knockback)
    end,
})

machine.enter("Stunned", 2, function()
    print("Ready", ctx.speed)
end)
```

You should see `Ready 16` after two seconds and no hit. Remove the stun and
you'll get one hit followed by recovery. Call `machine.destroy()` when the
character goes away.

## Where do the argument types come from?

Write the arguments for each state once in `Moves`. Each field is a function
**type**. You never have to build a table of placeholder functions.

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

The type checker uses the keys to build overloads for `start` and `enter`.
For example, `machine.enter("Recovering", 0.2)` works. Leave out the number,
give it a string, or try to pass that number to `Idle` and you'll get a type
error. The same checks apply to `state.enter` inside each body.

## Write the states

Annotate the table so Luau knows the type of each parameter as you write the
function. The first two parameters are the persistent context and the scope
for this visit. The rest come straight from the selected signature.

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

The explicit `<<Context, Moves>>` tells Luau which signatures to use at the
constructor. The checker can't reliably infer them backwards from the handler
table. All the overload generation happens during type checking. At runtime
the queue preserves argument order and nils. Tables and functions travel by
reference. Check untrusted input separately and keep function payloads local.

Notice what happens if `onHit` causes a stun. The old attack's scope expires
before `onHit` returns. Its next line asking for recovery does nothing, even
if the character has already started another attack.

## What belongs to a state?

Use ordinary functions for setup. Return one function if you need to undo
something on exit. Setup and cleanup must finish without yielding. A yield
reports an error and the machine attempts to cancel that thread. A failed
typed setup releases its registered resources. It doesn't undo arbitrary
writes you've already made.

| If you need to… | Use |
| --- | --- |
| Watch an engine signal | `state.on(signal, callback)` |
| Wait before doing something | `state.delay(seconds, callback)` |
| Run work that can yield | `state.spawn(callback)` |
| Own a connection, instance, thread, cleanup function or bin | `state.add(resource)` |
| Check whether this visit still owns a write | `state.isActive()` |

For example, inside an animation-driven attack you could replace the windup
timer with a marker. Connect before playing the track.

```lua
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

Exit invalidates the scope, disconnects `state.on` listeners and attempts to
cancel pending workers, including suspended signal callbacks. Then it disposes
explicit registrations in order, including the cleanup returned by setup.
A resource added after exit is disposed immediately. A new `on` registration
after exit raises an error. Keep nested bin cleanup synchronous and infallible.
One failing item inside a nested bin can interrupt that bin's cleanup.

A coroutine around setup can't discover raw `task.spawn`, `task.defer`,
`task.delay` or connections created inside it. This also applies to work
started by a managed callback. Use the scope helpers each time you start
work. For existing APIs, register the handle immediately. A raw
`task.spawn` can run before you receive its handle, so prefer `state.spawn`.

Cancellation is cooperative. A running callback can execute more lines after
it transitions. Return immediately or check `state.isActive()` before writing
to shared data, especially after another function can re-enter the machine.
An infinite loop without a yield cannot be interrupted. Keep one serial owner
for the machine. Two live workers can still race over the same data.

## Lifecycle and compatibility

- `machine.current()` is nil before `start`. Calling `enter` before startup
  raises an error. Repeated starts and destroys are harmless.
- Transitions drain in order. A body can queue another transition. The next
  body runs after setup returns. Repeating the last requested name does
  nothing, even with different arguments. Avoid cycles of unconditional
  transitions, which can keep the queue busy forever.
- `machine.changed` fires after the previous exit and before setup with the
  current name, previous name and payload. The payload here is unknown
  because this signal spans all states. Keep typed logic in the bodies.
  Destroy disconnects the signal. Already-running external listeners and
  their work belong to the caller.
- Existing `StateMachine.new` drivers and `wrapSource` followers keep their
  `self.bin` interface. Use these for manual ownership or external state.
  Scoped workers add scheduling and bookkeeping cost. Prefer a direct bin
  for simple, frequently repeated registrations when you own cancellation.

See [the checks](../tests/README.md) for the static fixtures and Studio stress run.
