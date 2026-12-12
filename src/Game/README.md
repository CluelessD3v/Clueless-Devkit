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
relative paths for feature imports. Put remotes in `src/Shared` so both
sides use the same instance.
