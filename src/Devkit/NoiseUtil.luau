--[[
    NoiseUtil (Shared)
    ===================
    Author: Clueless_Dev (1761758398)
    Updated: 30/05/26

    Perlin noise and Fractal Brownian Motion helpers for procedural generation.
    Inspired by The Book of Shaders (https://thebookofshaders.com/13/).
    All outputs are normalized to [0, 1].
]]

export type FbmArgs = {
    amplitude  : number?,
    frequency  : number?,
    octaves    : number?,
    lacunarity : number?,
    gain       : number?,
}

type VectorLike = Vector2 | Vector3 | Vector3int16

-- Vector2 uses (X, Y); Vector3 and Vector3int16 use (X, Z) to match world-space horizontal plane.
const function getCoords(pos: VectorLike): (number, number)
    if typeof(pos) == "Vector2" then
        const v = pos :: Vector2
        return v.X, v.Y
    end
    const v = pos :: any
    return v.X, v.Z
end

-- Clamps noise output to [-1, 1] then remaps to [0, 1].
const function normalizeNoise(v: number): number
    return (math.clamp(v, -1, 1) + 1) * 0.5
end

const NoiseUtil = {}

--[[
    sample
    ======
    Single-octave Perlin noise at the given position, normalized to [0, 1].

    @param pos : Vector2 | Vector3 | Vector3int16 -- sample point

    Vector2 maps to (X, Y); Vector3/Vector3int16 map to (X, Z).

    @return : number -- noise value in [0, 1]
]]
function NoiseUtil.sample(pos: VectorLike): number
    const x, z = getCoords(pos)
    return normalizeNoise(math.noise(x, z))
end

--[[
    fbm
    ===
    Fractal Brownian Motion — layers multiple octaves of Perlin noise to produce
    self-similar, natural-looking fields. Output is normalized to [0, 1].

    @param pos  : Vector2 | Vector3 | Vector3int16 -- sample point
    @param seed : number                           -- spatial offset; different seeds sample independent regions
    @param args : FbmArgs?                         -- optional tuning table (all fields optional)

    Defaults: amplitude=1, frequency=2, octaves=5, lacunarity=2, gain=0.5

    frequency is expressed in cycles per 100 studs when pos is a world-space Vector3.
    frequency=1 → one noise feature per 100 studs; frequency=2 → one per 50 studs.

    @return : number -- fbm value in [0, 1]
]]
function NoiseUtil.fbm(pos: VectorLike, seed: number, args: FbmArgs?): number
    const x, z = getCoords(pos)

    const cfg        = (args or {}) :: FbmArgs
    const amplitude  = cfg.amplitude  or 1
    const frequency  = cfg.frequency  or 2
    const octaves    = cfg.octaves    or 5
    const lacunarity = cfg.lacunarity or 2
    const gain       = cfg.gain       or 0.5
    const state      = {
        value  = 0,
        amp    = amplitude,
        freq   = frequency,
        maxAmp = 0,
    }

    -- Golden-ratio scaling keeps the seed offset irrational for any integer seed,
    -- preventing samples from landing on Perlin lattice points (where noise = 0).
    const seedX = seed * 1.6180339887
    const seedZ = seed * 2.6180339887

    for _ = 1, octaves do
        state.value  += state.amp * math.noise(x * state.freq / 100 + seedX, z * state.freq / 100 + seedZ)
        state.maxAmp += state.amp
        state.freq   *= lacunarity
        state.amp    *= gain
    end

    if state.maxAmp > 0 then
        state.value /= state.maxAmp
    end

    return normalizeNoise(state.value)
end

--[[
    ridgeFbm
    ========
    Ridged fBM for masks that need creases, veins, clumps, or carved paths.
    Unlike remapping a completed normalized fBM field, this applies the ridge
    transform per octave before accumulation:

        n = abs(n)
        n = 1 - n
        n = n * n

    @param pos  : Vector2 | Vector3 | Vector3int16 -- sample point
    @param seed : number                           -- spatial offset; different seeds sample independent regions
    @param args : FbmArgs?                         -- optional tuning table (all fields optional)

    Defaults match `fbm`: amplitude=1, frequency=2, octaves=5, lacunarity=2, gain=0.5

    @return : number -- ridged fBM value in [0, 1]
]]
function NoiseUtil.ridgeFbm(pos: VectorLike, seed: number, args: FbmArgs?): number
    const x, z = getCoords(pos)

    const cfg        = (args or {}) :: FbmArgs
    const amplitude  = cfg.amplitude  or 1
    const frequency  = cfg.frequency  or 2
    const octaves    = cfg.octaves    or 5
    const lacunarity = cfg.lacunarity or 2
    const gain       = cfg.gain       or 0.5
    const state      = {
        value  = 0,
        amp    = amplitude,
        freq   = frequency,
        maxAmp = 0,
    }

    -- Use the same irrational seed offsets as normal fBM so both functions
    -- can be swapped without accidentally sampling Perlin lattice seams.
    const seedX = seed * 1.6180339887
    const seedZ = seed * 2.6180339887

    for _ = 1, octaves do
        const sample = math.noise(x * state.freq / 100 + seedX, z * state.freq / 100 + seedZ)
        const ridge = (1 - math.abs(sample)) ^ 2

        state.value  += state.amp * ridge
        state.maxAmp += state.amp
        state.freq   *= lacunarity
        state.amp    *= gain
    end

    if state.maxAmp > 0 then
        state.value /= state.maxAmp
    end

    return math.clamp(state.value, 0, 1)
end

return NoiseUtil
