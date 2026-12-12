# Vendor Catalog

Before writing any utility function or helper, check this catalog first.
If a vendor module covers the need, use it — never reimplement what already exists.

---

## CleanupUtil

**Path:** `ReplicatedStorage.Devkit.CleanupUtil`; public access: `Devkit.CleanupUtil`.

Own resources in plain bins. `clean` disposes of contents while retaining nested
bin tables; `empty` also clears their parent entries. `cleanKeys` and `emptyKeys`
target selected entries. `nest` attaches a child bin; `extend` attaches one that
detaches when cleaned. Cleanup callbacks execute inline and may yield or raise.

## ObservableUtil

**Path:** `ReplicatedStorage.Devkit.ObservableUtil`; public access: `Devkit.ObservableUtil`.

Use change listeners for simple reactions and `observeAttribute`, `observeValue`,
`observeSource`, or `observeObservable` for callbacks that create resources.
The observers reuse a state bin, empty it before each callback, and return cleanup
for both the subscription and current state. Listeners deliver initial state unless
`skip` is true; observers always deliver it. Store returned cleanup in the owner.
Player, character, tag, child, descendant, touch, and click helpers live here too.

`Devkit.RCleanupBin`, `Devkit.ISource<T>`, and `Devkit.IObservable<T>` are exported
from the main Devkit module. Internally, require the specific child when only one
utility is needed; requiring CleanupUtil does not initialize the full facade.

## ResumeAfter

**Path:** `ReplicatedStorage.Devkit.ResumeAfter`; public access: `Devkit.ResumeAfter`.

ResumeAfter lets you wait for several things at once. `all` resumes your
thread when every input finishes. `first` resumes it as soon as one finishes
and disconnects the other listeners.

Both calls return immediately. Save the returned bin alongside the sequence
thread, then call `coroutine.yield()` on the next line in that thread:

```lua
bin.fade = Devkit.ResumeAfter.all(fadeIn, slideIn)
coroutine.yield()

bin.buttons = Devkit.ResumeAfter.first(play.Activated, back.Activated)
coroutine.yield()
```

Empty the parent bin to cancel the sequence and its remaining functions.
The caller owns playback.

---

## Stat

**Path:** `ReplicatedStorage.Devkit.Stat`; public access: `Devkit.Stat`.

Use `Stat.calculate(100, { Sharpness = { add = 20 }, Strength = { multiplier = 1.5 } })` for a one-off calculation. This gives you 180. Use `Stat.new(base)` when you need to change that number over time.

```lua
const stamina = Devkit.Stat.new(50)
bin.stamina = stamina.destroy
stamina.setModifier("Bounds", { min = 0, max = 100 })
bin.regen = stamina.setModifier("Rest", { rate = 5 })
bin.display = stamina.value.Observe(updateBar)
bin.empty = stamina.depleted:Connect(stopSprinting)

if stamina.trySpend(20) then
    dash()
end
```

Rates add up. Sprinting at -15 while recovering 5 costs 10 per second. Remove the sprint modifier to go back to recovering 5. Removing a rate keeps what you've gained or spent so far.

`getBase()` reads the balance. `modify(delta)` and `trySpend(cost)` change that balance. Bonuses, multipliers and overrides affect `stamina.value.Value` without adding spendable points. Bounds clamp the balance and the result. Without bounds a stat can go negative. Set `min = 0` to stop at zero.

Use one name per source. A modifier with a `duration` expires after that many seconds. The cleanup returned by `setModifier` only removes the version you installed. Watch a specific effect with `speed.observeModifier("Mud", callback)` so the icon disappears when you leave the mud even if a stun still holds your speed at zero.

---

## StateMachine
**Path:** `ReplicatedStorage.Devkit.StateMachine`

State lifetimes use `CleanupUtil` bins. Use `ObservableUtil.attributeChanged` for simple reactions and `ObservableUtil.observeAttribute` when each reaction owns resources. For named states, `StateMachine.new` owns state and `StateMachine.wrapSource` follows an external source. Each transition cleans the previous state bin before running the next state body.

---

## SpringInstance
**Path:** `ReplicatedStorage.Devkit.SpringInstance`

Use a spring for properties that may change direction while they're moving.
`SpringInstance.target(frame, 18, 0.8, goals)` keeps the current velocity when
you change the target. Frequency is in radians per second. For a delayed start,
use `SpringInstance.target(frame, { frequency = 18, damping = 0.8, delayTime = 0.1 }, goals)`.

Keep the returned cleanup in a bin to cancel just that call's remaining work.
`wait` includes pending delays. `stop` cancels all springs and delays on the instance.

---

## Tween
**Path:** `ReplicatedStorage.Devkit.Tween`

Use `Devkit.Tween` for timed animations, repeats, and reversals. Pass the
instance, goals, and optionally a TweenInfo or a table such as `{ Time = 0.25 }`.

