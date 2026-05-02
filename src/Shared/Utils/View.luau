--!strict
--[[
	ViewController
	==================
	Author: Clueless_Dev (1761758398)
	Updated: 10/03/26

	Builds state-driven UI view controllers. Each view exposes mount/dismount
	for lifecycle management, cleanup for emptying the bin, destroy for full
	teardown, and mounted/dismounted signals for external listeners.

	A View is intentionally generic — it's a lifecycle container that happens
	to be used for UI. It owns no rendering logic of its own; that lives in
	the onMount/onDismount callbacks you provide.

	Usage:
	
	```lua
		local myView = View.new("HealthBar", {
			instance  = playerGui.HealthBar,
			onMount   = function(self, player) ... end,
			onDismount = function(self) ... end,
		})

		myView:mount(player)  -- runs onMount, fires mounted signal
		myView:dismount()     -- runs onDismount, fires dismounted signal, clears bin
		myView:destroy()      -- full teardown, destroys signals
	```
	
	Although the name implies UI, a View is generic enough to manage the
	lifecycle of anything with a clear open/close or show/hide cycle —
	ragdoll states, minigame sessions, cutscene controllers, etc. UI is
	just the primary use case and where it shines most naturally.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ConnectUtil = require(ReplicatedStorage.Vendor.ConnectUtil)
local NamedSignal = require(ReplicatedStorage.Vendor.NamedSignal)

-- =======================
-- Types
-- =======================

--[=[
	The public shape of a View instance returned by `View.new`.
	`onMount` and `onDismount` are consumed at construction time and
	are not exposed on the controller directly.
]=]
export type ViewController = {
	name:       string,
	instance:   Instance?,
	bin:        { any },

	-- Lifecycle
	mount:    (self: ViewController, ...any) -> (),
	dismount: (self: ViewController, ...any) -> (),
	cleanup:  (self: ViewController) -> (),
	destroy:  (self: ViewController) -> (),

	-- Signals — fire after the corresponding lifecycle step completes.
	mounted:    NamedSignal.GenericSignal<(view: ViewController) -> ()>,
	dismounted: NamedSignal.GenericSignal<(view: ViewController) -> ()>,

	kind: "View",
	[string]: any,
}

--[=[
	Construction params passed to `View.new`.
	@field instance    Instance?                        -- Optional root instance the view manages.
	@field onMount     (self: View, ...any) -> ()       -- Called when the view is mounted.
	@field onDismount  (self: View, ...any) -> ()?      -- Called when the view is dismounted. Optional.
]=]
type ViewParams = {
	instance:   Instance?,
	onMount:    (self: ViewController, ...any) -> (),
	onDismount: ((self: ViewController, ...any) -> ())?,
}

-- =======================
-- Module
-- =======================

--[=[
	View
	Global signals that fire whenever *any* view mounts or dismounts.
	Useful for debugging or coordinating cross-view transitions.
]=]
local View = {
	-- Fires after any view's onMount completes.
	viewMounted    = NamedSignal.new() :: NamedSignal.Signal<(view: ViewController) -> ()>,
	-- Fires after any view's onDismount completes.
	viewDismounted = NamedSignal.new() :: NamedSignal.Signal<(view: ViewController) -> ()>,
	kind           = "View",
}


--[=[
	Creates a new View controller.

	@param name   string     -- A human-readable label, used for debugging.
	@param params ViewParams -- Lifecycle callbacks and optional root instance.
	@return View
]=]
function View.new(name: string, params: ViewParams): ViewController
	local mounted    = NamedSignal.new() :: NamedSignal.Signal<(view: ViewController) -> ()>
	local dismounted = NamedSignal.new() :: NamedSignal.Signal<(view: ViewController) -> ()>

	--[=[
		Clears the bin then runs `onMount`. Fires `mounted` and the global
		`View.viewMounted` signal when complete.
	]=]
	local function mount(self: ViewController, ...: any)
		self:cleanup()
		params.onMount(self, ...)
		self.mounted:Fire(self)
		View.viewMounted:Fire(self)
	end

	--[=[
		Runs `onDismount` (if provided), fires `dismounted` and the global
		`View.viewDismounted` signal, then clears the bin.
	]=]
	local function dismount(self: ViewController, ...: any)
		if params.onDismount then
			params.onDismount(self, ...)
		end
		self.dismounted:Fire(self)
		View.viewDismounted:Fire(self)
		self:cleanup()
	end

	--[=[
		Empties the bin, disconnecting all tracked connections.
		Called automatically at the start of mount and end of dismount.
	]=]
	local function cleanup(self: ViewController)
		ConnectUtil.empty(self.bin)
	end

	--[=[
		Full teardown. Empties the bin and destroys both signals.
		The view should not be used after this is called.
	]=]
	local function destroy(self: ViewController)
		ConnectUtil.empty(self.bin)
		self.mounted:Destroy()
		self.dismounted:Destroy()
	end

	local controller: ViewController = {
		name       = name,
		instance   = params.instance,
		bin        = {},
		mounted    = mounted,
		dismounted = dismounted,
		mount      = mount,
		dismount   = dismount,
		cleanup    = cleanup,
		destroy    = destroy,
		kind       = "View",
	}

	return controller
end

return View