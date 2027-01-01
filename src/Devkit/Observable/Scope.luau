--!strict
--[[
    Scope (Shared)
    ==============
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    A subscription belongs to the caller's bin. Each item it delivers owns
    a separate bin so a replacement never inherits unfinished setup.
]]

const CleanupUtil = require(script.Parent.Parent.CleanupUtil)
type Bin = CleanupUtil.RCleanupBin
type Entry = { bin: Bin, worker: thread? }
type Entries = { [any]: Entry }

const Scope = {}

-- An observer can close its own panel during initial delivery, before
-- Connect has handed us anything to put in the panel's bin.
function Scope.bind(owner: Bin, setup: (track: (any) -> (), active: () -> boolean) -> ())
    const handles: Bin = {}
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

    owner[stop] = stop
    const ok, err = pcall(setup, track, function()
        return alive
    end)
    if not ok then
        owner[stop] = nil
        stop()
        error(err, 0)
    end
end

const function retire(entry: Entry)
    const worker = entry.worker
    if worker and coroutine.status(worker) == "suspended" then
        task.cancel(worker)
    end
    CleanupUtil.empty(entry.bin)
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

    const function mount(key: any, replace: boolean, setup: (Bin) -> ())
        const old = entries[key]
        if not active() or (old and not replace) then
            return
        end
        const entry: Entry = { bin = {}, worker = nil }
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
            const ok, err = pcall(setup, entry.bin)
            entry.worker = nil
            if not ok and entries[key] == entry then
                entries[key] = nil
            end
            if entries[key] ~= entry then
                CleanupUtil.empty(entry.bin)
            end
            if not ok then
                error(err, 0)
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