`target` plays immediately and returns a cleanup. `create` returns an unplayed
tween you own, so you can connect `Completed` or pass it to `ResumeAfter`.
Use `easeValue` for numbers you want to read each frame.

---

## Tagged
**Path:** `ReplicatedStorage.Devkit.Tagged`

Drop-in for raw `CollectionService` calls. Maintains a live-updated internal cache per tag, making repeated reads cheap. Use `Tagged.all(tag)` for a snapshot, `Tagged.first`, `Tagged.withAncestor`, `Tagged.firstWithAncestor`, `Tagged.firstDescendant`, `Tagged.descendantsWhichAre` for filtered queries. Use the reactive `Tagged.observe` / `Tagged.observeWithAncestor` instead of `GetInstanceAddedSignal` — they also fire for already-tagged instances and clean up automatically. Prefer `ObservableUtil.tag` / `ObservableUtil.tagInstance` for reactive patterns; use `Tagged` when you need a snapshot or filtered query.

---

## SpatialQueryUtil
**Path:** `ReplicatedStorage.Devkit.SpatialQueryUtil`

Never use raw `GetPartBoundsInBox` or `GetPartBoundsInRadius`. Use the builder API for one-shot queries and the Zone API for ongoing area tracking. Builder: `SpatialQueryUtil.sphere(cframe, radius).overlap(params).pvInstances()`. Zone: stateful, created once, polled each frame via `zone.get(cframe, size)`, fires `entered`/`exited` automatically. `destroy` is a plain function — directly bin-compatible via `table.insert(bin, zone.destroy)`.

---

## AnimationUtil
**Path:** `ReplicatedStorage.Devkit.AnimationUtil`

Maintains an `(Animation, Model)` cache — safe to call every frame without reloading tracks. `AnimationUtil.play(animation, character)`, `AnimationUtil.stop(animation, character, fadeTime?)`, `AnimationUtil.stopAllAnimations(character, fadeTime?)`. Store `Animation` instances as `const` so the same object is always used as the cache key. Never load or play `AnimationTrack`s manually.

---

## TableUtil
**Path:** `ReplicatedStorage.Devkit.TableUtil`

Functional table utilities: `merge`, `mergeKeys`, `map`, `filter`, `filterKeys`, `forEach`, `every`, `some`, `values`, `keys`, `hasValue`, `hasKey`, `size`, `pick`, `pickKey`, `swapPop`, `deepCopy`, `deepFreeze`, `compareLexic`, `toString`. Check here before writing any table helper function.

---

