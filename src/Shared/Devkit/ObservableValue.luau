--!strict
--[[
    ObservableValue (Shared)
    ========================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    An ObservableValue holds a single value and tells you when it changes.
    When a health bar opens, you want it to show the player's health
    right away. You only want it to flash when the player takes damage.

        const health = Devkit.ObservableValue.new(100)

        bin.display = health.Observe(function(current)
            healthLabel.Text = tostring(current)
        end)

        bin.damage = health.Observe(function(current, previous)
            if previous and current < previous then
                flashHealthBar()
            end
        end, true)

        health.Value = 80

    The label starts at 100. Passing true skips the first call for the
    damage listener alone. When health drops to 80, both listeners run.
]]

const NamedSignal = require(script.Parent.NamedSignal)
const ObservableUtil = require(script.Parent.ObservableUtil)

type Listener<T> = (current: T, previous: T?) -> ()
type Fields<T> = {
    Value: T,
    FireIfSameValue: boolean,
    read Changed: NamedSignal.Signal<Listener<T>>,
    read Observe: (callback: Listener<T>, skip: boolean?) -> NamedSignal.Connection<Listener<T>>,
    read Destroy: () -> (),
}

export type ObservableValue<T> = setmetatable<Fields<T>, {
    __call: (self: Fields<T>, value: T) -> (),
}>

const ObservableValue = {}

--[=[
    new
    ===

    Assign to `Value` to notify listeners, or call the observable to change
    it silently. Either way, the next change uses that value as its previous
    one. Equal values only fire `Changed` if you set `FireIfSameValue` to true.

    If you store a table, editing its contents won't fire `Changed`. Assign
    a new table if you need both versions in your callback.

    Put `health.Destroy` in the owner's cleanup bin. It disconnects listeners
    and leaves the last value readable. Further writes raise an error.
]=]
function ObservableValue.new<T>(value: T): ObservableValue<T>
    -- NamedSignal's type functions can't resolve Fire until T is concrete.
    const changed = NamedSignal.new() :: NamedSignal.GenericSignal<(T, T?)>
    local destroyed = false

    const function destroy()
        if destroyed then
            return
        end
        destroyed = true
        changed:Destroy()
    end

    const fields = {
        Value = value,
        Changed = changed,
        FireIfSameValue = false,
        Destroy = destroy,
    }

    --[=[
        @yields

        Observe
        =======

        Connect to `Changed` and call your listener with the current value
        and nil as the previous value. This first call runs before Observe
        returns. If it raises an error, the listener is disconnected.

        @param skip -- Pass true to listen only for future changes, like `Changed:Connect`.
        @return Connection -- Disconnect it when you're done listening.
    ]=]
    function fields.Observe(callback: Listener<T>, skip: boolean?)
        assert(not destroyed, "[ObservableValue] Cannot observe after Destroy()")
        assert(type(callback) == "function", "[ObservableValue] Observe expects a callback")
        assert(skip == nil or type(skip) == "boolean", "[ObservableValue] skip must be a boolean")
        return ObservableUtil.observableChanged(fields, callback, skip)
    end

    -- Keep the proxy empty. Luau skips __newindex for keys already on the table.
    return setmetatable({}, {
        __metatable = "ObservableValue",
        __index = fields,
        __newindex = function(_, key: string, nextValue: unknown)
            assert(not destroyed, "[ObservableValue] Cannot write after Destroy()")
            if key == "FireIfSameValue" then
                assert(type(nextValue) == "boolean", "[ObservableValue] FireIfSameValue must be a boolean")
                fields.FireIfSameValue = nextValue
                return
            end

            assert(key == "Value", `[ObservableValue] Cannot assign to {key}`)
            const previous = fields.Value
            const notify = fields.FireIfSameValue or previous ~= nextValue
            fields.Value = nextValue :: T
            if notify then
                changed:Fire(fields.Value, previous)
            end
        end,
        __call = function(_, nextValue: T)
            assert(not destroyed, "[ObservableValue] Cannot write after Destroy()")
            fields.Value = nextValue
        end,
        __tostring = function()
            return `Value: {tostring(fields.Value)}`
        end,
    }) :: ObservableValue<T>
end

return ObservableValue
