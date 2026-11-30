--[[
    UICutoutHighlight (Shared)
    ==========================
    Author: Clueless_Dev (1761758398)
    Updated: 25/05/26

    Animates a shared frame overlay to highlight a target UI element.
    Supports client-only and server-replicated usage.
    The overlay ScreenGui is created at runtime on the client with a
    DisplayOrder of 100.
    IgnoreGuiInset is intentionally left false so AbsolutePosition values
    from normal ScreenGuis map directly into this one without offset correction.
]]

const RunService        = game:GetService("RunService")
const Players           = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const ConnectUtil = require(ReplicatedStorage.Vendor.ConnectUtil)
const TweenUtil   = require(ReplicatedStorage.Vendor.TweenUtil)
const Relays      = require(ReplicatedStorage.Relays)
const Replicate   = Relays.uiCutout.replicate

--[[
    UICutoutInfo
    ============
    Optional customisation fed into any highlight call.

    @field cornerRadius          : UDim              -- UICorner radius; nil leaves it unchanged.
    @field sizeScale             : number            -- multiplies the computed size on both axes; default 1.
    @field lineJoinMode          : Enum.LineJoinMode -- UIStroke corner style; default Miter.
    @field borderOffset          : UDim2             -- symmetric padding: frame shrinks/grows by this amount, centred on the target.
    @field positionOffset        : UDim2             -- direct offset applied to the final position after all other adjustments.
    @field vignetteTransparency  : number            -- final Transparency of the UIStroke (0 = opaque, 1 = invisible); default 0.5.
    @field cutoutTransparency    : number            -- frame BackgroundTransparency (0 = solid, 1 = clear); default 1.
    @field tweenDuration         : number            -- seconds for the highlight tween; default 0.4.
]]
export type UICutoutInfo = {
    cornerRadius:         UDim?,
    sizeScale:            number?,
    lineJoinMode:         Enum.LineJoinMode?,
    borderOffset:         UDim2?,
    positionOffset:       UDim2?,
    vignetteTransparency: number?,
    cutoutTransparency:   number?,
    tweenDuration:        number?,
}

local CutoutFrame: Frame?
const bin = {}

const UICutout = {}

if RunService:IsClient() then
    const player    = Players.LocalPlayer :: Player
    const playerGui = player:WaitForChild("PlayerGui")

    const uiCutoutGui              = Instance.new("ScreenGui")
    uiCutoutGui.Name               = "CutoutScreenGui"
    uiCutoutGui.ResetOnSpawn       = false
    uiCutoutGui.IgnoreGuiInset     = false
    uiCutoutGui.DisplayOrder       = 100
    uiCutoutGui.Enabled            = true
    uiCutoutGui.Parent             = playerGui

    const frame                  = Instance.new("Frame")
    frame.Name                   = "Frame"
    frame.Size                   = UDim2.fromScale(1, 1)
    frame.Position               = UDim2.fromScale(0, 0)
    frame.BackgroundTransparency = 1
    frame.Visible                = false
    frame.Parent                 = uiCutoutGui

    const stroke               = Instance.new("UIStroke")
    stroke.Name                = "UIStroke"
    stroke.Thickness           = 3000
    stroke.Transparency        = 1
    stroke.Color               = Color3.new(0, 0, 0)
    stroke.ApplyStrokeMode     = Enum.ApplyStrokeMode.Border
    stroke.Parent              = frame

    const corner               = Instance.new("UICorner")
    corner.Name                = "UICorner"
    corner.CornerRadius        = UDim.new(0, 0)
    corner.Parent              = frame

    CutoutFrame = frame :: {UIStroke: UIStroke} & Frame
end

