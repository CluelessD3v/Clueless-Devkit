--!strict
--[[
    SFX (Client)
    ============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    SFX plays audio on the client. Say you're picking a horn for your
    car. In the shop you just want to hear what it sounds like. Out on
    the road you also want to hear which car honked.

    In Studio, put an AudioPlayer named Horn in a Sounds folder under
    your Controller. Set its Asset, leave AutoPlay off and adjust Volume
    to taste. SFX takes care of the wiring.

        const SFX = Devkit.SFX
        const sounds = script.Sounds

        SFX.play(sounds.Horn)         -- Preview in the shop
        SFX.playAt(sounds.Horn, car)  -- Honk while driving

    How you hear it
    ===============
    An AudioPlayer reads the clip. A Wire carries the audio to another
    object. For the preview, SFX wires a copy of Horn straight to the
    AudioDeviceOutput, so moving the camera makes no difference.

    On the road, SFX wires the copy to an AudioEmitter on the car.
    Think of the emitter as a speaker and the AudioListener on your
    camera as a microphone. The listener picks up the horn in 3D and
    a second Wire carries what it hears to the output. Drive past the
    camera and you'll hear the horn go from one side to the other.

    This project sets SoundService.DefaultListenerLocation to Camera.
    If you bring SFX into another place and only the preview works,
    check that setting. Camera and Character both let Roblox set up
    the listener and its output for you.

    Both calls play for you alone. For another driver to hear the
    horn, their client needs to call playAt too.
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

--[=[
    @client

    SFXParams
    =========

    Use the AudioPlayer in Studio for the usual sound. Pass volume,
    pitch or looping to override Volume, PlaybackSpeed or Looping for
    one play. A pitch of 2 plays the clip at double speed, so it also
    finishes in half the time. Use an AudioPitchShifter in effects
    if you want to change pitch without changing the duration.

    volumeVariance and pitchVariance pick a new value once per play.
    With volume = 0.5 and volumeVariance = 0.1, the volume lands
    between 0.45 and 0.55. Both variances take a fraction from 0 up
    to, but excluding, 1.

    SFX copies the player and each effect when you play the clip.
    Changing the originals affects the next play. To hear a change
    while a clip is playing, see the distance curve in SFX.emitter.
]=]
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

    Use play for sounds you want to hear equally well wherever you
    are, like a click as you browse the shop.

    For a little variety, put several AudioPlayers in a folder named
    Clicks. Each time you call play, SFX picks one of its direct
    children at random. Two quick clicks can overlap.

        SFX.play(sounds.Clicks, {
            excludeLast = 2,
            excludeNames = { Confirm = true },
            pitchVariance = 0.1,
        })

    This reserves Confirm for purchases and avoids the last two picks
    from Clicks. If that leaves no choices, the least recent clip wins.
    Confirm stays out either way. The folder needs at least one clip
    you haven't ruled out by name.

    @return Stop -- Call it to cut the sound short. A clip that finishes
        cleans itself up. SFX gives up after 15 seconds if it never loads.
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

    Pass the car to keep the horn with it as it moves. Pass a position
    to leave the sound behind, as you would for a tire hitting a pothole.

        SFX.playAt(sounds.Thump, wheel.Position)

    Suppose the car is inside a garage. Set up an AudioEqualizer named
    Muffled and an AudioReverb named Garage in an Effects folder under
    the Controller. Turn down the high frequencies on Muffled.

        const effects = script.Effects
        SFX.playAt(sounds.Horn, car, {
            effects = { effects.Muffled, effects.Garage },
        })

    The equalizer softens the horn before the reverb adds the sound
    of the room. SFX wires the effects in list order, then connects
    the last one to the emitter. Pass effects explicitly. SFX doesn't
    keep children of the original AudioPlayer.

    @param target -- A Vector3 or CFrame stays put. A BasePart, Attachment
        or Model takes the emitter with it.
    @return Stop -- Stops this play and removes its temporary emitter.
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

    The engine and horn can share one AudioEmitter. This lets you
    change how far you can hear the car while the engine is running.

        const speaker = SFX.emitter(car)
        bin.speaker = speaker.destroy
        const stopEngine = speaker.play(sounds.Engine, { looping = true })

    speaker.instance is the live AudioEmitter. Give it a distance
    curve to tell Roblox how loud the car should be as you move away.
    The keys are distances in studs. The values multiply the volume.

        speaker.instance:SetDistanceAttenuation({
            [10] = 1,
            [40] = 0.5,
            [80] = 0,
        })
        speaker.play(sounds.Horn)

    The engine keeps playing. Both sounds now play at full volume
    within 10 studs, fade to half at 40 and fall silent at 80. Change
    the curve again to adjust both without restarting either one.

    Call stopEngine() to leave the horn playing. Each play gives you
    a stop function, not a handle to the playing AudioPlayer. If you
    need to vary PlaybackSpeed with engine RPM, wire an AudioPlayer
    you control to speaker.instance yourself.

    @return ISFXEmitter -- Keep speaker.destroy in the car's cleanup bin.
        It removes the emitter and stops all clips started by speaker.play.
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
