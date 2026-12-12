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

Use `Stat.calculate(100, { Sharpness = { add = 20 }, Strength = { multiplier = 1.5 } })` for a one-off calculation. This gives you 180. Use `Stat.new(base)` when several systems can change the same stat.

```lua
const speed = Devkit.Stat.new(16)
bin.speed = speed.destroy
bin.movement = speed.value.Observe(applySpeed)
bin.mud = speed.setModifier("Mud", { multiplier = 0.5 })
```

Each name holds one modifier. Calling the returned cleanup removes only the version you installed. Give it a `duration` in seconds to have it expire on its own. Use `speed.observeModifier("Mud", callback)` for a status icon. Leaving the mud while stunned should still hide the icon even though your speed stays at zero.

---

## Resource

**Path:** `ReplicatedStorage.Devkit.Resource`; public access: `Devkit.Resource`.

Use a resource for an amount you spend and recover. It starts full unless you specify a value. `getValue()` accounts for elapsed time, so you don't need to update the balance every frame.

```lua
const stamina = Devkit.Resource.new({ value = 50, max = 100, rate = 5 })
bin.stamina = stamina.destroy
bin.empty = stamina.depleted:Connect(stopSprinting)

if stamina.trySpend(20) then
    dash()
end
```

A negative rate drains the resource. To let equipment affect regeneration, use a separate stat and connect it with `bin.regen = regeneration.value.Observe(stamina.setRate)`. You can do the same for the cap with `stamina.setMax`. Increasing the cap leaves the current amount alone.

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

## Relay
**Path:** `ReplicatedStorage.Vendor.Relay`

Unified networking wrapper that combines `RemoteEvent`, `RemoteFunction`, and a local `BindableSignal` into one object. Always use `:` method syntax — never `.`. Server fires: `wire:Fire()`, `wire:FireSome(players, ...)`, `wire:FireExcept(players, ...)`. Client invokes: `wire:Invoke(...)`. Server handles: `wire:OnInvoke(handler)`. Listening (any context): `wire:Connect(handler)`, `wire:Once(handler)`, `wire:Wait()`. All wires are declared in `Relays.luau` — never instantiate a `Relay` inline inside a module unless authorized.

---

## ObservableValue
**Path:** `ReplicatedStorage.Devkit.ObservableValue`

Create a value with `const health = Devkit.ObservableValue.new(100)`. Assigning `health.Value = 80` fires `Changed(80, 100)`; calling `health(50)` updates it silently. Equal values only fire when `FireIfSameValue` is true.

`health.Observe(callback)` immediately calls `callback(health.Value, nil)` and returns a connection. Use `health.Observe(callback, true)` to skip that first call for this listener only. Put the connection in the listener's cleanup bin and `health.Destroy` in the owner's bin. Use `ObservableUtil.observeObservable` when each value needs its own cleanup.

---

## NamedSignal
**Path:** `ReplicatedStorage.Devkit.NamedSignal`

Creates local signals whose callback parameters can be named through function types. ObservableValue, StateMachine, and Relay use it internally. Store returned connections in a cleanup bin, and destroy the signal when its owner is done.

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

## SFXUtil
**Path:** `ReplicatedStorage.Vendor.SFXUtil`
Sound effect management. Use for playing, stopping, and managing `Sound` instances rather than raw `Sound:Play()` calls.


---

## PathUtil
**Path:** `ReplicatedStorage.Vendor.PathUtil`
Pathfinding utility wrapping `PathfindingService`. Use for NPC/bot navigation instead of raw `ComputeAsync` calls.

---

## LineUtil
**Path:** `ReplicatedStorage.Devkit.LineUtil`

Primarily a Bézier curve toolkit — computes points, lengths, and derivatives along cubic/quadratic curves and can render them as beams. Also includes straight-line drawing for debug lines, tracers, and visual connectors. Reach for this whenever path shapes, smooth arcs, or projectile trails are needed rather than raw beam manipulation.

---

## Typewriter
**Path:** `ReplicatedStorage.Devkit.Typewriter`

Animates text appearing character by character. Use for dialogue, announcements, or any text that should reveal incrementally.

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

## ProfileStore
**Path:** `ReplicatedStorage.Vendor.ProfileStore`

Player data persistence. Wraps DataStore with profile locking, session management, and reconciliation. Used exclusively by `PlayerDataService` — do not require it in other modules.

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

## FadeInFadeOut (Utils)
**Path:** `ReplicatedStorage.Utils.FadeInFadeOut`

Call `FadeInFadeOut.open()` to cover the screen during loading. Call `close()` to fade back into the game. Opening during the fade reuses the same screen.

---

## Devkit.preferredInput (Client)

Read `Devkit.preferredInput.Value` for the current `Enum.PreferredInput`. A player on a tablet can switch to a gamepad, so use `Devkit.preferredInput.Changed` to update prompts while they're visible. Put the connection in the view's cleanup bin.
