--!strict
local RunService        = game:GetService('RunService')
local CollectionService = game:GetService('CollectionService')
local ReplicatedStorage = game:GetService('ReplicatedStorage')
local CommonsTypes = require(script.CommonsTypes)

local CommonsLib = {}


--[=[
	Clones an existing instance, applies optional property overrides, and
	optionally parents it. Returns the same type as the template so the
	caller keeps full autocomplete without any casting.

	@param template  T & Instance      -- The instance to clone.
	@param props     { [string]: any }? -- Optional property overrides to apply after cloning.
	@param parent    Instance?          -- Optional parent, set last for performance.
	@return T

	Examples:
	- cloneInstance(Templates.Coin)                            -- bare clone
	- cloneInstance(Templates.Bomb, { Name = "BigBomb" })      -- clone with overrides
	- cloneInstance(Templates.Coin, nil, workspace)            -- clone directly into parent

	Note:

	createInstance and cloneInstance exist to collapse the
	new/clone → assign properties → set parent pattern into one line.

	```lua
	local part = if not somePart then createInstance("Part", { Anchored = true, Size = Vector3.new(4,1,4) }, workspace)
	local coin = workspace.Coin or  cloneInstance(Templates.Coin, { Name = "SpecialCoin" }, workspace)
	```
]=]
function CommonsLib.cloneInstance<T>(template: T & Instance, props: { [string]: any }?, parent: Instance?): T
	local clone = template:Clone()

	if props then
		for key, value in props do
			(clone :: any)[key] = value
		end
	end

	if parent then
		clone.Parent = parent
	end

	return clone
end

--[=[
	Creates a new Roblox instance of the given class, applies all provided
	properties, and optionally parents it.

	@param className string -- The class to instantiate.
	@param props { [string]: any }? -- Optional table of property name → value pairs to apply.
	@param parent Instance? -- Optional parent to set after applying all properties, just syntax sugar.
	@return Instance -- The newly created instance.

	Usage:
	```lua
	local part = commonsLib.createInstance("Part", {
		Anchored = true,
		Size = Vector3.new(4, 1, 4),
		Name = "Floor",
	}, workspace)
	```

	Note: Parent is intentionally set last for performance — Roblox begins
	listening to property changes for replication the moment a parent is assigned.

	createInstance and cloneInstance exist to collapse the
	new/clone → assign properties → set parent pattern into one line.

	```lua
	local part = if not somePart then createInstance("Part", { Anchored = true, Size = Vector3.new(4,1,4) }, workspace)
	local coin = workspace.Coin or  cloneInstance(Templates.Coin, { Name = "SpecialCoin" }, workspace)
	```
]=]
function CommonsLib.createInstance(className: string, props: { [string]: any }?, parent: Instance?): Instance
	local instance = Instance.new(className)

	if props then
		for key, value in props do
			(instance :: any)[key] = value
		end
	end

	if parent then
		instance.Parent = parent
	end

	return instance
end


--[[
    requireAttribute
	======================

	**Description**
	Ensures an instance has a specific attribute, setting it to a default
	value if missing. Optionally resolves type mismatches and emits warnings.

	This is the primary way to read attributes with guaranteed defaults,
	making attribute access safe and consistent across the codebase.

	**Behavior**
	- Returns the existing attribute value if present (unless forceDefault is set).
	- Sets the attribute to defaultValueIfNotFound when missing.
	- Optionally resolves type mismatches by overwriting with the default.
	- Optionally warns when defaulting or on type mismatch.

	**Params**
	- instance               `Instance`       -- Target instance.
	- key                    `string`         -- Attribute name.
	- defaultValueIfNotFound `AttributeName`  -- Default value if attribute is missing.
	- forceDefaultValueIfFound `true?`        -- Always overwrite with default.
	- resolveTypeMissMatch   `boolean?`       -- Overwrite if types don't match.
	- throwWarning           `true?`          -- Warn on default/mismatch.

	**Returns**
	- value `any` -- The attribute value (existing or default).
]]
function CommonsLib.requireAttribute(
	instance: Instance,
	key: string,
	defaultValueIfNotFound: CommonsTypes.AttributeName,
	forceDefaultValueIfFound: true?,
	resolveTypeMissMatch: boolean?,
	throwWarning: true?
): any
	local currentValue = instance:GetAttribute(key)
	local attributeType = typeof(currentValue)

	if currentValue == nil or forceDefaultValueIfFound then
		instance:SetAttribute(key, defaultValueIfNotFound)
		if throwWarning and not forceDefaultValueIfFound then
			warn(`{instance.Name} missing attribute "{key}", defaulting to {defaultValueIfNotFound}. Located at: {instance:GetFullName()}`)
		end
		return defaultValueIfNotFound
	end

	if resolveTypeMissMatch then
		if attributeType ~= typeof(defaultValueIfNotFound) then
			instance:SetAttribute(key, defaultValueIfNotFound)
			if throwWarning then
				warn(`Attribute type mismatch! {instance.Name} attribute "{key}" is of type {attributeType}, expected {typeof(defaultValueIfNotFound)}. Defaulting to {defaultValueIfNotFound}`)
			end
			return defaultValueIfNotFound
		end
	end

	return currentValue
end

--[=[
	assertBaseAssembly
	===========================
	Asserts that a Model is a valid BaseAssembly — it must have its PrimaryPart
	assigned and expose a "RootPart" BasePart child.

	Errors immediately with a descriptive message if either condition fails.
	Call this at the top of any function that receives an assembly before
	touching its members.

	@model - `Model` -- The model to validate.
]=]
function CommonsLib.assertBaseAssembly(model: Model)
	local rootPart = model:FindFirstChild('RootPart')
	assert(rootPart and rootPart:IsA('BasePart'), `{model.Name} is not a valid BaseAssembly: missing a "RootPart" BasePart child`)
	if not model.PrimaryPart then
		model.PrimaryPart = rootPart
	end
end

return CommonsLib
