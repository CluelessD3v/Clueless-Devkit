--!strict
local RunService = game:GetService("RunService")
local Vendor = game.ReplicatedStorage.Vendor
local Players = game:GetService("Players")
local ReplicatedEvent = require(game.ReplicatedStorage.Vendor.ReplicatedEvent)
local Replicate = ReplicatedEvent.new('uiCutout')

local CutoutFrame: Frame?
local bin = {}

local UICutout = {}

if RunService:IsClient() then
	local player = Players.LocalPlayer :: Player
	local playerGui = player:WaitForChild("PlayerGui")
	local uiCutoutGui = playerGui:WaitForChild("UICutout")
	uiCutoutGui.Enabled = true
	CutoutFrame = uiCutoutGui:WaitForChild("Frame") :: {UIStroke: UIStroke} & Frame
	CutoutFrame.Visible = false
	CutoutFrame.UIStroke.Transparency = 1
end

local function tweenCutout(targetPosition: UDim2, targetSize: UDim2)
	if not CutoutFrame then
		warn("UICutout tween called on client before CutoutFrame was initialized")
		return function() end
	end

	Vendor.connectUtil.empty(bin)

	table.insert(bin, Vendor.tweenUtil.createTween(
		CutoutFrame,
		{ Size = targetSize, Position = targetPosition},
		{Time = 0.25, EasingStyle = Enum.EasingStyle.Sine, EasingDirection = Enum.EasingDirection.Out}
		))
	
	table.insert(bin, Vendor.tweenUtil.createTween(
		CutoutFrame.UIStroke,
		{Transparency = 0.55},
		{Time = 0.25, EasingStyle = Enum.EasingStyle.Sine, EasingDirection = Enum.EasingDirection.Out}
	))
	
	CutoutFrame.Visible = true
	
	for _, v in bin do
		v:Play()
	end
	
	return function()
		Vendor.connectUtil.empty(bin)
	end
end

--[[
	unHighlightUI
	================
	**Description**
	Resets the cutout highlight effect back to its default state.

	On the server:
	- Forwards an "unHighlight" request to one or many clients using `Replicate`.

	On the client:
	- Clears any existing tweens or connections stored in `bin` using `Vendor.connectUtil.empty`.
	- Tweens `CutoutFrame` back to full-screen size at the top-left corner using scale `(1, 1)` and position `(0, 0)`.
	- Tweens `CutoutFrame.UIStroke` transparency to `1` so the highlight outline fades out.

	Use this when you want to gracefully hide the highlight instead of snapping it off.

	**Params**
	- playersToReplicate {Player}? -- (Server only) Optional list of players to send the unhighlight request to.
	  When omitted or empty, your ReplicatedEvent implementation should broadcast appropriately.

	**Returns**
	- None

	**Example**
	```luau
	-- Server
	local UICutout = require(game.ReplicatedStorage.UI.UICutout)
	UICutout.unHighlightUI({targetPlayer})

	-- Client
	-- Highlight something first
	UICutout.highlightUI(playerGui.HUD.TopHUD.UICutoutGuide)

	-- Later on, fade the highlight out locally
	UICutout.unHighlightUI()
	```
]]
function UICutout.unHighlightUI(playersToReplicate: {Player}?)
	if RunService:IsServer() then
		local targets = playersToReplicate or {}

		if #targets > 0 then
			Replicate:FireSome(targets, 0, "unHighlight")
		else
			Replicate:Fire(nil, "unHighlight")
		end

		return
	end

	if not CutoutFrame then
		warn("UICutout.unHighlightUI called on client before CutoutFrame was initialized")
		return
	end

	Vendor.connectUtil.empty(bin)

	table.insert(bin, Vendor.tweenUtil.createTween(
		CutoutFrame,
		{ Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0) },
		{Time = 0.2, EasingStyle = Enum.EasingStyle.Sine, EasingDirection = Enum.EasingDirection.Out}
	))

	table.insert(bin, Vendor.tweenUtil.createTween(
		CutoutFrame.UIStroke,
		{ Transparency = 1 },
		{Time = 0.2, EasingStyle = Enum.EasingStyle.Sine, EasingDirection = Enum.EasingDirection.Out}
	))

	for _, v in bin do
		v:Play()
	end
end

