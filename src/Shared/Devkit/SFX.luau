--!strict
--[[
    SFX (Client)
    ============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Play an AudioPlayer or pick one from a folder. A footstep should
    stay where your foot landed. An engine should follow the car.

        const SFX = Devkit.SFX
        SFX.play(sounds.Click)
        SFX.playAt(sounds.Grass, foot.Position, { excludeLast = 2 })
        bin.engine = SFX.playAt(sounds.Engine, car, { looping = true })

    Each call plays its own copy, so two footsteps can overlap.
    One-shots clean themselves up. Call the returned function to stop
    early, or keep it in a cleanup bin for as long as you need the sound.
]]

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")
const SoundService = game:GetService("SoundService")
const Workspace = game:GetService("Workspace")

const CleanupUtil = require(script.Parent.CleanupUtil)

export type SFXSource = AudioPlayer | Folder
export type SFXTarget = Vector3 | CFrame | BasePart | Attachment | Model
export type SFXEffect = AudioChorus | AudioCompressor | AudioDistortion | AudioEcho
    | AudioEqualizer | AudioFader | AudioFilter | AudioFlanger | AudioGate
    | AudioLimiter | AudioPitchShifter | AudioReverb | AudioTremolo

export type SFXParams = {
    volume: number?,
    pitch: number?,
    volumeVariance: number?,
    pitchVariance: number?,
    looping: boolean?,
    excludeLast: number?,
    excludeNames: { [string]: boolean }?,
    effects: { SFXEffect }?,
}

-- The engine gives each effect its own self type for the same two methods.
type EffectPins = {
    read GetInputPins: (self: EffectPins) -> { string },
    read GetOutputPins: (self: EffectPins) -> { string },
}

type Stop = () -> ()
export type ISFXEmitter = {
    read instance: AudioEmitter,
    read play: (source: SFXSource, params: SFXParams?) -> Stop,
    read destroy: Stop,
}

type Bank = {
    plays: number,
    last: { [AudioPlayer]: number },
}

const LOAD_TIMEOUT = 15
const random = Random.new()
const banks: { [Folder]: Bank } = setmetatable({}, { __mode = "k" })
const SFX = {}

--[=[
    @client
    @private

    pick
    ====

    A bank remembers plays on this client. If the requested history
    rules out every clip, take the least recent one. Names you explicitly
    excluded stay out of the draw, even in a folder with one clip.
]=]
const function pick(source: SFXSource, params: SFXParams): AudioPlayer
    if source:IsA("AudioPlayer") then
        return source
    end
    assert(source:IsA("Folder"), "[SFX] expected an AudioPlayer or Folder")
    const exclude = params.excludeLast or 0
    assert(exclude >= 0 and exclude % 1 == 0, "[SFX] excludeLast must be a nonnegative integer")

    local bank = banks[source]
    if not bank then
        const history: { [AudioPlayer]: number } = setmetatable({}, { __mode = "k" })
        bank = { plays = 0, last = history }
        banks[source] = bank
    end

    const choices: { AudioPlayer } = {}
    local oldest: AudioPlayer? = nil
    local earliest = math.huge
    for _, clip in source:GetChildren() do
        if not clip:IsA("AudioPlayer") or (params.excludeNames and params.excludeNames[clip.Name]) then
            continue
        end
        const last = bank.last[clip] or -math.huge
        if bank.plays - last >= exclude then
            table.insert(choices, clip)
        elseif last < earliest then
            earliest, oldest = last, clip
        end
    end

    const selected = if #choices > 0 then choices[random:NextInteger(1, #choices)] else oldest
    assert(selected, `[SFX] No eligible AudioPlayer in {source:GetFullName()}`)
    bank.plays += 1
    bank.last[selected] = bank.plays
    return selected
end

--[=[
    @client
    @private

    output
    ======

    The template uses SoundService's camera listener. Reuse its output
    for UI sounds. A click can arrive before the listener is ready, so
    keep one local output in that case.
]=]
const function output(): AudioDeviceOutput
    for _, child in SoundService:GetChildren() do
        if child:IsA("AudioDeviceOutput") and (not child.Player or child.Player == Players.LocalPlayer) then
            return child
        end
    end
    const device = Instance.new("AudioDeviceOutput")
    device.Name = "SFXOutput"
    device.Player = Players.LocalPlayer
    device.Parent = SoundService
    return device
end

--[=[
    @client
    @private

    place
    =====

    An emitter follows its parent. Give a fixed location its own attachment
    on Terrain. Only that attachment belongs to us, never the car or foot
    the caller passed in.
]=]
const function place(target: SFXTarget): (AudioEmitter, Instance)
    if typeof(target) == "Vector3" or typeof(target) == "CFrame" then
        const anchor = Instance.new("Attachment")
        anchor.Name = "SFXAnchor"
        anchor.Parent = Workspace.Terrain
        anchor.WorldCFrame = if typeof(target) == "Vector3" then CFrame.new(target) else target
        const emitter = Instance.new("AudioEmitter")
        emitter.Parent = anchor
        return emitter, anchor
    end

    assert(target:IsA("Attachment") or target:IsA("BasePart") or target:IsA("Model"),
        "[SFX] expected an Attachment, BasePart, Model, Vector3 or CFrame")
    const emitter = Instance.new("AudioEmitter")
    emitter.Parent = target
    return emitter, emitter
end

const function vary(base: number, spread: number?, maximum: number): number
    assert(base >= 0 and base <= maximum, `[SFX] expected a value between 0 and {maximum}`)
    if not spread or spread == 0 then
        return base
    end
    assert(spread > 0 and spread < 1, "[SFX] variance must be between 0 (inclusive) and 1 (exclusive)")
    return math.min(maximum, base * random:NextNumber(1 - spread, 1 + spread))
