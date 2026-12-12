# Networking with Zap

[Overview](../README.md) · [The bootloader](bootloader.md)

[Zap](https://zap.redblox.dev/usage/generated-api) generates the Luau
code that sends and receives your messages. You describe what's allowed
to travel between the client and the server in a file called `Network.zap`.

Let's give our six-sided die twenty sides.

If you opened [the service](../src/Game/DiceExample/Service/init.luau),
changed `random:NextInteger(1, 6)` to `random:NextInteger(1, 20)` and
called it a day, I can't say I'd blame you.

That'll work right up until you roll higher than a six.

## Where did we say six?

Here's the entire [`Network.zap`](../src/Game/DiceExample/Network.zap) file for
`DiceExample`.

```text
event Roll = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event Rolled = {
    from: Server,
    type: Reliable,
    call: SingleAsync,
    data: (Face: u8(1..6)),
}
```

`Roll` is the client asking to roll a die. There's nothing to send along
with the request. The server already knows who asked and it's going to
pick the number itself.

`Rolled` is the reply. We said we'd send a single unsigned byte, `Face`,
with a value between `1` and `6`. Roll a seven and the generated server
code will complain that `value is more than 6!` before it can send the
result.

Both events use reliable delivery. `SingleAsync` gives each event one
callback that runs in its own thread. That's why the examples below use
`SetCallback`.

## What actually happens when I roll?

Both [the service](../src/Game/DiceExample/Service/init.luau) and
[the controller](../src/Game/DiceExample/Controller/init.luau) have this
line at the top.

```lua
const Network = require(script.Network)
```

Those are two different modules. Zap generates both from the same file.
The [server module](../src/Game/DiceExample/Service/Network.luau) sets
up the remotes under `ReplicatedStorage.GameNetwork`. The
[client module](../src/Game/DiceExample/Controller/Network.luau) waits
for them.

[Enable the example](../README.md#try-it-in-studio) and have a look at
`DiceExample` in Explorer before and after you press Play.

<table>
  <thead>
    <tr>
      <th align="left">Before Play · ServerStorage</th>
      <th align="left">In Play · Client view</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td valign="top"><img src="assets/dice-original.png" alt="DiceExample has two Network ModuleScripts, one under Controller and one under Service."></td>
      <td valign="top"><img src="assets/dice-client.png" alt="The client sees Controller.Network and one RemoteEvent named Game_DiceExample_RELIABLE under ReplicatedStorage.GameNetwork."></td>
    </tr>
  </tbody>
</table>

See the two purple `Network` modules on the left? The client got the one
under `Controller`. Now look at the orange icon under `GameNetwork` on the
right. That's the actual RemoteEvent.

We described two events in `Network.zap`. Where's the other remote?

There isn't one. In this example `Roll` and `Rolled` share the same
reliable RemoteEvent. Zap sorts out which callback to run.

During `onInit` the service registers its one callback.

```lua
Network.Roll.SetCallback(function(player: Player)
    Network.Rolled.Fire(player, random:NextInteger(1, 6))
end)
```

The controller registers its own callback in `onInit`.

```lua
Network.Rolled.SetCallback(function(face: number)
    print(`[DiceExample] You rolled a {face}.`)
end)
```

So far nobody's rolled anything. In `onReady` the controller finally
asks for a roll.

```lua
Network.Roll.Fire()
```

Zap passes the player who sent `Roll` to the server callback. That's
where `player` came from. Passing that player back to `Rolled.Fire`
sends the result to that player alone. If three people join, each sees
their own roll.

Why have the client ask? The server can finish initializing long before
you join it. A roll sent once at server startup wouldn't do you much
good ten minutes later. [PlayerData](../src/Game/README.md#player-data)
uses the same idea for your starting balance.

## Back to the twenty-sided die

If you haven't already, [enable the example](../README.md#try-it-in-studio).
Stop Play and make these two changes in `src/Game/DiceExample`.

| File | Change | To |
| --- | --- | --- |
| `Service/init.luau` | `random:NextInteger(1, 6)` | `random:NextInteger(1, 20)` |
| `Network.zap` | `u8(1..6)` | `u8(1..20)` |

The controller prints whatever number it receives. It can stay exactly
as it is.

On Windows you'll need [Rokit](https://github.com/rojo-rbx/rokit) and
[PowerShell 7](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell-on-windows).
Run `rokit install` from the project root once to install the version
of Zap in [`rokit.toml`](../rokit.toml). Then run these from PowerShell.

```powershell
.\Zap.bat
.\Zap.bat -Check
```

The first command regenerates `Service/Network.luau` and
`Controller/Network.luau`. The second checks whether the files on disk
match what Zap would generate. It doesn't change anything.

Rebuild and reopen the place, or let Rojo sync, then press Play. You may
well roll a four again. To test the upper limit, temporarily change the reply
to `Network.Rolled.Fire(player, 20)` in the service. Sync or rebuild
and run it again. You should see `[DiceExample] You rolled a 20.`
Put the random roll back afterwards.

Commit the schema, both generated files and the code that uses them
together. If you edit a generated file by hand, the next person to run
[`Zap.bat`](../Zap.bat) gets to undo your work.

## What does the service still have to check?

Suppose a roll costs ten coins. A perfectly valid `Roll` request tells
you absolutely nothing about whether the player has ten coins. The
service still has to check the balance, enforce any cooldown and charge
the player before it rolls.

If you're [adding networking to your own feature](../src/Game/README.md#add-a-networked-feature),
give it its own `Network.zap`. The generator works out the remote names
from the folder path, so run it again if you move the feature.

Done with the example? You can disable it again or remove
`src/Game/DiceExample`. The service, the controller and both network
modules go with it.

[Next, let's use Zap and FAH to preview a model.](fah.md)
