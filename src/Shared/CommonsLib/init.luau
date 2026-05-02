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

	@param className ClassName -- The class to instantiate.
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
function CommonsLib.createInstance(className: CommonsTypes.ClassName, props: { [string]: any }?, parent: Instance?): Instance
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




-- Minimum shape we duck-type check at runtime before calling a hook.
-- Avoids calling into a non-table require result.
local function supportsLifecycleHooks(v: unknown): boolean
	return type(v) == "table"
end

--[=[
	Wraps a hook call in pcall and re-raises with the original error line
	rather than a full traceback. The error string Luau produces already
	contains the source and line number, so we strip everything after the
	first newline to keep the message clean.

	@param hookName  string   -- "onInit" or "onReady", used in the prefix.
	@param modName   string   -- The ModuleScript name, for context.
	@param fn        function -- The hook to call.
	@param flags     F        -- Forwarded straight into the hook.
]=]
local function callLifecycleHook<F>(hookName: string, modName: string, fn: (flags: F) -> (), flags: F)
	local ok, err = pcall(fn, flags)
	if not ok then
		-- Luau error strings look like:  "Script:42: some message"
		-- We keep only the first line so the output stays readable.
		local firstLine = tostring(err):match("([^\n]+)") or tostring(err)
		error(`[Bootstrap] {modName}.{hookName} failed — {firstLine}`, 0)
		-- Level 0 means Luau won't append its own " - Script:N" suffix,
		-- because we already have the original location embedded in `firstLine`.
	end
end

--[=[
	bootstrapModules
	===========================
	Loads a list of modules in two passes:

	Pass 1 — requires every module top-to-bottom. Requiring already runs
	         top-level code, which acts as implicit init. `onInit` is an
	         optional hook for modules that need the flags table during setup.

	Pass 2 — once *everything* is loaded, calls `onReady` on each module.
	         Because all modules exist by this point, `onReady` is the safe
	         place for cross-system wiring, frame loops, tag scanning, etc.

	Both hooks are completely optional. A module can return anything —
	the bootstrapper only calls a hook if it finds it on a table return.

	Modules with `Enabled = false` (as an instance Attribute) are skipped
	entirely, which is handy for disabling systems during testing.

	@param modules  {ModuleScript}  -- Modules to load, in order.
	@param flags    F               -- Shared table forwarded into every hook.
]=]
function CommonsLib.bootstrapModules<F>(modules: {ModuleScript}, flags: F)
	local loadedPairs: { { mod: CommonsTypes.Lifecycle<F>, name: string } } = {}

	-- ── Pass 1: Require & onInit ─────────────────────────────────────────
	for _, moduleScript in modules do
		-- Attribute-gated opt-out (useful during development/testing)
		if moduleScript:GetAttribute("Enabled") == false then
			warn(`[Bootstrap] {moduleScript.Name} is disabled — skipping`)
			continue
		end

		local required: unknown = require(moduleScript)
		local name = moduleScript.Name

		if supportsLifecycleHooks(required) then
			local sysModule = required :: CommonsTypes.Lifecycle<F>
			table.insert(loadedPairs, { mod = sysModule, name = name })

			if sysModule.onInit then
				callLifecycleHook("onInit", name, sysModule.onInit, flags)
			end
		else
			-- Non-table returns are fine — just skip hook resolution.
			table.insert(loadedPairs, { mod = {} :: CommonsTypes.Lifecycle<F>, name = name })
		end

		print(`✓ {name} initialized`)
	end

	print("All modules initialized!")

	-- ── Pass 2: onReady ──────────────────────────────────────────────────
	print("Readying game!")
	for _, entry in loadedPairs do
		if entry.mod.onReady then
			callLifecycleHook("onReady", entry.name, entry.mod.onReady, flags)
			print(`  ✓ {entry.name} ready`)
		end
	end
	print("All modules ready!")

end


return CommonsLib
