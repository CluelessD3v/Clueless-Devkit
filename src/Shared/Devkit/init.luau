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
const RichText = require(script.RichText)
const SonaSpringUtil = require(script.SonaSpringUtil)
const SpatialQueryUtil = require(script.SpatialQueryUtil)
const SpringInstance = require(script.SpringInstance)
const StateMachine = require(script.StateMachine)
const TableUtil = require(script.TableUtil)
const TextPlus = require(script.TextPlus)
const Tween = require(script.Tween)
const Typewriter = require(script.Typewriter)
const WeightedTableUtil = require(script.WeightedTableUtil)

export type RCleanupBin = CleanupUtil.RCleanupBin
export type ISource<T> = ObservableUtil.ISource<T>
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

-- ========================
-- Player Data
-- ========================

export type MigrationCallback = (data: {[string]: any}) -> ()

export type ProfileData = {
	Version             : number,
	totalTimePlayed     : number,
	timeSinceLastPlayed : number,
	coins               : number,
	bombs               : {[string]: number},
	cosmeticMaps        : {string},
	wins                : number,
	totalKills          : number,
	matchesPlayed       : number,
	dailyRewardIndex    : number,
	lastDailyClaimTime  : number,
	playtimeRewardIndex : number,
	shuffleCount        : number,
}

-- Structural subset of the ProfileStore session object — only the fields
-- PlayerDataService actually touches. Avoids depending on ProfileStore's
-- internal types directly.
export type Profile = {
	Data         : ProfileData,
	AddUserId    : (self: Profile, userId: number) -> (),
	Reconcile    : (self: Profile) -> (),
	EndSession   : (self: Profile) -> (),
	OnSessionEnd : RBXScriptSignal,
}



--[=[
	The shape a bootstrapped module *may* conform to.
	Both hooks are optional — a module can return literally anything,
	and the bootstrapper will just skip hooks it doesn't find.

	`F` is the flags type so callers get full autocomplete on `flags`
	inside their hooks without needing any casts.
]=]
export type Lifecycle<F> = {
	onInit: ((flags: F) -> ())?,
	onReady: ((flags: F) -> ())?,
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
export type Observable<T> = Observable.Observable<T>
export type RichTextParams = RichText.RichTextParams
export type RichTextStrokeParams = RichText.StrokeParams
export type RichTextMarkParams = RichText.MarkParams
export type FollowerFsm<C, V, A... = ()> = StateMachine.FollowerFsm<C, V, A...>
export type DriverFsm<C, V, A... = ()> = StateMachine.DriverFsm<C, V, A...>
export type State<S> = StateMachine.State<S>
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
    ResumeAfter = require(script.ResumeAfter),
    RichText = RichText,
    SonaSpringUtil = SonaSpringUtil,
    SpatialQueryUtil = SpatialQueryUtil,
    SpringInstance = SpringInstance,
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
    const preferredInput = Observable.new(UserInputService.PreferredInput, true)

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
	Wraps a hook call in pcall and re-raises with the original error line
	rather than a full traceback. The error string Luau produces already
	contains the source and line number, so we strip everything after the
	first newline to keep the message clean.

	@param hookName  string   -- "onInit" or "onReady", used in the prefix.
	@param modName   string   -- The ModuleScript name, for context.
	@param fn        function -- The hook to call.
	@param flags     F        -- Forwarded straight into the hook.
]=]
const function callLifecycleHook<F>(hookName: string, modName: string, fn: (flags: F) -> (), flags: F)
	const ok, err = pcall(fn, flags)
	if not ok then
		-- Luau error strings look like:  "Script:42: some message"
		-- We keep only the first line so the output stays readable.
		const firstLine = tostring(err):match("([^\n]+)") or tostring(err)
		error(`[Bootstrap] {modName}.{hookName} failed — {firstLine}`, 0)
		-- Level 0 means Luau won't append its own " - Script:N" suffix,
		-- because we already have the original location embedded in `firstLine`.
	end

	if hookName == "onReady" then
		print(`{modName}.onReady finished`)
	end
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

	`bootstrap` returns once all `onReady` hooks have started. An error in
	`require` or `onInit` stops bootstrap. An `onReady` error is reported
	in that hook's thread and the remaining hooks still start.

	@param flags -- Passed unchanged to both hooks.
]=]
function Devkit.bootstrap<F>(modules: {ModuleScript}, flags: F)
	const loadedPairs: { { mod: Lifecycle<F>, name: string } } = {}

	-- ── Pass 1: Require & onInit ─────────────────────────────────────────
	for _, moduleScript in modules do
		-- Attribute-gated opt-out (useful during development/testing)
		if moduleScript:GetAttribute("Enabled") == false then
			warn(`[Bootstrap] {moduleScript.Name} is disabled — skipping`)
			continue
		end

		const required: unknown = require(moduleScript)
		const name = moduleScript.Name

		if type(required) == "table" then
			const sysModule = required :: Lifecycle<F>
			table.insert(loadedPairs, { mod = sysModule, name = name })

			if sysModule.onInit then
				callLifecycleHook("onInit", name, sysModule.onInit, flags)
			end
		else
			-- Non-table returns are fine — just skip hook resolution.
			table.insert(loadedPairs, { mod = {} :: Lifecycle<F>, name = name })
		end

		print(`✓ {name} initialized`)
	end

	print("All modules initialized!")

	-- ── Pass 2: onReady ──────────────────────────────────────────────────
	for _, entry in loadedPairs do
		if entry.mod.onReady then
			task.spawn(callLifecycleHook, "onReady", entry.name, entry.mod.onReady, flags)
		end
	end
	print("All onReady hooks started!")
end

return Devkit
