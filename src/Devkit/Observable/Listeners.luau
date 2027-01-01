--!strict
--[[
    Changed (Shared)
    ================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Connection-based listeners shared by Value, Reactive and legacy imports.
]]

const CleanupUtil = require(script.Parent.Parent.CleanupUtil)

export type ISource<T> = {
    get: () -> T,
    changed: (handler: (current: T, previous: T) -> ()) -> any,
}
export type IObservable<T> = {
    Value: T,
    read Changed: { read Connect: (any, (T, T?) -> ()) -> any },
}

type Track = ((any) -> ())?
const Changed = {}

-- Initial delivery runs before the caller receives its connection.
-- On failure we are the only ones who can disconnect it.
const function initial(track: Track, handle: any, callback: any, ...: any)
    if track then
        callback(...)
        return
    end
    const ok, err = pcall(callback, ...)
    if not ok then
        CleanupUtil.empty({ handle })
        error(err, 0)
    end
end

--[=[
    propertyChanged
    ===============

    Subscribe to one property and track its previous value. Unless skip is true,
    registration invokes the callback inline with the current value in both slots.

    @param property -- Must name a readable property of the supplied instance.
    @return RBXScriptConnection -- Caller owns disconnection.
]=]
function Changed.propertyChanged<T>(instance: Instance, property: string, callback: (new: T, old: T) -> (), skip: boolean?, track: Track)
    const instanceProperties = instance :: any
    local old = instanceProperties[property] :: T
    const connection = instance:GetPropertyChangedSignal(property):Connect(function()
        const new = instanceProperties[property] :: T
        const previous = old
        old = new
        callback(new, previous)
    end)
    if track then
        track(connection)
    end
    if not skip then
        initial(track, connection, callback, old, old)
    end
    return connection
end

--[=[
    @tag Attribute

    attributeChanged
    ================

    Subscribe to one attribute and track its previous value. Unless skip is true,
    registration invokes the callback inline with the current value in both slots.
    A missing or removed attribute is delivered as nil.

    @return RBXScriptConnection -- Caller owns disconnection.
]=]
function Changed.attributeChanged(
    instance: Instance,
    attribute: string,
    callback: (new: any, old: any) -> (),
    skip: boolean?,
    track: Track
)
    local old = instance:GetAttribute(attribute)
    const connection = instance:GetAttributeChangedSignal(attribute):Connect(function()
        const new = instance:GetAttribute(attribute)
        const previous = old
        old = new
        callback(new, previous)
    end)
    if track then
        track(connection)
    end
    if not skip then
        initial(track, connection, callback, old, old)
    end
    return connection
end

--[=[
    @tag Attribute

    anyAttributeChanged
    ===================

    Track all attributes, delivering the attribute name with its new and previous
    values. Unless skip is true, existing attributes are delivered inline during
    registration with the same value in both slots. Removed attributes deliver nil.

    @return RBXScriptConnection -- Caller owns disconnection.
]=]
function Changed.anyAttributeChanged(
    instance: Instance,
    callback: (attribute: string, new: any, old: any) -> (),
    skip: boolean?,
    track: Track
)
    const old = {}
    for attribute, value in instance:GetAttributes() do
        old[attribute] = value
    end

    const connection = instance.AttributeChanged:Connect(function(attribute)
        const new = instance:GetAttribute(attribute)
        const previous = old[attribute]
        old[attribute] = new
        callback(attribute, new, previous)
    end)

    if track then
        track(connection)
    end
    if not skip then
        for attribute, value in instance:GetAttributes() do
            initial(track, connection, callback, attribute, value, old[attribute])
        end
    end

    return connection
end

--[=[
    @tag ValueObject

    valueChanged
    ============

    Subscribe to a ValueObject and track its previous Value. Unless skip is true,
    registration invokes the callback inline with the current value in both slots.

    @return RBXScriptConnection -- Caller owns disconnection.
]=]
function Changed.valueChanged<T>(instance: ValueBase, callback: (new: T, old: T) -> (), skip: boolean?, track: Track)
    local old = (instance :: any).Value :: T
    const connection = instance.Changed:Connect(function(new: any)
        const previous = old
        old = new
        callback(new, previous)
    end)

    if track then
        track(connection)
    end
    if not skip then
        initial(track, connection, callback, old, old)
    end
    return connection
end

--[=[
    sourceChanged
    =============

    Subscribe through source.changed, then read source.get for the initial
    delivery unless skip is true. That initial callback receives the current
    value in both slots; subsequent values are supplied by the source.

    @return any -- Cleanup handle supplied by source.changed; caller owns it.

    @error "MissingCleanup" -- source.changed must return a non-nil cleanup handle.
]=]
function Changed.sourceChanged<T>(source: ISource<T>, callback: (new: T, old: T) -> (), skip: boolean?, track: Track)
    const cleanup = source.changed(callback)
    assert(cleanup ~= nil, '[ObservableUtil] source.changed must return a bin-compatible cleanup')

    if track then
        track(cleanup)
    end
    if not skip then
        initial(track, cleanup, function()
            const current = source.get()
            callback(current, current)
        end)
    end

    return cleanup
end

--[=[
    observableChanged
    =================

    Subscribe to Changed on an object exposing Value. Unless skip is true,
    registration delivers Value inline with nil as the previous value.
    Later new and previous values are forwarded from the observable's signal.
    If the first call fails, the listener disconnects before the error propagates.

    @return any -- Connection returned by Changed:Connect; caller owns it.
]=]
function Changed.observableChanged<T>(
    observable: IObservable<T>,
    callback:   (new: T, old: T?) -> (),
    skip:       boolean?
)
    const connection = observable.Changed:Connect(callback)
    if not skip then
        initial(nil, connection, callback, observable.Value, nil)
    end
    return connection
end

return Changed
