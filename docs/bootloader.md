# The bootloader

[Overview](../README.md) · [Networking with Zap](zap.md)

I tend to flinch a little when someone tells me they've written their
own bootloader.

Am I going to have to tell the framework what my module is called,
where it lives, what it depends on and in what order it ought to load
every time I want to add a feature?

At some point you start to miss `require`.

[`Devkit.bootstrap`](../src/Devkit/init.luau) takes a list of
ModuleScripts, requires them in order and looks for two optional
functions, `onInit` and `onReady`.

You could do most of that with a `for` loop. We use two.

## Why two passes?

Say we have three controllers. One keeps track of the current round,
one plays the music and the other draws the timer.

As soon as the rounds controller knows we're in an intermission, it
fires a local signal. The other two listen for it. Simple enough.

What happens if the rounds controller loads first?

```mermaid
sequenceDiagram
    participant B as Bootloader
    participant R as Rounds
    participant M as Music
    participant H as Timer
    B->>R: Start
    Note over R,H: Intermission starts. Nobody is listening yet.
    B->>M: Start listening
    B->>H: Start listening
```

The first intermission is awfully quiet. We'd also quite like to know
when it's going to end.

We could make sure the rounds controller always loads last. That'll
work right up until somebody else needs to go last.

Instead, let's give everyone a chance to set up their listeners before
anyone starts announcing things.

```mermaid
sequenceDiagram
    participant B as Bootloader
    participant R as Rounds
    participant M as Music
    participant H as Timer
    B->>R: onInit · Prepare the round state
    B->>M: onInit · Listen for changes
    B->>H: onInit · Listen for changes
    Note over B,H: All three have finished onInit
    B->>R: onReady · Announce the current round
    R->>M: Intermission
    R->>H: Intermission
```

We loaded the controllers in exactly the same order.

On the **first pass** we require each enabled module and wait for its
`onInit` to finish before moving on to the next one. On the **second
pass** we start each `onReady` in its own thread.

Here's the gist of it, leaving out the error handling, disabled modules
and player data.

```lua
const loaded = {}

for _, moduleScript in modules do
    const module = require(moduleScript)
    table.insert(loaded, module)

    if module.onInit then
        module.onInit(flags)
    end
end

for _, module in loaded do
    if module.onReady then
        task.spawn(module.onReady, flags)
    end
end
```

By the time your `onReady` runs, everyone **in that group** has
finished initialising. Someone else's `onReady` might still be running.
It might not even have started.

The server and each client run their own passes. A server finishing
`onInit` tells you precisely nothing about a player joining ten minutes
later.

## When should I use onInit and onReady?

Here's the [dice controller](../src/Game/DiceExample/Controller/init.luau)
that comes with the project. It listens for the result, then asks the
server to roll a die.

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

Now suppose we're writing the round system on the server. Where would
you put a loop that waits for two players to join?

Put it in `onInit` and the bootloader will happily wait for player two
before it loads the next service. In the meantime, player one hasn't
even received the controllers.

Put it in `onReady` and you can wait for player two to your heart's
content.

Both hooks are optional. If a `require` or an `onInit` fails, startup
stops on that side. A failure in `onReady` gets reported independently.

## Where does the game start?

We use a single script architecture. Both scripts in
[`src/Bootstrap`](../src/Bootstrap) are called `Main` in Studio.

![Studio Explorer shows Main in ServerScriptService and another Main in StarterPlayerScripts. Devkit is in ReplicatedStorage and Game is in ServerStorage.](assets/entry-scripts.png)

[`Main.server.luau`](../src/Bootstrap/Main.server.luau) starts the
services in `ServerStorage.Game`. [`Main.client.luau`](../src/Bootstrap/Main.client.luau)
starts the controllers in `ReplicatedStorage.Game`.

If you're looking at that screenshot wondering where on earth
`ReplicatedStorage.Game` is, press Play and switch to the server.

![In Play the server sees two Game folders. ItemPlacement in ServerStorage has both services. ItemPlacement in ReplicatedStorage has neither.](assets/server-in-play.png)

