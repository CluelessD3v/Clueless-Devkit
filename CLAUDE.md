# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

---

## Language & Style

### Strict mode
Every module opens with `--!strict`.

### `const` vs `local`
Use `const` for any binding that will not be reassigned — services, requires, module-level constants, and functions. Use `local` only when you know the value will be mutated.

### Casing

| Kind | Convention |
|------|-----------|
| Roblox services, `require` results, Luau types | PascalCase |
| Everything else | camelCase |

### Module header
Every module must open with this block:

```lua
--[[
    ModuleName (Server | Client | Shared)
    ======================================
    Author: Clueless_Dev (1761758398)
    Updated: DD/MM/YY

    Short description.
]]
```

### Function documentation
Use this format on any exported function with non-obvious behaviour or parameters:

```lua
--[[
    functionName
    ============
    What it does.

    @param name : type -- short description
    @return     : type -- short description

    Any notes or caveats.

    ```lua
    -- example if helpful
    ```
]]
```

### Code style

- **String interpolation** — backtick templates only, never `..`.
- **Iteration** — generic `for _, v in t do`. Never `ipairs` or `pairs`.
- **Guards over nesting** — early returns at the top of a function rather than nested `if` chains.
- **Closures over metatables** — use closure constructors with the `.` operator. Never `:` methods or `__index`.
- **Named parameters** — prefer individual named arguments over a single params table.
- **`do` blocks** — use to scope constants and logic that belong together (e.g. one block per tag handler section). Case by case — not mandatory everywhere.
- **Vertical alignment** — align `require` blocks and struct-like table fields when it aids readability.
- **No return literals** — a module's return value must always be a named variable, function, or table. Never return a raw literal. Exception: `return true` is allowed for side-effect-only handlers that have no public API.
  ```lua
  -- bad
  return 'hello world'

  -- good
  const greeting = 'hello world'
  return greeting

  const function doThing() end
  return doThing

  -- allowed (side-effect-only handler, no public API)
  return true
  ```

### Patterns

**Bin pattern** — a bin is a plain table that works like a Janitor: you stash cleanup work into it (connections, threads, functions, instances) during setup, then call `CleanupUtil.empty(bin)` to run all of it at once. The `ObservableUtil.observe*` functions return cleanup functions, making them directly bin-compatible via `table.insert`.

Keep a bin for as long as you need the things inside it. A player bin might
last until the player leaves, while a menu bin might only last until the
menu closes. With `StateMachine.new` and `wrapSource`, the machine empties
`self.bin` each time you leave a state.

```lua
-- Each state handler is a named const function in its own module, returned directly.
-- The FSM states table is just a plain table of these functions.

const function inLobby(self: Types.PlayerFsm)
    -- setup: play music, mount UI, etc.

    table.insert(self.bin, function()
        -- teardown when state exits: cancel in-flight tweens, fade music out
    end)

    -- ObservableUtil.observeAttribute returns a cleanup fn — insert it into self.bin
    -- so the listener is also killed when the FSM exits this state
    table.insert(self.bin, ObservableUtil.observeAttribute(GameState, 'MatchState', function(stateBin, state)
        -- stateBin is emptied before each attribute change; put per-change cleanup here
        table.insert(stateBin, ObservableUtil.attributeChanged(GameState, 'Timer', function(n)
            -- react to timer tick
        end))
        table.insert(stateBin, function()
            -- teardown when MatchState changes again (dismount UI, etc.)
        end)
    end))
end

return inLobby
```

**Tag pattern** — apply a `CollectionService` tag only *after* an instance is fully initialised. Listeners added via `ObservableUtil.tag` are guaranteed to receive a ready object.

**Config → attribute flow** — static config lives in Luau code tables under `Configs/`. Whether any of it gets serialised onto instance attributes is a feature-by-feature call: if other systems need to read a value at runtime without importing the config module, stamp it as an attribute; otherwise leave it in the table. `GameState` is the exception — it is a static `Instance` in `ReplicatedStorage` that acts as a global runtime state container, written to directly (not seeded from config).

---

## Devkit

### `Devkit.CleanupUtil`

Own a feature's connections, threads, instances, and cleanup callbacks in a plain bin.
Use `clean(bin)` to dispose of its contents while retaining nested bin tables, or
`empty(bin)` to remove all entries. `cleanKeys` and `emptyKeys` target selected entries.
Cleanup callbacks run inline and may yield or raise; cleanup order is unspecified.

`nest(bin, key?)` attaches a reusable child bin. `extend(bin)` attaches a child
that removes its parent entry when cleaned. Keep unrelated state outside bins.
The bin type is available from the main require as `Devkit.RCleanupBin`.

### `Devkit.ObservableUtil`

Use `attributeChanged`, `propertyChanged`, `valueChanged`, `sourceChanged`,
`observableChanged`, or `anyAttributeChanged` for callbacks that react to values.
They deliver current state during registration unless `skip` is true, then listen
for later changes. Store the returned connection or cleanup handle in the owner's bin.
`observableChanged` supplies nil for the initial previous value; the others supply
the current value in both slots.

