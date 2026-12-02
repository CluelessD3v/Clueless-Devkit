--!strict
--[[
    Devkit (Shared)
    ===============
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/02

    Shared utilities and their public types.
]]

const FAH = require(script.FAH)
const NamedSignal = require(script.NamedSignal)
const SonaSpringUtil = require(script.SonaSpringUtil)
const SpatialQueryUtil = require(script.SpatialQueryUtil)
const TextPlus = require(script.TextPlus)
const Typewriter = require(script.Typewriter)

export type AttributeName =
	number | string | boolean | NumberRange | ColorSequence | NumberSequence
| CFrame | Vector3 | Vector2 | UDim2 | UDim | Font | Rect | BrickColor | Color3


-- Common Roblox class names for giveInstance
export type ClassName =
	-- Parts & Geometry
	| "Part"
| "MeshPart"
| "SpecialMesh"
| "WedgePart"
| "CornerWedgePart"
| "TrussPart"
| "SpawnLocation"
| "Seat"
| "VehicleSeat"
| "Platform"
| "SkateboardPlatform"

-- Models & Organisation
| "Model"
| "Folder"
| "Configuration"
| "WorldModel"
| "Actor"

-- Attachments & Bones
| "Attachment"
| "Bone"
| "NoCollisionConstraint"

-- Welds & Rigid Constraints
| "WeldConstraint"
| "Weld"
| "Motor"
| "Motor6D"
| "Snap"
| "RigidConstraint"
| "ManualWeld"
| "ManualGlue"

-- Physics Constraints
| "HingeConstraint"
| "BallSocketConstraint"
| "RopeConstraint"
| "SpringConstraint"
| "SlidingBallConstraint"
| "PrismaticConstraint"
| "CylindricalConstraint"
| "UniversalConstraint"
| "PlaneConstraint"

-- Forces
| "AngularVelocity"
| "LinearVelocity"
| "VectorForce"
| "Torque"
| "AlignOrientation"
| "AlignPosition"
| "LineForce"
| "BodyAngularVelocity"
| "BodyForce"
| "BodyGyro"
| "BodyPosition"
| "BodyThrust"
| "BodyVelocity"
| "RocketPropulsion"

-- Interaction
| "ClickDetector"
| "ProximityPrompt"
| "DragDetector"
| "TouchTransmitter"

-- Characters & Animation
| "Humanoid"
| "Animator"
| "AnimationController"
| "Animation"
| "HumanoidDescription"
| "IKControl"
| "AnimationRigData"

-- Accessories & Clothing
| "Accessory"
| "Hat"
| "Shirt"
| "Pants"
| "ShirtGraphic"
| "CharacterMesh"
| "BodyColors"

-- Tools
| "Tool"
| "Flag"
| "HopperBin"
| "SelectionBox"
| "SelectionSphere"

-- Sound
| "Sound"
| "SoundGroup"
| "ChorusSoundEffect"
| "CompressorSoundEffect"
| "DistortionSoundEffect"
| "EchoSoundEffect"
| "EqualizerSoundEffect"
| "FlangeSoundEffect"
| "PitchShiftSoundEffect"
| "ReverbSoundEffect"
| "TremoloSoundEffect"

-- VFX
| "ParticleEmitter"
| "Trail"
| "Beam"
| "Smoke"
| "Fire"
| "Sparkles"
| "Explosion"
| "SelectionPartLasso"
| "SelectionPointLasso"

-- Lighting & Atmosphere
| "Decal"
| "Texture"
| "Highlight"
| "PointLight"
| "SpotLight"
| "SurfaceLight"
| "Atmosphere"
| "Sky"
| "Clouds"
| "SunRaysEffect"
| "ColorCorrectionEffect"
| "BloomEffect"
| "BlurEffect"
| "DepthOfFieldEffect"

-- GUI (3D)
| "BillboardGui"
| "SurfaceGui"
| "SurfaceSelection"
| "SelectionBox"

-- GUI (2D)
| "ScreenGui"
| "Frame"
| "ScrollingFrame"
| "TextLabel"
| "TextButton"
| "TextBox"
| "ImageLabel"
| "ImageButton"
| "VideoFrame"
| "ViewportFrame"
| "CanvasGroup"
| "UIAspectRatioConstraint"
| "UICorner"
| "UIGradient"
| "UIGridLayout"
| "UIListLayout"
| "UIPadding"
| "UIPageLayout"
| "UIScale"
| "UISizeConstraint"
| "UIStroke"
| "UITableLayout"
| "UITextSizeConstraint"

-- Networking
| "RemoteEvent"
| "RemoteFunction"
| "UnreliableRemoteEvent"
| "BindableEvent"
| "BindableFunction"

-- Value objects
| "BoolValue"
| "IntValue"
| "NumberValue"
| "StringValue"
| "ObjectValue"
| "Vector3Value"
| "CFrameValue"
| "Color3Value"
| "RayValue"
| "BrickColorValue"

-- Terrain & World
| "Handles"
| "ArcHandles"

-- Pathfinding
| "PathfindingLink"
| "PathfindingModifier"

-- Tags & Collections
| "CollectionService"

-- Tween & Scripts
| "LocalScript"
| "Script"
| "ModuleScript"

-- Misc
| "SpecialMesh"
| "BlockMesh"
| "CylinderMesh"
| "FileMesh"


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

const Devkit = {
    AnimationUtil = require(script.AnimationUtil),
    CameraShakeUtil = require(script.CameraShakeUtil),
    FAH = FAH,
    Iris = require(script.Iris),
    NamedSignal = NamedSignal,
    SonaSpringUtil = SonaSpringUtil,
    SpatialQueryUtil = SpatialQueryUtil,
    SpringInstance = require(script.SpringInstance),
    Tagged = require(script.Tagged),
    TextPlus = TextPlus,
    Typewriter = Typewriter,
}

return Devkit
