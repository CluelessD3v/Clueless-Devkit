# Project Guidelines

Guidelines for working in this pure Luau Roblox game project.

## Module Basics

- Every Luau module should start with `--!strict`.
- New modules should include a header comment with `Clueless_Dev (1761758398)`, an `Updated: YY/MM/DD` date, and a short overview.

```lua
--!strict
--[[
    Flags (Shared)
    ==============
    Author: Clueless_Dev (1761758398)
    Updated: YY/MM/DD

    Overview here.
]]
```

## Architecture

- Group gameplay by feature under [src/Game](src/Game/README.md). Each folder can have a `Service`, a `Controller`, shared modules, and nested features.
- Rojo maps `src/Game` to `ServerStorage.Game`. The server keeps that tree and publishes a filtered copy to `ReplicatedStorage.Game`. Use relative requires inside features.
- Only `Service` and its descendants stay private. Put server-only helpers under `Service/init.luau`. A sibling named `InventoryService` is shared.
- Keep the two startup scripts in `src/Bootstrap`. Rojo maps `src/Devkit` to `ReplicatedStorage.Devkit`.
- Use `Devkit.View.new(root, params)` for UI with an open/close lifecycle. Keep lifetime connections in `view.bin`, per-opening resources in the `onOpen` bin, and exit animations in the `onClose` bin. Observe `view.state` instead of maintaining separate visibility flags.
- Config modules hold tuning data and should return frozen data when practical.
- Type modules should stay inert: export types, stable state names, and frozen lookup tables, but do not own runtime behavior.
- Command modules should be small command table modules that validate input, call services, and reply.

## Lifecycle

