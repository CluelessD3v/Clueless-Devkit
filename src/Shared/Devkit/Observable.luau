-- ============================================================
-- Observable
-- A lightweight proxy that wraps a value and exposes a typed
-- NamedSignal `Changed` fired whenever the stored value is
-- updated.  Assigning through the proxy fires the signal;
-- calling the observable as a function silently updates the
-- value without notifying listeners.
-- ============================================================

const NamedSignal = require(script.Parent.NamedSignal)

-- ------------------------------------------------------------ Types

-- Internal store; never exposed directly to callers.
type Store<T> = {
	Value:           T,
	Changed:         NamedSignal.Signal<(current: T, previous: T?) -> ()>,
	FireIfSameValue: boolean,
	Destroy:         () -> (),
}

export type Observable<T> = Store<T>

-- ------------------------------------------------------------ Module

local Observable = {}

-- ------------------------------------------------------------ Proxy metamethods

local meta = {}

--[[
	Intercepts field writes on the proxy.
	• Writing `obs.Value = x` fires Changed(new, old) before returning.
	• Any other field is written directly to the internal store (e.g. FireIfSameValue).
]]
function meta.__newindex(t, k, v)
	local self = rawget(t, "_self") :: Store<any>

	if k ~= "Value" then
		self[k] = v
		return
	end

	local old = self.Value
	if old == v and not self.FireIfSameValue then
		return
	end

	self.Value = v
	self.Changed:Fire(v, old)
end

-- Routes field reads back to the internal store.
function meta.__index(t, k)
	local self = rawget(t, "_self") :: Store<any>
	return self[k]
end

function meta.__tostring(t)
	local self = rawget(t, "_self") :: Store<any>
	return `Value: {tostring(self.Value)}`
end

--[[
	Calling the observable as a function silently sets the stored
	value without firing Changed.  Useful for initialising state
	from an authoritative source without triggering reactive work.
]]
function meta.__call(t, v)
	local self = rawget(t, "_self") :: Store<any>
	self.Value = v
end

-- ------------------------------------------------------------ Constructor

--[[
	Creates a new Observable wrapping `value`.

	Parameters:
	  value  — the initial stored value.
	  skip   — when true, Changed is NOT fired with the initial
	           value on construction (default: fire immediately).

	Usage:
	    local health = Observable.new(100)

	    health.Changed:Connect(function(new, old)
	        print(`health changed: {old} → {new}`)
	    end)

	    health.Value = 80    -- fires Changed(80, 100)
	    health(50)           -- silent update; Changed is NOT fired

	    health.Destroy()     -- disconnects all listeners and frees the signal
]]
function Observable.new<T>(value: T, skip: boolean?): Observable<T>
	const changed: NamedSignal.Signal<(current: T, previous: T?) -> ()> = NamedSignal.new()

	local self = {
		Value           = value,
		Changed         = changed,
		FireIfSameValue = false,
	}

	function self.Destroy()
		changed:Destroy()
	end

	if not skip then
		changed:Fire(value, nil)
	end

	return setmetatable({ _self = self }, meta) :: any
end

return Observable
