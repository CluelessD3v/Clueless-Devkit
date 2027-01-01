--!strict
--[[
    Observable (Shared)
    ===================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Use Observable.new for a value you own. Lifecycle follows Roblox
    objects as they come and go. Reactive watches changes to an existing
    value. Store the returned subscription in a scope to stop it later.
    Scoped callbacks can return a function to run when the scope ends.

    See docs/reactivity.md for a spectator panel that switches fighters.
]]

const CleanupUtil = require(script.Parent.CleanupUtil)
const Value = require(script.Value)
const Reactive = require(script.Reactive)
const Lifecycle = require(script.Lifecycle)
const Util = require(script.Util)

export type Scope = CleanupUtil.Scope
export type ObservableValue<T> = Value.ObservableValue<T>
export type IReadable<T, Handle = Value.IDisconnectable> = Value.IReadable<T, Handle>
export type ISource<T> = Reactive.ISource<T>

return table.freeze({
    new = Value.new,
    Lifecycle = Lifecycle,
    Reactive = Reactive,
    Util = Util,
})
