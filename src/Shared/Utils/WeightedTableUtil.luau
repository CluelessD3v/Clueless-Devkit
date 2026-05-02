--!strict
--[[
	WeightedTablesUtil
	==================

	Universal, instantiable weighted-table utility. Supports any key type
	(strings, tables, userdata) so it can be used for loot tables, reward
	sheets, or any weighted-pick scenario.

	Module-level helpers (no registry, stateless):
	  pickFrom                -- single weighted pick from a raw table
	  newNoDuplicatesPickFrom -- returns a closure that picks without replacement

	Instance (WeightedTablesUtil.new):
	  registerTable           -- store a named table in the instance registry
	  pick                    -- pick from a registered table by name
	  newNoDuplicatesPick     -- no-replacement picker from a registered table
	  getLootTable            -- read-only copy of a registered table
	  luckFunctions           -- shared luck modifier presets

	Luck system
	-----------
	Luck functions bias the effective weight distribution before picking.
	Pass `luck = 1` (or omit) for a neutral pick.
	  luckFunctions.rareBoost      -- boosts lower-weight entries
	  luckFunctions.commonSuppress -- suppresses higher-weight entries
	  luckFunctions.normalize      -- flattens distribution toward the average
]]

-- ==============================
-- Types
-- ==============================

export type LootTable = { [any]: number }
export type PickFn    = () -> any

export type LuckContext = {
	weight      : number,
	luck        : number,
	minWeight   : number,
	maxWeight   : number,
	totalWeight : number,
	entryCount  : number,
}

export type LuckFunction = (context: LuckContext) -> number

export type WTUInstance = {
	registerTable       : (name: string, t: LootTable) -> boolean,
	pick                : (name: string, luck: number?, luckFn: LuckFunction?) -> any,
	newNoDuplicatesPick : (name: string, luck: number?, luckFn: LuckFunction?) -> PickFn,
	getLootTable        : (name: string) -> LootTable?,
	luckFunctions       : { [string]: LuckFunction },
}

-- ==============================
-- Luck Functions
-- ==============================

local luckFunctions: { [string]: LuckFunction } = {}

--[[
	rareBoost
	=========
	Boosts rare (lower-weight) entries. luck=1 is neutral, luck=2 gives full effect.
	Formula: offset = maxWeight * rarityFactor * (luck - 1)
]]
function luckFunctions.rareBoost(ctx: LuckContext): number
	local range = ctx.maxWeight - ctx.minWeight
	if range <= 0 then return 0 end
	local rarityFactor = (ctx.maxWeight - ctx.weight) / range
	return ctx.maxWeight * rarityFactor * (ctx.luck - 1)
end

--[[
	commonSuppress
	==============
	Suppresses common (higher-weight) entries. luck=1 is neutral.
	Formula: offset = -weight * commonFactor * (luck - 1)
]]
function luckFunctions.commonSuppress(ctx: LuckContext): number
	local range = ctx.maxWeight - ctx.minWeight
	if range <= 0 then return 0 end
	local commonFactor = (ctx.weight - ctx.minWeight) / range
	return -ctx.weight * commonFactor * (ctx.luck - 1)
end

--[[
	normalize
	=========
	Pushes all weights toward the average. luck=2 produces a flat distribution.
	Formula: offset = (avg - weight) * (luck - 1)
]]
function luckFunctions.normalize(ctx: LuckContext): number
	if ctx.entryCount <= 0 then return 0 end
	local avg = ctx.totalWeight / ctx.entryCount
	return (avg - ctx.weight) * (ctx.luck - 1)
end

-- ==============================
-- Internal Helpers
-- ==============================

local function applyLuck(t: LootTable, luck: number, luckFn: LuckFunction): LootTable
	local minW, maxW, total, count = math.huge, -math.huge, 0, 0
	for _, w in t do
		minW  = math.min(minW, w)
		maxW  = math.max(maxW, w)
		total += w
		count += 1
	end
	if count == 0 then return {} end

	local out: LootTable = {}
	for key, w in t do
		local offset = luckFn({ weight = w, luck = luck, minWeight = minW, maxWeight = maxW, totalWeight = total, entryCount = count })
		out[key] = math.max(1, math.floor(w + offset))
	end
	return out
