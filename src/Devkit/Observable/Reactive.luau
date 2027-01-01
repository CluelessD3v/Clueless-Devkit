--!strict
--[[
    Reactive (Shared)
    =================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Use a Changed helper for a label that updates in place. Each returns
    its connection or source handle. Pass true last to skip the first call.

    The observe helpers give each delivery a fresh scope and return a
    stop function. Replacement cancels suspended setup, cleans the scope
    and runs the optional cleanup function returned by your callback.
]]

const CleanupUtil = require(script.Parent.Parent.CleanupUtil)
const Changed = require(script.Parent.Listeners)
const Value = require(script.Parent.Value)
const Scope = require(script.Parent.Scope)
export type ISource<T> = Changed.ISource<T>

const Reactive = {
    propertyChanged = Changed.propertyChanged,
    attributeChanged = Changed.attributeChanged,
    anyAttributeChanged = Changed.anyAttributeChanged,
    valueChanged = Changed.valueChanged,
    sourceChanged = Changed.sourceChanged,
}

--[=[
    @tag Cleanup

    observeAttribute
    ================

    Start with the current attribute, including nil. The first previous value
    equals the current value. Each delivery ends the previous scope.
]=]
function Reactive.observeAttribute(
    instance: Instance, attribute: string,
    callback: (scope: CleanupUtil.Scope, current: any, previous: any) -> ...Scope.Cleanup?
)
    return Scope.bind(function(track, active)
        const mount = Scope.items(track, active)
        track(Changed.attributeChanged(instance, attribute, function(current: any, previous: any)
            mount(1, true, function(scope)
                return callback(scope, current, previous)
            end)
        end))
    end)
end

--[=[
    @tag Cleanup

    observeValue
    ============

    Start with the current ValueBase value. The first previous value
    equals the current value. Each delivery ends the previous scope.
]=]
function Reactive.observeValue<T>(
    objectValue: ValueBase,
    callback: (scope: CleanupUtil.Scope, current: T, previous: T) -> ...Scope.Cleanup?
)
    return Scope.bind(function(track, active)
        const mount = Scope.items(track, active)
        track(Changed.valueChanged(objectValue, function(current: T, previous: T)
            mount(1, true, function(scope)
                return callback(scope, current, previous)
            end)
        end))
    end)
end

--[=[
    @tag Cleanup

    observeSource
    =============

    Start with the result of source.get(). The first previous value
    equals the current value. Each delivery ends the previous scope.
]=]
function Reactive.observeSource<T>(
    source: ISource<T>,
    callback: (scope: CleanupUtil.Scope, current: T, previous: T) -> ...Scope.Cleanup?
)
    return Scope.bind(function(track, active)
        const mount = Scope.items(track, active)
        track(Changed.sourceChanged(source, function(current: T, previous: T)
            mount(1, true, function(scope)
                return callback(scope, current, previous)
            end)
        end))
    end)
end

--[=[
    @tag Cleanup

    observeScoped
    =============

    Start with the current readable value. The first previous value
    is nil. Each delivery ends the previous scope.
]=]
function Reactive.observeScoped<T>(
    value: Value.IReadable<T>,
    callback: (scope: CleanupUtil.Scope, current: T, previous: T?) -> ...Scope.Cleanup?
)
    return Scope.bind(function(track, active)
        const mount = Scope.items(track, active)
        track(value.Observe(function(current: T, previous: T?)
            mount(1, true, function(scope)
                return callback(scope, current, previous)
            end)
        end))
    end)
end

return table.freeze(Reactive)