const function tweenCutout(targetPosition: UDim2, targetSize: UDim2, info: UICutoutInfo?)
    if not CutoutFrame then
        warn("UICutout tween called on client before CutoutFrame was initialized")
        return function() end
    end

    const cornerRadius   = info and info.cornerRadius
    const scale          = (info and info.sizeScale)            or 1
    const vignette       = (info and info.vignetteTransparency) or 0.15
    const cutoutBg       = (info and info.cutoutTransparency)   or 1
    const duration       = (info and info.tweenDuration)        or 0.4
    const offset         = info and info.borderOffset
    const positionOffset = info and info.positionOffset
    const joinMode       = info and info.lineJoinMode

    -- Scale size and re-centre the position so the target stays in the middle.
    local scaledSize = UDim2.new(
        targetSize.X.Scale  * scale, targetSize.X.Offset * scale,
        targetSize.Y.Scale  * scale, targetSize.Y.Offset * scale
    )
    local adjustedPosition = UDim2.new(
        targetPosition.X.Scale  - (scaledSize.X.Scale  - targetSize.X.Scale)  / 2,
        targetPosition.X.Offset - (scaledSize.X.Offset - targetSize.X.Offset) / 2,
        targetPosition.Y.Scale  - (scaledSize.Y.Scale  - targetSize.Y.Scale)  / 2,
        targetPosition.Y.Offset - (scaledSize.Y.Offset - targetSize.Y.Offset) / 2
    )

    -- borderOffset: shift frame outward symmetrically (negative half on position, full on size).
    if offset then
        adjustedPosition = UDim2.new(
            adjustedPosition.X.Scale  - offset.X.Scale  / 2,
            adjustedPosition.X.Offset - offset.X.Offset / 2,
            adjustedPosition.Y.Scale  - offset.Y.Scale  / 2,
            adjustedPosition.Y.Offset - offset.Y.Offset / 2
        )
        scaledSize = UDim2.new(
            scaledSize.X.Scale  + offset.X.Scale,  scaledSize.X.Offset + offset.X.Offset,
            scaledSize.Y.Scale  + offset.Y.Scale,  scaledSize.Y.Offset + offset.Y.Offset
        )
    end

    if positionOffset then
        adjustedPosition = UDim2.new(
            adjustedPosition.X.Scale  + positionOffset.X.Scale,
            adjustedPosition.X.Offset + positionOffset.X.Offset,
            adjustedPosition.Y.Scale  + positionOffset.Y.Scale,
            adjustedPosition.Y.Offset + positionOffset.Y.Offset
        )
    end

    CutoutFrame.BackgroundTransparency = cutoutBg
    if joinMode then
        CutoutFrame.UIStroke.LineJoinMode = joinMode
    end

    ConnectUtil.empty(bin)

    const tweenInfo = { Time = duration, EasingStyle = Enum.EasingStyle.Sine, EasingDirection = Enum.EasingDirection.Out }

    table.insert(bin, TweenUtil.createTween(
        CutoutFrame,
        { Size = scaledSize, Position = adjustedPosition },
        tweenInfo
    ))

    table.insert(bin, TweenUtil.createTween(
        CutoutFrame.UIStroke,
        { Transparency = vignette },
        tweenInfo
    ))

    if cornerRadius then
        const corner = CutoutFrame:FindFirstChildOfClass("UICorner")
        if corner then
            table.insert(bin, TweenUtil.createTween(
                corner,
                { CornerRadius = cornerRadius },
                tweenInfo
            ))
        end
    end

    CutoutFrame.Visible = true

    for _, v in bin do
        v:Play()
    end

    return function()
        ConnectUtil.empty(bin)
    end
end

--[[
    unHighlightUI
    =============
    Fades the cutout overlay out and hides it, or clears it immediately for
    lifecycle teardown where a lingering fade would leak into the next state.

    @param playersToReplicate : {Player}? -- (Server only) targets; nil = all clients.
    @param skipAnimation       : boolean?  -- true hides the cutout immediately.
]]
function UICutout.unHighlightUI(playersToReplicate: {Player}?, skipAnimation: boolean?)
    if RunService:IsServer() then
        const targets = playersToReplicate or {}
        if #targets > 0 then
            Replicate:FireSome(targets, "unHighlight", skipAnimation)
        else
            Replicate:Fire("unHighlight", skipAnimation)
        end
        return
    end

    if not CutoutFrame then
        warn("UICutout.unHighlightUI called on client before CutoutFrame was initialized")
        return
    end

    ConnectUtil.empty(bin)

    if skipAnimation then
        CutoutFrame.UIStroke.Transparency = 1
        CutoutFrame.Visible = false
        return
    end

    const tween = TweenUtil.createTween(
        CutoutFrame.UIStroke,
        { Transparency = 1 },
        { Time = 0.2, EasingStyle = Enum.EasingStyle.Sine, EasingDirection = Enum.EasingDirection.Out }
    )
    table.insert(bin, tween)
    table.insert(bin, tween.Completed:Connect(function()
        if CutoutFrame then
            CutoutFrame.Visible = false
        end
    end))
    tween:Play()
end

