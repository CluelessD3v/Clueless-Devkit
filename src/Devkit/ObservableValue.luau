--!strict
--[[
    ObservableValue (Shared)
    ========================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Compatibility import for existing games. Use Devkit.Observable.new.
    Calls now notify by default. Pass false for a silent write.
]]

const Value = require(script.Parent.Observable.Value)
export type ObservableValue<T> = Value.ObservableValue<T>
return Value
