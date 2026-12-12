# The bootloader

[Overview](../README.md) · [Networking with Zap](zap.md)

Open the place in Studio and look for `DiceExample`. You'll find it
in `ServerStorage.Game`, client code and all.

Why on earth would we put a controller in `ServerStorage`?

[Enable the example](../README.md#try-it-in-studio), press Play and
switch to the server in Studio. You should now see two copies of
`Game`. Open `DiceExample` in both.

| Module | `ServerStorage.Game` | `ReplicatedStorage.Game` |
| --- | --- | --- |
| `DiceExample.Service` | Rolls the die | Absent |
| `DiceExample.Service.Network` | Receives requests and sends results | Absent |
| `DiceExample.Controller` | Original module | Runs on the client |
| `DiceExample.Controller.Network` | Original module | Sends requests and receives results |

The client only sees the second copy. You can check this by switching
between the server and client in Studio.

## Where does the game start?

We use a single script architecture. There's one entry script on the
server and one on the client. [Rojo](../default.project.json) puts
[`Main.server.luau`](../src/Bootstrap/Main.server.luau) in
`ServerScriptService` and [`Main.client.luau`](../src/Bootstrap/Main.client.luau)
in `StarterPlayerScripts`. That's everything in `src/Bootstrap`.

The server makes its copy of `Game` **before** running any services. It takes
every `Service` and its children out of the copy, then starts the services
in the original. Once initialization succeeds, it puts the copy in
`ReplicatedStorage`.

Why bother keeping the original? Say we move the shop service out of
`Shop` to hide it from the client. We've also moved it away from
`Catalogue`. That `require(script.Parent.Catalogue)` we wrote earlier
would break. Keeping the original where it is lets us use the same
relative paths on both sides.

There's a consequence to making that copy early. If a service adds
`DailySpecial` to the original `Shop` folder in `onInit`, the client will never see
it. Use an attribute on a replicated instance or send an update over
[Zap](zap.md) for things that change while the game is running.

A controller can reach the client before the module sitting right next
to it. The server records how many descendants the copy has, and the
client waits for that many to arrive before starting any controllers.
That's why we could require `Catalogue` directly in the shop example.

## What gets loaded?

Both scripts use the same two functions in [Devkit](../src/Devkit/init.luau).
Here are the two calls from the server. `source` is `ServerStorage.Game`
and `loader` is the optional [PlayerData service](../src/Game/PlayerData/Service/init.luau).

```lua
const services = Devkit.getFeatureModules(source, "Service")
Devkit.bootstrap(services, {}, loader)
```

`getFeatureModules` walks folders looking for ModuleScripts named exactly
`Service` on the server or `Controller` on the client. It stops at each
ModuleScript. That distinction matters when you start nesting things.

| Path under `src/Game` | What happens |
| --- | --- |
| `Shop/Service/init.luau` | The server starts the shop. |
| `Shop/Returns/Service.luau` | The server also starts the returns feature. |
| `Shop/Service/Returns.luau` | The shop decides when to require this private helper. |
| `Shop/ReturnsService.luau` | Both sides can see this module. Neither starts it. |

You give `bootstrap` the list and whatever flags you want to pass to
`onInit` and `onReady`. Both startup scripts pass an empty table.
The optional third argument handles [player data](#what-if-i-need-player-data).

## When should I use onInit and onReady?

Take a look at the [dice controller](../src/Game/DiceExample/Controller/init.luau).
It does two things. It listens for the result and it asks the server to
roll a die.

```lua
function Controller.onInit()
    Network.Rolled.SetCallback(function(face: number)
        print(`[DiceExample] You rolled a {face}.`)
    end)
end

function Controller.onReady()
    Network.Roll.Fire()
end
```

**On the first pass**, the bootloader requires each enabled module and
calls its `onInit(flags)` if it has one. It waits for that call to finish
before moving on to the next module. This is where we register the listener.

**On the second pass**, every enabled module on this side has finished
initializing. The bootloader starts each `onReady(flags)` in its own thread.
By the time we ask for a roll, we're already listening for the reply.

So, where do we put a round loop that waits for two players?

Put it in `onInit` and the server won't publish `Game` until the
second player joins. If the loop runs forever, nobody gets a controller.
Put it in `onReady` and the loop can wait as long as it likes.

Both hooks are optional. A failed `require` or `onInit` stops that side's
startup. On the server that means the client copy never gets published.
An `onReady` error is reported independently. You can't assume someone
else's `onReady` has finished just because yours has started.

## Can I change the order?

Give the entry ModuleScript a numeric `Order` attribute. Lower numbers
go first, the default is `0` and ties go by folder path.
[Here's how to set it with Rojo](../src/Game/README.md#startup).

`Enabled = false` skips automatic startup. It won't stop another module
from requiring yours directly. Neither will `Order`. If two modules
require each other, changing which one gets stuck first won't help.

There's one detail worth knowing about [the disabled dice example](../src/Game/DiceExample/Service/init.meta.json).
When both entry points have a `Network` child, disabling the service
also disables the controller in the client copy. Otherwise it would sit
there waiting for remotes the service never created.

## What if I need player data?

The shop can be ready to sell you a chair well before we know how much
money you have. Use `onPlayerLoaded` for work that needs the save.

With [PlayerData](../src/Game/README.md#player-data) enabled, the server
launches the `onReady` hooks and starts loading players. It picks up
anyone who joined during initialization too. Each service that implements
`onPlayerLoaded(player, data, bin)` gets the live save and its own cleanup
bin for that session. On the client, the third argument is a function
that requests a snapshot. Each controller with `onPlayerLoaded(snapshot)`
receives it once for the local player.

The template sends the starting balance. If you buy the chair, updating
the balance on the server won't update that snapshot. You'll need to
tell the client what changed.

[Next, let's send a message with Zap.](zap.md)
