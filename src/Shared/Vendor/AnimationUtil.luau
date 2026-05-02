--!strict
--[[
	AnimationUtil (Shared)
	======================
	Author: Clueless_Dev (1761758398)
	Updated: 25/04/26

	Normally playing an animation requires you to first load a track from an
	Animator, hold onto it, and remember to reuse it instead of loading it
	again. AnimationUtil handles all of that — just call play() with an
	Animation and a Model and it plays. Tracks are loaded on first use and
	cached internally, so it's safe to call every frame without paying the
	loading cost twice.

	Animation instances should be stored as module-level constants so the
	same object is always passed in — the cache is keyed by reference.
]]

const AnimationUtil = {}

local cache: { [Model]: { [Animation]: AnimationTrack } } = {}
local lastPlayingAnimationCache: { [Model]: Animation } = {}

-- =================
-- Helpers
-- =================

-- Ensures the model always has a valid Animator.
-- Priority: existing Animator → new Animator under Humanoid → AnimationController + Animator.
const function getAnimatorFor(model: Model): Animator
	const existing = model:FindFirstChildWhichIsA("Animator", true)
	if existing then
		return existing
	end

	const humanoid = model:FindFirstChildWhichIsA("Humanoid", true)
	if humanoid then
		const newAnimator = Instance.new("Animator")
		newAnimator.Parent = humanoid
		return newAnimator
	end

	local controller = model:FindFirstChildWhichIsA("AnimationController", true)
	if not controller then
		controller = Instance.new("AnimationController")
		controller.Name = "AnimationController"
		controller.Parent = model
	end

	const controllerAnimator = Instance.new("Animator")
	controllerAnimator.Parent = controller
	return controllerAnimator
end

-- Ensures a per-model cache bucket exists and registers cleanup for when the model is destroyed.
const function getModelCache(model: Model): { [Animation]: AnimationTrack }
	const existing = cache[model]
	if existing then
		return existing
	end

	const modelBucket = {}
	cache[model] = modelBucket

	model.Destroying:Once(function()
		const bucket = cache[model]
		if bucket then
			for _, track in bucket do
				pcall(function() track:Stop(0) end)
				pcall(function() track:Destroy() end)
			end
		end
		cache[model] = nil
	end)

	return modelBucket
end

-- Best-effort search for a currently playing track that matches the animation by Name.
-- Used to adopt tracks not originally loaded through this util.
const function findPlayingTrackByName(animation: Animation, model: Model): AnimationTrack?
	const animator = getAnimatorFor(model) :: any
	const playing = animator:GetPlayingAnimationTracks()
	for _, track in playing do
		if track.Name == animation.Name then
			return track
		end
	end
	return nil
end

-- =================
-- API
-- =================

--[[
	getAnimationTrack
	=================
	Returns the AnimationTrack for the given Animation on the model, loading
	and caching it if needed.

	Resolution order:
	  1. Return cached track if present.
	  2. Match a currently playing track by name and cache it.
	  3. Load a fresh track via the model's Animator.

	@param animation : Animation -- the animation asset to resolve.
	@param model     : Model     -- the rig to load the track on.
	@return          : AnimationTrack
]]
function AnimationUtil.getAnimationTrack(animation: Animation, model: Model): AnimationTrack
	const modelCache = getModelCache(model)

	const cached = modelCache[animation]
	if cached then
		return cached
	end

	const playingMatch = findPlayingTrackByName(animation, model)
	if playingMatch then
		modelCache[animation] = playingMatch
		return playingMatch
	end

	const animator = getAnimatorFor(model) :: any
	const track = (animator :: Animator):LoadAnimation(animation)
	track.Name = animation.Name
	modelCache[animation] = track

	track.Destroying:Connect(function()
		modelCache[animation] = nil
		if lastPlayingAnimationCache[model] == animation then
			lastPlayingAnimationCache[model] = nil
		end
	end)

	return track
end

