--[[
	Authors: SOLARSCUFFLE_BOT (discord @solarscuffle_bot), Great_Bird (discord @great_bird)
	Initial Date: 2024/10/21
	Last Date: 2026/2/21

	Simple procedural / reactive spring implementation for Roblox Luau.
	
	Changelog:
	v8
		- Fixed UDim2 rounding out subpixel changes to position values preventing motion
		- Made Spring usable outside of Roblox context
	v7
		- Fixed spring color not accounting for grays
		- Changed onChanged to fire even if target == position on first iteration
	v6
		- Added spring.sleeping, removed Spring.isSleeping, added Spring.step, added Spring.isConnected
	v5
		- Added spring sleeping and Color3 & UDim2 springs
	v4
		- Used exact integration method to improve numerical stability
		- Changed from time clamping to time accumulating and timestepping to improve stability
	v3
		- Stopped returning `spring.disconnect` from `Spring.new` and `Spring.cframe`
	v2
		- Made changed types optional
		- Made disconnect a method of the spring
		- Fixed bug with iterating over indexes instead of springs in the cframeSprings table
		- Fixed type errors with calling `spring:changed`
	v1
		- Release
]]

local Spring = {}

export type Spring<T> = {
	frequency: number,
	damping: number,
	target: T,
	position: T,
	velocity: T,

	sleeping: boolean,
	disconnect: () -> (),
	changed: (self: Spring<T>, dt: number) -> ()?,
}

export type SpringCFrame = {
	frequency: number,
	angularFrequency: number,
	damping: number,
	angularDamping: number,

	target: CFrame,
	position: CFrame,

	velocity: Vector3,
	angularVelocity: Vector3,

	sleeping: boolean,
	disconnect: () -> (),
	changed: (self: SpringCFrame, dt: number) -> ()?,
}

export type SpringColor3 = {
	frequency: number,
	damping: number,
	target: Color3, -- sRGB
	position: Color3, -- sRGB
	velocity: vector, -- LCH

	sleeping: boolean,
	disconnect: () -> (),
	changed: (self: SpringColor3, dt: number) -> ()?,
}

export type SpringUDim2 = {
	pixelFrequency: number,
	scaleFrequency: number,

	pixelDamping: number,
	scaleDamping: number,

	target: UDim2,
	position: UDim2,

	pixelPosition: vector,
	pixelVelocity: Vector3,
	scaleVelocity: Vector3,

	sleeping: boolean,
	disconnect: () -> (),
	changed: (self: SpringUDim2, dt: number) -> ()?,
}

local PI = math.pi
local TAU = 2 * PI

-- The closed-form integration of a dampened spring over elements of a field
local function springIntegrate<T>(dt: number, position: T, velocity: T, frequency: number, damping: number): (T, T)
	if dt == 0 then
		return position, velocity
	end

	local w = frequency
	if w <= 0 then
		-- No spring force: x' constant
		return position + velocity * dt, velocity
	end

	local z = damping
	local EPSILON = 1e-4

	-- Precompute
	local wt = w * dt
	local w2 = w * w

	-- Near-critical branch to avoid division blowups and precision loss
	if math.abs(z - 1) < EPSILON then
		-- Critically damped:
		-- x(t) = e^{-w t} ( x0 + (v0 + w x0) t )
		-- v(t) = e^{-w t} ( v0 - w (v0 + w x0) t )
		local e = math.exp(-wt)
		local b = velocity + position * w
		local x1 = (position + b * dt) * e
		local v1 = (velocity - b * (w * dt)) * e
		return x1, v1
	end

	if z < 1 then
		-- Underdamped
		local s = math.sqrt(1 - z * z)
		local wd = w * s
		local e = math.exp(-z * wt)

		local c = math.cos(wd * dt)
		local si = math.sin(wd * dt)
		local invWd = 1 / wd

		-- x1 = e*( x0*c + (v0 + z*w*x0)/wd * sin )
		local xInner = position * c + (velocity + position * (z * w)) * (invWd * si)

		-- v1 = e*( v0*c - (z*w*v0 + w^2*x0)/wd * sin )
		local vInner = velocity * c - (velocity * (z * w) + position * w2) * (invWd * si)

		return xInner * e, vInner * e
	else
		-- Overdamped
		local s = math.sqrt(z * z - 1)
		local wh = w * s
		local e = math.exp(-z * wt)

		local c = math.cosh(wh * dt)
		local sh = math.sinh(wh * dt)
		local invWh = 1 / wh

		-- Same algebraic form as underdamped, but cosh/sinh
		local xInner = position * c + (velocity + position * (z * w)) * (invWh * sh)
		local vInner = velocity * c - (velocity * (z * w) + position * w2) * (invWh * sh)

		return xInner * e, vInner * e
	end
