local Spring = require(script.Parent.SonaSpringUtil)

--[[
	SpringInstance
	==============
	
	A high-level wrapper around Sona's spring utility that makes springs instantiable 
	and easy to use for animations.
	
	This is an extremely forgiving library that allows developers to simply set a target 
	to instantiate a spring, which then self-cleans once it finishes. Furthermore, 
	retargeting the same instance will reuse the existing spring.
	
	This allows developers to write one-line animations without having to worry 
	about cleaning up the spring.
]]

local SpringInstance = {}

local allRunningSprings = {}

-- Set the spring targets of different Instance properties to be interpolated.
-- * Frequency: Radians a second, not oscillations a second. An underdamped
--   spring rings at `frequency * math.sqrt(1 - damping^2)` radians a second,
--   so divide that by `2 * math.pi` for a rate in Hz
-- * Damping: How fast the spring converges to the target (0 is never, 1 means as fast as possible, >1 means it will never reach)
function SpringInstance.target(instance: Instance, frequency: number, damping: number, properties: { [string]: any })
	local metadata = allRunningSprings[instance]
	if not metadata then
		metadata = {}
		metadata.springs = {}

		function metadata.cleanup()
			metadata.destroying:Disconnect()

			for property, spring in metadata.springs do
				spring.disconnect()
			end

			allRunningSprings[instance] = nil
		end

		metadata.destroying = instance.Destroying:Once(metadata.cleanup)

		allRunningSprings[instance] = metadata
	end

	for property, value in properties do
		local currentValue = instance[property]
		local ty = typeof(currentValue)

		local spring = metadata.springs[property]
		if spring then
			if 
				ty == 'Color3'
				or ty == 'number' or ty == 'vector' or ty == 'Vector3' or ty == 'Vector2' or ty == 'Vector3int16' or ty == 'Vector2int16'
			then
				spring.frequency = frequency
				spring.damping = damping
			elseif ty == 'UDim2' then
				spring.scaleFrequency = frequency
				spring.scaleDamping = damping
				spring.pixelFrequency = frequency
				spring.pixelDamping = damping
			elseif ty == 'CFrame' then
				spring.frequency = frequency
				spring.damping = damping
				spring.angularFrequency = frequency
				spring.angularDamping = damping
			else
				error(`Unsupported property type: {ty}`)
			end
		else
			local function onChanged(self)
				instance[property] = self.position

				if self.sleeping then
					self.disconnect()
					metadata.springs[property] = nil
					if not next(metadata.springs) then
						metadata.cleanup()
					end
				end
			end

			if ty == 'number' or ty == 'vector' or ty == 'Vector3' or ty == 'Vector2' or ty == 'Vector3int16' or ty == 'Vector2int16' then
				spring = Spring.new(currentValue, frequency, damping, onChanged)
			elseif ty == 'Color3' then
				spring = Spring.color3(currentValue, frequency, damping, onChanged)
			elseif ty == 'UDim2' then
				spring = Spring.udim2(currentValue, frequency, damping, frequency, damping, onChanged)
			elseif ty == 'CFrame' then
				spring = Spring.cframe(currentValue, frequency, damping, frequency, damping, onChanged)
			else
				error(`Unsupported property type: {ty}`)
			end

			metadata.springs[property] = spring
		end

		spring.target = value
	end
end

-- Set the target of every spring to their current position, without affecting the current velocities
function SpringInstance.recenter(instance: Instance, frequency: number, damping: number)
	local metadata = allRunningSprings[instance]
	if metadata then
		for property, spring in metadata.springs do
			local ty = typeof(spring.target)
			if 
				ty == 'Color3'
				or ty == 'number' or ty == 'vector' or ty == 'Vector3' or ty == 'Vector2' or ty == 'Vector3int16' or ty == 'Vector2int16'
			then
				spring.frequency = frequency
				spring.damping = damping
			elseif ty == 'UDim2' then
				spring.scaleFrequency = frequency
				spring.scaleDamping = damping
				spring.pixelFrequency = frequency
				spring.pixelDamping = damping
			elseif ty == 'CFrame' then
				spring.frequency = frequency
				spring.damping = damping
				spring.angularFrequency = frequency
				spring.angularDamping = damping
			else
				error(`Unsupported property type: {ty}`)
			end

			spring.target = spring.position
		end
	end
end

-- Stop the springs dead in their tracks and disconnect everything
function SpringInstance.stop(instance: Instance)
	local metadata = allRunningSprings[instance]
	if metadata then
		metadata.cleanup()
	end
end

-- Waits for specified instance's springs to sleep (all springs if no properties are passed)
function SpringInstance.wait(instance: Instance, ...: string)
	local metadata = allRunningSprings[instance]
	if not metadata then
		return
	end

	local props: { string } = { ... }
	if not props[1] then
		while allRunningSprings[instance] do
			task.wait()
		end
	else
		while true do
			local notSleeping = false
			for _, prop in props do
				if metadata.springs[prop] then
					notSleeping = true
					break
				end
			end

			if notSleeping then
				task.wait()
			else
				break
			end
		end
	end
end

return SpringInstance