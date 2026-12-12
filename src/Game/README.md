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
thread. Both hooks are optional. If a service fails to load or initialize,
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
