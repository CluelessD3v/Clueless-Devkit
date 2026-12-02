# Style Guide

A procedural guide through this codebase's conventions and patterns, using a faux round-cycle game as a running example. Each section builds on the code introduced before it.

The game has three server-driven phases — `lobby`, `match`, and `matchEnd` — managed by `RoundCycle` on the server and reacted to by `RoundClient` on the client.

### Casing

| Kind | Convention | Example |
|------|-----------|---------|
| Roblox services | PascalCase | `Players`, `CollectionService` |
| `require` results | PascalCase | `ObservableUtil`, `StateMachine` |
| Luau types | PascalCase | `type RoundState = 'lobby' \| 'match'` |
| Everything else | camelCase | `initPlayer`, `roundBin`, `spawnHazard` |

---

## Bootstrapper

`Devkit.bootstrap` is the standard entry point for loading a group of related systems. It runs modules through two phases:

1. **Require phase** — every module is `require`d in order. Top-level code executes here. This is sufficient for most setup work.
2. **`onReady` phase** — after *all* modules have been required, `onReady()` is called on each that exposes it. Safe for cross-system communication — every module's top-level code has already run.

```lua
-- ServerMain.server.luau
--!strict                                              -- [strict mode on every module]
local ReplicatedStorage = game:GetService('ReplicatedStorage') -- [services: PascalCase]
const Devkit            = require(ReplicatedStorage.Devkit)   -- [requires: PascalCase]
                                                               -- [vertically aligned]
local ServerModules = script.Parent.Modules
local SharedModules = ReplicatedStorage.SharedModules

Devkit.bootstrap({
    ServerModules.RoundCycle,
    ServerModules.PlayersManager,
    SharedModules.MineService,
}, Registry.flags)
```

```lua
-- ClientMain.server.luau  (ReplicatedStorage, RunContext = Client)
--!strict
local ReplicatedStorage = game:GetService('ReplicatedStorage')
const Devkit            = require(ReplicatedStorage.Devkit)

local SharedModules = script.Parent.SharedModules

Devkit.bootstrap({
    SharedModules.PlayerStateManager,
    SharedModules.MusicHandler,
}, Registry.flags)
```

Main scripts are thin entry points — their only job is to boot the right modules. All logic belongs in the modules they load.

## Script types

All active modules (Systems and Services) are auto-bootstrapped via `Devkit.bootstrap`. The affix signals the type:
- **`*System`** — stateful, lifecycle-only, no public API.
- **`*Service`** — stateful, also exports a public API table.
- **`*Util`** — passive library in `Utils/`, never bootstrapped, required on demand.

### Systems / Services (formerly PseudoScripts / API Modules)

A **System** (`*System`) is a `ModuleScript` whose primary purpose is to execute logic, not export an API. It sets up listeners and manages a system's lifecycle when required. It returns `true` (or a table when lifecycle hooks are needed) to signal successful loading.

A **Service** (`*Service`) does the same but additionally exports a table of functions for other modules to call.

```lua
-- RoundCycle.luau
--!strict
--[[
    RoundCycle (Server)        -- [module header: name + context]
    ==================
    Author: Clueless_Dev (1761758398)
    Updated: 25/03/26

    Drives the round loop: lobby → match → matchEnd → lobby.
]]
local ReplicatedStorage = game:GetService('ReplicatedStorage')

local GameState = ReplicatedStorage.GameState

-- =================          -- [h1 ribbon: major section]
-- Round Loop
-- =================
-- Drive round state forward on a fixed schedule
do                             -- [do block: wraps each implementation chunk]
    GameState:SetAttribute('RoundState', 'lobby')

    task.spawn(function()
        while true do
            task.wait(30)
            GameState:SetAttribute('RoundState', 'match')
            task.wait(120)
            GameState:SetAttribute('RoundState', 'matchEnd')
            task.wait(10)
            GameState:SetAttribute('RoundState', 'lobby')
        end
    end)
end

return true
```

#### Lifecycle hooks