## Zap
**Example:** [DiceExample](../../../../src/Game/README.md#networking-with-zap)

Write the messages in the feature's `Network.zap`. Run `Zap.bat` to generate the two `Network.luau` children. A Service and its Controller both call `require(script.Network)`. Use the generated methods directly. Bind callbacks in `onInit`; put a disconnect function in a cleanup bin if the listener ends before the session.

---

## ObservableValue
**Path:** `ReplicatedStorage.Devkit.ObservableValue`

Create a value with `const health = Devkit.ObservableValue.new(100)`. Assigning `health.Value = 80` fires `Changed(80, 100)`; calling `health(50)` updates it silently. Equal values only fire when `FireIfSameValue` is true.

`health.Observe(callback)` immediately calls `callback(health.Value, nil)` and returns a connection. Use `health.Observe(callback, true)` to skip that first call for this listener only. Put the connection in the listener's cleanup bin and `health.Destroy` in the owner's bin. Use `ObservableUtil.observeObservable` when each value needs its own cleanup.

---

## NamedSignal
**Path:** `ReplicatedStorage.Devkit.NamedSignal`

Creates local signals whose callback parameters can be named through function types. ObservableValue and StateMachine use it internally. Store returned connections in a cleanup bin, and destroy the signal when its owner is done.

---

## SonaSpringUtil
**Path:** `ReplicatedStorage.Devkit.SonaSpringUtil`

Alternative spring implementation (SOLARSCUFFLE_BOT / Great_Bird). Procedural and reactive. Supports Color3, UDim2, CFrame, and standard numeric/Vector springs. Exposes `spring.sleeping`, `spring.step`, `spring.isConnected`. Use `SpringInstance` for property animations on Roblox Instances; use `SonaSpringUtil` when you need a raw spring value driving custom logic not attached to an Instance property.

---

## SimpleRagdoll
**Path:** `ReplicatedStorage.Vendor.SimpleRagdoll`

Applies and removes a `BallSocketConstraint`-based ragdoll on any R15 or R6 character. Use instead of manually wiring motor/constraint physics for death or stagger effects.

---

## CameraShake
**Path:** `ReplicatedStorage.Vendor.CameraShake`

Camera trauma and shake effects. Use for explosions, impacts, and environmental feedback instead of manually offsetting `workspace.CurrentCamera.CFrame`.

---

## SFX (Client)
**Path:** `ReplicatedStorage.Devkit.SFX`; public access: `Devkit.SFX`.

Author clips as AudioPlayers. Give each one an Asset, leave AutoPlay off, and set Volume and PlaybackSpeed in Studio. Use a folder of AudioPlayers when you want a different clip each time.

```lua
const SFX = Devkit.SFX
SFX.play(sounds.Click)
SFX.playAt(sounds.Grass, foot.Position, { excludeLast = 2, pitchVariance = 0.1 })
bin.engine = SFX.playAt(sounds.Engine, car, { looping = true })
```

A Vector3 or CFrame stays put. A part, attachment or model takes the sound with it. For several sounds on the same object, keep a speaker from `SFX.emitter(car)`, call `speaker.play(clip)` and put `speaker.destroy` in the car's bin.

Each play returns a stop function. One-shots clean up when they finish. An asset that hasn't loaded after 15 seconds also gets cleaned up. Use `effects = { muffled, reverb }` to route that play through copies of two audio effects in order.

`excludeLast` avoids recent picks. `excludeNames = { Reserved = true }` keeps a named clip out of the draw. For spatial playback, the template sets `SoundService.DefaultListenerLocation` to `Camera`. If you copy the Devkit into another place, set it to `Camera` or `Character` there.

---

## PathUtil
**Path:** `ReplicatedStorage.Devkit.PathUtil`; public access: `Devkit.PathUtil`.

[PathUtil](../../../../src/Devkit/PathUtil.luau) moves a part or model without a Humanoid. Use `moveTo` for a clear, straight run. A position getter lets the target move. A speed getter can read a stat each frame.

```lua
const PathUtil = Devkit.PathUtil
bin.chase = PathUtil.moveTo(npc, function()
    return target:GetPivot().Position
end, {
    speed = function() return walkSpeed.value.Value end,
    arrivalRadius = 4,
    timeout = 5,
})
```

For a route around obstacles, call `getWaypoints(start, goal, { path = path })`. It yields and recomputes the route even on a reused Path. Omit the third argument to let PathUtil create and destroy its own Path.

```lua
const route = PathUtil.getWaypoints(npc:GetPivot().Position, goal)
if #route > 0 then
    bin.walk = PathUtil.followPath(npc, route, {
        onWaypointReached = function(waypoint, index)
            print(index, waypoint.status, waypoint.label)
        end,
        onFinished = function(reason)
            print(reason)
        end,
    })
end
```

Both movers use `PivotTo`, so the caller handles jumps, custom traversal and replanning. Speed is in studs per second. Turn rate is in degrees per second; zero preserves rotation. The arrival radius only applies at the end. Finishing reports `"reached"` or `"timeout"`. Calling the cleanup function or starting another move on that instance cancels silently.

Use `getStandOffPosition(origin, goal, padding, raycastParams)` to stop short of the first hit or the goal. The last two arguments are optional.

---

## LineUtil
**Path:** `ReplicatedStorage.Devkit.LineUtil`

Primarily a Bézier curve toolkit — computes points, lengths, and derivatives along cubic/quadratic curves and can render them as beams. Also includes straight-line drawing for debug lines, tracers, and visual connectors. Reach for this whenever path shapes, smooth arcs, or projectile trails are needed rather than raw beam manipulation.

---

## Typewriter
**Path:** `ReplicatedStorage.Devkit.Typewriter`

Animates text appearing character by character. Use for dialogue, announcements, or any text that should reveal incrementally.

---

## OffsetCamera (Client)

[Devkit.OffsetCamera](../../../../src/Devkit/OffsetCamera/init.luau) keeps the player's usual camera controls and moves the view over one shoulder. Enable it from the controller that owns the view.

```lua
const camera = Devkit.OffsetCamera
camera.enable()
bin.camera = camera.disable
```

Set `camera.settings.mirrorOffsets` to switch shoulders. Set `managesCharacterFacing` to false if your movement code turns the character. `bendToFollowCamera` controls the waist and neck separately.

[Game/OffsetCamera](../../../../src/Game/OffsetCamera) shares the look direction through Zap. It doesn't enable the camera or bind any keys. Disable its service to keep poses local.

---

## PointingBeam (Client)
**Path:** `ReplicatedStorage.Devkit.PointingBeam`; public access: `Devkit.PointingBeam`.

A service can tell a player which objective is active through Zap. Their controller draws the guide and removes it when the step ends.

```lua
const PointingBeam = Devkit.PointingBeam
bin.findFuel = PointingBeam.closest(player, fuelCans)

-- After pickup:
Devkit.CleanupUtil.cleanKeys(bin, "findFuel")
bin.refuel = PointingBeam.create(player, boat.FuelTank, { width = 0.5 })
```

Each cleanup function stops one beam. Use a player to follow their character through respawns, `"Cursor"` to follow the mouse or `"Center"` for a fixed crosshair. A part, model or attachment moves with the world. A Vector3 stays put.

`closest` reads the same list each frame. Keep that list up to date as new targets appear. If every target leaves Workspace, the beam hides until one returns. Empty the step's bin even if the beam is hidden.

---

## UICutout (Client)
**Path:** `ReplicatedStorage.Devkit.UICutout`

Use `bin.shop = Devkit.UICutout.highlight(shopButton, { padding = 8 })` to dim the screen around a moving button. For an area without a button, pass a position and size to `highlightRect`. Use two Vector2s for absolute pixels or two UDim2s for the full screen.

Only one highlight is open at a time. Empty the bin to close its highlight immediately, or call `Devkit.UICutout.clear()` to fade out the current one. Tutorial progression and input belong to the calling controller.

---

## RichText
**Path:** `ReplicatedStorage.Devkit.RichText`; public access: `Devkit.RichText`.

Use `RichText` to style part of a string in a Roblox label, button, or text box.
Set the object's `RichText` property to true. Use `TextPlus` when you need
individual character instances or a custom font renderer.

```lua
const RichText = Devkit.RichText
const price = RichText.format("500", { color = "#FFBC40", bold = true })
label.RichText = true
label.Text = `You need {price} coins.`
```

Use `color`, `bold`, `italic`, `underline`, `strike`, `uppercase`, `smallCaps`,
`mark`, or `stroke` for a single style. Text, strokes, and highlights accept
Color3, six-digit hex, or `rgb(r,g,b)` colors. Keep game-specific styles in
the project as `Devkit.RichTextParams`.

Insert `RichText.lineBreak` between lines or `RichText.comment("pause")` for
a hidden cue. Use `escape` on literal text before formatting and `strip` to
get the plain text back.

---

## NumberFormatUtil
**Path:** `ReplicatedStorage.Devkit.NumberFormatUtil`

Number formatting utilities — comma separators, K/M/B abbreviations, padding, decimal control. Use instead of `tostring` on any number displayed in UI.

---

## DebugVisualize
**Path:** `ReplicatedStorage.Vendor.DebugVisualize`

Runtime debug visualisation — draws parts, spheres, rays, and labels in the world. Use for spatial debugging instead of spawning manual `Part` instances.

---

## Grids
**Path:** `ReplicatedStorage.Devkit.Grids`

Generates structured sets of world positions for spawn points and area layouts. `Grids.square(cframe, size, cellSize, jitter)` produces a rectangular 2D grid; `Grids.polar(cframe, rings, pointsPerRing, spacing, jitter)` produces a concentric-ring layout; `Grids.flatten` collapses either into a flat array. Always use this for arena spawn point generation — never compute spawn positions manually.

---

## ProfileLoader
**Path:** `ReplicatedStorage.Devkit.ProfileLoader`; public access: `Devkit.ProfileLoader.new(info)` on the server.

[PlayerData](../../../../src/Game/README.md#player-data) configures the store, template and migrations. Services receive the live save and their own cleanup bin through `onPlayerLoaded(player, data, bin)`. Use `PlayerData.getData(player)` for later requests. Only the loader opens sessions through `ReplicatedStorage.Vendor.ProfileStore`.

---

## WeightedTableUtil
**Path:** `ReplicatedStorage.Devkit.WeightedTableUtil`

Weighted random selection from a table. Use for loot tables, random event pools, or any selection where items should have unequal probability.

---

## View (Client)
**Path:** `ReplicatedStorage.Devkit.View`

`Devkit.View.new(root, { onOpen = ..., onClose = ... })` starts a GuiObject hidden or a ScreenGui disabled. Both hooks are optional. Type their arguments after the bin to tell Luau what `open` and `close` accept.

Keep permanent connections in `view.bin`. Each `onOpen` gets a fresh bin that empties when closing starts. Keep exit tweens in the `onClose` bin and wait for completion inside the hook. Reopening cancels the fade.

`view.state.Observe(callback)` reports Closed, Opening, Open and Closing. Use `view.destroy()` to stop immediately. The caller owns the root. For a custom command, extend the returned controller without losing its inferred arguments:

```lua
const view = Devkit.View.new(shopFrame, {
    onOpen = function(bin, category: string)
        showCategory(category)
    end,
})
const Shop = view :: typeof(view) & { selectItem: (itemId: number) -> () }
function Shop.selectItem(itemId: number)
    showDetails(itemId)
end
```

---

## Devkit.preferredInput (Client)

Read `Devkit.preferredInput.Value` for the current `Enum.PreferredInput`. A player on a tablet can switch to a gamepad, so use `Devkit.preferredInput.Changed` to update prompts while they're visible. Put the connection in the view's cleanup bin.
