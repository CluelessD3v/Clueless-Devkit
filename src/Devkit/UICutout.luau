--!strict
--[[
    UICutout (Client)
    =================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    UICutout dims the screen around a button, a panel, or a rectangle.
    Give it the button itself so the opening follows it as the menu moves.

        const bin: Devkit.RCleanupBin = {}
        bin.shop = Devkit.UICutout.highlight(shopButton, { padding = 8 })

    When the tutorial moves on, highlight the next button. The opening
    slides over to it, and cleaning up the shop step won't close it.
    Call clear() to fade out, or empty the current step's bin to close
    the overlay immediately.
]]

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")
const TweenService = game:GetService("TweenService")
const CleanupUtil = require(script.Parent.CleanupUtil)
const Tween = require(script.Parent.Tween)

export type UICutoutParams = {
    padding: number?,
    transparency: number?,
    duration: number?,
    cornerRadius: UDim?,
    sizeScale: number?,
    lineJoinMode: Enum.LineJoinMode?,
    borderOffset: UDim2?,
    positionOffset: UDim2?,
    cutoutTransparency: number?,
}

type Region = { position: Vector2 | UDim2, size: Vector2 | UDim2 }
type Overlay = {
    frame: Frame,
    stroke: UIStroke,
    bin: CleanupUtil.RCleanupBin,
}

const UICutout = {}
local active: Overlay? = nil

--[=[
    @client
    @private

    dismiss
    =======

    An old step's cleanup or fade can run after the next step starts.
    Only the step that still owns the overlay may close it.
]=]
const function dismiss(overlay: Overlay)
    if active ~= overlay then
        return
    end
    active = nil
    CleanupUtil.empty(overlay.bin)
end

const function pixels(value: Vector2 | UDim2, canvas: Vector2): Vector2
    if typeof(value) == "Vector2" then
        return value
    end
    return Vector2.new(value.X.Scale * canvas.X + value.X.Offset, value.Y.Scale * canvas.Y + value.Y.Offset)
end

--[=[
    @client
    @private

    visibleScreen
    =============

    A button can still have Visible set while its menu is closed or
    after it's scrolled out of view. Intersect the clipping rectangles
    on the way up to its ScreenGui.
]=]
const function visibleScreen(target: GuiObject, overlay: ScreenGui): ScreenGui?
    local topLeft = target.AbsolutePosition:Max(overlay.AbsolutePosition)
    local bottomRight = (target.AbsolutePosition + target.AbsoluteSize):Min(overlay.AbsolutePosition + overlay.AbsoluteSize)
    local node: Instance? = target
    while node do
        if node:IsA("GuiObject") then
            if not node.Visible or (node:IsA("CanvasGroup") and node.GroupTransparency == 1) then
                return nil
            end
            if node.ClipsDescendants and node ~= target then
                topLeft = topLeft:Max(node.AbsolutePosition)
                bottomRight = bottomRight:Min(node.AbsolutePosition + node.AbsoluteSize)
            end
        elseif node:IsA("ScreenGui") then
            const visible = node.Enabled and topLeft.X < bottomRight.X and topLeft.Y < bottomRight.Y
            return if visible then node else nil
        elseif node:IsA("LayerCollector") then
            return nil
        end
        node = node.Parent
    end
    return nil
end