When loaded via `Devkit.bootstrap`, a module can optionally expose `onReady()`. This runs after every module in the batch has been required — safe to reference state set up by other modules.

In `RoundCycle`, the round loop should not start before `PlayerServer` has initialized players. `onReady` guarantees that order:

```lua
-- RoundCycle.luau  (with onReady)
local RoundCycle = {}

-- Top-level: runs during the require phase
GameState:SetAttribute('RoundState', 'lobby')

-- onReady: every module's top-level code has already run by now
function RoundCycle.onReady()
    task.spawn(function()
        while true do
            task.wait(30)
            GameState:SetAttribute('RoundState', 'match')
            task.wait(120)
            GameState:SetAttribute('RoundState', 'matchEnd')
            task.wait(10)
            GameState:SetAttribute('RoundState', 'lobby')
        end
    end)
end

return RoundCycle
```

### Utils

A **Util** (`*Util`) is a passive library — exports a table of functions, no side effects on require. Lives in `ReplicatedStorage/Utils/`. Never listed in a bootstrap call; always required explicitly by whoever needs it.

```lua
-- PlayerServer.luau
--!strict
--[[
    PlayerServer (Server)
    =====================
    Author: Clueless_Dev (1761758398)
    Updated: 25/03/26

    Handles player initialization and exposes player-related utilities.
]]
local Players = game:GetService('Players')

local PlayerServer = {}

-- Named params over a params table               -- [prefer named params]
local function initPlayer(player: Player)
    player:SetAttribute('Health', 100)
    player:SetAttribute('Score', 0)
end

-- Closure constructor: `.` operator, upvalues as self, never `:` or metatables
local function createRoundTimer(duration: number)  -- [closures over metatables]
    local self    = {}                             -- [vertically aligned fields]
    local elapsed = 0

    function self.tick(dt: number)                 -- [dot `.` operator, never `:`]
        elapsed += dt
    end

    function self.isDone(): boolean
        return elapsed >= duration
    end

    return self
end

--[=[
    addScore                   -- [function doc format]
    ===========================
    Adds to a player's score attribute.

    @player - `Player` -- target player.
    @amount - `number` -- score to add.
]=]
function PlayerServer.addScore(player: Player, amount: number)
    local current = player:GetAttribute('Score') :: number
    player:SetAttribute('Score', current + amount)
end

function PlayerServer.onReady()
    Players.PlayerAdded:Connect(initPlayer)
    for _, player in Players:GetPlayers() do       -- [generic for, never ipairs/pairs]
        initPlayer(player)
    end
end

return PlayerServer
```

## ObservableUtil

`ObservableUtil.attributeChanged` is the primary tool for reacting to attribute state. It fires the callback immediately with the current value (pass `skip = true` to suppress), then again on every change.

`RoundCycle.onReady` replaces the raw `task.spawn` loop with a reactive listener on `GameState.RoundState`:

```lua
-- RoundCycle.luau  (onReady)
const Devkit = require(ReplicatedStorage.Devkit)
const ObservableUtil = Devkit.ObservableUtil
const CleanupUtil = Devkit.CleanupUtil

function RoundCycle.onReady()
    -- =================
    -- Round State Listener
    -- =================
    -- React to state transitions driven by the round loop below
    do
        ObservableUtil.attributeChanged(GameState, 'RoundState', function(state: string)
            if state == 'match' then return end    -- [guard over nesting]
            local msg = `Round is now: {state}`   -- [backtick interpolation, never ..]
            print(msg)
        end)
    end

    -- Round Loop
    -- =================
    do
        task.spawn(function()
            while true do
                task.wait(30)
                GameState:SetAttribute('RoundState', 'match')
                task.wait(120)
                GameState:SetAttribute('RoundState', 'matchEnd')
                task.wait(10)
                GameState:SetAttribute('RoundState', 'lobby')
            end
        end)
    end
end
```

## Instance-Centric Data

Primitive state lives as **attributes on the instances they describe**, not in module tables or upvalues. State is visible in Studio's Properties panel, and any script can read it without importing a manager.

