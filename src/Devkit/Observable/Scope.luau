--!strict
--[[
    Scope (Shared)
    ==============
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Each object or delivered value owns a plain table. Keep setup and
    teardown bookkeeping separate so callbacks can use any field name.
]]

const CleanupUtil = require(script.Parent.Parent.CleanupUtil)
type Resources = CleanupUtil.Scope
export type Cleanup = () -> ()
type Entry = {
    scope: Resources,
    worker: thread?,
    pending: Resources?,
    destructor: Cleanup?,
}
type Entries = { [any]: Entry }

const Scope = {}
const workers: { [thread]: Entry } = {}

-- While scope.hp = attributeChanged(...) is still evaluating, the
-- connection exists only on the stack. Keep it reachable for cancellation
-- if the initial callback yields inside a lifecycle or scoped observer.
function Scope.initial(handle: any, callback: any, ...: any)
    const entry = workers[coroutine.running()]
    if entry then
        const pending = entry.pending or {}
        entry.pending = pending
        table.insert(pending, handle)
    end
    const ok, err = pcall(callback, ...)
    if entry and entry.pending then
        table.remove(entry.pending)
    end
    if not ok then
        CleanupUtil.empty({ handle })
        error(err, 0)
    end
end

function Scope.bind(setup: (track: (any) -> (), active: () -> boolean) -> ()): Cleanup
    const handles: Resources = {}
    local alive = true
    const function stop()
        if alive then
            alive = false
            -- Connections are registered after the item cleanup. Disconnect
            -- them first, as a cleanup may yield or raise.
            local failure: string? = nil
            for i = #handles, 1, -1 do
                const ok, err = pcall(CleanupUtil.cleanKeys, handles, i)
                if not ok then
                    failure = tostring(err)
                end
            end
            table.clear(handles)
            if failure then
                error(failure, 0)
            end
        end
    end
    const function track(handle: any)
        if alive then
            table.insert(handles, handle)
        else
            CleanupUtil.empty({ handle })
        end
    end

    Scope.initial(stop, setup, track, function()
        return alive
    end)
    return stop
end

const function retire(entry: Entry)
    const worker = entry.worker
    if worker and coroutine.status(worker) == "suspended" then
        workers[worker] = nil
        entry.worker = nil
        task.cancel(worker)
        if entry.pending then
            for _, handle in entry.pending do
                table.insert(entry.scope, handle)
            end
            entry.pending = nil
        end
    elseif worker then
        -- Setup can resume after a wait, replace itself and yield again.
        -- It's still on the stack now. Let it return its destructor, or
        -- cancel it once it suspends and collect any late assignments.
        task.defer(function()
            if entry.worker == worker and coroutine.status(worker) == "suspended" then
                retire(entry)
            end
        end)
    end

    -- Clear ownership before running user code. A cleanup can re-enter
    -- this observer. The returned function always runs after the scope.
    const destructor = entry.destructor
    entry.destructor = nil
    const ok, err = pcall(CleanupUtil.empty, entry.scope)
    if destructor then
        destructor()
    end
    if not ok then
        error(err, 0)
    end
end

-- Reserve the slot before cleaning the previous item. Cleanup can yield,
-- end the subscription, or even publish a newer item synchronously.
function Scope.items(track: (any) -> (), active: () -> boolean)
    const entries: Entries = {}
    const function remove(key: any)
        const entry = entries[key]
        if entry then
            entries[key] = nil
            retire(entry)
        end
    end

    track(function()
        local failure: string? = nil
        for key in entries do
            const ok, err = pcall(remove, key)
            if not ok then
                failure = tostring(err)
            end
        end
        if failure then
            error(failure, 0)
        end
    end)

    const function mount(key: any, replace: boolean, setup: (Resources) -> ...Cleanup?)
        const old = entries[key]
        if not active() or (old and not replace) then
            return
        end
        const entry: Entry = { scope = {} }
        entries[key] = entry
        if old then
            retire(old)
        end
        if entries[key] ~= entry or not active() then
            return
        end

        -- Only the scoped callback runs on this thread. Cancelling a
        -- suspended callback must never cancel the publisher or caller.
        const worker = coroutine.create(function()
            const running = coroutine.running()
            workers[running] = entry
            const ok, result = pcall(setup, entry.scope)
            workers[running] = nil
            entry.worker = nil
            entry.pending = nil

            if not ok or (result ~= nil and type(result) ~= "function") then
                if entries[key] == entry then
                    entries[key] = nil
                end
                retire(entry)
                error(if ok then "[Observable] Expected a cleanup function or nil" else result, 0)
            end
            entry.destructor = result
            if entries[key] ~= entry then
                -- The callback replaced itself before returning.
                retire(entry)
            end
        end)
        entry.worker = worker
        const ok, err = coroutine.resume(worker)
        if not ok then
            error(err, 0)
        end
        if entries[key] ~= entry and entry.worker then
            retire(entry)
        end
    end

    return mount, remove
end

return Scope
