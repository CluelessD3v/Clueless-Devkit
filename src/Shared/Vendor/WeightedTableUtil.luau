--[[
    WeightedTableUtil (Shared)
    ==========================
    Author: Clueless_Dev (1761758398)
    Updated: 05/05/26

    Stateless weighted-pick utilities. Supports any key type (strings, tables,
    userdata). All state lives in the caller's table — the util holds nothing
    between calls.

    pick          -- single weighted pick from any table
    pickAndRemove -- picks one entry and removes it from the caller-owned pool
    luckFunctions -- shared luck modifier presets (rareBoost, commonSuppress, normalize)
]]

-- ==============================
-- Types
-- ==============================

export type LootTable = { [any]: number }

export type LuckContext = {
    weight      : number,
    luck        : number,
    minWeight   : number,
    maxWeight   : number,
    totalWeight : number,
    entryCount  : number,
}

export type LuckFunction = (context: LuckContext) -> number

-- ==============================
-- Luck Functions
-- ==============================

const luckFunctions: { [string]: LuckFunction } = {}

--[[
    rareBoost
    =========
    Boosts rare (lower-weight) entries. luck=1 is neutral, luck=2 gives full effect.
]]
function luckFunctions.rareBoost(ctx: LuckContext): number
    const range = ctx.maxWeight - ctx.minWeight
    if range <= 0 then return 0 end
    const rarityFactor = (ctx.maxWeight - ctx.weight) / range
    return ctx.maxWeight * rarityFactor * (ctx.luck - 1)
end

--[[
    commonSuppress
    ==============
    Suppresses common (higher-weight) entries. luck=1 is neutral.
]]
function luckFunctions.commonSuppress(ctx: LuckContext): number
    const range = ctx.maxWeight - ctx.minWeight
    if range <= 0 then return 0 end
    const commonFactor = (ctx.weight - ctx.minWeight) / range
    return -ctx.weight * commonFactor * (ctx.luck - 1)
end

--[[
    normalize
    =========
    Pushes all weights toward the average. luck=2 produces a flat distribution.
]]
function luckFunctions.normalize(ctx: LuckContext): number
    if ctx.entryCount <= 0 then return 0 end
    const avg = ctx.totalWeight / ctx.entryCount
    return (avg - ctx.weight) * (ctx.luck - 1)
end

-- ==============================
-- Internal Helpers
-- ==============================

const function applyLuck(t: LootTable, luck: number, luckFn: LuckFunction): LootTable
    local minW, maxW, total, count = math.huge, -math.huge, 0, 0
    for _, w in t do
        minW  = math.min(minW, w)
        maxW  = math.max(maxW, w)
        total += w
        count += 1
    end
    if count == 0 then return {} end

    const out: LootTable = {}
    for key, w in t do
        const offset = luckFn({
            weight      = w,
            luck        = luck,
            minWeight   = minW,
            maxWeight   = maxW,
            totalWeight = total,
            entryCount  = count,
        })
        out[key] = math.max(1, math.floor(w + offset))
    end
    return out
end

const function rawPick(t: LootTable, rng: Random): any
    local total = 0
    for _, w in t do total += w end
    if total <= 0 then return nil end

    const target = rng:NextNumber() * total
    local cumulative = 0
    for key, w in t do
        cumulative += w
        if cumulative >= target then return key end
    end
    return nil
end

-- ==============================
-- API
-- ==============================

const defaultRng = Random.new()

const WeightedTableUtil = {}

WeightedTableUtil.luckFunctions = luckFunctions

--[[
    pick
    ====
    Single weighted pick from a LootTable. Does not modify the table.

    @param t      : LootTable     -- table to pick from
    @param luck   : number?       -- luck multiplier (1 = neutral, omit to skip)
    @param luckFn : LuckFunction? -- which luck modifier to apply
    @param rng    : Random?       -- shared RNG; a fresh one is used if omitted

    @return : any -- the picked key, or nil if the table is empty
]]
function WeightedTableUtil.pick(t: LootTable, luck: number?, luckFn: LuckFunction?, rng: Random?): any
    if next(t) == nil then return nil end
    const rand      = rng or defaultRng
    const effective = (luck and luckFn and luck ~= 1) and applyLuck(t, luck, luckFn) or t
    return rawPick(effective, rand)
end

--[[
    pickAndRemove
    =============
    Picks one entry from `pool` and removes it in place. The caller is responsible
    for passing a mutable copy when the source table should stay intact. Call in a
    loop to draw without replacement — the shrinking pool is the state.

    @param pool   : LootTable     -- mutable pool; picked entry is removed in place
    @param luck   : number?       -- luck multiplier (1 = neutral, omit to skip)
    @param luckFn : LuckFunction? -- which luck modifier to apply
    @param rng    : Random?       -- shared RNG; a fresh one is used if omitted

    @return : any -- the picked key, or nil if the pool is empty
]]
function WeightedTableUtil.pickAndRemove(pool: LootTable, luck: number?, luckFn: LuckFunction?, rng: Random?): any
    if next(pool) == nil then return nil end
    const rand      = rng or defaultRng
    const effective = (luck and luckFn and luck ~= 1) and applyLuck(pool, luck, luckFn) or pool
    const picked    = rawPick(effective, rand)
    if picked ~= nil then pool[picked] = nil end
    return picked
end

--[[
    dropChance
    ==========
    Returns the probability (0–1) that `entry` is picked from `t`.

    @param t      : LootTable     -- the table to evaluate against
    @param entry  : any           -- the key whose chance to compute
    @param luck   : number?       -- luck multiplier; omit for raw odds
    @param luckFn : LuckFunction? -- which luck modifier to apply

    @return : number -- probability in [0, 1], or 0 if entry is absent or table is empty
]]
function WeightedTableUtil.dropChance(t: LootTable, entry: any, luck: number?, luckFn: LuckFunction?): number
    const effective = (luck and luckFn and luck ~= 1) and applyLuck(t, luck, luckFn) or t
    const weight    = effective[entry]
    if not weight then return 0 end
    local total = 0
    for _, w in effective do total += w end
    if total <= 0 then return 0 end
    return weight / total
end

return WeightedTableUtil
