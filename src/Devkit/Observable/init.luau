--!strict
--[[
    Observable (Shared)
    ===================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Use Observable.new for a value you own. Lifecycle follows Roblox
    objects as they come and go. Reactive watches changes to an existing
    value. Both keep their subscriptions in the first bin you pass in.

    See docs/reactivity.md for a spectator panel that switches fighters.
]]

const Value = require(script.Value)
const Reactive = require(script.Reactive)
const Lifecycle = require(script.Lifecycle)
const Util = require(script.Util)

export type ObservableValue<T> = Value.ObservableValue<T>
export type IReadable<T, Handle = Value.IDisconnectable> = Value.IReadable<T, Handle>
export type ISource<T> = Reactive.ISource<T>

return table.freeze({
    new = Value.new,
    Lifecycle = Lifecycle,
    Reactive = Reactive,
    Util = Util,
})