When a callback creates resources for the current value, use `observeAttribute`,
`observeValue`, `observeSource`, or `observeObservable`. Each passes a reusable
state bin and empties it before the next callback. Its returned cleanup function
ends the subscription and disposes of the current state's resources.

Player, character, appearance, humanoid, team, tag, child, descendant, touch, and
click helpers are also available. Their initial-delivery and return contracts
differ; consult the module docs before choosing an owning bin.

The main Devkit require exports `ISource<T>` for `get()` / `changed(callback)`
sources and `IObservable<T>` for objects exposing `Value` and `Changed`.

### `Devkit.ResumeAfter`

Use `ResumeAfter` to wait for signals, tweens, sounds, animation tracks, or
functions together. `first` resumes your thread when one finishes. `all` waits
for every input. Both return a cleanup bin immediately. Save it and call
`coroutine.yield()` on the next line, in the same thread.

Here we play both tweens together, then wait for either button:

```lua
const bin: Devkit.RCleanupBin = {}
bin.sequence = task.defer(function()
    bin.fade = Devkit.ResumeAfter.all(fadeIn, slideIn)
    coroutine.yield()

    bin.buttons = Devkit.ResumeAfter.first(play.Activated, back.Activated)
    coroutine.yield()
end)
```

If the menu closes early, `Devkit.CleanupUtil.empty(bin)` cancels the sequence
and cleans its listeners and deferred threads. Manage playback separately.
For function inputs, `assert(coroutine.yield())` propagates a callback error.

### `StateMachine`

If a label just needs to display the current round, use
`ObservableUtil.attributeChanged`. If each update starts a timer that
you'll need to cancel, `ObservableUtil.observeAttribute` gives you a bin
for it. The equivalents for ValueObjects are `valueChanged` and
`observeValue`.

Reach for a state machine when the round itself has rules for what
happens in the lobby, during a match and when the match ends.

- Use `StateMachine.typed` when the states take different arguments.
  Describe them once in `Moves` and annotate the table of functions
  with `StateMachine.States<Context, Moves>`. The
  [combat example](docs/state-machine.md) shows how that works.
- Use `StateMachine.new` if you want to call `enterState` and manage
  tasks and connections in `self.bin`.
- Use `StateMachine.wrapSource` if something else decides the state
  and you need to follow it.

In a typed state, give `state.add` the resources you want cleaned up when
you leave. You can also return a function to undo a temporary change.
Neither setup nor cleanup may yield.

