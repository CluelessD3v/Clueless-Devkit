--!strict
--[[
	Hook
	==================

	Author: Clueless_Dev (1761758398)
	Updated: 21/03/26

	A minimal callback-aggregator utility. Unlike signals, hooks run inline on
	the caller's thread — yielding inside a hook yields the caller, which makes
	them suitable for request/response patterns where signals would not work.

	`Hook.new()` returns a single object with all three methods. Privacy is the
	caller's responsibility — destructure to keep `call` internal:

	Usage:
	```lua
	local Hook = require(ReplicatedStorage.Vendor.Hook)

	-- SystemA owns the hook point
	local SystemA = {}
	local onFoo = Hook.new()
	local fireOnFoo = onFoo.call  -- keep private, never expose this reference
	SystemA.OnFoo = onFoo         -- consumers get the full object, or expose only
	                              -- hook/unhook by passing those references instead

	function SystemA.foo()
		-- code
		fireOnFoo("some", "args")
		-- code
	end

	-- Boot script wires consumers up
	SystemA.OnFoo.hook(SystemB.onFoo)
	SystemA.OnFoo.hook(SystemC.onFoo)
	```
]]

--- A hook point. `T...` is the callback signature.
export type Hook<T...> = {
	--- Dispatches all registered callbacks synchronously on the caller's thread.
	call:   (T...) -> (),
	--- Subscribes a callback to this hook point.
	hook:   (fn: (T...) -> ()) -> (),
	--- Removes a previously registered callback.
	unhook: (fn: (T...) -> ()) -> (),
}

--[=[
	Hook.new
	===========================
	Creates and returns a new hook point as a single object.

	All three methods live on the same table. Privacy is achieved by the caller
	choosing what to expose — typically `call` is kept private and only
	`hook`/`unhook` (or the full object) are passed to consumers:
	```lua
	local h = Hook.new()
	local fire = h.call  -- private
	SystemA.OnFoo = h    -- or pass only h.hook / h.unhook
	```

	@return `Hook<T...>`
]=]
local function new<T...>(): Hook<T...>
	local callbacks: {(T...) -> ()} = {}

	return {

		--[=[
			hook.call
			===========================
			Dispatches all registered callbacks synchronously on the caller's thread.
			Iterates in reverse-insertion order so a callback may safely unhook
			itself during dispatch without skipping or double-firing other entries.

			@... - `T...` -- Arguments forwarded to every callback.
		]=]
		call = function(...: T...)
			for i = #callbacks, 1, -1 do
				callbacks[i](...)
			end
		end,

		--[=[
			hook.hook
			===========================
			Subscribes a callback to this hook point. The callback will be
			invoked synchronously on the caller's thread every time `call` is fired.

			@fn - `(T...) -> ()` -- The callback to register.
		]=]
		hook = function(fn: (T...) -> ())
			table.insert(callbacks, fn)
		end,

		--[=[
			hook.unhook
			===========================
			Removes a previously registered callback via pop-swap (O(1) removal).
			Only the first match is removed. Order of remaining callbacks may change.

			@fn - `(T...) -> ()` -- The exact callback reference to unregister.
		]=]
		unhook = function(fn: (T...) -> ())
			for i = #callbacks, 1, -1 do
				if callbacks[i] == fn then
					callbacks[i] = callbacks[#callbacks]
					callbacks[#callbacks] = nil
					break
				end
			end
		end,
	}
end

return {
	new = new
}
