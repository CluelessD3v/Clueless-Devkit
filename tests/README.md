# State machine checks

The [combat example](StateMachine/CombatController.luau) uses a table for
movement so it doesn't need a character, assets or a data store. The test
project is separate from the default game.

## Check the types

From this folder, use a Luau LSP that supports `const` and explicit type
arguments (tested with 1.71.0) and a Roblox definitions file.

```sh
rojo sourcemap state-machine.project.json -o sourcemap.json
luau-lsp analyze --sourcemap=sourcemap.json --defs=PATH_TO_ROBLOX_DEFINITIONS --ignore="**/NamedSignal/**" ../src/Devkit/StateMachine.luau StateMachine
```

The ignore filter suppresses existing diagnostics inside the vendored signal
implementation. Its exported types still resolve. The checked files should
pass. In a scratch copy, remove the `-- REJECT ` prefix from the nine lines
in [Types](StateMachine/Types.luau) and run it again. Expect a diagnostic on
each line. For handler checks, change the recovery argument to `false`, read
`attack.missing` or pass an argument to `onReady` in the controller.

## Run in Studio

Build from this folder with `rojo build state-machine.project.json -o checks.rbxlx`.
Open the result, start Play and run this in the server command bar.

```lua
local results = require(game.ServerStorage.Tests.Run)()
print(results.passed, results.races, results.stats)
task.wait(10)
print("Payloads still reachable", results.remaining())
```

Expect 10 lifecycle cases, 90 signal interruptions, 90 timers and 90 attacks.
Thirty attacks are destroyed immediately. Of the 60 hits, 30 cause a stun
inside the hit callback. A stale recovery request must never override that
stun. The scheduler checks exercise real frame timing. If they fail on a
busy server, inspect the event counts and timing before interpreting the result.

The stress pass creates 10,000 machines and enters the resource-owning state
twice per machine. Expect 40,000 disposals and zero stale or resumed workers.
`cpu` is elapsed time in seconds inside the measured loops, excluding frame
waits. It isn't process CPU usage. The loop is labelled `DevkitStateBurst`
in the MicroProfiler.

The weak table tracks one payload per machine. The first sample can include
objects awaiting collection. Recheck after GC advances. Ten seconds doesn't
guarantee a collection. `gcinfo()` includes other activity in the VM. A zero
weak count establishes that the sampled payloads were released.

## Miami Retreat Dev, 2027-01-01

Isolated Play sessions only. No changes to the saved place.

| Probe | Observed |
| --- | --- |
| 10,000 machines per side, client and server | 40,000 disposals each, zero stale callbacks, zero suspended workers resuming after exit, zero payloads remaining after collection |
| Scheduler cases on each side | 90 events, 90 timers, 60 hits, 30 completed stuns, zero stale writes |
| 300 server loops and Heartbeat listeners | 2,700 loop ticks and 2,100 events before destroy, zero additional calls during 60 frames after destroy |
| Raw task control | Both unmanaged tasks ran after destroy. The managed equivalents and a registered raw timer did not. Yielding setup and cleanup each reported an error and did not resume. |

In four server runs of 5,000 alternating transitions per case, an empty
manual state took 1.07–1.47 µs per transition and an empty typed state took
2.60–3.66 µs. Registering a 60-second timer on each entry and cancelling
on exit took 2.55–4.14 µs with a manual bin and 4.54–5.28 µs with
`state.delay`. These are local elapsed times, including cleanup, with frame
waits excluded. They are useful for comparing ownership costs in this run.

These checks cover serial scheduler interleavings and sampled lifetimes.
They don't prove the absence of leaks or races in arbitrary gameplay code,
parallel Actors or callbacks that create unregistered work.
