--!strict
--[[
    Reactive (Shared)
    =================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Pass the owner's cleanup bin first. Use a Changed helper to update
    the same UI in place. Choose observeScoped, observeAttribute,
    observeValue or observeSource when each change replaces resources.
    Each setup gets a fresh bin and can yield. Replacement cancels suspended
    setup. Register independent tasks and connections in the supplied bin.
]]

const CleanupUtil = require(script.Parent.Parent.CleanupUtil)
const Changed = require(script.Parent.Listeners)
const Value = require(script.Parent.Value)
const Scope = require(script.Parent.Scope)
type Bin = CleanupUtil.RCleanupBin
export type ISource<T> = Changed.ISource<T>

const Reactive = {}

--[=[
    @tag Cleanup

    propertyChanged
    ===============

    Deliver the current property unless skip is true.
    Each initial callback receives the current value in both slots.
]=]
function Reactive.propertyChanged<T>(
    owner: Bin,
    instance: Instance, property: string,
    callback: (current: T, previous: T) -> (),
    skip: boolean?
)
    Scope.bind(owner, function(track, active)
        Changed.propertyChanged(instance, property, function(current: T, previous: T)
            if active() then
                callback(current, previous)
            end
        end, skip, track)
    end)
end

--[=[
    @tag Cleanup

    attributeChanged
    ================

    Deliver the current attribute, including nil unless skip is true.
    Each initial callback receives the current value in both slots.
]=]
function Reactive.attributeChanged(
    owner: Bin,
    instance: Instance, attribute: string,
    callback: (current: any, previous: any) -> (),
    skip: boolean?
)
    Scope.bind(owner, function(track, active)
        Changed.attributeChanged(instance, attribute, function(current: any, previous: any)
            if active() then
                callback(current, previous)
            end
        end, skip, track)
    end)
end

--[=[
    @tag Cleanup

    anyAttributeChanged
    ===================

    Deliver each existing attribute unless skip is true.
    Each initial callback receives the current value in both slots.
]=]
function Reactive.anyAttributeChanged(
    owner: Bin,
    instance: Instance,
    callback: (attribute: string, current: any, previous: any) -> (),
    skip: boolean?
)
    Scope.bind(owner, function(track, active)
        Changed.anyAttributeChanged(instance, function(attribute, current: any, previous: any)
            if active() then
                callback(attribute, current, previous)
            end
        end, skip, track)
    end)
end

--[=[
    @tag Cleanup

    valueChanged
    ============

    Deliver the current ValueBase value unless skip is true.
    Each initial callback receives the current value in both slots.
]=]
function Reactive.valueChanged<T>(
    owner: Bin,
    objectValue: ValueBase,
    callback: (current: T, previous: T) -> (),
    skip: boolean?
)
    Scope.bind(owner, function(track, active)
        Changed.valueChanged(objectValue, function(current: T, previous: T)
            if active() then
                callback(current, previous)
            end
        end, skip, track)
    end)
end

--[=[
    @tag Cleanup

    sourceChanged
    =============

    Deliver the result of source.get() unless skip is true.
    Each initial callback receives the current value in both slots.
]=]
function Reactive.sourceChanged<T>(
    owner: Bin,
    source: ISource<T>,
    callback: (current: T, previous: T) -> (),
    skip: boolean?
)
    Scope.bind(owner, function(track, active)
        Changed.sourceChanged(source, function(current: T, previous: T)
            if active() then
                callback(current, previous)
            end
        end, skip, track)
    end)
end

--[=[
    @tag Cleanup

    observeAttribute
    ================

    Start with the current attribute, including nil. The first previous value
    equals the current value. Each delivery ends the previous bin.
]=]
function Reactive.observeAttribute(
    owner: Bin,
    instance: Instance, attribute: string,
    callback: (bin: Bin, current: any, previous: any) -> ()
)
    Scope.bind(owner, function(track, active)
        const mount = Scope.items(track, active)
        Changed.attributeChanged(instance, attribute, function(current: any, previous: any)
            mount(1, true, function(bin)
                callback(bin, current, previous)
            end)
        end, false, track)
    end)
end

--[=[
    @tag Cleanup

    observeValue
    ============

    Start with the current ValueBase value. The first previous value
    equals the current value. Each delivery ends the previous bin.
]=]
function Reactive.observeValue<T>(
    owner: Bin,
    objectValue: ValueBase,
    callback: (bin: Bin, current: T, previous: T) -> ()
)
    Scope.bind(owner, function(track, active)
        const mount = Scope.items(track, active)
        Changed.valueChanged(objectValue, function(current: T, previous: T)
            mount(1, true, function(bin)
                callback(bin, current, previous)
            end)
        end, false, track)
    end)
end

--[=[
    @tag Cleanup

    observeSource
    =============

    Start with the result of source.get(). The first previous value
    equals the current value. Each delivery ends the previous bin.
]=]
function Reactive.observeSource<T>(
    owner: Bin,
    source: ISource<T>,
    callback: (bin: Bin, current: T, previous: T) -> ()
)
    Scope.bind(owner, function(track, active)
        const mount = Scope.items(track, active)
        Changed.sourceChanged(source, function(current: T, previous: T)
            mount(1, true, function(bin)
                callback(bin, current, previous)
            end)
        end, false, track)
    end)
end

--[=[
    @tag Cleanup

    observeScoped
    =============

    Start with the current readable value. The first previous value
    is nil. Each delivery ends the previous bin.
]=]
function Reactive.observeScoped<T>(
    owner: Bin,
    value: Value.IReadable<T>,
    callback: (bin: Bin, current: T, previous: T?) -> ()
)
    Scope.bind(owner, function(track, active)
        const mount = Scope.items(track, active)
        track(value.Observe(function(current: T, previous: T?)
            mount(1, true, function(bin)
                callback(bin, current, previous)
            end)
        end))
    end)
end

return table.freeze(Reactive)
