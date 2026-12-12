--!strict
--[[
    View (Client)
    =============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    A view opens and closes a piece of UI. A shop, for example, can
    listen for purchases while it's open and stop when the player leaves.

        const shop = Devkit.View.new(shopFrame, {
            onOpen = function(bin, category: string)
                showCategory(category)
                bin.buy = buyButton.Activated:Connect(buySelectedItem)
            end,
        })

        shop.bin.close = closeButton.Activated:Connect(function()
            shop.close()
        end)
        shop.open("Seeds")

    The close button works for the lifetime of the view. The buy button
    gets a fresh connection each time the shop opens. Use shop.destroy()
    when you're done with the shop itself.
]]

const CleanupUtil = require(script.Parent.CleanupUtil)
const NamedSignal = require(script.Parent.NamedSignal)
const ObservableValue = require(script.Parent.ObservableValue)

type Bin = CleanupUtil.RCleanupBin
type Root = GuiObject | LayerCollector
type Hook<A...> = (bin: Bin, A...) -> ()
export type ViewState = "Closed" | "Opening" | "Open" | "Closing"
type Listener = (current: ViewState, previous: ViewState?) -> ()

export type ViewParams<O... = (), C... = ()> = {
    read onOpen: Hook<O...>?,
    read onClose: Hook<C...>?,
}

export type IView<O... = (), C... = ()> = {
    read instance: Root,
    read bin: Bin,
    read state: {
        read Value: ViewState,
        read Changed: NamedSignal.Signal<Listener>,
        read Observe: (callback: Listener, skip: boolean?) -> NamedSignal.Connection<Listener>,
    },
    open: (O...) -> (),
    close: (C...) -> (),
    destroy: () -> (),
}

type Phase = {
    bin: Bin,
    worker: thread?,
}

const View = {}

--[=[
    @client
    @tag Cleanup
    @private

    release
    =======

    Stop a waiting hook before cleaning its tween. Otherwise the old
    animation can finish and hide a menu that's already open again.
]=]
const function release(phase: Phase)
    const worker = phase.worker
    if worker and coroutine.status(worker) == "suspended" then
        task.cancel(worker)
    elseif worker then
        -- A hook can close its own view. Give it a chance to return,
        -- then cancel it if it yielded and clean up anything it added.
        task.defer(function()
            const pending = phase.worker
            if pending and coroutine.status(pending) == "suspended" then
                task.cancel(pending)
                CleanupUtil.empty(phase.bin)
            end
        end)
    end
    CleanupUtil.empty(phase.bin)
end

--[=[
    @client
    @tag Cleanup

    new
    ===

    Start with a hidden GuiObject or disabled ScreenGui. The root is
    visible during both animations. A hook can wait for a tween to finish
    without making the caller wait. Put the tween in the hook's bin so
    changing direction stops it at its current position. For a CanvasGroup:

        const menu = Devkit.View.new(panel, {
            onOpen = function()
                panel.GroupTransparency = 0
            end,
            onClose = function(bin)
                const fade = Devkit.Tween.create(panel, { GroupTransparency = 1 })
                bin.fade = fade
                fade:Play()
                fade.Completed:Wait()
            end,
        })

    Use `menu.state.Observe(callback)` to follow Closed, Opening, Open
    and Closing. Opening an open menu or closing a closed one does nothing.
    If a hook fails, the view closes and releases that hook's resources.

    @param root -- The caller owns the root. Destroying it also ends the view.
    @return IView -- Keep its destroy function in the owning controller's bin.
]=]
function View.new<O..., C...>(root: Root, params: ViewParams<O..., C...>?): IView<O..., C...>
    const state = ObservableValue.new("Closed" :: ViewState)
    const lifetime: Bin = {}
    local active: Phase? = nil
    local destroyed = false

    const function setVisible(visible: boolean)
        if root:IsA("GuiObject") then
            root.Visible = visible
        else
            root.Enabled = visible
        end
    end

    setVisible(false)

    --[=[
        @client
        @private

        transition
        ==========

        A state listener can call open or close before this call returns.
        Each transition gets a separate bin, and only the current one can
        commit its result. Finish cleaning up before publishing Closed.
    ]=]
    const function transition<A...>(opening: boolean, hook: Hook<A...>?, ...: A...)
        const previous = active
        const phase: Phase = { bin = {} }
        active = phase
        state.Value = if opening then "Opening" else "Closing"
        if previous then
            release(previous)
        end
        if active ~= phase then
            return
        end

        const function run(...: A...)
            if opening then
                setVisible(true)
            end

            local ok, err = true, nil
            if hook and active == phase then
                ok, err = pcall(hook, phase.bin, ...)
            end
            phase.worker = nil

            if active ~= phase then
                -- The hook itself may have requested another transition.
                CleanupUtil.empty(phase.bin)
            elseif ok and opening then
                state.Value = "Open"
            else
                active = nil
                setVisible(false)
                CleanupUtil.empty(phase.bin)
                if not active and not destroyed then
                    state.Value = "Closed"
                end
            end
            if not ok then
                error(`[View] {root.Name} failed to {if opening then "open" else "close"}: {err}`, 0)
            end
        end

        const worker = coroutine.create(run)
        phase.worker = worker
        const ok, err = coroutine.resume(worker, ...)
        if not ok then
            error(err, 0)
        end
    end

    --[=[
        @client

        open
        ====

        Show the root and run onOpen. An opening interrupted by close
        won't publish Open. Calling open during Closing starts a new opening.
    ]=]
    const function open(...: O...)
        assert(not destroyed, `[View] {root.Name} has been destroyed`)
        if state.Value == "Opening" or state.Value == "Open" then
            return
        end
        transition(true, if params then params.onOpen else nil, ...)
    end

    --[=[
        @client

        close
        =====

        End the current opening. The root stays visible until onClose
        returns. Its bin lasts only for that closing animation.
    ]=]
    const function close(...: C...)
        if destroyed or state.Value == "Closing" or state.Value == "Closed" then
            return
        end
        transition(false, if params then params.onClose else nil, ...)
    end

    --[=[
        @client
        @tag Cleanup

        destroy
        =======

        Hide the root immediately, skipping the closing animation.
        Disconnect state listeners and clean up the view's lifetime bin.
        Calling destroy again is safe.
    ]=]
    const function destroy()
        if destroyed then
            return
        end
        destroyed = true
        const previous = active
        active = nil
        if previous then
            release(previous)
        end
        setVisible(false)
        state.Value = "Closed"
        state.Destroy()
        CleanupUtil.empty(lifetime)
    end

    table.insert(lifetime, root.Destroying:Connect(destroy))
    return {
        instance = root,
        bin = lifetime,
        state = state,
        open = open,
        close = close,
        destroy = destroy,
    }
end

return View
