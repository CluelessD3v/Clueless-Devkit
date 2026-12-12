--!strict
--[[
    ObservableValue (Shared)
    ========================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    An ObservableValue holds a single value and tells you when it changes.
    Say you want to flash a health bar whenever the player takes damage:

        const health = Devkit.ObservableValue.new(100)

        health.Changed:Connect(function(current, previous)
            if previous and current < previous then
                flashHealthBar()
            end
        end)

        health.Value = 80  -- The player took 20 damage.
        health(50)         -- Load a saved value without flashing the bar.
        health.Value = 40  -- Changed receives 40 and 50.

    Changed only tells you about future writes. If you also want the
    current value when you connect, use ObservableUtil.observableChanged.
]]

const NamedSignal = require(script.Parent.NamedSignal)

type Fields<T> = {
    Value: T,
    FireIfSameValue: boolean,
    read Changed: NamedSignal.Signal<(current: T, previous: T?) -> ()>,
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

    The old `skip` argument is still accepted. The initial fire happened
    before you could connect a listener, so there was nothing to skip.
]=]
function ObservableValue.new<T>(value: T, _skip: boolean?): ObservableValue<T>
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