--[[
	isLoaded
	========
	Returns true if a track for this animation is cached or currently playing
	on the model.

	@param animation : Animation -- the animation to check.
	@param model     : Model     -- the rig to check against.
	@return          : boolean
]]
function AnimationUtil.isLoaded(animation: Animation, model: Model): boolean
	const modelBucket = cache[model]
	if modelBucket and modelBucket[animation] then
		return true
	end

	const playingMatch = findPlayingTrackByName(animation, model)
	if playingMatch then
		const bucket = getModelCache(model)
		bucket[animation] = playingMatch
		return true
	end

	return false
end

--[[
	getAllAnimationTracks
	=====================
	Returns all tracks currently visible for this model — the union of cached
	tracks (loaded through this util) and currently playing tracks.

	@param model : Model -- the rig to query.
	@return      : { AnimationTrack }

	Non-playing, non-cached tracks are invisible to Roblox and will not appear.
]]
function AnimationUtil.getAllAnimationTracks(model: Model): { AnimationTrack }
	const results: { AnimationTrack } = {}
	const seen: { [AnimationTrack]: true } = {}

	const modelCache = getModelCache(model)
	for _, track in modelCache do
		if not seen[track] then
			seen[track] = true
			table.insert(results, track)
		end
	end

	const animator: Animator = getAnimatorFor(model)
	const playing: { AnimationTrack } = animator:GetPlayingAnimationTracks()
	for _, track in playing do
		if not seen[track] then
			seen[track] = true
			table.insert(results, track)
		end
	end

	return results
end

--[[
	play
	====
	Loads (if needed) and plays the animation on the model. Safe to call every
	frame — does nothing if the track is already playing.

	@param animation : Animation -- the animation asset to play.
	@param model     : Model     -- the rig to play it on.
	@param speed     : number?   -- playback speed multiplier.
	@param fadeTime  : number?   -- blend-in time in seconds.
	@param weight    : number?   -- blend weight.
	@return          : AnimationTrack
]]
function AnimationUtil.play(
	animation: Animation,
	model: Model,
	speed: number?,
	fadeTime: number?,
	weight: number?
): AnimationTrack
	const track = AnimationUtil.getAnimationTrack(animation, model)
	lastPlayingAnimationCache[model] = animation

	if not track.IsPlaying then
		track:Play(fadeTime, weight)
	end

	if speed ~= nil then
		track:AdjustSpeed(speed)
	end

	return track
end

--[[
	stop
	====
	Stops a specific animation on the model.

	@param animation : Animation -- the animation to stop.
	@param model     : Model     -- the rig to stop it on.
	@param fadeTime  : number?   -- blend-out time in seconds.
]]
function AnimationUtil.stop(animation: Animation, model: Model, fadeTime: number?)
	const track = AnimationUtil.getAnimationTrack(animation, model)
	track:Stop(fadeTime or 0)
end

--[[
	assetIdToAnimation
	==================
	Creates an Animation instance from a raw asset ID string. Use this when
	you only have the asset ID and need a full Animation object as a cache key.

	@param animationId : string -- the asset ID (e.g. 'rbxassetid://123456').
	@return            : Animation
]]
function AnimationUtil.assetIdToAnimation(animationId: string): Animation
	const animation: Animation = Instance.new('Animation')
	animation.AnimationId = animationId
	return animation
end

--[[
	getLastPlayingAnimation
	=======================
	Returns the last animation played on the model via this util, or nil if
	none has been played yet.

	@param model : Model -- the rig to query.
	@return      : Animation?
]]
function AnimationUtil.getLastPlayingAnimation(model: Model): Animation?
	return lastPlayingAnimationCache[model]
end

--[[
	stopAllAnimations
	=================
	Stops every visible animation track on the model (cached + currently
	playing). Non-playing, non-cached tracks are invisible and won't be stopped.

	@param model    : Model   -- the rig to stop animations on.
	@param fadeTime : number? -- blend-out time in seconds.
]]
function AnimationUtil.stopAllAnimations(model: Model, fadeTime: number?)
	for _, track in AnimationUtil.getAllAnimationTracks(model) do
		track:Stop(fadeTime or 0)
	end
end

return AnimationUtil
