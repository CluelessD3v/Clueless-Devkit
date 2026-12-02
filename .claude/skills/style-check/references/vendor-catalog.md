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
Player, character, tag, child, descendant, touch, click, and wait helpers live here.
The wait helpers retain their documented legacy limitations.

`Devkit.RCleanupBin`, `Devkit.ISource<T>`, and `Devkit.IObservable<T>` are exported
from the main Devkit module. Internally, require the specific child when only one
utility is needed; requiring CleanupUtil does not initialize the full facade.

---

## StateMachine
**Path:** `ReplicatedStorage.Devkit.StateMachine`

State lifetimes use `CleanupUtil` bins. Use `ObservableUtil.attributeChanged` for simple reactions and `ObservableUtil.observeAttribute` when each reaction owns resources. For named states, `StateMachine.new` owns state and `StateMachine.wrapSource` follows an external source. Each transition cleans the previous state bin before running the next state body.

---

## SpringInstance
**Path:** `ReplicatedStorage.Devkit.SpringInstance`

The default tool for feel-driven property animations — UI elements sliding in, hover responses, swoops. Self-cleaning (destroys when settled) and retargetable mid-flight (carries velocity), so interrupting one animation into another feels natural. Use `SpringInstance.target(instance, frequency, damping, { Property = value })`. `frequency` = oscillations/second (higher is snappier); `damping = 1` is critically damped (no overshoot), below `1` bounces. Use `SpringInstance.wait` to yield until settled, `SpringInstance.stop` to cancel. Prefer this over `TweenUtil` for anything where the destination matters more than the duration.

---

## TweenUtil
**Path:** `ReplicatedStorage.Devkit.TweenUtil`

Concise wrapper around `TweenService`. Accepts table-based `TweenInfo` definitions so you don't need to construct `TweenInfo` manually. Also provides lightweight number easing via `Heartbeat` for custom animation logic. Use for animations that need a precise duration, reversal, or cyclic behaviour. Never use raw `TweenService` directly — always go through `TweenUtil`.

---

## UpdateEvery
**Path:** `ReplicatedStorage.Vendor.UpdateEvery`

Standard way to declare per-frame or interval work. Centralised frame-loop batching — safer and more efficient than raw `RunService` connections. Returns a bin-compatible cleanup function. Two forms: `UpdateEvery(60).hertz('PostSimulation', callback)` for rate-limited per-frame work, `UpdateEvery(1).seconds('Heartbeat', callback)` for timed intervals. Always prefer this over a raw `RunService.Heartbeat:Connect`.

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

## Observable
**Path:** `ReplicatedStorage.Devkit.Observable`

A typed proxy that wraps a value and exposes a `Changed` signal. Assigning through the proxy fires `Changed`; calling it as a function silently updates the value without notifying listeners. Use when you need a value that other systems can reactively subscribe to without importing a manager. Pairs with `ObservableUtil.observableChanged` and `ObservableUtil.observeObservable`.

---

## Hook
**Path:** `ReplicatedStorage.Vendor.Hook`

A minimal callback-aggregator. Unlike signals, hooks run inline on the caller's thread — yielding inside a hook yields the caller. Suitable for request/response patterns where a signal would not work. `Hook.new()` returns an object with `call` (fire all registered callbacks), `hook` (register), and `unhook` (remove). Keep `call` private by destructuring — only expose `hook`/`unhook` to consumers.

---

## LemonSignal
**Path:** `ReplicatedStorage.Vendor.LemonSignal`

The signal implementation used by `Observable` and `StateMachine`. Class 3 certified (Scheduler, Speed, Connected, Snapshot, Synchronous, Order). Use `ObservableUtil` for instance and value subscriptions, or `Relay` for named communication. Use directly only when you need a standalone signal not tied to any instance or relay.

---

## IASW
**Path:** `ReplicatedStorage.Vendor.IASW`

Input Action System Wrapper. Maps `KeyCode` bindings to named input actions with support for directional inputs (up/left/down/right/forward/backward), modifiers, press/release thresholds, and magnitude clamping. Use for any rebindable or context-aware input rather than raw `UserInputService` connections.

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

## HighlightUtil
**Path:** `ReplicatedStorage.Vendor.HighlightUtil`
Manages `Highlight` instances on models. Use instead of creating and parenting raw `Highlight` objects — handles pooling and cleanup.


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

## RichText
**Path:** `ReplicatedStorage.Vendor.RichText`

Builds Roblox rich text markup strings (`<b>`, `<font>`, `<stroke>`, etc.) programmatically. Use instead of concatenating raw markup tags.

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

## View (Utils)
**Path:** `ReplicatedStorage.Utils.View`

ViewController pattern for UI components. Wraps a Roblox UI instance with `mount`/`dismount` lifecycle and a `bin` for connection cleanup. Use for any UI component that needs structured setup and teardown. `View.new(name, { instance, onMount, onDismount })`.

---

## FadeInFadeOut (Utils)
**Path:** `ReplicatedStorage.Utils.FadeInFadeOut`

Fades UI elements or parts in and out. Use instead of manual `TweenService` opacity animations on UI or transparency on parts.

---

## TargetDeviceUtil (Utils)
**Path:** `ReplicatedStorage.Utils.TargetDeviceUtil`

Detects the player's input device (PC, mobile, console). Use for conditional UI or input handling based on platform.
