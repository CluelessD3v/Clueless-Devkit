# Clueless Devkit

Clueless Devkit is a Roblox framework that lets you build games using a
**pure folder-per-feature architecture**.

It's also home to a collection of libraries and utilities I've accumulated
over the years, some of which I've written myself and others I've
shamelessly borrowed from people considerably smarter than me.

## Why another framework?

If you've worked on a few Roblox games, chances are you've come across
something along these lines.

![Studio Explorer with shared modules and remotes in ReplicatedStorage, services in ServerScriptService and controllers in StarterPlayerScripts.](docs/assets/by-type.png)

You've got your services in `ServerScriptService`, your controllers
somewhere under `StarterPlayer` or `ReplicatedStorage` and a handful of
utilities in `ReplicatedStorage`.

Which is fine! I've organised plenty of projects this way myself.

What I find a little odd is that I can tell you exactly where to find
every controller in the game, but if you ask me where the placement
system is, I'll have to point at three different places in Explorer.

Then there's `Shared`. Shared between the client and the server? Several
features? Both? Does anything even use this anymore?

Say I hand you a game you've never worked on and ask you to get rid of
the shop. You'll probably find `ShopService` and `ShopController` fairly
quickly. What about the twenty-odd modules sitting in `Shared`? Which
ones can you get rid of without taking the inventory down with it?

I'd much rather tell you to delete `Shop`.

And yes, if you've got a button in the lobby that opens the shop,
you'll still have to do something about the button.

## What does that look like?

I've yet to sit down and think to myself, *"Right, today I'll be working
on all the controllers."*

If I asked you what you were working on, you'd probably tell me you're
working on the fishing system, the inventory or what have you.

So why can't it just look like this?

![Game in Studio with eleven collapsed feature folders, from Crafting and Fishing to Trading and Weather.](docs/assets/features-closed.png)

Well, it can. It does take a little bit of machinery, mind you.

That's all I mean by **folder-per-feature**. Open a folder and you'll
find everything specific to that feature, right down to the messages
the client and server send each other.

Let's open `Inventory`, `ItemPlacement` and `Shop`.

![The same Game folder in ServerStorage with Inventory, ItemPlacement and Shop expanded. Each has a Service and a Controller. Fences sits inside ItemPlacement.](docs/assets/features-open.png)

Have a look at `ItemPlacement`. Say I want to put a chair next to the
table. As I move my mouse around, I'd like to see where the chair's
going to end up before I place it.

<table>
  <thead>
    <tr>
      <th align="left">What I see while moving the mouse</th>
      <th align="left">Where the chair ends up</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td width="50%"><img src="docs/assets/placement-preview.jpg" alt="A translucent chair snaps to the grid beside the breakfast table."></td>
      <td width="50%"><img src="docs/assets/placement-result.jpg" alt="The wooden chair sits on the same tile, facing the table."></td>
    </tr>
  </tbody>
</table>

The `Controller` draws the preview. The `Service` checks that I own the
chair, that this is my plot and that I'm allowed to put it there.

Now, which of the two should know how to snap a chair to a grid?

Well, both. Preferably to the same square.

That's what `PlacementSolver` is doing in there. It's a plain ModuleScript
that both can require. I gave it a two-stud grid and tried the same
position on the client and the server. Both snapped `(3.7, 0, 1.8)` to
`(4, 0, 2)` relative to the plot.

It's shared, sure, but the only thing in the entire game that cares
about it is `ItemPlacement`.

You can nest features, too. Dragging out a length of fence is different
enough from placing a chair to warrant its own `Service` and `Controller`.
I'd still go looking for `Fences` under `ItemPlacement`.

By now you may have noticed something a little unorthodox. We've put
the service and the controller right next to each other.

Where exactly do we put the bloody folder?

Put it in `ReplicatedStorage` and everyone gets a copy of our server
code. Put it in `ServerStorage` and the client can't get to its own
controller.

If you paid particularly close attention when we opened those three
folders, you'll notice I've gone with the latter.

## Enter the bootloader

[Rojo](default.project.json) puts `src/Game` in `ServerStorage`. That's
where we work on the game, and that's where the server runs its services.

Before any of those services run, the [bootloader](docs/bootloader.md)
makes a copy of `Game`.
While the copy is still unparented, it removes every `Service` and
everything underneath it. Once the services have initialised, it puts
what's left in `ReplicatedStorage` for the client.

I've left just those three features in the place so you can see what
happens when we press Play.

<table>
  <thead>
    <tr>
      <th align="left">Before Play</th>
      <th align="left">In Play · Server</th>
      <th align="left">In Play · Client</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td valign="top"><img src="docs/assets/game-server.png" alt="The original Game in ServerStorage with all four services and their children."></td>
      <td valign="top"><img src="docs/assets/server-in-play.png" alt="The running server sees two Game folders. ItemPlacement and Fences still have their services in ServerStorage. The copy in ReplicatedStorage has neither service."></td>
      <td valign="top"><img src="docs/assets/game-client.png" alt="The client sees Game in ReplicatedStorage. PlacementSolver and both placement controllers remain. All services and their children are gone."></td>
    </tr>
  </tbody>
</table>

Look at `ItemPlacement` in the middle screenshot. The server can see
**both** copies of `Game`. The original is still sitting there in
`ServerStorage`, services and all. The client only sees the top one.

`PlacementSolver` is still right next to the controller on the client
and right next to the service on the server. We can write the exact
same line in both.

```lua
const PlacementSolver = require(script.Parent.PlacementSolver)
```

Now look at `GrantItem`. It disappeared along with the service it
belongs to. **If something's private to the server, put it under
`Service`.** Put it beside `Service` and you've sent it to everyone.

Calling it `SuperSecretServerOnlyModule` won't help.

