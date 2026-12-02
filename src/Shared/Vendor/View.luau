--[[
    View (Shared)
    =============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/02

    Builds lifecycle controllers for UI and other mount/dismount surfaces.

    Controllers expose dot-call lifecycle methods. Concrete views can extend
    the returned controller by assigning named methods directly on their module.
]]

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const CleanupUtil = require(ReplicatedStorage.Devkit.CleanupUtil)
const NamedSignal = require(ReplicatedStorage.Devkit.NamedSignal)

type Signal<T...> = NamedSignal.GenericSignal<T...>

export type BaseViewController = {
    name: string,
    instance: Instance?,
    bin: { any },
    isMounted: boolean,
    isMounting: boolean,

    mount: (...any) -> (),
    dismount: (...any) -> (),
    cleanup: () -> (),
    destroy: () -> (),

    mounting: Signal<BaseViewController>,
    mounted: Signal<BaseViewController>,
    dismounted: Signal<BaseViewController>,

    kind: "View",
}

export type ViewController<TCustom = {}> = BaseViewController & TCustom
export type ViewHookFn<T...> = (view: BaseViewController, T...) -> ()
export type ViewParams<T...> = {
    instance: Instance?,
    onMount: ViewHookFn<T...>,
    onDismount: ViewHookFn<T...>?,
}

const View = {}

View.viewMounting = NamedSignal.new() :: Signal<BaseViewController>
View.viewMounted = NamedSignal.new() :: Signal<BaseViewController>
View.viewDismounted = NamedSignal.new() :: Signal<BaseViewController>
View.kind = "View"

--[=[
    new(name, params)
    =================

    Creates a lifecycle controller with dot-call methods:
    `view.mount()`, `view.dismount()`, `view.cleanup()`, and `view.destroy()`.

    View-specific commands should be assigned as named functions on the returned
    controller and typed by intersecting `BaseViewController` with the concrete
    method surface. That keeps autocomplete explicit without a construction-time
    `methods` table.

    @param name string -- Debug name for the controller.
    @param params ViewParams -- Lifecycle hooks and optional root instance.
    @return BaseViewController -- Base controller ready for direct extension.
]=]
function View.new<T...>(name: string, params: ViewParams<T...>): BaseViewController
    const mounting = NamedSignal.new() :: Signal<BaseViewController>
    const mounted = NamedSignal.new() :: Signal<BaseViewController>
    const dismounted = NamedSignal.new() :: Signal<BaseViewController>

    const controller = {
        name = name,
        instance = params.instance,
        bin = {},
        isMounted = false,
        isMounting = false,
        mount = nil :: any,
        dismount = nil :: any,
        cleanup = nil :: any,
        destroy = nil :: any,
        mounting = mounting,
        mounted = mounted,
        dismounted = dismounted,
        kind = "View" :: "View",
    } :: BaseViewController

    const function cleanup()
        CleanupUtil.empty(controller.bin)
    end

    const function mount(...: any)
        cleanup()
        controller.isMounting = true
        controller.isMounted = false
        controller.mounting:Fire(controller)
        View.viewMounting:Fire(controller)

        controller.isMounting = false
        controller.isMounted = true
        params.onMount(controller, ...)
        controller.mounted:Fire(controller)
        View.viewMounted:Fire(controller)
    end

    const function dismount(...: any)
        controller.isMounted = false
        controller.isMounting = false

        if params.onDismount then
            params.onDismount(controller, ...)
        end

        controller.dismounted:Fire(controller)
        View.viewDismounted:Fire(controller)
        cleanup()
    end

    const function destroy()
        cleanup()
        controller.mounting:Destroy()
        controller.mounted:Destroy()
        controller.dismounted:Destroy()
    end

    controller.mount = mount
    controller.dismount = dismount
    controller.cleanup = cleanup
    controller.destroy = destroy

    return controller
end

return View