--[[
    highlightUI
    ===========
    Animates the overlay to match the given GuiObject in screen space.

    @param guiObject          : GuiObject      -- element to highlight.
    @param info               : UICutoutInfo?  -- optional style overrides (includes cornerRadius).
    @param playersToReplicate : {Player}?      -- (Server only) targets; nil = all clients.
    @return                   : () -> ()       -- cancels the in-flight tween.
]]
function UICutout.highlightUI(guiObject: GuiObject, info: UICutoutInfo?, playersToReplicate: {Player}?)
    if RunService:IsServer() then
        const targets = playersToReplicate or {}
        if #targets > 0 then
            Replicate:FireSome(targets, "highlight", guiObject, info)
        else
            Replicate:Fire("highlight", guiObject, info)
        end
        return function() end
    end

    if not CutoutFrame then
        warn("UICutout.highlightUI called on client before CutoutFrame was initialized")
        return function() end
    end

    const viewportSize = workspace.CurrentCamera.ViewportSize
    const absPos       = guiObject.AbsolutePosition

    const resultPosition = UDim2.fromScale(
        absPos.X / viewportSize.X,
        absPos.Y / viewportSize.Y
    )
    const resultSize = UDim2.fromScale(
        guiObject.AbsoluteSize.X / viewportSize.X,
        guiObject.AbsoluteSize.Y / viewportSize.Y
    )

    return tweenCutout(resultPosition, resultSize, info)
end

--[[
    setUICutoutFromVector
    =====================
    Sets the cutout using absolute screen-space pixel coordinates.

    @param position           : Vector2       -- absolute top-left corner in pixels.
    @param size               : Vector2       -- absolute size in pixels.
    @param info               : UICutoutInfo? -- optional style overrides.
    @param playersToReplicate : {Player}?     -- (Server only) targets; nil = all clients.
    @return                   : () -> ()      -- cancels the in-flight tween.
]]
function UICutout.setUICutoutFromVector(position: Vector2, size: Vector2, info: UICutoutInfo?, playersToReplicate: {Player}?)
    if RunService:IsServer() then
        const targets = playersToReplicate or {}
        if #targets > 0 then
            Replicate:FireSome(targets, "setVector", position, size, info)
        else
            Replicate:Fire("setVector", position, size, info)
        end
        return function() end
    end

    if not CutoutFrame then
        warn("UICutout.setUICutoutFromVector called on client before CutoutFrame was initialized")
        return function() end
    end

    const viewportSize = workspace.CurrentCamera.ViewportSize

    const resultPosition = UDim2.fromScale(
        position.X / viewportSize.X,
        position.Y / viewportSize.Y
    )
    const resultSize = UDim2.fromScale(
        size.X / viewportSize.X,
        size.Y / viewportSize.Y
    )

    return tweenCutout(resultPosition, resultSize, info)
end

--[[
    setUICutoutFromUdim2
    ====================
    Sets the cutout directly using pre-computed UDim2 values.

    @param position           : UDim2         -- target Position.
    @param size               : UDim2         -- target Size.
    @param info               : UICutoutInfo? -- optional style overrides.
    @param playersToReplicate : {Player}?     -- (Server only) targets; nil = all clients.
    @return                   : () -> ()      -- cancels the in-flight tween.
]]
function UICutout.setUICutoutFromUdim2(position: UDim2, size: UDim2, info: UICutoutInfo?, playersToReplicate: {Player}?)
    if RunService:IsServer() then
        const targets = playersToReplicate or {}
        if #targets > 0 then
            Replicate:FireSome(targets, "setUDim2", position, size, info)
        else
            Replicate:Fire("setUDim2", position, size, info)
        end
        return function() end
    end

    if not CutoutFrame then
        warn("UICutout.setUICutoutFromUdim2 called on client before CutoutFrame was initialized")
        return function() end
    end

    return tweenCutout(position, size, info)
end

-- Client replication hook — action is always the first received argument.
if RunService:IsClient() then
    Replicate:Connect(function(action: any, arg1: any, arg2: any, arg3: any, arg4: any)
        if action == "highlight" then
            UICutout.highlightUI(arg1 :: GuiObject, arg2 :: UICutoutInfo?)
        elseif action == "unHighlight" then
            UICutout.unHighlightUI(nil, arg1 :: boolean?)
        elseif action == "setVector" then
            UICutout.setUICutoutFromVector(arg1 :: Vector2, arg2 :: Vector2, arg3 :: UICutoutInfo?)
        elseif action == "setUDim2" then
            UICutout.setUICutoutFromUdim2(arg1 :: UDim2, arg2 :: UDim2, arg3 :: UICutoutInfo?)
        end
    end)
end

return UICutout