The [helpers](docs/state-machine.md#when-is-stateadd-enough) are optional.
Use `state.spawn` if the thread needs to be registered before it starts,
`state.delay` if you want to release finished timers as you go, and
`state.on` if a listener might still be waiting when you disconnect it.

### `SpringInstance`

Use a spring when you might change the target while a property is still moving.
It keeps its velocity when you retarget it and disconnects when it settles.

```lua
SpringInstance.target(frame, 18, 0.8, { Position = targetPosition })
const info: Devkit.SpringInfo = { frequency = 18, damping = 0.8, delayTime = 0.15 }
bin.hover = SpringInstance.target(scale, info, { Scale = 1.1 })
```

`frequency` is in radians per second. A damping ratio of 1 is critically damped.
`wait` includes pending delays. The cleanup stops only properties still owned by
that call. Use `SpringInstance.stop(instance)` to stop the whole instance.

### `Devkit.Tween`

Use `Devkit.Tween` for timed animations, reversals, and repeats. Both `create`
and `target` take the instance, properties, and an optional TweenInfo or table.

```lua
bin.fade = Devkit.Tween.target(frame, { BackgroundTransparency = 1 }, { Time = 0.25 })
```

`target` plays immediately and returns cleanup. Use `create` for a tween you
play and destroy yourself, including tweens passed to `ResumeAfter`.
Use `easeValue` when you need each intermediate number in a callback.
Use these helpers instead of calling `TweenService` directly.

### Frame loops

Connect to the appropriate RunService event and keep the connection in the owning bin.

```lua
const RunService = game:GetService("RunService")
table.insert(bin, RunService.PostSimulation:Connect(callback))
```

### `Tagged`

Drop-in for raw `CollectionService` calls with a live-updated internal cache. Prefer `ObservableUtil.tag` / `ObservableUtil.tagInstance` for reactive patterns; use `Tagged` when you need a snapshot or a filtered query (e.g. `Tagged.descendants`, `Tagged.withAncestor`).

### `SpatialQueryUtil`

Never use raw `GetPartBoundsInBox` / `GetPartBoundsInRadius`. Use the builder API for one-shot queries and the Zone API for ongoing area tracking (stateful, fires `entered`/`exited` automatically).

### `AnimationUtil`

Maintains an `(Animation, Model)` cache — safe to call every frame. Store `Animation` instances as constants so the same object is always used as the cache key.

---

## Project

### Commands
```bash
rojo serve default.project.json   # sync via Rojo
argon serve                        # sync via Argon (alternative)
wally install                      # install packages
```

### Folder → Roblox mapping

| `src/` | Roblox |
|---|---|
| `Bootstrap/Main.client.luau` | `StarterPlayer/StarterPlayerScripts/Main` |
| `Bootstrap/Main.server.luau` | `ServerScriptService/Main` |
| `Devkit/` | `ReplicatedStorage/Devkit` |
| [Game/](src/Game/README.md) | `ServerStorage/Game` at build time, filtered copy in `ReplicatedStorage/Game` at runtime |

### Module types

Each folder in `src/Game` can contain a server `Service`, a client `Controller`, shared helpers, and more feature folders. Discovery stops at ModuleScripts. Only the exact names `Service` and `Controller` start automatically.

Keep private code under `Service`. Everything else is shared, including files like `InventoryService.luau`. Require helpers directly using relative paths and avoid circular requires.

A module can return anything. Bootstrap calls hooks only on tables that expose them. Set the entry point's `Enabled` attribute to false to skip automatic startup.

### Bootstrapper (`Devkit`)

`Devkit.bootstrap(modules, flags, players?)` starts the modules in two passes:

1. **Require + `onInit`**: Bootstrap requires each module in order and waits for its optional `onInit(flags)` to finish. An error here stops bootstrap.
2. **`onReady`**: Once initialization finishes, bootstrap starts each `onReady(flags)` in its own thread. If one hook yields or errors, the others can still start. When bootstrap returns, some hooks may still be running.

With the optional third argument, services receive `onPlayerLoaded(player, data, bin)` per session and controllers receive `onPlayerLoaded(snapshot)` once for the local player. See [player data](src/Game/README.md#player-data).

The server starts services in `ServerStorage.Game` and publishes a copy without the `Service` branches. The client waits for the complete copy before starting controllers. On each side, `Devkit.getFeatureModules` sorts by numeric `Order` (default 0), then folder path.

### `Constants`

Central registry for all static identifiers. Always use `Constants.tags.*`, `Constants.attributes.*`, `Constants.matchState.*`, and `Constants.roundState.*` — never hardcode these strings.

### Networking

Use [Zap](src/Game/README.md#networking-with-zap) for feature messages. Edit `Network.zap` and run `Zap.bat`. Commit the generated `Network.luau` files under both entry points. Require `script.Network` directly from each. Register callbacks in `onInit` and send the first requests from the controller's `onReady`. For local events, use `Devkit.NamedSignal`.

### Data layer

Server startup doesn't guarantee a player's profile is ready. If the client needs initial data, have it request the snapshot once its listeners are connected. The server checks that the profile is loaded and only sends the fields the player should see.

---

## Task Design Documents (TDDs)

All task-related GitHub issues follow a three-section format. When asked to create or edit an issue, produce exactly this structure — no more, no less.

### Format

```
## Description
Player-facing framing: what the feature is and why it exists. As long as it needs
to be — no length target. Prioritise precision and clarity over brevity.

## Acceptance Criteria
- [ ] Observable, testable condition written as a plain statement.
- [ ] One condition per checkbox. No implementation detail here either.
- [ ] Cover the happy path and any edge cases worth calling out explicitly.

## Implementation Guidelines
> Optional. Omit entirely if there are no strong opinions on how.

Bullet points only. Each point is a constraint, a pattern to follow, a Devkit API
to prefer, or a footgun to avoid — not a step-by-step recipe. Think "steer away
from wrong turns", not "here is the algorithm".
```

### Rules

- **Description** is player/designer framing. Never mention specific functions, modules, or APIs here.
- **Acceptance Criteria** are observable outcomes, not implementation steps. If a checkbox mentions a function name it belongs in Implementation Guidelines instead.
- **Implementation Guidelines** is the only section where code, module names, event names, patterns, and API choices belong. Always optional — omit the section header entirely when empty rather than leaving it blank.
- When editing an existing issue to add this structure, preserve the original intent of the description verbatim; only reformat, never reinterpret.

### Closing notes

When a task is done, add a brief closing note (comment, annotation, or inline text — whatever the tracker supports) with two sections:

- **Deviations** — anything that diverged from the spec: a module renamed, a state removed, a mechanism swapped for a better one. One bullet per item.
- **Additions** — anything implemented beyond the acceptance criteria that is load-bearing or non-obvious.

Keep it to bullet points. The closing note + the AC checkboxes are the complete record. No separate implementation documents are needed once a task is closed — delete them.

---

## Workflow Rules

### Stop-and-ask rule
If at any point a spec is ambiguous, contradicts the existing code, or the right approach is genuinely unclear — **stop**. Describe the incongruency in one sentence and wait for direction. Never resolve ambiguity by guessing or by picking the path of least resistance.

### Devkit reuse
Before writing any utility function or helper, check `.claude/skills/style-check/references/devkit-catalog.md`. Use an existing Devkit module when it covers the need.

### Issue-first rule
No production code without an open GitHub issue. If the work doesn't map to an existing issue, flag it to the user before writing code. Creating issues is the PM's job (via `/new-build`); coding is Claude's job.
