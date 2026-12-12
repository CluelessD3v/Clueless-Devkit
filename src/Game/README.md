# Game

Put everything a feature needs in one folder. Say you're placing fences.
The client needs to work out where to draw the preview, and the server
needs the same math to place the fence. Both can call
`require(script.Parent.PlacementSolver)`.

| File under `src/Game/ItemPlacement/` | Who uses it? |
| --- | --- |
| `PlacementSolver.luau` | Both sides require it as needed. |
| `Service/init.luau` | The server starts this module. |
| `Service/Validation.luau` | Only the server can require this. |
| `Controller.luau` | The client starts this module. |
| `Fences/Service.luau` | The server starts the nested feature too. |
| `Fences/Controller.luau` | The client starts its controller. |

Rojo puts this folder in `ServerStorage.Game`. The server keeps the original
and sends each client a copy in `ReplicatedStorage.Game` without any
`Service` modules or their children. **Everything else is shared.** A file
named `PlacementService.luau` would be an ordinary shared module. If you
need private helpers, use `Service/init.luau` so you can put them under
`Service` and call `require(script.Validation)`.

Only folders introduce more features. You can use `Controller/init.luau`
to keep UI helpers together too. Helpers under a module never start on
their own. Either entry point can be omitted.

## Startup

Devkit requires each entry point and waits for its `onInit(flags)` before
moving on. After the last one, it starts each `onReady(flags)` in its own
thread. These hooks are optional. If a service fails to load or initialize,
the server doesn't publish the client copy.

Usually the order doesn't matter. If ItemPlacement needs Plots to finish
`onInit` first, give `Plots/Service.luau` a numeric `Order` attribute of
`-1`. With Rojo, put this in `Plots/Service.meta.json` (or
`Plots/Service/init.meta.json` for a module with children):

```json
{ "attributes": { "Order": -1 } }
```

Lower numbers go first. The default is `0`, with ties sorted by folder
path. Setting `Enabled` to `false` skips automatic startup. Neither setting
changes what a direct `require` does. Keep those dependencies acyclic.

The copy is a snapshot taken before services run. Keep it static and use
relative paths for feature imports.

## Player data

A player can join while a service is still starting. The shop might
also start before the player's coins arrive. Use `onPlayerLoaded` when
you need the balance. Bootstrap handles both cases, including players
who were already connected.

```lua
-- Game/Wallet/Service.luau
const PlayerData = require(script.Parent.Parent.PlayerData.Service)
const Wallet = {}

function Wallet.onPlayerLoaded(player: Player, data: PlayerData.RPlayerData)
    player:SetAttribute("Coins", data.coins)
end

function Wallet.grant(player: Player, amount: number)
    const data = PlayerData.getData(player)
    if not data then return end
    data.coins += amount
    player:SetAttribute("Coins", data.coins)
end

return Wallet
```

Every service gets the same live `profile.Data` table. If you keep a
separate balance until the player leaves, an autosave can miss whole
purchases. Write changes to the table as they happen. After yielding,
look up the data again: `getData(player)` returns nil before loading
and after release.

A service can take a third argument, `bin: Devkit.RCleanupBin`. Each
service gets its own bin for each player. Leaving or losing the profile
cancels unfinished player hooks and empties the bins. Don't put final
save work in cleanup. Hooks run independently and can start while an
`onReady` is still running. A failed load skips the hooks and asks the
player to rejoin.

### What the client gets

The [controller](PlayerData/Controller/init.luau) asks for a starting
balance after the controllers initialize. If the profile is still
loading, the [service](PlayerData/Service/init.luau) holds the request
until it's ready. Either way, only the owner gets the reply.

```lua
-- Game/Wallet/Controller.luau
const PlayerData = require(script.Parent.Parent.PlayerData.Controller)
const Wallet = {}

function Wallet.onPlayerLoaded(data: PlayerData.RPlayerData)
    print("Starting balance:", data.coins)
end

return Wallet
```

This is one snapshot, not a subscription. In the wallet example, the
HUD can watch the `Coins` attribute for changes. To include another
field at startup, update [Network.zap](PlayerData/Network.zap), run
`Zap.bat`, and update the sender and receiver. Adding a field to the
server template alone keeps it private.

### Changing a save

[Template.luau](PlayerData/Service/Template.luau) defines a fresh save
and the server's `RPlayerData` type. Studio uses an in-memory mock.
Published servers use the `PlayerData` store, keyed by the decimal
UserId. Set the store name and mock mode in the service.

For example, [V1](PlayerData/Service/Migrations/V1.luau) renames `cash`
to `coins`. If we reconciled first, an old save with no version would
pick up today's version and skip the rename. Instead, the loader treats
a missing version as zero, runs each upgrade on a copy, then reconciles
missing defaults. New saves start at the template version.

For the next upgrade, add `V2.luau`, append it to the
[migration list](PlayerData/Service/Migrations/init.luau) and set
`Version = 2` in the template. Each migration is a function that edits
its input table without yielding. The loader advances the version.
It rejects missing steps at startup and releases newer saves or failed
upgrades without committing partial edits.

