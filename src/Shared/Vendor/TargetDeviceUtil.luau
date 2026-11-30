--[[
    TargetDeviceUtil (Shared)
    =========================
    Author: Clueless_Dev (1761758398)
    Updated: 20/06/26

    Detects the client's active input device and exposes small viewport scaling
    helpers for UI authored against a target resolution.
]]

const ReplicatedStorage = game:GetService('ReplicatedStorage')
const UserInputService  = game:GetService('UserInputService')
const Workspace         = game:GetService('Workspace')

const LemonSignal = require(ReplicatedStorage.Vendor.LemonSignal)

type Signal<T...> = LemonSignal.Signal<T...>

export type DeviceType = 'pc' | 'gamepad' | 'mobile'
export type ObserveCallback = (device: DeviceType, previousDevice: DeviceType?) -> ()

const deviceChanged = LemonSignal.new() :: Signal<DeviceType, DeviceType?>
local currentDevice: DeviceType

const function toDeviceType(inputType: Enum.UserInputType): DeviceType
    if inputType == Enum.UserInputType.Touch then
        return 'mobile'
    end

    if inputType.Name:find('Gamepad') then
        return 'gamepad'
    end

    return 'pc'
end

currentDevice = toDeviceType(UserInputService:GetLastInputType())

UserInputService.LastInputTypeChanged:Connect(function(inputType: Enum.UserInputType)
    const nextDevice: DeviceType = toDeviceType(inputType)
    if nextDevice == currentDevice then
        return
    end

    const previousDevice: DeviceType = currentDevice
    currentDevice = nextDevice
    deviceChanged:Fire(currentDevice, previousDevice)
end)

const TargetDeviceUtil = {
    deviceChanged = deviceChanged,
}

function TargetDeviceUtil.getLastInput(): DeviceType
    return currentDevice
end

function TargetDeviceUtil.observe(callback: ObserveCallback): () -> ()
    const observeState = {
        alive = true,
    }
    const connection = deviceChanged:Connect(function(device: DeviceType, previousDevice: DeviceType?)
        if not observeState.alive then
            return
        end

        callback(device, previousDevice)
    end)

    callback(currentDevice, nil)

    const function cleanup()
        if not observeState.alive then
            return
        end

        observeState.alive = false
        connection:Disconnect()
    end

    return cleanup
end

function TargetDeviceUtil.scaleFromTargetResolution(
    value: number,
    targetResolution: Vector2,
    multiplier: number?
): number
    const currentCamera = Workspace.CurrentCamera
    assert(currentCamera, '[TargetDeviceUtil] CurrentCamera is required to scale from target resolution')

    const scale = currentCamera.ViewportSize.Y / targetResolution.Y
    return value * scale * (multiplier or 1)
end

return TargetDeviceUtil