end

const function wire(player: AudioPlayer, from: Instance, to: Instance)
    const link = Instance.new("Wire")
    link.SourceInstance = from
    link.TargetInstance = to
    link.Parent = player
end

--[=[
    @client
    @private

    start
    =====

    Own the player, its wires and its effects together. A temporary
    emitter goes away with the clip. A shared emitter can keep playing
    its other clips when this one stops.
]=]
const function start(
    source: SFXSource,
    params: SFXParams?,
    destination: AudioEmitter | AudioDeviceOutput,
    placement: Instance?
): Stop
    const bin: CleanupUtil.RCleanupBin = { placement = placement }
    local stopped = false

    const function stop()
        if stopped then
            return
        end
        stopped = true
        CleanupUtil.empty(bin)
    end

    const function play()
        const settings: SFXParams = params or {}
        const template = pick(source, settings)
        assert(template.Archivable, `[SFX] {template.Name} must be archivable`)
        assert(template.Asset ~= "", `[SFX] {template.Name} has no audio asset`)

        const player = template:Clone()
        bin.player = player
        player:ClearAllChildren()
        player.AutoPlay = false
        player.AutoLoad = true
        player.TimePosition = player.PlaybackRegion.Min
        player.Volume = vary(settings.volume or template.Volume, settings.volumeVariance, 10)
        const pitch = settings.pitch or template.PlaybackSpeed
        assert(pitch > 0, "[SFX] pitch must be positive")
        player.PlaybackSpeed = vary(pitch, settings.pitchVariance, 20)
        if settings.looping ~= nil then
            player.Looping = settings.looping
        end

        local tail: Instance = player
        if settings.effects then
            for _, effect in settings.effects do
                assert(effect.Archivable, `[SFX] {effect.Name} must be archivable`)
                const pins = effect :: EffectPins
                assert(table.find(pins:GetInputPins(), "Input") and table.find(pins:GetOutputPins(), "Output"),
                    `[SFX] {effect.Name} needs both Input and Output pins`)
                const copy = effect:Clone()
                copy:ClearAllChildren()
                copy.Parent = player
                wire(player, tail, copy)
                tail = copy
            end
        end
        wire(player, tail, destination)
        player.Parent = destination
        if placement then
            -- The temporary emitter now owns the whole playback tree.
            bin.player = nil
        end

        bin.destroying = player.Destroying:Connect(function()
            if not stopped then
                bin.player = nil
                stop()
            end
        end)
        bin.ended = player.Ended:Connect(stop)
        bin.stopped = player:GetPropertyChangedSignal("IsPlaying"):Connect(function()
            if not player.IsPlaying then
                stop()
            end
        end)

        -- A failed load never reaches Ended. Only time out the load, so
        -- a long clip, a loop or a slower playback speed can run normally.
        if not player.IsReady then
            bin.timeout = task.delay(LOAD_TIMEOUT, function()
                bin.timeout = nil
                if not player.IsReady then
                    stop()
                end
            end)
            bin.loaded = player:GetPropertyChangedSignal("IsReady"):Connect(function()
                if player.IsReady then
                    CleanupUtil.cleanKeys(bin, "timeout", "loaded")
                end
            end)
        end
        player:Play()
    end

    const ok, err = pcall(play)
    if not ok then
        stop()
        error(err, 0)
    end
    return stop
end

--[=[
    @client
    @tag Cleanup

    play
    ====

    Play directly through the local output. Pass a folder to pick from
    its AudioPlayer children. Volume and pitch default to the template's
    Volume and PlaybackSpeed. Variance is a fraction: 0.1 varies that
    setting by up to 10 percent either way.

        SFX.play(sounds.Click)
        SFX.play(sounds.CoinDrops, { excludeLast = 2, pitchVariance = 0.1 })

    @return Stop -- Safe to call after the clip finishes.
]=]
function SFX.play(source: SFXSource, params: SFXParams?): Stop
    assert(RunService:IsClient(), "[SFX.play] call this on the client")
    return start(source, params, output(), nil)
end

--[=[
    @client
    @tag Cleanup

    playAt
    ======

    A Vector3 or CFrame stays where you put it. Pass a part, attachment
    or model to follow it. Each playback gets its own copies of the
    effects, wired in the order you supply them.

        SFX.playAt(sounds.Bell, tower, {
            effects = { effects.Muffled, effects.CavernReverb },
        })

    @return Stop -- Stops the clip and removes its temporary emitter.
]=]
function SFX.playAt(source: SFXSource, target: SFXTarget, params: SFXParams?): Stop
    assert(RunService:IsClient(), "[SFX.playAt] call this on the client")
    const destination, placement = place(target)
    return start(source, params, destination, placement)
end

--[=[
    @client
    @tag Cleanup

    emitter
    =======

    Keep one emitter when several sounds come from the same place.
    You can tune its distance curve on speaker.instance. Stopping one
    clip leaves the others alone.

        const speaker = SFX.emitter(car)
        bin.speaker = speaker.destroy
        speaker.play(sounds.Engine, { looping = true })
        speaker.play(sounds.Horn)

    @return ISFXEmitter -- Call destroy to stop every clip and remove the emitter.
]=]
function SFX.emitter(target: SFXTarget): ISFXEmitter
    assert(RunService:IsClient(), "[SFX.emitter] call this on the client")
    const destination, placement = place(target)

    const function play(source: SFXSource, params: SFXParams?): Stop
        assert(destination.Parent, "[SFX.emitter] emitter was destroyed")
        return start(source, params, destination, nil)
    end

    const function destroy()
        placement:Destroy()
    end

    return table.freeze({ instance = destination, play = play, destroy = destroy })
end

return SFX
