
export type RandomFn = (min: number, max: number) -> number

local module = {}

--==================================================
-- Shared functions
--==================================================

-- Returns true if `a` comes before `b` lexicographically (shorter length first, then byte-by-byte).
function module.compareLexic(a: string, b: string): boolean
	local aLength, bLength = string.len(a), string.len(b)

	if aLength ~= bLength then
		return aLength < bLength
	end

	for index = 1, math.max(aLength, bLength) do
		local aByte = string.byte(string.sub(a, index, index))
		local bByte = string.byte(string.sub(b, index, index))
		if aByte ~= bByte then
			return aByte < bByte
		end
	end
	return true
end

-- Iterates every key-value pair and calls `callback` with each.
function module.forEach<K, V>(t: {[K]: V}, callback: (k: K, v: V) -> ()): ()
	for k, v in t do
		callback(k, v)
	end
end

-- Returns a new table with each value replaced by the result of `callback(v, k)`.
-- The mapped value type `R` is inferred from the callback's return type.
function module.map<K, V, R>(t: {[K]: V}, callback: (v: V, k: K) -> R): {[K]: R}
	local result = {} :: {[K]: R}
	for k, v in t do
		result[k] = callback(v, k)
	end
	return result
end

-- Recursively freezes `tbl` and all nested tables.
function module.deepFreeze<K, V>(tbl: {[K]: V}): {[K]: V}
	table.freeze(tbl)
	for _, v in tbl do
		if type(v) == "table" then
			module.deepFreeze(v)
		end
	end
	return tbl
end

-- Returns a deep copy of `tbl`, recursively cloning all nested tables.
function module.deepCopy<K, V>(tbl: {[K]: V}): {[K]: V}
	local copy = table.clone(tbl) :: {[K]: V}
	for k, v in copy do
		if type(v) == "table" then
			-- nested tables share the same key/value shape in practice;
			-- we cast through `any` because Luau can't express recursive
			-- structural generics without a named alias.
			const copyAny = copy :: {[K]: any}
			copyAny[k] = module.deepCopy(v :: {[any]: any})
		end
	end
	return copy
end

-- Picks a random value from `tbl`. Uses `seed` for the RNG when provided.
function module.pick<K, V>(tbl: {[K]: V}, seed: number?): V
	local values = module.values(tbl) :: {V}
	return values[Random.new(seed or os.clock()):NextInteger(1, #values)]
end

-- Picks a random key from `tbl`. Uses `seed` for the RNG when provided.
function module.pickKey<K, V>(tbl: {[K]: V}, seed: number?): K
	local keys = {} :: {K}
	for key in tbl do
		table.insert(keys, key)
	end
	return keys[Random.new(seed or os.clock()):NextInteger(1, #keys)]
end

local defaultRng = Random.new()

-- Picks a key from `weightsList` with probability proportional to its weight.
-- Returns `nil` if the total weight is zero or negative.
-- If `rng` is not provided, a shared module-level RNG is used (seeded once at load time).
local function weightedPick<K>(weightsList: {[K]: number}, rng: Random?): K?
	local sumOfAllWeights = 0
	for _, weight in weightsList do
		sumOfAllWeights += weight
	end

	if sumOfAllWeights <= 0 then
		return nil
	end

	local resolvedRng = rng or defaultRng
	local randomNumber = math.floor(resolvedRng:NextNumber() * sumOfAllWeights)

	local cumulative = 0
	for key, weight in weightsList do
		cumulative += weight
		if randomNumber < cumulative then
			return key
		end
	end

	-- Fallback: return the first key (handles floating-point edge cases).
	for key in weightsList do
		return key
	end
	return nil
end

-- Returns `true` if `callback` returns truthy for every key-value pair.
function module.every<K, V>(t: {[K]: V}, callback: (k: K, v: V) -> boolean): boolean
	for k, v in t do
		if not callback(k, v) then
			return false
		end
	end
	return true
end

-- Returns `true` if `callback` returns truthy for at least one key-value pair.
function module.some<K, V>(t: {[K]: V}, callback: (k: K, v: V) -> boolean): boolean
	for k, v in t do
		if callback(k, v) then
			return true
		end
	end
	return false
end

-- Returns `true` if `t` has no entries.
function module.isEmpty(t: {[any]: any}): boolean
	return next(t) == nil
end

-- Returns a human-readable string representation of `t`.
function module.toString(t: {[any]: any}): string
	local result = {}
	for key, value in t do
		local stringifiedKey = typeof(key) == "string" and `"{tostring(key)}"` or tostring(key)
		local stringifiedValue = typeof(value) == "string" and `"{tostring(value)}"` or tostring(value)
		local newline = `\t[{stringifiedKey}] = {stringifiedValue}`
		table.insert(result, newline)
	end
	return "{\n" .. table.concat(result, "\n") .. "\n}"
end

-- Returns an array of values from `t` for which `callback(v)` returns true.
function module.filter<V>(t: {[any]: V}, callback: (v: V) -> boolean): {V}
	local nt = {} :: {V}
	for _, v in t do
		if callback(v) then
			table.insert(nt, v)
		end
	end
	return nt
end

-- Returns an array of keys from `t` for which `callback(k)` returns true.
function module.filterKeys<K>(t: {[K]: any}, callback: (k: K) -> boolean): {K}
	local nt = {} :: {K}
	for k in t do
		if callback(k) then
			table.insert(nt, k)
		end
	end
	return nt
end

-- Merges the values of all provided tables into a single flat array.
function module.merge<V>(...: {[any]: V}): {V}
	local t = { ... }
	local nt = {} :: {V}
	for _, sub in t do
		for _, v in sub do
			table.insert(nt, v)
		end
	end
	return nt
end

-- Merges the keys of all provided tables into a single flat array.
function module.mergeKeys<K>(...: {[K]: any}): {K}
	local t = { ... }
	local nt = {} :: {K}
	for _, sub in t do
		for k in sub do
			table.insert(nt, k)
		end
	end
	return nt
end

-- Returns an array of all keys in `tbl`.
function module.keys<K>(tbl: {[K]: any}): {K}
	local keysTable = {} :: {K}
	for key in tbl do
		table.insert(keysTable, key)
	end
	return keysTable
end

-- Returns an array of all values in `tbl`.
function module.values<V>(tbl: {[any]: V}): {V}
	local vals = {} :: {V}
	for _, v in tbl do
		table.insert(vals, v)
	end
	return vals
end

-- Returns `true` if `value` exists anywhere in `t`.
function module.hasValue<V>(t: {[any]: V}, value: V): boolean
	for _, v in t do
		if v == value then
			return true
		end
	end
	return false
end

-- Returns `true` if `key` exists in `t` (i.e. its value is non-nil).
function module.hasKey<K>(t: {[K]: any}, key: K): boolean
	return t[key] ~= nil
end

-- Returns the number of entries in `dictionary` (works for both arrays and dictionaries).
function module.size(dictionary: {[any]: any}): number
	local s = 0
	for _ in dictionary do
		s += 1
	end
	return s
end

-- Removes the element at index `i` from `arr` by swapping it with the last element.
-- Returns the removed value, or `nil` if `i` is out of bounds.
function module.swapPop<V>(arr: {V}, i: number): V?
	if i < 1 or i > #arr then
		return nil
	end

	local last = #arr
	local value = arr[i]

	if i ~= last then
		arr[i] = arr[last]
	end

	arr[last] = nil
	return value
end

return module