`PlayerServer` sets `Health` and `Score` as attributes on each player. Any system reading a player's score does so directly — no `PlayerServer` import required:

```lua
-- Anywhere in the codebase
local function getLeader(): Player?
    local leader: Player? = nil
    local topScore        = 0

    for _, player in Players:GetPlayers() do
        local score = player:GetAttribute('Score') :: number
        if score > topScore then
            topScore = score
            leader   = player
        end
    end

    return leader
end
```

`GameState` is an `Instance` in `ReplicatedStorage` that holds global game attributes. Its `RoundState` attribute is the single source of truth for the current phase — readable by any script on server or client without coupling to `RoundCycle`.

## Tag pattern

`CollectionService` tags mark instances as *ready and belonging to a system*. The critical rule: **tag an instance only after it is fully initialized**. Any listener on `GetInstanceAddedSignal` is guaranteed to receive a ready object.

During the `match` state, hazards are fully configured before being tagged:

```lua
-- RoundCycle.luau
local CollectionService = game:GetService('CollectionService')

local function spawnHazard(position: Vector3)
    local part    = Instance.new('Part')
    part.Position = position
    part.Anchored = true
    part:SetAttribute('Damage', 10) -- configure fully first
    part.Parent = workspace         -- parent so physics can settle
    part:AddTag('Hazard')           -- tag LAST — signals the instance is ready
end

local function cleanupHazards()
    for _, hazard in CollectionService:GetTagged('Hazard') do
        hazard:Destroy()
    end
end
```

Any system can independently react to hazards being added without knowing who spawned them:

```lua
CollectionService:GetInstanceAddedSignal('Hazard'):Connect(function(hazard: Instance)
    local damage = hazard:GetAttribute('Damage') :: number -- 'Damage' is guaranteed set
end)
```

## Bin pattern

A **bin** is a plain table used for resource cleanup. Connections, instances, threads, and cleanup functions are stored in it. `CleanupUtil.empty(bin)` disconnects, destroys, or calls everything inside.

The `match` state needs a per-frame hazard tick and a delayed transition to `matchEnd` — both must stop if the round changes early. A bin makes this automatic:

```lua
-- RoundCycle.luau  (onReady — manual bin management)
const RunService = game:GetService("RunService")

function RoundCycle.onReady()
    local roundBin = {}

    ObservableUtil.attributeChanged(GameState, 'RoundState', function(state: string)
        CleanupUtil.empty(roundBin) -- cancel all resources from the previous state

        if state == 'match' then
            spawnHazard(Vector3.new(0, 5, 0))
            spawnHazard(Vector3.new(10, 5, -10))

            local elapsed = 0
            table.insert(roundBin, RunService.PostSimulation:Connect(function(dt: number)
                elapsed += dt
                while elapsed >= 1 do
                    elapsed -= 1
                    for _, hazard in CollectionService:GetTagged('Hazard') do
                        -- proximity damage logic
                    end
                end
            end))

            table.insert(roundBin, task.delay(120, function()
                GameState:SetAttribute('RoundState', 'matchEnd')
            end))

        elseif state == 'matchEnd' then
            table.insert(roundBin, task.delay(10, function()
                cleanupHazards()
                GameState:SetAttribute('RoundState', 'lobby')
            end))
        end
    end)
end
```

## State pattern

The manual `CleanupUtil.empty(roundBin)` at the top of every branch is the right idea, but `StateMachine` formalises it. `StateMachine.wrapAttribute` wraps the attribute and **automatically empties `self.bin` before each state handler runs** — the if chain becomes clearly named state handlers:

