--!strict
--[[
    Devkit (Shared)
    ===============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    Shared utilities, lifecycle bootstrapping, and public types.
]]

const RunService = game:GetService("RunService")

const CleanupUtil = require(script.CleanupUtil)
const FAH = require(script.FAH)
const Grids = require(script.Grids)
const LineUtil = require(script.LineUtil)
const NamedSignal = require(script.NamedSignal)
const NoiseUtil = require(script.NoiseUtil)
const NumberFormatUtil = require(script.NumberFormatUtil)
const Observable = require(script.Observable)
const ObservableUtil = require(script.ObservableUtil)
const ObservableValue = require(script.ObservableValue)
const OffsetCamera = require(script.OffsetCamera)
const PathUtil = require(script.PathUtil)
const PointingBeam = require(script.PointingBeam)
const ProfileLoader = require(script.ProfileLoader)
const RichText = require(script.RichText)
const SFX = require(script.SFX)
const SonaSpringUtil = require(script.SonaSpringUtil)
const SpatialQueryUtil = require(script.SpatialQueryUtil)
const SpringInstance = require(script.SpringInstance)
const Stat = require(script.Stat)
const StateMachine = require(script.StateMachine)
const TableUtil = require(script.TableUtil)
const TextPlus = require(script.TextPlus)
const Tween = require(script.Tween)
const Typewriter = require(script.Typewriter)
const UICutout = require(script.UICutout)
const View = require(script.View)
const WeightedTableUtil = require(script.WeightedTableUtil)

export type RCleanupBin = CleanupUtil.RCleanupBin
export type IReadable<T> = Observable.IReadable<T>
export type ISource<T> = Observable.ISource<T>
export type IObservable<T> = ObservableUtil.IObservable<T>

export type AttributeName =
	number | string | boolean | NumberRange | ColorSequence | NumberSequence
| CFrame | Vector3 | Vector2 | UDim2 | UDim | Font | Rect | BrickColor | Color3


export type BaseR15Rig = {
	Humanoid: Humanoid,
	HumanoidRootPart: BasePart,
	Head: BasePart,
	UpperTorso: BasePart,
	LowerTorso: BasePart,
	LeftUpperArm: BasePart,
	LeftLowerArm: BasePart,
	LeftHand: BasePart,
	RightUpperArm: BasePart,
	RightLowerArm: BasePart,
	RightHand: BasePart,
	LeftUpperLeg: BasePart,
	LeftLowerLeg: BasePart,
	LeftFoot: BasePart,
	RightUpperLeg: BasePart,
	RightLowerLeg: BasePart,
	RightFoot: BasePart,
} & Model


-- Model groupings with a rootPart are commonly known as "assemblies"
export type BaseAssembly = {RootPart: BasePart} & Model

export type SoundConfig = {
	id: string,
	timePosition: number?,
	volume: number?
}

export type MigrationCallback = ProfileLoader.MigrationCallback
export type ProfileLoaderInfo<T> = ProfileLoader.ProfileLoaderInfo<T>

-- The game supplies the session implementation. If a session ends
-- before PlayerRemoving, notify bootstrap so it can release the bins.
export type IPlayerLoader<T> = {
    read load: (player: Player, ended: (() -> ())?) -> T?,
    read unload: (player: Player) -> (),
}

export type ClientRequest<T> = (loaded: (data: T) -> ()) -> ()

type PlayerHook<T> = {
    path: string,
    run: (player: Player, data: T, bin: RCleanupBin) -> (),
}

export type Lifecycle<F, T = unknown> = {
    onInit: ((flags: F) -> ())?,
    onReady: ((flags: F) -> ())?,
    onPlayerLoaded: ((player: Player, data: T, bin: RCleanupBin) -> ())?,
    [string]: any,
}

export type ClientLifecycle<F, T> = {
    onInit: ((flags: F) -> ())?,
    onReady: ((flags: F) -> ())?,
    onPlayerLoaded: ((data: T) -> ())?,
    [string]: any,
}

export type Connection<Signature = () -> ()> = NamedSignal.Connection<Signature>
export type Signal<Signature = (...unknown) -> ()> = NamedSignal.Signal<Signature>
export type GenericSignal<Params...> = NamedSignal.GenericSignal<Params...>
export type Spring<T> = SonaSpringUtil.Spring<T>
export type SpringCFrame = SonaSpringUtil.SpringCFrame
export type SpringColor3 = SonaSpringUtil.SpringColor3
export type SpringUDim2 = SonaSpringUtil.SpringUDim2
export type Size = SpatialQueryUtil.Size
export type PositionResolver<T> = SpatialQueryUtil.PositionResolver<T>
export type Querier = SpatialQueryUtil.Querier
export type Zone = SpatialQueryUtil.Zone
export type TypewriterParams = Typewriter.TypewriterParams
export type UICutoutParams = UICutout.UICutoutParams
export type ViewState = View.ViewState
export type ViewParams<O... = (), C... = ()> = View.ViewParams<O..., C...>
export type IView<O... = (), C... = ()> = View.IView<O..., C...>