--[=[
    @client
    @private

    show
    ====

    Read the destination again during the transition. A menu sliding in
    can move the highlighted button before the opening reaches it.
]=]
const function show(target: GuiObject | Region, params: UICutoutParams): () -> ()
    assert(RunService:IsClient(), "[UICutout] Highlights run on the client")
    const playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
    assert(playerGui, "[UICutout] Expected a PlayerGui")

    const duration = params.duration or 0.4
    const transparency = params.transparency or 0.15
    const scale = params.sizeScale or 1
    const padding = params.padding or 0
    assert(duration >= 0 and scale > 0, "[UICutout] Expected a nonnegative duration and positive sizeScale")
    assert(transparency >= 0 and transparency <= 1, "[UICutout] Expected transparency between 0 and 1")

    const previous = active
    const startPosition = if previous then previous.frame.Position else UDim2.new()
    const startSize = if previous then previous.frame.Size else UDim2.fromScale(1, 1)
    const startTransparency = if previous then previous.stroke.Transparency else 1
    if previous then
        dismiss(previous)
    end

    const gui = Instance.new("ScreenGui")
    gui.Name = "CutoutScreenGui"
    gui.ResetOnSpawn = false
    gui.ScreenInsets = Enum.ScreenInsets.None
    gui.DisplayOrder = 100

    const frame = Instance.new("Frame")
    frame.BorderSizePixel = 0
    frame.BackgroundTransparency = params.cutoutTransparency or 1
    frame.Visible = false
    frame.Parent = gui

    const stroke = Instance.new("UIStroke")
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.LineJoinMode = params.lineJoinMode or Enum.LineJoinMode.Miter
    stroke.Color = Color3.new(0, 0, 0)
    stroke.Parent = frame

    const corner = Instance.new("UICorner")
    corner.Parent = frame
    gui.Parent = playerGui

    const overlay: Overlay = { frame = frame, stroke = stroke, bin = { gui } }
    active = overlay
    const function stop()
        dismiss(overlay)
    end

    local elapsed = 0
    const function update(dt: number)
        if active ~= overlay then
            return
        end
        if gui.Parent ~= playerGui or not playerGui.Parent then
            stop()
            return
        end

        const canvas = gui.AbsoluteSize
        if canvas.X <= 0 or canvas.Y <= 0 then
            frame.Visible = false
            return
        end
        local position: Vector2
        local size: Vector2
        local radius = params.cornerRadius
        if type(target) == "table" then
            position = pixels(target.position, canvas)
            if typeof(target.position) == "Vector2" then
                position -= gui.AbsolutePosition
            end
            size = pixels(target.size, canvas)
        else
            if not target:IsDescendantOf(playerGui) then
                stop()
                return
            end
            const screen = visibleScreen(target, gui)
            if not screen then
                frame.Visible = false
                return
            end
            gui.DisplayOrder = math.max(100, screen.DisplayOrder + 1)
            position = target.AbsolutePosition - gui.AbsolutePosition
            size = target.AbsoluteSize
            if not radius then
                const sourceCorner = target:FindFirstChildOfClass("UICorner")
                if sourceCorner then
                    radius = sourceCorner.CornerRadius
                end
            end
        end

        const extent = size * scale + Vector2.one * (2 * padding) + pixels(params.borderOffset or Vector2.zero, canvas)
        const origin = position + (size - extent) / 2 + pixels(params.positionOffset or Vector2.zero, canvas)
        if size.X <= 0 or size.Y <= 0 or extent.X <= 0 or extent.Y <= 0 then
            frame.Visible = false
            return
        end

        elapsed += dt
        const alpha = if elapsed >= duration then 1
            else TweenService:GetValue(elapsed / duration, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
        -- Offset truncates fractional pixels on anchored or scaled buttons.
        const destination = UDim2.fromScale(origin.X / canvas.X, origin.Y / canvas.Y)
        const dimensions = UDim2.fromScale(extent.X / canvas.X, extent.Y / canvas.Y)
        frame.Position = startPosition:Lerp(destination, alpha)
        frame.Size = startSize:Lerp(dimensions, alpha)
        corner.CornerRadius = radius or UDim.new()
        stroke.Thickness = canvas.Magnitude
        stroke.Transparency = startTransparency + (transparency - startTransparency) * alpha
        frame.Visible = true
    end

    overlay.bin.track = RunService.PreRender:Connect(update)
    update(0)
    return stop
end

--[=[
    @client
    @tag Cleanup

    highlight
    =========

    Follow a GuiObject in the local player's ScreenGui. The opening hides
    with the menu and comes back when it reopens. Removing the target from
    PlayerGui ends the highlight.

    Set `padding` in pixels per side, `duration` in seconds, and
    `transparency` for the surrounding shade. The opening uses the target's
    UICorner unless you supply a `cornerRadius`.

    @return Cleanup -- Closes this highlight immediately if it's still current.
]=]
function UICutout.highlight(target: GuiObject, params: UICutoutParams?): () -> ()
    return show(target, params or {})
end

--[=[
    @client
    @tag Cleanup

    highlightRect
    =============

    Use a rectangle when there's no GuiObject to follow. Pass two Vector2s
    for pixels in the same coordinates as AbsolutePosition, or two UDim2s
    relative to the full overlay. Position is the top-left corner.

        bin.center = Devkit.UICutout.highlightRect(UDim2.fromScale(0.4, 0.4), UDim2.fromScale(0.2, 0.2))

    @return Cleanup -- Closes this rectangle immediately if it's still current.
]=]
function UICutout.highlightRect(position: Vector2 | UDim2, size: Vector2 | UDim2, params: UICutoutParams?): () -> ()
    assert(typeof(position) == typeof(size), "[UICutout] Use two Vector2s or two UDim2s")
    return show({ position = position, size = size }, params or {})
end

--[=[
    @client
    @tag Cleanup

    clear
    =====

    Fade out the current highlight. Pass true to remove it immediately.
    Calling clear with no highlight open is safe.
]=]
function UICutout.clear(skipAnimation: boolean?)
    const overlay = active
    if not overlay then
        return
    end
    if skipAnimation or not overlay.frame.Visible then
        dismiss(overlay)
        return
    end
    if overlay.bin.fade then
        return
    end

    CleanupUtil.cleanKeys(overlay.bin, "track")
    const shade = overlay.stroke.Transparency
    const fill = overlay.frame.BackgroundTransparency
    overlay.bin.fade = Tween.easeValue(0, 1, 0.2, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, function(alpha)
        overlay.stroke.Transparency = shade + (1 - shade) * alpha
        overlay.frame.BackgroundTransparency = fill + (1 - fill) * alpha
    end, function()
        dismiss(overlay)
    end)
end

return UICutout