```lua
-- RoundCycle.luau  (onReady — refactored to StateMachine)
const RunService = game:GetService("RunService")
local StateMachine = require(ReplicatedStorage.Devkit.StateMachine)

type RoundCtx = {}
type RoundFsm = StateMachine.Fsm<RoundCtx, string>

function RoundCycle.onReady()
    StateMachine.wrapAttribute(GameState, 'RoundState', {} :: RoundCtx, {

        lobby = function(self: RoundFsm)
            -- self.bin is cleaned automatically on every transition
            table.insert(self.bin, task.delay(30, function()
                self.enterState('match')
            end))
        end,

        match = function(self: RoundFsm)
            spawnHazard(Vector3.new(0, 5, 0))
            spawnHazard(Vector3.new(10, 5, -10))

            local elapsed = 0
            table.insert(self.bin, RunService.PostSimulation:Connect(function(dt: number)
                elapsed += dt
                while elapsed >= 1 do
                    elapsed -= 1
                    for _, hazard in CollectionService:GetTagged('Hazard') do
                        -- proximity damage
                    end
                end
            end))

            table.insert(self.bin, task.delay(120, function()
                self.enterState('matchEnd')
            end))
        end,

        matchEnd = function(self: RoundFsm)
            table.insert(self.bin, task.delay(10, function()
                cleanupHazards()
                self.enterState('lobby')
            end))
        end,

    }, true) -- true = run the current state's handler immediately on creation
end
```

When you need bin-scoped cleanup on a single attribute without multiple named states, use `StateMachine.attributeChanged` directly:

```lua
StateMachine.attributeChanged(GameState, 'RoundState', function(bin, state: string)
    if state == 'match' then
        table.insert(bin, RunService.PostSimulation:Connect(syncLeaderboard))
    end
end)
```

## Replication

`GameState` is in `ReplicatedStorage`, so its attributes replicate to all clients automatically — the client reacts to `RoundState` the same way the server does, no extra networking needed.

For **momentary notifications with a payload**, attributes are the wrong tool — they model persistent state, not one-shot events. A `ReplicatedEvent` handles these: the server fires it once, all connected clients receive it.

```lua
-- RoundClient.luau
--!strict
--[[
    RoundClient (Client)
    ====================
    Author: Clueless_Dev (1761758398)
    Updated: 25/03/26

    Reacts to server-driven round state and to elimination events.
]]
local ReplicatedStorage = game:GetService('ReplicatedStorage')
local StateMachine      = require(ReplicatedStorage.Devkit.StateMachine)
local ReplicatedEvent   = require(ReplicatedStorage.Vendor.ReplicatedEvent)

local GameState = ReplicatedStorage:WaitForChild('GameState')

-- =================
-- Round State Reactions
-- =================
-- GameState attributes replicate automatically — no extra networking needed
do
    StateMachine.attributeChanged(GameState, 'RoundState', function(bin, state: string)
        if state == 'lobby' then
            showLobbyUI()
        elseif state == 'match' then
            showMatchHUD()
        elseif state == 'matchEnd' then
            showResultsScreen()
        end
    end)
end

-- =================
-- Elimination Feed
-- =================
-- A momentary event with a payload (who was eliminated, by whom) — not representable
-- as an attribute. ReplicatedEvent broadcasts it to all clients once.
local playerEliminated = ReplicatedEvent.new('playerEliminated')

do
    playerEliminated:Connect(function(eliminated: Player, killer: Player?)
        showEliminationBanner(eliminated, killer)
    end)
end

return true
```

On the server:

```lua
-- RoundCycle.luau
local playerEliminated = ReplicatedEvent.new('playerEliminated')

local function eliminatePlayer(player: Player, killer: Player?)
    player:SetAttribute('Health', 0)
    playerEliminated:Fire(player, killer)
end
```

## Registry

`RoundCycle` and `RoundClient` both call `ReplicatedEvent.new('playerEliminated')` independently. This works — `ReplicatedEvent` resolves by name — but `'playerEliminated'`, `'RoundState'`, `'Health'`, `'Score'`, and `'Hazard'` are now magic strings duplicated across files.

`Registry` is the single shared module that owns all of them. It declares every attribute name, tag, and `ReplicatedEvent` instance in one place. Any module requiring `Registry` gets the same objects — no duplication, no circular dependencies.