export type QueryRow = FAH.QueryRow
export type QueryResult = FAH.QueryResult
export type CustomFont = TextPlus.CustomFont
export type TextOptions = TextPlus.Options

export type Cleanup = Tween.Cleanup
export type PropertyTable = Tween.PropertyTable
export type SpringInfo = SpringInstance.SpringInfo
export type TweenInfo = Tween.TInfo
export type Grid = Grids.Grid
export type RBezierPath = LineUtil.RBezierPath
export type FbmArgs = NoiseUtil.FbmArgs
export type ClockFormat = NumberFormatUtil.ClockFormat
export type ObservableValue<T> = Observable.ObservableValue<T>
export type RWaypoint = PathUtil.RWaypoint
export type WaypointParams = PathUtil.WaypointParams
export type MoveDestination = PathUtil.MoveDestination
export type MoveFinishedReason = PathUtil.MoveFinishedReason
export type MoveParams = PathUtil.MoveParams
export type FollowPathParams = PathUtil.FollowPathParams
export type ROffsetCameraSettings = OffsetCamera.ROffsetCameraSettings
export type BeamSource = PointingBeam.BeamSource
export type BeamTarget = PointingBeam.BeamTarget
export type BeamParams = PointingBeam.BeamParams
export type SFXSource = SFX.SFXSource
export type SFXTarget = SFX.SFXTarget
export type SFXEffect = SFX.SFXEffect
export type SFXParams = SFX.SFXParams
export type ISFXEmitter = SFX.ISFXEmitter
export type StatModifierInfo = Stat.StatModifierInfo
export type IStat = Stat.IStat
export type RichTextParams = RichText.RichTextParams
export type RichTextStrokeParams = RichText.StrokeParams
export type RichTextMarkParams = RichText.MarkParams
export type FollowerFsm<C, V, A... = ()> = StateMachine.FollowerFsm<C, V, A...>
export type DriverFsm<C, V, A... = ()> = StateMachine.DriverFsm<C, V, A...>
export type State<S> = StateMachine.State<S>
export type States<C, M> = StateMachine.States<C, M>
export type IStateScope<M> = StateMachine.IScope<M>
export type IStateMachine<M> = StateMachine.IMachine<M>
export type StateSource<V, A... = ()> = StateMachine.StateSource<V, A...>
export type RandomFn = TableUtil.RandomFn
export type LootTable = WeightedTableUtil.LootTable
export type LuckContext = WeightedTableUtil.LuckContext
export type LuckFunction = WeightedTableUtil.LuckFunction

const Devkit = {
    AnimationUtil = require(script.AnimationUtil),
    CameraShakeUtil = require(script.CameraShakeUtil),
    CleanupUtil = CleanupUtil,
    DeltaCompress = require(script.DeltaCompress),
    FAH = FAH,
    Grids = Grids,
    Iris = require(script.Iris),
    LineUtil = LineUtil,
    NamedSignal = NamedSignal,
    NoiseUtil = NoiseUtil,
    NumberFormatUtil = NumberFormatUtil,
    Observable = Observable,
    ObservableUtil = ObservableUtil,
    ObservableValue = ObservableValue,
    PathUtil = PathUtil,
    ProfileLoader = ProfileLoader,
    ResumeAfter = require(script.ResumeAfter),
    RichText = RichText,
    SonaSpringUtil = SonaSpringUtil,
    SpatialQueryUtil = SpatialQueryUtil,
    SpringInstance = SpringInstance,
    Stat = Stat,
    StateMachine = StateMachine,
    TableUtil = TableUtil,
    Tagged = require(script.Tagged),
    TextPlus = TextPlus,
    Tween = Tween,
    Typewriter = Typewriter,
    WeightedTableUtil = WeightedTableUtil,
}