There it is. I've expanded `ItemPlacement` in both copies of the
[furniture example](../README.md#what-does-that-look-like). Even the
service tucked away inside `Fences` is missing from the top one.
Switch to the client and the bottom copy is out of reach altogether.

If you're following along with the template, expand `DiceExample`
instead. Same idea.

## Why bother making a copy?

We could move `ItemPlacement/Service` somewhere private and replicate
the rest of the folder. We've also just moved the service away from
`PlacementSolver`. Remember this line?

```lua
const PlacementSolver = require(script.Parent.PlacementSolver)
```

I'd quite like that to keep working.

So the server leaves the original alone. Before running any services,
it clones `Game` and removes every `Service` and its children from the
unparented copy. It runs the services in the original, then puts the
copy in `ReplicatedStorage` once initialisation succeeds.

This is why waiting for player two in `onInit` was a particularly bad
idea. We haven't got to the line that gives player one their code yet.

There are two details here that are easy to miss.

**The copy is taken early.** If you add a `CurrentMap` value to the
original `Rounds` folder during `onInit`, it won't be in the copy.
Use an attribute on a replicated instance or send an update over
[Zap](zap.md) for things that change as you play.

**The copy can arrive a bit at a time.** A controller can arrive before
the module sitting right next to it. The server records the number of
descendants in the copy as `DescendantCount`. The client waits for that
many to arrive before starting the controllers. That's why we could
require `PlacementSolver` directly.

## What gets loaded?

Here's how the server hands the bootloader its list of modules.

```lua
const services = Devkit.getFeatureModules(source, "Service")
Devkit.bootstrap(services, {}, loader)
```

`source` is `ServerStorage.Game`. [`getFeatureModules`](../src/Devkit/init.luau)
walks through folders looking for ModuleScripts named exactly `Service`.
The client does the same thing with `Controller` in its copy.

The interesting bit is where it stops looking.

<table>
  <thead>
    <tr>
      <th align="left">Rounds in ServerStorage</th>
      <th align="left">Rounds on the client</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td valign="top"><img src="assets/rounds-expanded.png" alt="Rounds has a nested Intermission folder with a Service. MapSelection is a child of the main Service."></td>
      <td valign="top"><img src="assets/rounds-client.png" alt="The client has an empty Intermission folder, Controller with Network, and Settings."></td>
    </tr>
  </tbody>
</table>

`Intermission` is a folder, so the bootloader goes in and finds another
`Service` to start. `Rounds/Service` is a ModuleScript, so it stops there.
When the service needs `MapSelection` it can call `require(script.MapSelection)`
itself.

Notice the empty `Intermission` folder on the right? The only thing in
it was a service. We removed the service. We kept the folder.

`Settings` is an ordinary ModuleScript. Both sides can require it.
Neither side automatically starts it.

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

## Can I use the bootloader elsewhere?

Of course. Say you've got a list of ability modules that need to set
themselves up before any of them start listening for input.

```lua
Devkit.bootstrap(abilities, { input = input })
```

You supply the list in the order you want. The second argument goes
straight to `onInit` and `onReady` as `flags`. Both `Main` scripts pass
an empty table. You don't have to name your abilities `Controller`.

## What if I need player data?

A round can start before we know which abilities a player has unlocked.
If you need their save, use `onPlayerLoaded`.

That's where the optional third argument to `bootstrap` comes in. On
the server it's the [PlayerData service](../src/Game/PlayerData/Service/init.luau).
Once the bootloader has launched the `onReady` hooks, it starts loading
players, including anyone who joined during initialisation.

Each service with an `onPlayerLoaded(player, data, bin)` hook gets the
same live save and its own cleanup bin for that session. When the
session ends, the bootloader cancels unfinished player hooks and empties
the bins.

On the client the third argument is a function that requests a snapshot.
Each controller with an `onPlayerLoaded(snapshot)` hook receives it once
for the local player. The template sends the starting balance. If the
balance changes, you'll have to tell the client about it.

[Here's a working wallet example](../src/Game/README.md#player-data).

[Next, let's send a message with Zap.](zap.md)