end

local fieldUpdate
do
	local function fieldCanSleep<T>(displacement: T, velocity: T): boolean
		local DISPLACEMENT_THRESHOLD = 1e-3
		local VELOCITY_THRESHOLD = 1e-1

		local d = displacement :: any
		local v = velocity :: any
		local ty = typeof(d)
		if ty == 'number' then
			return math.abs(d) <= DISPLACEMENT_THRESHOLD and math.abs(v) <= VELOCITY_THRESHOLD
		elseif ty == 'vector' or ty == 'Vector3' then
			return vector.magnitude(d) <= DISPLACEMENT_THRESHOLD and vector.magnitude(v) <= VELOCITY_THRESHOLD
		elseif ty == 'Vector2' or ty == 'Vector3int16' or ty == 'Vector2int16' then
			return d.Magnitude <= DISPLACEMENT_THRESHOLD and v.Magnitude <= VELOCITY_THRESHOLD
		else
			return false
		end
	end

	function fieldUpdate<T>(self: Spring<T>, dt: number): T
		-- Track if position has changed, if 0 then no changes
		local changesMade = 1
		local isSleeping = 1

		local v = self.velocity
		local p = self.position
		local t = self.target
		local d = p - t

		if fieldCanSleep(d, v) then
			isSleeping -= 1

			if t ~= p then
				self.position = t
				self.velocity = t * 0
			else
				changesMade -= 1
			end
		else
			local d, v = springIntegrate(dt, d, v, self.frequency, self.damping)
			self.position, self.velocity = d + t, v
		end

		local wasSleeping = self.sleeping
		local shouldSleep = isSleeping == 0
		local shouldChange = changesMade > 0

		self.sleeping = shouldSleep

		if self.changed and (shouldChange or shouldSleep and not wasSleeping) then
			self.changed(self, dt)
		end

		return self.position
	end
end
Spring.update = fieldUpdate

local cframeUpdate
do
	-- Inlined
	local function cframeLinearCanSleep(displacement: vector, velocity: vector): boolean
		return vector.magnitude(displacement) <= 1e-3 and vector.magnitude(velocity) <= 1e-1
	end

	-- Inlined
	local function cframeAngularCanSleep(angularDisplacement: number, angularVelocity: vector)
		return math.abs(angularDisplacement) <= 1e-3 and vector.magnitude(angularVelocity) <= 1e-1
	end

	function cframeUpdate(self: SpringCFrame, dt: number): CFrame
		-- Track if position or rotation have changed, if 0 then no changes
		local changesMade = 2
		local isSleeping = 2

		-- Compute displacement relative to target
		local nextPosition = self.position.Position
		local targetPosition = self.target.Position
		local displacement = nextPosition - targetPosition
		local velocity = self.velocity
		if cframeLinearCanSleep(displacement, velocity) then
			isSleeping -= 1

			if nextPosition ~= targetPosition then
				nextPosition = targetPosition
				self.velocity = vector.zero
			else
				changesMade -= 1
			end
		else
			local newDisplacement, newVelocity = springIntegrate(dt, displacement, velocity, self.frequency, self.damping)

			-- Compute the change in displacement
			nextPosition += newDisplacement - displacement
			-- Update position incrementally
			self.velocity = newVelocity
		end

		-- Compute the relative rotation from current to target
		local nextOrientation = self.position.Rotation
		local targetOrientation = self.target.Rotation
		local deltaCF = nextOrientation * targetOrientation:Inverse()
		local deltaAxis, deltaAngle = deltaCF:ToAxisAngle()
		-- Ensure angle is within [-pi, pi]
		if deltaAngle > PI then
			deltaAngle = deltaAngle - TAU
		elseif deltaAngle < -PI then
			deltaAngle = deltaAngle + TAU
		end
		local angularVelocity = self.angularVelocity
		if cframeAngularCanSleep(deltaAngle, angularVelocity) then
			isSleeping -= 1

			if nextOrientation ~= targetOrientation then
				nextOrientation = targetOrientation
				self.angularVelocity = vector.zero
			else
				changesMade -= 1
			end
		else
			-- Represent rotational displacement as a vector
			local rotationDisplacement = deltaAxis * deltaAngle
			local newRotationDisplacement, newAngularVelocity = springIntegrate(dt, rotationDisplacement, angularVelocity, self.angularFrequency, self.angularDamping)
			-- Compute the change in rotational displacement
			local deltaRotationDisplacement = newRotationDisplacement - rotationDisplacement
			-- Reconstruct the incremental rotation
			local newDeltaAngle = deltaRotationDisplacement.Magnitude
			local newDeltaAxis = Vector3.new(0, 1, 0)  -- Default axis
			if newDeltaAngle > 1e-8 then
				newDeltaAxis = deltaRotationDisplacement / newDeltaAngle
			else
				newDeltaAngle = 0
			end

			-- Create the incremental rotation CFrame
			local incrementalRotation = CFrame.fromAxisAngle(newDeltaAxis, newDeltaAngle)
			self.angularVelocity = newAngularVelocity
			nextOrientation = incrementalRotation * nextOrientation
		end

		local wasSleeping = self.sleeping
		local shouldSleep = isSleeping == 0
		local shouldChange = changesMade > 0

		self.sleeping = shouldSleep

		if shouldChange then
			self.position = nextOrientation + nextPosition
		end

		if self.changed and (shouldChange or shouldSleep and not wasSleeping) then
			self.changed(self, dt)
		end

		return self.position
	end