if RunService:IsClient() then
    --[=[
        @client

        SFX
        ===

        Use the same AudioPlayer for a menu preview and the sound
        you hear in the world. SFX makes a copy each time.

            Devkit.SFX.play(sounds.Horn)
            Devkit.SFX.playAt(sounds.Horn, car)

        Use SFX.emitter(car) to change how far you can hear the car
        while it's moving. See SFX.luau for the Studio setup and wiring.
    ]=]
    Devkit.SFX = SFX
    Devkit.PointingBeam = PointingBeam

    --[=[
        @client

        OffsetCamera
        ============

        Call Devkit.OffsetCamera.enable() to look over your shoulder.
        Keep Devkit.OffsetCamera.disable in the controller's cleanup bin.
        See OffsetCamera/init.luau for zoom, side and turn settings.
    ]=]
    Devkit.OffsetCamera = OffsetCamera
    Devkit.UICutout = UICutout
    Devkit.View = View

    --[=[
        @client

        Prisma
        ======

        Use Prisma.Emit for a single burst or Prisma.newEmitter for
        something that lasts, like dust behind a moving cart.

        Keep the cleanup function in your bin. The emitter itself is a
        table, so CleanupUtil would treat it as another bin.

            const emitter = Devkit.Prisma.newEmitter({ Adornee = cart, Rate = 10 })
            bin.dust = function()
                emitter:Destroy()
            end
    ]=]
    Devkit.Prisma = require(script.Prisma)

    const UserInputService = game:GetService("UserInputService")
    const preferredInput = Observable.new<<Enum.PreferredInput>>(UserInputService.PreferredInput)

    --[=[
        @client

        preferredInput
        ==============

        Read `Value` to pick the right button prompts when a menu opens.
        Listen to `Changed` to swap them if the player switches input methods.
        The menu owns its connection. Devkit keeps the observable for the session.
    ]=]
    Devkit.preferredInput = preferredInput

    UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
        preferredInput.Value = UserInputService.PreferredInput
    end)
end

--[=[
    getFeatureModules
    =================

    Gather the entry points you'll pass to `bootstrap`. Each folder can
    hold a feature and any number of smaller features. Once we reach a
    ModuleScript, its children belong to that module.

    If Plots has to initialize before ItemPlacement, give Plots.Service
    an `Order` of -1. Lower numbers go first. The default is 0, and ties
    go by folder path.

        const services = Devkit.getFeatureModules(ServerStorage.Game, "Service")
        Devkit.bootstrap(services, {})
]=]
function Devkit.getFeatureModules(root: Instance, entryName: "Service" | "Controller"): {ModuleScript}
    type Entry = { module: ModuleScript, order: number, path: string }
    const entries: {Entry} = {}

    const function visit(folder: Instance, path: string)
        const names: { [string]: boolean } = {}
        for _, child in folder:GetChildren() do
            const name = child.Name
            assert(not names[name], `[Bootstrap] Duplicate child {child:GetFullName()}`)
            names[name] = true

            if name == "Service" or name == "Controller" then
                assert(child:IsA("ModuleScript"), `[Bootstrap] {child:GetFullName()} must be a ModuleScript`)
                const order = child:GetAttribute("Order")
                assert(order == nil or type(order) == "number", `[Bootstrap] {child:GetFullName()}.Order must be a number`)
                if name == entryName then
                    table.insert(entries, { module = child, order = order or 0, path = path })
                end
            elseif child:IsA("Folder") then
                visit(child, `{path}/{name}`)
            end
        end
    end

    visit(root, "")
    table.sort(entries, function(a: Entry, b: Entry)
        return if a.order == b.order then a.path < b.path else a.order < b.order
    end)

    const modules: {ModuleScript} = {}
    for i, entry in entries do
        modules[i] = entry.module
    end
    return modules
end

--[=[
    @private
    @yields

    callLifecycleHook
    =================

    Every feature uses the same two module names. Keep the full path
    alongside the original error so you can tell which hook failed.
]=]
const function callLifecycleHook<A...>(hookName: string, path: string, fn: (A...) -> (), ...: A...)
    const ok, err = pcall(fn, ...)
    if not ok then
        const firstLine = tostring(err):match("([^\n]+)") or tostring(err)
        error(`[Bootstrap] {path}.{hookName} failed - {firstLine}`, 0)
    end

    if hookName == "onReady" then
        print(`{path}.onReady finished`)
    end
end