```lua
-- Registry.luau  (ReplicatedStorage)
--!strict
--[[
    Registry
    ========
    Single source of truth for all shared string constants and event objects.
    Require this instead of hardcoding attribute names, tags, or event names.
]]
local ReplicatedEvent = require(script.Parent.Vendor.ReplicatedEvent)

local Registry = {
    attributes = {
        round = {
            state = 'RoundState',
        },
        player = {
            health = 'Health',
            score  = 'Score',
        },
        hazard = {
            damage = 'Damage',
        },
    },
    tags = {
        hazard = 'Hazard',
    },
    events = {
        round = {
            playerEliminated = ReplicatedEvent.new('playerEliminated'),
        },
    },
}

return Registry
```

Both sides now require `Registry` — the string `'playerEliminated'` exists in exactly one place, and neither module depends on the other:

```lua
-- RoundCycle.luau  (updated)
local Registry = require(ReplicatedStorage.Registry)

local function eliminatePlayer(player: Player, killer: Player?)
    player:SetAttribute(Registry.attributes.player.health, 0)
    Registry.events.round.playerEliminated:Fire(player, killer)
end

for _, hazard in CollectionService:GetTagged(Registry.tags.hazard) do end
```

```lua
-- RoundClient.luau  (updated)
local Registry = require(ReplicatedStorage.Registry)

StateMachine.attributeChanged(GameState, Registry.attributes.round.state, function(bin, state: string)
    if state == 'lobby' then showLobbyUI()
    elseif state == 'match' then showMatchHUD()
    elseif state == 'matchEnd' then showResultsScreen()
    end
end)

Registry.events.round.playerEliminated:Connect(function(eliminated: Player, killer: Player?)
    showEliminationBanner(eliminated, killer)
end)
```

---

## Vendor

Key utilities in `src/Shared/Devkit/` and `src/Shared/Vendor/`:

| Module | Purpose |
|--------|---------|
| **SpringInstance** | Default animation/tween tool. Self-cleaning, one-liner friendly. |
| **AnimationUtil** | Animation track cache. Treats `Animation` instances as typed track keys. |
| **Tagged** | CollectionService helpers. Default for querying tagged descendants. |
| **SimpleRagdoll** | Applies/removes `BallSocketConstraint` ragdoll on any character. |
| **StateMachine** | FSM wrapper around attributes and ValueObjects. Covered in [State pattern](#state-pattern). |
| **ObservableUtil** | Devkit subscriptions and scoped observers. Covered in [ObservableUtil](#observableutil). |
| **CleanupUtil** | Devkit bin cleanup and nested ownership. Covered in [Bin pattern](#bin-pattern). |
| **ReplicatedEvent** | Unified `RemoteEvent`/`BindableEvent`/`RemoteFunction` wrapper. Covered in [Replication](#replication). |
| **SpatialQueryUtil** | Stateful zone queries that fire `entered`/`exited` signals automatically. |

---

### SpringInstance

The default tool for any property animation. Two reasons it replaces `TweenService`:

1. **Self-cleaning** — the spring destroys itself once it reaches its target. No connection to store in a bin.
2. **Retargetable** — calling `.target` again on the same instance reuses the running spring, preserving velocity. Interrupting an animation mid-way feels natural.

```lua
-- One-liner: slide a frame in, no cleanup needed
SpringInstance.target(frame, 8, 0.85, { Position = UDim2.fromScale(0.5, 0.5) })

-- Retarget mid-animation — the spring carries its current velocity into the new target
SpringInstance.target(frame, 8, 0.85, { Position = UDim2.fromScale(0.5, 0.8) })

-- Yield until the spring sleeps (optional — only needed if you must sequence work after)
SpringInstance.wait(frame, 'Position')

-- Kill immediately (e.g. on cleanup)
SpringInstance.stop(frame)
```

`frequency` controls oscillations per second (higher = snappier). `damping` controls convergence — `1` is critically damped (no overshoot), values below `1` overshoot and bounce.

---

### AnimationUtil

Maintains a cache of `AnimationTrack`s keyed by `(Animation, Model)`. Calling `.play` on an already-loaded animation reuses the cached track rather than reloading it — safe to call every frame.

```lua
-- One-liner play — loads, caches, and plays in one call
AnimationUtil.play(Animations.run, character)

-- With optional params
AnimationUtil.play(Animations.attack, character, 1.5, 0.1) -- speed=1.5, fadeTime=0.1

-- Stop a specific animation
AnimationUtil.stop(Animations.run, character, 0.2)         -- 0.2s fade out

-- Stop everything on a model
AnimationUtil.stopAllAnimations(character, 0.1)

-- Convert a raw asset ID when you only have the ID, not an Animation instance
local anim = AnimationUtil.assetIdToAnimation('rbxassetid://123456')
AnimationUtil.play(anim, character)
```

Store `Animation` instances as constants (e.g. in a shared `Animations` module) so the same object is used as the cache key everywhere.

---

### Tagged

Drop-in replacement for raw `CollectionService` calls. Maintains an internal live-updated cache per tag, making repeated reads cheap. **The `get` function returns the internal array — treat it as read-only.** Use `all` when you need a copy to mutate.

Choose the right function based on what you're searching through:

```lua
-- Global search (iterates cached tag list — fast when few tagged instances)
Tagged.first('Hazard')                             -- first tagged instance anywhere
Tagged.withAncestor('Hazard', workspace.Arena)     -- all tagged under a specific ancestor
Tagged.firstWithAncestorWhichIsA('Hazard', workspace, 'BasePart')

-- Descendant search (iterates the ancestor's descendants — fast when small hierarchy)
Tagged.firstDescendant('Hazard', workspace.Arena)
Tagged.descendantsWhichAre('Hazard', workspace.Arena, 'BasePart')

-- Reactive — fires callback on add, calls returned cleanup on remove
local stop = Tagged.observeWithAncestor('Hazard', workspace, function(hazard)
    local conn = hazard.Touched:Connect(onTouched)
    return function()
        conn:Disconnect()  -- called automatically when hazard is removed or untagged
    end
end)
```

`observe` / `observeWithAncestor` are the reactive counterpart to `CollectionService:GetInstanceAddedSignal` — they also fire for instances already tagged at call time and clean up automatically.

---

### SpatialQueryUtil

The default tool for any spatial detection. Never use raw `GetPartBoundsInBox`/`GetPartBoundsInRadius` directly — use this instead.

Two distinct APIs depending on whether you need a one-shot result or ongoing tracking:

**One-shot queries** — use when you need a snapshot at a single point in time (e.g. explosion radius, ability hit detection). Results are sorted by distance from the query origin by default.

```lua
-- Builder API — chainable, reads clearly
local players = SpatialQueryUtil.box(explosionCF, Vector3.new(20, 20, 20))
    .overlap(overlapParams)
    .players()

local humanoids = SpatialQueryUtil.sphere(hitCF, 15)
    .overlap(overlapParams)
    .raycast(raycastParams) -- optional: only line-of-sight results
    .humanoids()
```

**Zone API** — the default for any "who is in this area right now" tracking. A zone is created once, polled each frame via `zone.get`, and fires `entered`/`exited` signals automatically as things move in and out. No manual diffing.

```lua
-- Create once — zones are stateful
local dangerZone = SpatialQueryUtil.zone.box()
    .queryType('players')  -- 'players' | 'humanoids' | 'pvInstances' | 'parts'
    .overlap(overlapParams) -- required — zone warns loudly if omitted

dangerZone.entered:Connect(function(player: Player)
    applyDamageOverTime(player)
end)

dangerZone.exited:Connect(function(player: Player)
    removeDamageOverTime(player)
end)

-- Poll each frame — pass the current CFrame and size so the zone can move
table.insert(bin, RunService.PostSimulation:Connect(function()
    dangerZone.get(hazardPart:GetPivot(), hazardPart.Size)
end))

-- Clean up when done
table.insert(bin, function()
    dangerZone.destroy()
end)
```

The zone's position and size are passed into `.get` each frame, so a moving zone just tracks the part it's attached to with no extra work. `destroy` is a plain function, making it directly bin-compatible via `table.insert(bin, dangerZone.destroy)`.

---


