--!strict
local RunService = game:GetService('RunService')
local ReplicatedStorage = game:GetService('ReplicatedStorage')
local ServerStorage = game:GetService('ServerStorage')

local Module = {
	assetIds = {} :: { string },
}

--[=[
	FAH — Fetch Assets Here
	=======================

	A tool that allows you to keep all your assets in one place and have
	both the server and client clone them through the same API, regardless
	of where they physically live (Workspace included).

	You choose what the client gets — only assets you explicitly replicate
	ever land there, which keeps memory lean and avoids managing separate
	asset trees across Workspace, ReplicatedStorage, and ServerStorage.

	On the client, fetches use WaitForChild so they yield until the asset
	arrives rather than failing immediately. Use the optional `timeout`
	parameter to tune how long to wait, or pass 0 to skip waiting entirely.

	Quick reference:
		- `registerAsset`  — give FAH your template to hold onto.
		- `replicateAsset` — push it to ReplicatedStorage for the client.
		- `clonePrefab`    — get a fresh clone, works the same on both sides.

	Each asset is identified by an "asset id":
		- Derived from attributes listed in `Module.assetIds`.
		- Falls back to `instance.Name` if none are found.
]=]


local assetPool = ReplicatedStorage:FindFirstChild('__AssetPool__') :: Folder?
if not assetPool then
	assetPool = Instance.new('Folder')
	assetPool.Name = '__AssetPool__'
	assetPool.Parent = ReplicatedStorage
end

local assetRequested = script:FindFirstChild('AssetRequested')
if not assetRequested then
	assetRequested = Instance.new("RemoteEvent")
	assetRequested.Name = 'AssetRequested'
	assetRequested.Parent = script 
end

local poolAssets = script:FindFirstChild('PoolAssets')
if not poolAssets then
	poolAssets = Instance.new("RemoteEvent")
	poolAssets.Name = 'PoolAssets'
	poolAssets.Parent = script 
end

local assetRegister: Folder? = nil

local function safeIndex(container: Instance?, name: string): Instance?
	if not container then
		return nil
	end
	local ok, result = xpcall(function()
		return (container :: any)[name]
	end, function()
		return nil
	end)
	return ok and result or nil
end

local function getAssetId(instance: Instance): string
	for _, key in Module.assetIds do
		local value = instance:GetAttribute(key)
		if type(value) == 'string' then
			return value
		end
	end
	return instance.Name
end

--[=[
	registerAsset(asset, consumeAsset?)

	Registers a canonical template for `asset` on the server.

	Location:
		Stored under `ServerStorage/__assetRegister__/[assetId]`.

	Parameters:
		asset          - Instance used as the source template.
		consumeAsset   - If true, moves the instance into the registry.
		                 Otherwise stores a clone and leaves `asset` untouched.

	Server-only.
]=]
function Module.registerAsset(asset: Instance, consumeAsset: boolean?)
	if RunService:IsClient() then
		warn('FAH.registerAsset can only be called on the server')
		return
	end

	if not assetRegister then
		warn('FAH.registerAsset: assetRegister folder is not available')
		return
	end

	local assetId = getAssetId(asset)
	local existing = safeIndex(assetRegister, assetId)
	if existing then
		return
	end

	local toStore = consumeAsset and asset or asset:Clone()
	toStore.Name = assetId
	toStore.Parent = assetRegister
end

--[=[
	replicateAsset(assetOrAssetId)

	Ensures a replication template for this asset id exists in ReplicatedStorage.

	Location:
		Stored under `ReplicatedStorage/__AssetPool__/[assetId]`.

	Behavior:
		- If already replicated, returns it.
		- Otherwise clones the canonical template from ServerStorage and
		  places the clone in ReplicatedStorage.
		- Returns the replicated template instance.

	Server-only.
]=]
function Module.replicateAsset(assetOrAssetId: any): Instance?
	if RunService:IsClient() then
		warn('FAH.replicateAsset can only be called on the server')
		return nil
	end

	if not assetPool or not assetRegister then
		warn('FAH.replicateAsset: registry or pool folder missing')
		return nil
	end

	local assetId = if typeof(assetOrAssetId) == 'Instance'
		then getAssetId(assetOrAssetId :: Instance)
		else (assetOrAssetId :: string)

	local replicated = safeIndex(assetPool, assetId)
	if replicated then
		return replicated
	end

	local registered = safeIndex(assetRegister, assetId)
	if not registered then
		warn(`FAH.replicateAsset: asset "{assetId}" is not registered`)
		return nil
	end

	local template = registered:Clone()
	template.Name = assetId
	template.Parent = assetPool

	return template
end