end

local function rawWeightedPick(t: LootTable, rng: Random): any
	local total = 0
	for _, w in t do total += w end
	if total <= 0 then return nil end

	local target     = rng:NextNumber() * total
	local cumulative = 0
	for key, w in t do
		cumulative += w
		if cumulative >= target then return key end
	end
	return nil
end

-- ==============================
-- Module-Level Static Helpers
-- ==============================

local WeightedTablesUtil = {}

WeightedTablesUtil.luckFunctions = luckFunctions

--[[
	pickFrom
	========
	Single weighted pick from any LootTable. Pass a shared `rng` for reproducibility.
]]
function WeightedTablesUtil.pickFrom(t: LootTable, luck: number?, luckFn: LuckFunction?, rng: Random?): any
	local rand = rng or Random.new()
	if next(t) == nil then return nil end
	local effective = (luck and luckFn and luck ~= 1) and applyLuck(t, luck, luckFn) or t
	return rawWeightedPick(effective, rand)
end

--[[
	newNoDuplicatesPickFrom
	=======================
	Returns a closure that picks from `t` without replacement.
	Luck is applied once to the full pool before any picks are made so the
	weight statistics remain stable across the pick sequence.
	The returned closure is O(1) per call — the full pick order is pre-generated.
]]
function WeightedTablesUtil.newNoDuplicatesPickFrom(t: LootTable, luck: number?, luckFn: LuckFunction?, rng: Random?): PickFn
	local rand   = rng or Random.new()
	local source = (luck and luckFn and luck ~= 1) and applyLuck(t, luck, luckFn) or t

	local pool: LootTable = {}
	for key, w in source do
		if typeof(w) == 'number' and w > 0 then pool[key] = w end
	end

	local order: { any } = {}
	while next(pool) ~= nil do
		local picked = rawWeightedPick(pool, rand)
		if picked == nil then break end
		table.insert(order, picked)
		pool[picked] = nil
	end

	local index = 0
	return function(): any
		index += 1
		return order[index]
	end
end

-- ==============================
-- Instance Factory
-- ==============================

--[[
	new
	===
	Creates an isolated WeightedTablesUtil instance with its own named-table
	registry. Pass `rng` to make picks reproducible (e.g. seeded per player).
	Instance methods close over `registry` and `rand` directly — no self needed.
]]
function WeightedTablesUtil.new(rng: Random?): WTUInstance
	local rand     = rng or Random.new()
	local registry: { [string]: LootTable } = {}

	local function getLootTable(name: string): LootTable?
		local t = registry[name]
		if not t then
			warn(`WeightedTablesUtil: table "{name}" is not registered`)
			return nil
		end
		local copy: LootTable = {}
		for k, v in t do copy[k] = v end
		return copy
	end

	local function registerTable(name: string, t: LootTable): boolean
		if registry[name] then
			warn(`WeightedTablesUtil: duplicate table name "{name}" — ignoring new registration`)
			return false
		end
		local base: LootTable = {}
		for key, w in t do
			local intW = math.floor(w)
			if intW > 0 then base[key] = intW end
		end
		registry[name] = base
		return true
	end

	local function pick(name: string, luck: number?, luckFn: LuckFunction?): any
		local t = getLootTable(name)
		if not t or next(t) == nil then return nil end
		return WeightedTablesUtil.pickFrom(t, luck, luckFn, rand)
	end

	local function newNoDuplicatesPick(name: string, luck: number?, luckFn: LuckFunction?): PickFn
		local t = getLootTable(name)
		if not t then return function() return nil end end
		return WeightedTablesUtil.newNoDuplicatesPickFrom(t, luck, luckFn, rand)
	end

	return {
		registerTable       = registerTable,
		pick                = pick,
		newNoDuplicatesPick = newNoDuplicatesPick,
		getLootTable        = getLootTable,
		luckFunctions       = luckFunctions,
	}
end

return WeightedTablesUtil