## How does this compare to a Service/Controller framework?

We still use services and controllers. Here's where I'd go looking for
the code if the preview snapped to the wrong square.

| What I'm looking for | Grouped by type | Grouped by feature |
| --- | --- | --- |
| The preview | `Controllers/ItemPlacementController` | `ItemPlacement/Controller` |
| The grid math | `Shared/PlacementSolver` | `ItemPlacement/PlacementSolver` |
| The final placement | `Services/ItemPlacementService` | `ItemPlacement/Service` |
| The bit specific to fence previews | `Controllers/FenceController` | `ItemPlacement/Fences/Controller` |

There's a perfectly reasonable downside to this. Press `Ctrl+P` in
Studio and try searching for `Service` in a game with fifty features.

![Roblox Studio's Quick Open window showing twenty results named Service, each in a different feature folder, followed by Show More (44).](docs/assets/quick-open-service.png)

yeah...

### A word on dependency gore

There's another, slightly less obvious benefit to organising your code
by feature.

Say we're adding an inventory. We'd like to restore the player's items
when their data loads. Well, `PlayerDataService` already loads their
data, so we might as well require `InventoryService` and do it from
there.

Perfectly reasonable.

Now make a few dozen perfectly reasonable decisions like that over the
course of six months.

Let's give someone 15 XP for killing a mob. Each arrow below is a
`require`.

```mermaid
flowchart TD
    Mobs["MobService"] -->|hand out rewards| Rewards["RewardService"]
    Rewards -->|award XP| Levels["LevelService"]
    Levels -->|save progress| Data["PlayerDataService"]
    Data -->|restore items on join| Inventory["InventoryService"]
    Inventory -->|look up an item| Items["ItemService"]
    Items -->|show where it drops| Loot["LootTableService"]
    Loot -.->|read each mob's drops| Mobs
```

Seven modules and a circular dependency later, we've yet to give the
poor bastard his 15 XP.

This is what I lovingly refer to as **dependency gore**. I've run into
it fairly often in Service/Controller architectures. `LevelService`
needed the player's data and somehow ended up depending on the loot
tables.

I've found folder-per-feature surprisingly resilient to this. Have
another look at the arrow from `PlayerDataService` to `InventoryService`.

If I'm working on the inventory, why did I have to open `PlayerData`
in the first place?

With the Devkit, I can implement
[`onPlayerLoaded`](docs/bootloader.md#what-if-i-need-player-data) in
`Inventory/Service`. The bootloader hands it the player's save and
the inventory restores itself.

`PlayerData` doesn't even need to know we have an inventory.

## How do I use it?

Let's start with a round system. Make a folder called `Rounds` under
[`src/Game`](src/Game) and put this in `Rounds/Service.luau`.

```lua
--!strict
const Service = {}

function Service.onReady()
    print("Ready to start a round!")
end

return Service
```

Sync with [Rojo](https://rojo.space/docs/v7/getting-started/installation/)
or [build a place](#try-it-in-studio), press Play and check the server
Output. You should see `Ready to start a round!`

That's the entire feature so far. The bootloader found `Service` and
called `onReady` for us. We can leave it at that until we actually
have something for the client to do.

<table>
  <thead>
    <tr>
      <th align="left">Our first round system</th>
      <th align="left">A few rounds later</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td valign="top"><img src="docs/assets/rounds-first.png" alt="Rounds starts with a single Service ModuleScript."></td>
      <td valign="top"><img src="docs/assets/rounds-expanded.png" alt="Rounds now has an Intermission feature, a Controller, a Service with MapSelection, two Network modules and shared Settings."></td>
    </tr>
  </tbody>
</table>

Now we'd like to show a timer, pick a map and give everyone a breather
between rounds. The timer gives us a reason to add a `Controller`.
`Settings` can tell both sides how long a round lasts. Only the server
picks the map, so `MapSelection` goes under `Service`.

To give the service children in Rojo, move `Service.luau` to
`Service/init.luau`. You still get a ModuleScript called `Service` in
Studio. [Zap](docs/zap.md) generates the two `Network` modules from a
single `Rounds/Network.zap` file.

I staged the furniture and rounds examples in Studio for this guide.
As for the game that actually ships with the project, I've spared no
expense.

## Try it in Studio

[DiceExample](src/Game/DiceExample) lets you roll a die.

1. Set `Enabled` to `true` in
   [`DiceExample/Service/init.meta.json`](src/Game/DiceExample/Service/init.meta.json).
2. From the project root, run `rojo build default.project.json -o Dice.rbxlx`
   and open `Dice.rbxlx` in Studio. If Rojo is already syncing your
   place, skip this step.
3. Press Play and check the client Output. You should see something
   along the lines of `[DiceExample] You rolled a 4.`

Riveting gameplay.

The generated network modules are checked in, so you can run the
example without installing Zap.

## Read the guide

1. [The bootloader](docs/bootloader.md) covers how the game starts
   and why waiting for a second player can leave the first one staring
   at a blank screen.
2. [Networking with Zap](docs/zap.md) follows one roll from the client
   to the server and back. Then we'll give the die twenty sides.
3. [Fetch Assets Here](docs/fah.md) covers why I keep my assets laid
   out in `Workspace`, how I register them and what I replicate.
4. [Working on a feature](src/Game/README.md) covers nested features,
   [player data](src/Game/README.md#player-data) and the
   [shoulder camera](src/Game/README.md#looking-over-your-shoulder).
5. [State machines](docs/state-machine.md) starts with a two-state
   combat controller. Then we'll give the character a sword and see
   what happens when we interrupt a swing.
6. [A word on reactivity and observability](docs/reactivity.md) follows
   a spectator panel through a fight. We'll switch fighters and see
   who still has a say in what shows up on the health bar.