--[=[
    @private
    @server

    startPlayers
    ============

    Connecting before enumerating covers players who joined during
    onInit. Claim each player before load yields, since the join event
    and the initial scan can both see them.
]=]
const function startPlayers<T>(loader: IPlayerLoader<T>, hooks: {PlayerHook<T>})
    const Players = game:GetService("Players")
    const active: { [Player]: { RCleanupBin } } = {}

    const function remove(player: Player, ended: boolean?)
        const bins = active[player]
        if not bins then
            return
        end
        active[player] = nil
        if not ended then
            loader.unload(player)
        end
        for _, bin in bins do
            const ok, err = pcall(CleanupUtil.empty, bin)
            if not ok then
                warn(`[Bootstrap] Cleanup failed for {player.UserId}: {err}`)
            end
        end
    end

    const function join(player: Player)
        if active[player] or player.Parent ~= Players then
            return
        end
        const bins: { RCleanupBin } = {}
        active[player] = bins
        const ok, data = pcall(loader.load, player, function()
            if active[player] == bins then
                remove(player, true)
            end
        end)

        if active[player] ~= bins then
            return
        end
        if not ok or data == nil or player.Parent ~= Players then
            remove(player)
            if player.Parent == Players then
                player:Kick("Your data couldn't be loaded. Please rejoin.")
            end
            if not ok then
                error(`[Bootstrap] Failed to load {player.UserId}: {data}`, 0)
            end
            return
        end

        for _, hook in hooks do
            if active[player] ~= bins then
                break
            end
            -- A yielding hook must stop on leave. Keep the thread outside
            -- the bin the feature can empty and reuse on its own.
            const bin: RCleanupBin = {}
            const thread = coroutine.create(callLifecycleHook)
            table.insert(bins, { thread, bin })
            task.spawn(thread, "onPlayerLoaded", hook.path, hook.run, player, data, bin)
        end
    end

    -- The loader owns in-flight reads. Let join finish its session check
    -- after unload, even if the player leaves while load is yielding.
    const session: RCleanupBin = {}
    Observable.Lifecycle.player(session, function(bin, player)
        bin.unload = function()
            remove(player)
        end
        task.spawn(join, player)
    end)
end

--[=[
    @yields

    bootstrap
    =========

    Requires each module in order and waits for its optional `onInit` to
    finish before loading the next one. A module with the `Enabled` attribute
    set to false is skipped.

    Once every module has initialized, each `onReady` runs in its own thread.
    For example, a round loop can wait for players while other modules start.
    If another module needs something at startup, set it up in `onInit`.

    After starting the hooks, bootstrap starts loading players. Each
    service gets onPlayerLoaded(player, data, bin) once per session.
    The services share data, but each owns its bin. Leaving or losing
    the session stops unfinished hooks and empties those bins.

    Controllers get onPlayerLoaded(snapshot) once for the local player.
    Neither side waits for another feature's onReady to finish. A failed
    require or onInit stops startup; later hooks run independently.

    @param flags -- Passed unchanged to onInit and onReady.
    @param players -- Optional. Pass the server loader, or a client
        function that requests a snapshot after listeners are ready.
        Without it, bootstrap never starts a player lifecycle.
]=]
function Devkit.bootstrap<F, T>(modules: {ModuleScript}, flags: F, players: (IPlayerLoader<T> | ClientRequest<T>)?)
    const loadModule: (ModuleScript) -> unknown = require
    const loaded: { { mod: Lifecycle<F, T>, path: string } } = {}

    for _, moduleScript in modules do
        const path = moduleScript:GetFullName()
        if moduleScript:GetAttribute("Enabled") == false then
            warn(`[Bootstrap] {path} is disabled - skipping`)
            continue
        end

        const required = loadModule(moduleScript)
        if type(required) == "table" then
            const mod = required :: Lifecycle<F, T>
            table.insert(loaded, { mod = mod, path = path })
            if mod.onInit then
                callLifecycleHook("onInit", path, mod.onInit, flags)
            end
        end
        print(`{path} initialized`)
    end

    print("All modules initialized!")
    for _, entry in loaded do
        if entry.mod.onReady then
            task.spawn(callLifecycleHook, "onReady", entry.path, entry.mod.onReady, flags)
        end
    end
    print("All onReady hooks started!")

    if not players then
        return
    end
    if type(players) == "function" then
        assert(RunService:IsClient(), "[Bootstrap] A snapshot request belongs on the client")
        local received = false
        players(function(data: T)
            if received then
                return
            end
            received = true
            for _, entry in loaded do
                const controller = (entry.mod :: any) :: ClientLifecycle<F, T>
                if controller.onPlayerLoaded then
                    task.spawn(callLifecycleHook, "onPlayerLoaded", entry.path, controller.onPlayerLoaded, data)
                end
            end
        end)
        return
    end

    assert(RunService:IsServer(), "[Bootstrap] A player loader belongs on the server")
    const hooks: { PlayerHook<T> } = {}
    for _, entry in loaded do
        if entry.mod.onPlayerLoaded then
            table.insert(hooks, { path = entry.path, run = entry.mod.onPlayerLoaded })
        end
    end
    startPlayers(players, hooks)
end

return Devkit