--[=[
	refresh(assetOrAssetId, replicateIfNot?)

	Rebuilds the replicated prefab from the canonical registry template.

	Source of truth:
		ServerStorage.__assetRegister__[assetId]

	Replication target:
		ReplicatedStorage.__AssetPool__[assetId]

	Behavior:
		- Server-only.
		- If a replicated prefab already exists, it is replaced with a fresh clone
		  from the registry.
		- If the prefab is missing:
			* if replicateIfNot is true, it will be created from the registry.
			* otherwise returns nil.

	Important:
		- This does not update any already-cloned live instances in the world.
		- Any stored references to the old replicated prefab become invalid.

	Returns:
		The refreshed replicated prefab instance, or nil if unavailable.
]=]
function Module.refresh(assetOrAssetId: any, replicateIfNot: true?): Instance?
	if RunService:IsClient() then
		warn('FAH.refresh can only be called on the server')
		return nil
	end

	if not assetPool or not assetRegister then
		warn('FAH.refresh: registry or pool folder missing')
		return nil
	end

	local assetId = if typeof(assetOrAssetId) == 'Instance'
		then getAssetId(assetOrAssetId :: Instance)
		else (assetOrAssetId :: string)

	local registered = safeIndex(assetRegister, assetId)
	if not registered then
		warn(`FAH.refresh: asset "{assetId}" is not registered`)
		return nil
	end

	local replicated = safeIndex(assetPool, assetId)
	if not replicated and not replicateIfNot then
		return nil
	end
	
	--\\ parent first, then destroy to avoid the prefab not being there when gotten
	local template = registered:Clone()
	template.Name = assetId
	template.Parent = assetPool
	
	if replicated then
		replicated:Destroy()
	end

	return template
end

--[=[
	getPrefab(assetOrAssetId, sourceFromRegistry?)

	Returns the prefab template for an asset id.

	Two possible sources:
		1) Replicated prefab (default):
		   ReplicatedStorage.__AssetPool__[assetId]
		2) Canonical registry template (sourceFromRegistry = true):
		   ServerStorage.__assetRegister__[assetId]

	Important:
		- This does NOT clone. Treat the returned instance as read-only.
		- Mutating the returned prefab will affect future clones from that same source.
		- Registry and replicated prefabs are different instances. Changes do not sync
		  unless you call `refresh`.

	Server:
		- Default: returns replicated prefab if present, otherwise replicates on demand.
		- If sourceFromRegistry: returns the canonical registry template directly.

	Client:
		- Default: waits up to `timeout` seconds for the replicated prefab to
		  arrive (default 10s). Returns nil and warns if it times out.
		- If sourceFromRegistry: returns nil and warns (no access to ServerStorage).

	Parameters:
		timeout  - (client only) how long to wait for the asset to replicate.
		           Defaults to 10 seconds. Pass 0 to skip waiting entirely.

	Returns:
		The prefab instance, or nil if unavailable.
]=]
function Module.getPrefab(assetOrAssetId: any, sourceFromRegistry: true?, timeout: number?): Instance?
	local assetId = if typeof(assetOrAssetId) == 'Instance'
		then getAssetId(assetOrAssetId :: Instance)
		else (assetOrAssetId :: string)

	--\\ Server-only path: fetch directly from the canonical registry.
	if sourceFromRegistry then
		if RunService:IsClient() then
			warn(`FAH.getPrefab: cannot sourceFromRegistry on the client for "{assetId}"`)
			return nil
		end

		if not assetRegister then
			warn('FAH.getPrefab: assetRegister folder is not available')
			return nil
		end

		local registered = safeIndex(assetRegister, assetId)
		if not registered then
			warn(`FAH.getPrefab: asset "{assetId}" is not registered`)
			return nil
		end

		return registered
	end

	--\\ Default path: fetch from replicated pool (and replicate on demand on server).
	if not assetPool then
		warn('FAH.getPrefab: assetPool folder is not available')
		return nil
	end

	if RunService:IsServer() then
		local replicated = safeIndex(assetPool, assetId)
		return replicated or Module.replicateAsset(assetId)
	end

	local waitTime = if timeout ~= nil then timeout else 10
	local replicated = if waitTime > 0
		then assetPool:WaitForChild(assetId, waitTime)
		else safeIndex(assetPool, assetId)

	if not replicated then
		warn(`FAH.getPrefab: timed out waiting for "{assetId}" to replicate`)
	end

	return replicated
end

--[=[
	clonePrefab(assetOrAssetId, sourceFromRegistry?)

	Returns a fresh clone of an asset prefab.

	Default:
		Clones from the replicated prefab in ReplicatedStorage.__AssetPool__.

	If sourceFromRegistry is true:
		Server-only. Clones from the canonical registry template in ServerStorage.
		This does not create or update the replicated prefab.

	Server:
		- Default: clones from replicated prefab, replicating on demand if missing.
		- If sourceFromRegistry: clones directly from the registry.

	Client:
		- Default: waits for the replicated prefab (see getPrefab `timeout`).
		- If sourceFromRegistry: returns nil and warns.

	Returns:
		A new clone instance, or nil if unavailable.
]=]
function Module.clonePrefab(assetOrAssetId: any, sourceFromRegistry: true?, timeout: number?): Instance?
	local prefab = Module.getPrefab(assetOrAssetId, sourceFromRegistry, timeout)
	if not prefab then
		return nil
	end
	return prefab:Clone()
end


function Module.isAssetRegistered(assetOrAssetId: any): boolean
	local assetId = if typeof(assetOrAssetId) == 'Instance'
		then getAssetId(assetOrAssetId :: Instance)
		else (assetOrAssetId :: string)
	
	if RunService:IsServer() then 
		return (safeIndex(assetPool, assetId) or safeIndex(assetRegister, assetId)) ~= nil
	else
		return safeIndex(assetPool, assetId) ~= nil
	end
end

-- bootstrap registry
if RunService:IsServer() then
	assetRegister = ServerStorage:FindFirstChild('__assetRegister__') :: Folder?
	if not assetRegister then
		assetRegister = Instance.new('Folder')
		assetRegister.Name = '__assetRegister__'
		assetRegister.Parent = ServerStorage
	end
end

return Module