--[[
	highlightUI
	================
	**Description**
	Animates the shared `CutoutFrame` so it lines up with the given `guiObject` in screen space.

	On the server:
	- Forwards the `guiObject` and a `"highlight"` action to one or many clients using `Replicate`.

	On the client:
	- Reads the target's `AbsolutePosition` and `AbsoluteSize` in screen space.
	- Converts that rectangle into coordinates relative to `CutoutFrame.Parent` using `AbsolutePosition`.
	- Converts the result to scale values by dividing by `CutoutFrame.Parent.AbsoluteSize`.
	- Tweens `CutoutFrame` to the computed `Position` and `Size` in scale space.

	**Best practice / warning**
	- The most reliable way to use this is to create small `UICutoutGuide` frames as children of the UI you want to highlight.
	- Pass those guide frames into `highlightUI`. This avoids layout edge cases and keeps the highlight aligned even if the main UI container has padding, constraints, or nested layout.

	`CutoutFrame.Parent` should typically be a full-screen container (for example, a full-screen `ScreenGui` frame) that covers the entire region where your `UICutoutGuide` frames live.

	**Params**
	- guiObject GuiObject -- The guide UI to match. Recommended to be a `UICutoutGuide` frame parented under the UI element you want to highlight.
	- playersToReplicate {Player}? -- (Server only) Optional list of players who should see this highlight.
	  When omitted or empty, your ReplicatedEvent implementation should broadcast appropriately.

	**Returns**
	- cancel (() -> ()) -- A function that clears any tweens stored in `bin` using `Vendor.connectUtil.empty`.
	  Call this if you want to immediately stop or overwrite the current highlight tween on the calling side.

	**Example**
	```luau
	-- Server usage:
	local UICutout = require(game.ReplicatedStorage.UI.UICutout)
	local someGuide = workspace.SharedHUD.TopHUD.UICutoutGuide

	-- Highlight for a single player
	UICutout.highlightUI(someGuide, {targetPlayer})

	-- Client-only usage:
	local Players = game:GetService("Players")
	local player = Players.LocalPlayer :: Player
	local playerGui = player.PlayerGui

	local UICutout = require(playerGui:WaitForChild("UICutout").UICutout)
	local cancelHighlight = UICutout.highlightUI(playerGui.HUD.TopHUD.UICutoutGuide)

	cancelHighlight()
	UICutout.unHighlightUI()
	```
]]
function UICutout.highlightUI(guiObject: GuiObject, playersToReplicate: {Player}?)
	if RunService:IsServer() then
		local targets = playersToReplicate or {}

		if #targets > 0 then
			Replicate:FireSome(targets, guiObject, "highlight")
		else
			Replicate:Fire(guiObject, "highlight")
		end

		return function() end
	end

	if not CutoutFrame then
		warn("UICutout.highlightUI called on client before CutoutFrame was initialized")
		return function() end
	end
	
	local targetAbsPos = guiObject.AbsolutePosition
	local targetAbsSize = guiObject.AbsoluteSize

	local parent = CutoutFrame.Parent :: GuiObject
	local parentAbsPos = parent.AbsolutePosition
	local parentAbsSize = parent.AbsoluteSize

	local relX = targetAbsPos.X - parentAbsPos.X
	local relY = targetAbsPos.Y - parentAbsPos.Y

	local sx = relX / parentAbsSize.X
	local sy = relY / parentAbsSize.Y

	local sw = targetAbsSize.X / parentAbsSize.X
	local sh = targetAbsSize.Y / parentAbsSize.Y

	local resultPosition = UDim2.fromScale(sx, sy)
	local resultSize = UDim2.fromScale(sw, sh)

	return tweenCutout(resultPosition, resultSize)
end

