# Testing Observable

To try the [spectator panel](../docs/reactivity.md) under rapid changes,
build the [Observable checks](Observable/Run.luau) from the `tests` folder.

```sh
rojo build observable.project.json -o observable-checks.rbxlx
```

Open the place, start Play and use the server command bar.

```lua
const results = require(game.ServerStorage.Tests.Run)()
const stats = results.stats
print(results.stale, results.removed, stats.calls, stats.closed, stats.destructors)
print("Seconds for 100,000 changes and 100,000 repeats", stats.seconds)
print("Payloads still reachable", stats.remaining())
task.wait(10)
print("After a pause", stats.remaining())
stats.destroy()
```

Expect `0, 100, 100000, 20000, 20000`. We cancel suspended callbacks, simulate
100 character removals and send each number twice. Only the first
write should notify the listener. Each of the 10,000 subscriptions
creates two scopes, one on connection and one on the next change.
Each scope holds a resource and each callback returns a destructor.
The last two counts tell us that every resource was cleaned and every
destructor ran. We also check that the scope is empty when it runs.

The panel opens 500 times on a target with zero health. Each time,
its first health update closes it. Healing the target afterwards
should leave the callback count at 500.

We also swap weapons 1,000 times. Both weapons fire after each swap,
but only the equipped weapon should update the ammo display. Including
the initial value and the value shown at each swap, that's 2,001 draws.

The publisher stays alive while you check the weak references. A
positive count can mean the collector hasn't run yet. Sample again
after collection before investigating a leak. Call `stats.destroy()`
when you've finished sampling.

# Testing the state machine

If you change how a state ends, try interrupting an attack. Can the
old hit still land? Does the character get their speed back? What if
the hit itself starts a stun?

The [combat controller](StateMachine/CombatController.luau) keeps the
character's speed in a table so we can try all three without a rig.
The tests have their own Rojo project. You can run them without
starting your game.

## Run in Studio

From the `tests` folder, build a place with the controller and the
checks in `ServerStorage.Tests`.

```sh
rojo build state-machine.project.json -o checks.rbxlx
```

Open `checks.rbxlx`, start Play and run this in the server command bar.

```lua
local results = require(game.ServerStorage.Tests.Run)()
print(results.passed, results.races, results.stats)
task.wait(10)
print("Payloads still reachable", results.remaining())
```

You should get 10 passing [lifecycle tests](StateMachine/StateMachine_Test.luau).
The other two tables tell you what happened when we interrupted callbacks
and repeatedly created and destroyed machines.

### Why did only 60 of the 90 attacks land?

[Scheduler](StateMachine/Scheduler.luau) destroys every third machine
before the hit can land. Of the 60 hits left, half stun the attacker.
If the old attack manages to put the character into recovery afterwards,
it cuts the stun short and the test fails.

The same test fires a signal 90 times. Each time, the listener starts,
waits a frame and tries to change a counter. A timer ends the state
while the listener is waiting. Both callbacks should have started 90
times, and neither should have changed the counter after the state ended.
Look for `events = 90`, `timers = 90` and `stale = 0`.

These checks use Studio's scheduler. If a count is off, check which
callbacks started and which resumed before drawing conclusions about
what leaked.

### Is the machine still holding onto anything?

[Stress](StateMachine/Stress.luau) creates 10,000 machines. Each one
enters `Live` twice. Each visit registers one cleanup function with
`state.add` and returns another. That's where `exits = 40000` comes
from. Both `stale` and `resumed` should be zero.

We also give each machine a table and keep a weak reference to it.
That lets us count how many tables are left without keeping them alive
ourselves. `stats.retained` is the first count. `results.remaining()`
counts again whenever you call it.

If the second count is still above zero, give the garbage collector
time to run. Ten seconds is just a convenient time to check. A count
of zero tells us the collector reclaimed all the tables we tracked.
The memory readings from `gcinfo()` include other scripts too.

For timing, look for `DevkitStateBurst` in the MicroProfiler.
`stats.cpu` measures elapsed seconds inside the test loops. It excludes
the waits between batches and doesn't measure total CPU usage.

## Check the types

Try passing a number to `Attacking` in [Types.luau](StateMachine/Types.luau).
Luau should catch that before you press Play.

To check all the examples together, run these commands from `tests`.
Point `--defs` at your Roblox definitions file. We used Luau LSP 1.71.0,
which understands `const` and explicit type arguments.

```sh
rojo sourcemap state-machine.project.json -o sourcemap.json
luau-lsp analyze --sourcemap=sourcemap.json --defs=PATH_TO_ROBLOX_DEFINITIONS --ignore="**/NamedSignal/**" ../src/Devkit/StateMachine.luau StateMachine
```

The first run should pass. We ignore existing diagnostics inside
`NamedSignal` while still checking code that uses its exported types.

In a scratch copy, remove the `-- REJECT ` prefix from the nine calls
in `Types.luau` and run the checker again. You should get an error on
each of those lines. You can also try passing `false` to `Recovering`
inside the attack, reading `attack.missing` or calling `onReady(1)`.
Luau should catch all three inside the controller.

## Miami Retreat Dev, 2027-01-01

We ran the checks in Play on both the client and the server. The
saved place didn't change. We also tried two things outside the test
runner to see what happened to ongoing work after `destroy()`.

| Check | What happened |
| --- | --- |
| 10,000 machines on each side | Each side ran 40,000 cleanup functions. No old callbacks ran and no suspended tasks resumed after exit. The collector reclaimed all the tables we tracked. |
| Interrupted callbacks on each side | Each side recorded 90 events, 90 timers, 60 hits and 30 completed stuns. Neither side recorded a write after exit. |
| 300 server loops and Heartbeat listeners | We counted 2,700 loop iterations and 2,100 events before destruction. Neither count changed over the next 60 frames. |
| Tasks started directly and through the state | Both unregistered tasks ran after destruction. The tasks we started through the state and the timer we registered with `state.add` stopped. Waiting in setup or cleanup produced an error in each case. Neither function resumed. |

### What did the extra cleanup cost?

We switched back and forth between two states 5,000 times per run.
Here are the ranges across four server runs, including cleanup time
and excluding waits between frames.

| Work per transition | `new` with a manual bin | `typed` with a scope |
| --- | ---: | ---: |
| Run an empty function | 1.07–1.47 µs | 2.60–3.66 µs |
| Start a 60-second timer and cancel it on exit | 2.55–4.14 µs | 4.54–5.28 µs |

The manual bin was faster in these runs. If you're choosing between
the two for a busy part of your game, measure how often it actually
changes state.

These checks exercise callbacks taking turns on the same scheduler.
They don't cover parallel Actors or every way your own callbacks
might share data or start work outside the machine.