### Using another loader

The [server](../Bootstrap/Main.server.luau) passes the service as the
third argument to `Devkit.bootstrap`. Its `load(player, ended)` returns
the data or nil. Call `ended()` if the session ends independently.
`unload(player)` must also cancel a pending load. The
[client](../Bootstrap/Main.client.luau) passes a function that delivers
the snapshot to a callback. To opt out, remove the whole `PlayerData`
folder or disable its service. The two-argument bootstrap still works.

## Looking over your shoulder

Call `Devkit.OffsetCamera.enable()` in a client controller when you want
the shoulder view. Save `Devkit.OffsetCamera.disable` in the bin that
owns it. The camera stays off until you enable it.

```lua
const camera = Devkit.OffsetCamera
camera.settings.mirrorOffsets = true
camera.enable()
bin.camera = camera.disable
```

Turn a little and your character looks over their shoulder. Turn past
the yaw limit and their feet follow. Set `managesCharacterFacing` to
`false` if your movement controller already turns the character. Set
`bendToFollowCamera` to `false` to keep the view and let the character's
animation take over. Both settings live in [settings](../Devkit/OffsetCamera/Settings.luau).

[OffsetCamera](OffsetCamera/Controller/init.luau) shares the direction
with other players. The server puts the latest angles on the character
so someone joining later sees the same turn. Each client smooths the
motion locally. Remove the `Game/OffsetCamera` folder or disable its
service to keep the effect local. The camera works either way.

## Networking with Zap

Say you want to roll a die. The client asks to roll, the server picks a
number, and only the player who asked sees the result. Those are two
messages. You describe both in [Network.zap](DiceExample/Network.zap).

To try it, change `Enabled` to `true` in
[DiceExample/Service/init.meta.json](DiceExample/Service/init.meta.json)
and start Play. Look for `[DiceExample] You rolled a 4.` in the client
output. Your number may vary. The generated code is checked in, so you
can do this without installing Zap. Delete the whole `DiceExample`
folder when you're done with the example.

### Where the messages go

Both entry points start with `const Network = require(script.Network)`.
Each requires its own child. Here's what happens on the first roll:

1. The [Service](DiceExample/Service/init.luau) loads the server module.
   Zap creates the remotes under `ReplicatedStorage.GameNetwork`. In
   `onInit`, the service registers `Network.Roll.SetCallback`.
2. The server publishes the client copy of Game. The
   [Controller](DiceExample/Controller/init.luau) binds
   `Network.Rolled.SetCallback` in `onInit`, then calls
   `Network.Roll.Fire()` in `onReady`.
3. Zap passes the sender to the server callback. The server rolls and
   calls `Network.Rolled.Fire(player, face)`. The client prints the result.

A server's `onReady` can run before any client has loaded. If players need
an initial inventory, for example, let each client request it after binding
its listeners. A player who joins later still gets their inventory.

Zap checks the shape of a message. The service still decides whether the
player can roll, what it costs and when they can roll again. For events
on the same side use `Devkit.NamedSignal`. For a local value that changes
over time use `Devkit.ObservableValue`.

### Add a networked feature

1. Install [Rokit](https://github.com/rojo-rbx/rokit) and PowerShell 7.
   Run `rokit install` from the repo root to get the pinned Zap compiler.
2. Put `Network.zap`, `Service/init.luau` and `Controller/init.luau` in
   the feature folder. If you have a flat `Service.luau`, move it to
   `Service/init.luau` so the module can have children. Move any
   `Service.meta.json` to `Service/init.meta.json` too. Do the same for
   the controller.
3. Define the [events](https://zap.redblox.dev/config/events) or
   [functions](https://zap.redblox.dev/config/functions) in your schema.
   Double-click [Zap.bat](../../Zap.bat) to generate `Service/Network.luau`
   and `Controller/Network.luau`. Keep both files alongside the schema
   and commit all three with the code that uses them.

Use one schema for related messages. A nested feature can have its own:
`ItemPlacement/Network.zap` and `ItemPlacement/Fences/Network.zap` get
different remote names from their paths. Leave names and output options
to the generator. Only the server copy keeps the service's network code.

If both entry points have a `Network` child, setting the service's
`Enabled` attribute to `false` skips the paired controller too. Otherwise
it would wait for remotes the service never created. Nested features keep
their own settings.

### Regenerate after a change

Run `Zap.bat` after edits, merges or moves, then restart Play so the two
sides agree. If a schema fails to compile, fix it and run again. No
outputs change until every schema compiles. If you remove a schema,
the generator reports leftover modules for you to remove.

Run `Zap.bat -Check` to check for stale files without changing them.
From PowerShell you can also run `pwsh -NoProfile -File Tools/Generate-Network.ps1`
with or without `-Check`. To test the generator itself, run
`pwsh -NoProfile -File Tools/Test-NetworkGeneration.ps1`.