- Only ModuleScripts named exactly `Service` (server) or `Controller` (client) start automatically. Discovery follows folders and stops at ModuleScripts. Require helpers directly and keep requires acyclic.
- Entry points start by ascending numeric `Order` attribute (default 0), then folder path. Set `Enabled` to false to skip automatic startup.
- Modules may expose `onInit(flags)`, `onReady(flags)` and `onPlayerLoaded`. See [player data](src/Game/README.md#player-data).
- With a loader, services receive `onPlayerLoaded(player, data, bin)` once per loaded session. Mutate the live data as changes happen. Own connections in the per-service bin. After a yield, check `PlayerData.getData(player)` before writing.
- Controllers receive `onPlayerLoaded(snapshot)` once for the local player. Send only selected fields via Zap. Keep templates and sequential migrations under `PlayerData/Service`.
- Use `onInit` for setup other modules need at startup. Bootstrap waits for each `onInit` before requiring the next module.
- After initialization, bootstrap starts each `onReady` in its own thread and returns without waiting for the hooks to finish. Use it for cross-system wiring, frame loops, tag scans, and subscriptions. Never assume another `onReady` has finished.

## Coding Practices

- Use `const` for immutable data, for example `const x = 10`. Use `local` only for mutable values or forward declarations.
- Prefer clear domain names over abbreviations. Common terms like `fsm`, `bin`, `dt`, `ui`, `vfx`, `uid`, and `ctx` are fine when they are established by context.
- Prefer guard clauses over deeply nested conditionals.
- Use Luau `if else` expressions instead of `and`/`or` ternary logic.

```lua
const x: number? = if y then z else nil
```

- Check `src/Devkit` and existing features in `src/Game` before writing new utility behavior.

### Table Naming: `info` vs `params`

- Do not name table-shaped argument or type aliases `Options`. Use either `params` or `info`.
- Use `info` for descriptive data or state. An `info` table tells what something is: object data, player/session data, save data, marketplace asset data, or authored asset metadata.
- Use `info` for creation/register tables when the table describes the initial state of the object being created.
- Use `params` for action configuration. A `params` table tells an engine system, service method, or operation how to execute: filters, target slots, counts, lock states, teleport/raycast/overlap configuration, or other call-time behavior.
- Type aliases should follow the same rule: `type AddParams = InventoryTypes.AddParams`, not `AddOptions`.
- Variable names should follow the same rule: `insertParams`, `raycastParams`, `playerInfo`, `assetInfo`.

```lua
type PlayerInfo = {
    username: string,
    level: number,
    isPremium: boolean,
}

const playerInfo: PlayerInfo = {
    username = "RobloxDev",
    level = 50,
    isPremium = true,
}

const function populateProfileCard(info: PlayerInfo)
    usernameLabel.Text = info.username
    levelLabel.Text = `LVL {info.level}`
end
```

```lua
type InsertParams = {
    count: number?,
    slot: number?,
}

const hitscanParams = RaycastParams.new()
hitscanParams.FilterType = Enum.RaycastFilterType.Exclude
hitscanParams.FilterDescendantsInstances = { player.Character }

const result = workspace:Raycast(origin, direction, hitscanParams)
```

### Type Naming

- Prefix exported record/data table types with `R`, for example `RInventory`, `RSlot`, or `RPlayerInventory`. A record describes state or data fields.
- Prefix exported interface/contract table types with `I`, for example `IInventoryStore` or `IInteractable`. An interface describes behavior a value must provide.
- Do not add `R` or `I` to params/info tables. Keep action configuration as `Params` and descriptive metadata as `Info`.
- Primitive aliases, string unions, ids, enum-like unions, and scalar domain aliases should keep clear domain names without `R` or `I`.
- Avoid adding `Record` or `Interface` suffixes when the prefix already communicates the category.

## Offensive Programming

- Assert aggressively at service boundaries, lifecycle entry points, and invariant checks so failures are loud and close to the cause.
- Do not silently return on invalid state, missing required instances, malformed config, failed ownership checks, or impossible branches.
- Silent `return` is only allowed when it is a documented, valid return path that satisfies the function contract, such as returning `nil` from a lookup or ignoring an idempotent no-op.
- If a caller violates the contract, use `assert` or `error` with a message that names the service/function and the broken assumption.
- Only soften a failure into `warn`/`return` when explicitly requested or when the function contract says best-effort behavior is valid.

```lua
const character = player.Character
assert(character, `[PlayerManagerService] {player.Name} has no character`)

const state = PlayerManagerService.getState(player)
assert(state, `[PlayerManagerService] {player.Name} has no replicated state`)
```

## Flat Code

- Generate the flattest code that still reads clearly.
- Follow these core code-structure principles to avoid abstraction rabbit holes:
  - **INLINE (*Isolate Necessary Logic, Inline Nothing Else*)**: Keep standard checks, single property accesses, and local conditionals directly in the main execution flow. Only extract a helper when it owns real complexity or lifecycle.
  - **YAGNI (*You Ain't Gonna Need It*)**: Do not build utility functions, layers, or abstractions for theoretical future use cases. Solve only the immediate problem at hand.
  - **AHA (*Avoid Hasty Abstractions*)**: Prefer local duplication over premature abstraction. Resist introducing single-use helpers until a clear, repeated pattern demands it.
  - **KISS (*Keep It Simple, Stupid*)**: Keep logic straightforward and transparent. Do not hide simple language constructs or direct engine calls behind thin wrapper functions.
  - **SLAP (*Single Level of Abstraction Principle*)**: Maintain a consistent mental level within a function, but do not force single-line expressions out into micro-helpers just to satisfy artificial layering.
- Do not introduce helper functions for one-line table lookups, simple predicates, direct property checks, or aliases around existing APIs.
- Avoid rabbit holes of single-use helpers; they break code reading flow by forcing readers to jump away from the logic they are trying to understand.
- Prefer descriptive variables or direct inline logic when the expression is local, obvious, and used once.
- Add a helper only when it removes real duplication, isolates meaningful complexity, captures a non-obvious contract, owns lifecycle/cleanup, or is explicitly requested.
- Extra abstraction is a design choice for the project owner, not a default code-generation habit.

Avoid:

```lua
const function getArchetype(buildingId: string): BuildingArchetype?
    return (BuildingConfig.buildings :: { [string]: BuildingArchetype })[buildingId]
end

const function isScriptContainer(instance: Instance): boolean
    return instance:IsA("Script") or instance:IsA("LocalScript") or instance:IsA("ModuleScript")
end

const function isVerticalSnapLayer(layer: string): boolean
    return VERTICAL_SNAP_LAYERS[layer] == true
end

const archetype = getArchetype(buildingId)
if not archetype or isScriptContainer(descendant) or not isVerticalSnapLayer(layer) then
    return
end
```

Prefer:

```lua
const buildings = BuildingConfig.buildings :: { [string]: BuildingArchetype }
const archetype = buildings[buildingId]
const isScriptContainer =
    descendant:IsA("Script")
    or descendant:IsA("LocalScript")
    or descendant:IsA("ModuleScript")
const isVerticalLayer = VERTICAL_SNAP_LAYERS[layer] == true

if not archetype or isScriptContainer or not isVerticalLayer then
    return
end
```

## Function Documentation

- Document exported service APIs, lifecycle entry points, and helpers whose contract is not obvious from the name and type signature.
- Private helper docs should explain the reason the helper exists: the engine quirk, lifecycle hazard, state invariant, race condition, or caller contract that would be easy to miss.
- Do not write comments that only restate what the code does. Prefer better names and types for that.
- Include parameter and return notes only when they clarify ownership, mutation, replication, cleanup, yielding, or a non-obvious valid range.
- If a function creates connections, tasks, observers, animations, springs, or temporary state, document who owns cleanup when that ownership is not local and obvious.
- Use Moonwave-compatible tags. Prefer `@server` and `@client` for runtime-specific APIs; use `@tag Shared` only when a shared API would otherwise be ambiguous.
- Useful `@tag` labels for this project: `Authoritative`, `Replica`, `Attribute`, `ValueObject`, and `Cleanup`.
- Use `@yields`, `@error`, `@deprecated`, `@private`, and `@ignore` only when the function truly has that behavior.
- Put realm and behavior tags at the top of the block before the function title. If present, `@server` or `@client` must be first, followed by `@tag` lines and behavior tags like `@yields` or `@private`.
- Separate tag groups with blank lines: top tags, title/prose, params/returns, then errors.
- The title line is only the function name. Do not include parameters there; parameters belong in `@param` tags and the Luau signature.
- Do not add `@param` or `@return` just to repeat Luau types; add them when the parameter or return value needs contract detail.
- Do not use `@function` for normal function definitions. Moonwave detects real functions automatically; reserve `@function` or `@method` for generated or missing definitions.

```lua
--[=[
    @server
    @tag Authoritative
    @tag Cleanup
    @yields

    functionName
    ============

    Explain the non-obvious contract: why this function exists, what invariant
    it protects, what engine behavior it works around, or what lifecycle rule
    callers must respect.

    @param owner -- Include only when ownership, mutation, yielding, cleanup,
        replication, or valid range is not obvious from the Luau type.
    @param shouldStart -- Explain caller-visible behavior, not syntax.
    @return () -> () -- Cleanup function; caller owns teardown.

    @error "MissingOwner" -- Raised when the required owner state is absent.
]=]
const function functionName(owner: Player, shouldStart: boolean): () -> ()
    -- ...
end
```

## Reactivity And Cleanup

A scope is a plain table (`Devkit.Scope`). Save each subscription under a
name, e.g. `scope.health = Reactive.attributeChanged(model, "HP", draw)`.
Change listeners run immediately unless the last argument is `true`.
`Lifecycle` callbacks get a scope per object and `Reactive.observe*`
callbacks get one per delivery. They may return a function that runs
after Observable cleans that scope. Both families return a stop function.
Keep it unless you want to listen for the whole session. Register tasks
and other resources in the scope before yielding.

Create local values with `Devkit.Observable.new`. Calling `hp(50)` notifies
observers. Use `hp(50, false)` to write silently. Store the connection from
`hp.Observe` in the listener's scope and `hp.Destroy` in the owner's scope.
Use `Devkit.IReadable<T>` when a consumer just needs `Value` and `Observe`.

```lua
const Observable = Devkit.Observable
panel.character = Observable.Lifecycle.character(player, function(scope, character)
    scope.health = Observable.Reactive.attributeChanged(character, "Health", function(hp)
        label.Text = tostring(hp)
    end)
end)
```

See [Reactivity and observability](docs/reactivity.md) for examples and migration.

## State And Replication

- Use `StateMachine` for modeful gameplay lifecycle, such as player state, mob movement, item pickup/grab modes, game cycle, and UI drag modes.
- Do not force simple stat math, config lookup, validation, or pure transforms into state machines.
- Prefer attributes or ValueObjects for automatically replicated primitive state.
- Use Zap for gameplay requests, replies, and events between client and server. Keep one `Network.zap` next to `Service/init.luau` and `Controller/init.luau`. Both entry points use `const Network = require(script.Network)`. See [DiceExample](src/Game/README.md#networking-with-zap).
- Run `Zap.bat` after schema changes or feature moves. Commit both generated `Network.luau` files with the schema and callers. Never edit or reformat compiler output. Verify it with `Zap.bat -Check`.
- Register listeners in `onInit`. Use `onReady` for initial requests. Server startup doesn't imply a client is listening. Validate permissions, cooldowns and game rules on the server.
- Disabling a networked Service skips its paired Controller on the client. Keep `Network` reserved for the generated modules in these entry points.
- Use `Devkit.NamedSignal` for local events and `Devkit.Observable.new` for local reactive values. For complex replicated state, define how late joiners receive the initial state and subsequent changes.

## Don'ts

- Do not use metatable-based OOP.
- Do not wrap functions or properties in new functions that add no logic. Call the source directly.
- Do not add alias helpers that only rename an existing service method or property.
- Do not split obvious one-line logic into helpers just to give it a name.

```lua
const uidService = require(path.to.service)

local function generateUID()
    return uidService.uid
end
```

## Technical documentation

Use Document Scribe (`$document-scribe`) when available. For a review, suggest wording without editing files. Keep a focused correction small.

- Start by placing the subject in the reader's work. Explain what it does and why it's useful before introducing a failure or workaround. An anecdote works if the opening also introduces the tool.
- Write as one developer talking to another. Keep the author's voice. Connect each design choice to its practical consequence and make clear what the Devkit handles and what you implement.
- Carry one example through a walkthrough. Introduce each complication when the reader has a reason to care, put warnings before the relevant step and show what success looks like.
- Read the opening as a newcomer and scan the headings as a returning reader. Verify claims and examples against the project. Follow [Function Documentation](#function-documentation) for Moonwave.

Before drafting or revising Devkit docs, read [Squash](https://data-oriented-house.github.io/Squash/docs/intro), [Stew](https://data-oriented-house.github.io/Stew/docs/intro), [Cursor](https://data-oriented-house.github.io/Cursor/docs/Tutorial) and [Sandwich](https://data-oriented-house.github.io/Sandwich/docs/intro) once per task. Use them for voice, pacing and how examples fit the explanation. Revisit relevant passages during review. If a page is unavailable, name it in your report and continue with the others.