--[[
	setUICutoutFromVector
	=====================
	**Description**
	Sets the cutout highlight using absolute screen coordinates.

	On the server:
	- Forwards `position` and `size` along with a `"setVector"` action to one or many clients using `Replicate`.

	On the client:
	- Treats `position` as the absolute top-left corner in screen space.
	- Treats `size` as the absolute size in pixels.
	- Converts that rectangle into coordinates relative to `CutoutFrame.Parent` using `AbsolutePosition`.
	- Converts the result to scale values by dividing by `CutoutFrame.Parent.AbsoluteSize`.
	- Tweens `CutoutFrame` to the computed `Position` and `Size` in scale space.

	This is basically `highlightUI` without needing a `GuiObject` reference.

	**Params**
	- position Vector2 -- Absolute top-left position in pixels, in the same space as `AbsolutePosition`.
	- size Vector2 -- Absolute size in pixels, in the same space as `AbsoluteSize`.
	- playersToReplicate {Player}? -- (Server only) Optional list of players who should see this cutout.

	**Returns**
	- cancel (() -> ()) -- A function that clears any tweens stored in `bin` using `Vendor.connectUtil.empty`.
	  On the server this is a no-op stub.

	**Example**
	```luau
	-- Server: manually target a screen region
	local pos = Vector2.new(640, 360)
	local size = Vector2.new(200, 100)
	UICutout.setUICutoutFromVector(pos, size, {targetPlayer})
	```
]]
function UICutout.setUICutoutFromVector(position: Vector2, size: Vector2, playersToReplicate: {Player}?)
	if RunService:IsServer() then
		local targets = playersToReplicate or {}

		if #targets > 0 then
			print('Firing for', targets)
			Replicate:FireSome(targets, position, size, "setVector")
		else
			Replicate:Fire(position, size, "setVector")
		end

		return function() end
	end
	
	print('SETTING')
	
	if not CutoutFrame then
		warn("UICutout.setUICutoutFromVector called on client before CutoutFrame was initialized")
		return function() end
	end

	local parent = CutoutFrame.Parent :: GuiObject
	local parentAbsPos = parent.AbsolutePosition
	local parentAbsSize = parent.AbsoluteSize

	local relX = position.X - parentAbsPos.X
	local relY = position.Y - parentAbsPos.Y

	local sx = relX / parentAbsSize.X
	local sy = relY / parentAbsSize.Y

	local sw = size.X / parentAbsSize.X
	local sh = size.Y / parentAbsSize.Y

	local resultPosition = UDim2.fromScale(sx, sy)
	local resultSize = UDim2.fromScale(sw, sh)
	
	print(resultPosition, resultSize, position, size)
	return tweenCutout(resultPosition, resultSize)
end

--[[
	setUICutoutFromUdim2
	====================
	**Description**
	Sets the cutout highlight using already computed `UDim2` values.

	On the server:
	- Forwards `position` and `size` along with a `"setUDim2"` action to one or many clients using `Replicate`.

	On the client:
	- Directly tweens `CutoutFrame` to the given `position` and `size` `UDim2` values.

	This is useful when you already have layout logic that produces `UDim2` in the same space as `CutoutFrame.Parent`.

	**Recommendation**
	- Prefer pure scale `UDim2.fromScale(x, y)` when possible so the cutout adapts better to different resolutions.
	- Mixed scale/offset will work, but can be more fragile if the parent layout changes.

	**Params**
	- position UDim2 -- Target `Position` for `CutoutFrame` relative to its parent.
	- size UDim2 -- Target `Size` for `CutoutFrame` relative to its parent.
	- playersToReplicate {Player}? -- (Server only) Optional list of players who should see this cutout.

	**Returns**
	- cancel (() -> ()) -- A function that clears any tweens stored in `bin` using `Vendor.connectUtil.empty`.
	  On the server this is a no-op stub.

	**Example**
	```luau
	local pos = UDim2.fromScale(0.25, 0.25)
	local size = UDim2.fromScale(0.5, 0.5)

	-- Client-only direct use
	UICutout.setUICutoutFromUdim2(pos, size)

	-- Or from server, replicated to a player
	UICutout.setUICutoutFromUdim2(pos, size, {targetPlayer})
	```
]]
function UICutout.setUICutoutFromUdim2(position: UDim2, size: UDim2, playersToReplicate: {Player}?)
	print('CALLED')

	if RunService:IsServer() then
		local targets = playersToReplicate or {}

		if #targets > 0 then
			Replicate:FireSome(targets, position, size, "setUDim2")
		else
			Replicate:Fire(position, size, "setUDim2")
		end

		return function() end
	end

if not CutoutFrame then
		warn("UICutout.setUICutoutFromUdim2 called on client before CutoutFrame was initialized")
		return function() end
	end

	return tweenCutout(position, size)
end

-- Client replication hook
if RunService:IsClient() then
	Replicate:Connect(function(arg1: any, arg2: any, arg3: any)
		local action = arg3
		print('ID', Replicate.networkId)
		print(arg1, arg2, arg3)
		if action == "highlight" then
			local guiObject = arg1 :: GuiObject
			UICutout.highlightUI(guiObject)
		elseif action == "unHighlight" then
			UICutout.unHighlightUI()
		elseif action == "setVector" then
			local position = arg1 :: Vector2
			local size = arg2 :: Vector2
			UICutout.setUICutoutFromVector(position, size)
		elseif action == "setUDim2" then
			local positionUDim2 = arg1 :: UDim2
			local sizeUDim2 = arg2 :: UDim2
			UICutout.setUICutoutFromUdim2(positionUDim2, sizeUDim2)
		end
	end)
else
	Replicate:Connect(function(arg1: any, arg2: any, arg3: any)
		print(arg1, arg2, arg3)
	end)
end

return UICutout