end
Spring.updateCFrame = cframeUpdate

local color3Update
do
	-- Linear sRGB -> LMS (OkLab) matrix rows (dot with linear RGB)
	local LMS_FROM_RGB_L = vector.create(0.4122214708, 0.5363325363, 0.0514459929)
	local LMS_FROM_RGB_M = vector.create(0.2119034982, 0.6806995451, 0.1073969566)
	local LMS_FROM_RGB_S = vector.create(0.0883024619, 0.2817188376, 0.6299787005)

	-- LMS^(1/3) -> OkLab matrix rows (dot with LMS')
	local OKLAB_FROM_LMS_L = vector.create(0.2104542553, 0.7936177850, -0.0040720468)
	local OKLAB_FROM_LMS_A = vector.create(1.9779984951, -2.4285922050, 0.4505937099)
	local OKLAB_FROM_LMS_B = vector.create(0.0259040371, 0.7827717662, -0.8086757660)

	-- OkLab -> LMS^(1/3) as vector ops: lms_ = L*ONE + a*LMS_I_A + b*LMS_I_B
	local LMS_I_A = vector.create(0.3963377774, -0.1055613458, -0.0894841775)
	local LMS_I_B = vector.create(0.2158037573, -0.0638541728, -1.2914855480)

	-- LMS -> linear sRGB matrix rows (dot with LMS)
	local RGB_FROM_LMS_R = vector.create(4.0767416621, -3.3077115913, 0.2309699292)
	local RGB_FROM_LMS_G = vector.create(-1.2684380046, 2.6097574011, -0.3413193965)
	local RGB_FROM_LMS_B = vector.create(-0.0041960863, -0.7034186147, 1.7076147010)

	local function rgbToOklch(srgb: vector): vector
		-- sRGB -> linear RGB
		local r = srgb.X
		local g = srgb.Y
		local b = srgb.Z

		if r <= 0.04045 then
			r = r / 12.92
		else
			r = ((r + 0.055) / 1.055) ^ 2.4
		end

		if g <= 0.04045 then
			g = g / 12.92
		else
			g = ((g + 0.055) / 1.055) ^ 2.4
		end

		if b <= 0.04045 then
			b = b / 12.92
		else
			b = ((b + 0.055) / 1.055) ^ 2.4
		end

		local rgbLin = vector.create(r, g, b)

		-- linear RGB -> LMS
		local lms = vector.create(
			vector.dot(rgbLin, LMS_FROM_RGB_L),
			vector.dot(rgbLin, LMS_FROM_RGB_M),
			vector.dot(rgbLin, LMS_FROM_RGB_S)
		)

		-- LMS -> LMS' (cube root)
		local l_ = lms.X ^ (1 / 3)
		local m_ = lms.Y ^ (1 / 3)
		local s_ = lms.Z ^ (1 / 3)
		local lms_ = vector.create(l_, m_, s_)

		-- LMS' -> OkLab
		local L = vector.dot(lms_, OKLAB_FROM_LMS_L)
		local a = vector.dot(lms_, OKLAB_FROM_LMS_A)
		local bb = vector.dot(lms_, OKLAB_FROM_LMS_B)

		-- OkLab -> OkLCH
		local C = math.sqrt(a * a + bb * bb)
		local h = 0.0
		if C > 0 then
			h = math.atan2(bb, a)
			if h < 0 then
				h += TAU
			end
		end

		return vector.create(L, C, h)
	end

	local function oklchToRgb(lch: vector): Color3
		local L = lch.X
		local C = lch.Y
		local h = lch.Z

		-- OkLCH -> OkLab
		local a = C * math.cos(h)
		local bb = C * math.sin(h)

		-- OkLab -> LMS' (vector ops)
		local lms_ = (vector.one * L) + (LMS_I_A * a) + (LMS_I_B * bb)

		-- LMS' -> LMS (cube)
		local lms = lms_ * lms_ * lms_

		-- LMS -> linear RGB
		local rgbLin = vector.create(
			vector.dot(lms, RGB_FROM_LMS_R),
			vector.dot(lms, RGB_FROM_LMS_G),
			vector.dot(lms, RGB_FROM_LMS_B)
		)

		-- linear RGB -> sRGB + clamp
		local r = rgbLin.X
		local g = rgbLin.Y
		local b = rgbLin.Z

		if r <= 0.0031308 then
			r = 12.92 * r
		else
			r = 1.055 * (r ^ (1 / 2.4)) - 0.055
		end

		if g <= 0.0031308 then
			g = 12.92 * g
		else
			g = 1.055 * (g ^ (1 / 2.4)) - 0.055
		end

		if b <= 0.0031308 then
			b = 12.92 * b
		else
			b = 1.055 * (b ^ (1 / 2.4)) - 0.055
		end

		return Color3.new(
			math.clamp(r, 0, 1),
			math.clamp(g, 0, 1),
			math.clamp(b, 0, 1)
		)
	end

	local function color3CanSleep(rgbTarget: vector, displacement: vector, velocity: vector)
		local VELOCITY_THRESHOLD = 1e-1
		local GRAYNESS_THRESHOLD = 1 / 255

		local avg = (rgbTarget.x + rgbTarget.y + rgbTarget.z) / 3
		local colorful = vector.magnitude(rgbTarget - (vector.one * avg))
		return vector.magnitude(displacement) <= 1e-2
			and if colorful < GRAYNESS_THRESHOLD
			then vector.magnitude(vector.create(velocity.x, velocity.y)) <= 1e-2
			else vector.magnitude(velocity) <= 1e-1
	end

	function color3Update(self: SpringColor3, dt: number): Color3
		-- Track if position or rotation have changed, if 0 then no changes
		local changesMade = 1
		local isSleeping = 1

		local rgbPosition = vector.create(
			self.position.R,
			self.position.G,
			self.position.B
		)

		local rgbTarget = vector.create(
			self.target.R,
			self.target.G,
			self.target.B
		)

		local velocity = self.velocity
		if color3CanSleep(rgbTarget, rgbTarget - rgbPosition, velocity) then
			isSleeping -= 1

			if rgbPosition ~= rgbTarget then
				self.position = self.target
				self.velocity = vector.zero
			else
				changesMade -= 1
			end
		else
			-- Work in OKLCH space, but store target/position as sRGB Color3
			local targetLch = rgbToOklch(rgbTarget)
			local currentLch = rgbToOklch(rgbPosition)

			-- Displacement relative to target (wrap hue to shortest arc)
			local displacement = currentLch - targetLch
			local dh = displacement.Z
			if dh > PI then
				dh = dh - TAU
			elseif dh < -PI then
				dh = dh + TAU
			end
			displacement = vector.create(displacement.X, displacement.Y, dh)

			-- Integrate spring in L, C, h (h treated as an angular coordinate via wrapped displacement above)
			local newDisplacement, newVelocity =
				springIntegrate(dt, displacement, self.velocity, self.frequency, self.damping)

			self.velocity = newVelocity

			-- Back to absolute LCH
			local newLch = newDisplacement + targetLch

			-- Canonicalize: keep C >= 0 by flipping hue by pi if needed
			local L = newLch.X
			local C = newLch.Y
			local h = newLch.Z

			if C < 0 then
				C = -C
				h += PI
			end
			h %= TAU

			local rgb = oklchToRgb(vector.create(L, C, h))
			self.position = rgb
		end

		local wasSleeping = self.sleeping
		local shouldSleep = isSleeping == 0
		local shouldChange = changesMade > 0

		self.sleeping = shouldSleep

		if self.changed and (shouldChange or shouldSleep and not wasSleeping) then
			self.changed(self, dt)
		end

		return self.position
	end
end
Spring.updateColor3 = color3Update

local udim2Update
do
	-- Inlined
	local function udim2PixelCanSleep(displacement: vector, velocity: vector)
		return vector.magnitude(displacement) <= 1e-2 and vector.magnitude(velocity) <= 1e-1
	end

	-- Inlined
	local function udim2ScaleCanSleep(displacement: vector, velocity: vector)
		return vector.magnitude(displacement) <= 1e-5 and vector.magnitude(velocity) <= 1e-3
	end

	function udim2Update(self: SpringUDim2, dt: number): UDim2
		-- Track if position or rotation have changed, if 0 then no changes
		local changesMade = 2
		local isSleeping = 2

		-- Compute displacement relative to target
		local nextPixelPosition = self.pixelPosition --vector.create(self.position.X.Offset, self.position.Y.Offset)
		do
			local targetPixelPosition = vector.create(self.target.X.Offset, self.target.Y.Offset)
			local pixelDisplacement = nextPixelPosition - targetPixelPosition
			local pixelVelocity = self.pixelVelocity
			if udim2PixelCanSleep(pixelDisplacement, pixelVelocity) then
				isSleeping -= 1

				if nextPixelPosition ~= targetPixelPosition then
					nextPixelPosition = targetPixelPosition
					self.pixelVelocity = vector.zero
				else
					changesMade -= 1
				end
			else
				local newDisplacement, newVelocity = springIntegrate(dt, pixelDisplacement, pixelVelocity, self.pixelFrequency, self.pixelDamping)

				-- Compute the change in displacement
				nextPixelPosition = newDisplacement + targetPixelPosition
				-- Update position incrementally
				self.pixelVelocity = newVelocity
			end
		end

		local nextScalePosition = vector.create(self.position.X.Scale, self.position.Y.Scale)
		do
			local targetScalePosition = vector.create(self.target.X.Scale, self.target.Y.Scale)
			local scaleDisplacement = nextScalePosition - targetScalePosition
			local scaleVelocity = self.scaleVelocity
			if udim2ScaleCanSleep(scaleDisplacement, scaleVelocity) then
				isSleeping -= 1

				if nextScalePosition ~= targetScalePosition then
					nextScalePosition = targetScalePosition
					self.scaleVelocity = vector.zero
				else
					changesMade -= 1
				end
			else
				local newDisplacement, newVelocity = springIntegrate(dt, scaleDisplacement, scaleVelocity, self.scaleFrequency, self.scaleDamping)

				-- Compute the change in displacement
				nextScalePosition = newDisplacement + targetScalePosition
				-- Update position incrementally
				self.scaleVelocity = newVelocity
			end
		end

		local wasSleeping = self.sleeping
		local shouldSleep = isSleeping == 0
		local shouldChange = changesMade > 0

		self.sleeping = shouldSleep

		if shouldChange then
			self.pixelPosition = nextPixelPosition
			self.position = UDim2.new(nextScalePosition.x, nextPixelPosition.x, nextScalePosition.y, nextPixelPosition.y)
		end

		if self.changed and (shouldChange or shouldSleep and not wasSleeping) then
			self.changed(self, dt)
		end

		return self.position
	end
end
Spring.updateUDim2 = udim2Update

local linearSprings = {}
Spring.linearSprings = linearSprings

local cframeSprings = {}
Spring.cframeSprings = cframeSprings

local color3Springs = {}
Spring.color3Springs = color3Springs

local udim2Springs = {}
Spring.udim2Springs = udim2Springs

-- Create a spring for a number, vector, Vector3, Vector2, Vector3int16, Vector2int16, or any other element of a field (supports)
function Spring.new<T>(initialPosition: T, frequency: number, damping: number, onChanged: (self: Spring<T>, dt: number) -> ()?): Spring<T>
	local self = {
		frequency = frequency,
		damping = damping,
		target = initialPosition,
		position = initialPosition,
		velocity = ((initialPosition :: any) * 0) :: T,
		sleeping = false,
	}

	self.changed = onChanged

	table.insert(linearSprings, self)

	function self.disconnect()
		local index = table.find(linearSprings, self)
		if index then
			local last = #linearSprings
			linearSprings[index], linearSprings[last] = linearSprings[last], nil
		end
	end

	return self
end

function Spring.cframe(initialPosition: CFrame, frequency: number, damping: number, angularFrequency: number, angularDamping: number, onChanged: (self: SpringCFrame, dt: number) -> ()?): SpringCFrame
	local self = {
		target = initialPosition,
		position = initialPosition,
		frequency = frequency,
		angularFrequency = angularFrequency,
		damping = damping,
		angularDamping = angularDamping,
		velocity = vector.zero,
		angularVelocity = vector.zero,
		sleeping = false,
	}

	self.changed = onChanged

	table.insert(cframeSprings, self)

	function self.disconnect()
		local index = table.find(cframeSprings, self)
		if index then
			local last = #cframeSprings
			cframeSprings[index], cframeSprings[last] = cframeSprings[last], nil
		end
	end

	return self
end

function Spring.color3(initialPosition: Color3, frequency: number, damping: number, onChanged: (self: SpringColor3, dt: number) -> ()?): SpringColor3
	local self = {
		frequency = frequency,
		damping = damping,
		target = initialPosition,
		position = initialPosition,
		velocity = vector.zero,
		sleeping = false,
	}

	self.changed = onChanged

	table.insert(color3Springs, self)

	function self.disconnect()
		local index = table.find(color3Springs, self)
		if index then
			local last = #color3Springs
			color3Springs[index], color3Springs[last] = color3Springs[last], nil
		end
	end

	return self
end

function Spring.udim2(initialPosition: UDim2, scaleFrequency: number, scaleDamping: number, pixelFrequency: number, pixelDamping: number, onChanged: (self: SpringUDim2, dt: number) ->()?): SpringUDim2
	local self = {
		pixelFrequency = pixelFrequency,
		scaleFrequency = scaleFrequency,

		pixelDamping = pixelDamping,
		scaleDamping = scaleDamping,
		
		target = initialPosition,
		position = initialPosition,
		
		pixelPosition = vector.create(initialPosition.X.Offset, initialPosition.Y.Offset),
		pixelVelocity = vector.zero,
		scaleVelocity = vector.zero,

		sleeping = false,
	}

	self.changed = onChanged

	table.insert(udim2Springs, self)

	function self.disconnect()
		local index = table.find(udim2Springs, self)
		if index then
			local last = #udim2Springs
			udim2Springs[index], udim2Springs[last] = udim2Springs[last], nil
		end
	end

	return self
end

local FIXED_DT = 1 / 120
local accumulator = 0

function Spring.step(dt: number)
	accumulator += dt

	--? Avoid spiral-of-death if the game hitches badly
	if accumulator > 0.25 then
		accumulator = 0.25
	end

	while accumulator >= FIXED_DT do
		for i = #linearSprings, 1, -1 do
			local spring = linearSprings[i]
			fieldUpdate(spring, FIXED_DT)
		end

		for i = #cframeSprings, 1, -1 do
			local spring = cframeSprings[i]
			cframeUpdate(spring, FIXED_DT)
		end

		for i = #color3Springs, 1, -1 do
			local spring = color3Springs[i]
			color3Update(spring, FIXED_DT)
		end

		for i = #udim2Springs, 1, -1 do
			local spring = udim2Springs[i]
			udim2Update(spring, FIXED_DT)
		end

		accumulator -= FIXED_DT
	end
end

local connection

function Spring.isConnected(): boolean
	return not not connection
end

function Spring.connect()
	if connection or not game then
		return
	end
	
	local RunService = game:GetService("RunService")
	connection = RunService.PreSimulation:Connect(Spring.step)
end

function Spring.disconnect()
	if connection then
		connection:Disconnect()
		connection = nil
	end
end

Spring.connect()

return Spring