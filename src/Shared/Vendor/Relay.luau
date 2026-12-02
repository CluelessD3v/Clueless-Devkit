
--[=[	
	A hybrid networking wrapper that unifies RemoteEvents, RemoteFunctions, and 
	BindableSignals into a single "Wire" object.
	
	### 1. Signaling (Asynchronous)
	- Use `Fire()` or `FireSome()` for one-way messaging.
	- Replicates Server -> Client and (optionally) Client -> Server.
	- Automatically handles client handshake/lazy-binding logic.

	### 2. Requesting (Synchronous)
	- Use `Invoke()` (Client) and `OnInvoke()` (Server).
	- Standard request-response pattern that yields the client thread.
	- RemoteFunctions are lazy-loaded only when `OnInvoke` is called.

	### 3. Sender Logic
	For server-side listeners (`Connect`), the last argument provided to the handler
	is always the `Player` who fired the event.
	- If fired via network: `(...args, player)`
	- If fired locally: `(...args, nil)`

	### Usage
	Always call Wire methods with `:` (method syntax), never `.` (function syntax).

	```lua
	-- Server: listen for a client invoke and reply
	Relays.bomb.bombPlaced:OnInvoke(function(player: Player, position: Vector3): boolean
	    return tryPlaceBomb(player, position)
	end)

	-- Server: broadcast an event to all clients
	Relays.lives.allLivesLost:Fire(assembly)

	-- Server: send only to specific players
	Relays.playerData.profileLoaded:FireSome({ player }, player, profile.Data)

	-- Server/Client: subscribe to an event
	Relays.playerData.profileLoaded:Connect(function(player: Player, data: PlayerData)
	    initPlayer(player, data)
	end)

	-- Client: invoke the server and yield for the result
	const success = Relays.bomb.bombPlaced:Invoke(placedPos)
	```
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local isServer = RunService:IsServer()
local isClient = RunService:IsClient()

const NamedSignal = require(game:GetService("ReplicatedStorage").Devkit.NamedSignal)

type Connection<T...> = NamedSignal.Connection<(T...) -> ()>

export type Wire<T...> = {
	Fire: (self: Wire<T...>, T...) -> (),
	FireSome: (self: Wire<T...>, players: { Player }, T...) -> (),
	FireExcept: (self: Wire<T...>, players: { Player }, T...) -> (),
	FireLocally: (self: Wire<T...>, T...) -> (),
	SetAllowClientReplication: (self: Wire<T...>, allowed: boolean) -> (),

	Invoke: (self: Wire<T...>, T...) -> ...any,
	OnInvoke: (self: Wire<T...>, handler: (player: Player, T...) -> ...any) -> (),

	Connect: (self: Wire<T...>, handler: (T...) -> ()) -> Connection<T...>,
	Once: (self: Wire<T...>, handler: (T...) -> ()) -> Connection<T...>,
	Wait: (self: Wire<T...>) -> T...,
	Destroy: (self: Wire<T...>) -> (),
	networkId: string,
}

export type EventWire<T...> = {
	Fire: (self: EventWire<T...>, T...) -> (),
	FireSome: (self: EventWire<T...>, players: { Player }, T...) -> (),
	FireExcept: (self: EventWire<T...>, players: { Player }, T...) -> (),
	FireLocally: (self: EventWire<T...>, T...) -> (),
	SetAllowClientReplication: (self: EventWire<T...>, allowed: boolean) -> (),

	Connect: (self: EventWire<T...>, handler: (T...) -> ()) -> Connection<T...>,
	Once: (self: EventWire<T...>, handler: (T...) -> ()) -> Connection<T...>,
	Wait: (self: EventWire<T...>) -> T...,
	Destroy: (self: EventWire<T...>) -> (),
	networkId: string,
}

export type InvokeWire<R, A...> = {
	Invoke: (self: InvokeWire<R, A...>, A...) -> R,
	OnInvoke: (self: InvokeWire<R, A...>, handler: (player: Player, A...) -> R) -> (),
	Destroy: (self: InvokeWire<R, A...>) -> (),
	networkId: string,
}

local functionsFolder: Folder
if isServer then
	functionsFolder = script:FindFirstChild("RemoteFunctions") or Instance.new("Folder")
	functionsFolder.Name = "RemoteFunctions"
	functionsFolder.Parent = script
end

local Relay = {}

local HANDSHAKE_TOKEN = "\1_RELAY_HANDSHAKE_\0"
local C2S_TOKEN = "\1_RELAY_C2S_\0"

function Relay.new<T...>(name: string, config: { enableClientReplicationToServer: boolean?, unreliable: boolean? }?): Wire<T...>
	if type(name) ~= "string" or name == "" then
		error("Relay.new(name: string) requires a non-empty string name", 2)
	end

	--// Internal State
	local self = {} :: Wire<T...>
	self.networkId = name

	local remote: RemoteEvent
	local remoteFunc: RemoteFunction? = nil
	local hasAnyClientHooked = false
	local connections: { RBXScriptConnection } = {}
	local clientReplicationAllowed = config ~= nil and config.enableClientReplicationToServer == true

	const signal: NamedSignal.Signal<(...any) -> ()> = NamedSignal.new()
	local remoteHookedClient = false

	if isServer then
		const isUnreliable = config ~= nil and config.unreliable == true
		remote = (if isUnreliable
			then (Instance.new("UnreliableRemoteEvent") :: any)
			else Instance.new("RemoteEvent")) :: RemoteEvent
		remote.Name = name
		remote.Parent = script
	else
		remote = nil :: any
	end

	--// Internal Helpers

	-- Fires the signal and appends `sender` as the last argument.
	-- When firing client -> server this is how the player is passed to server listeners.
	local function fireSignalWithSender(sender: Player?, ...: any)
		local packed = table.pack(...)
		packed.n += 1
		packed[packed.n] = sender
		signal:Fire(table.unpack(packed, 1, packed.n))
	end

	local function disconnectAllConnections()
		for _, conn in connections do conn:Disconnect() end
		table.clear(connections)
	end

	local function fireSignal(fromNetwork: boolean, sender: Player?, ...: any)
		fireSignalWithSender(sender, ...)
		if fromNetwork then return end

		if isServer then
			if hasAnyClientHooked then remote:FireAllClients(...) end
		elseif isClient then
			if remote then
				const clientRemote = remote :: RemoteEvent
				clientRemote:FireServer(C2S_TOKEN, ...)
			else
				warn(`[Relay:{name}] Client fired before remote was bound; ignoring`)
			end
		end
	end

	local function getRemoteFuncClient(): RemoteFunction?
		if remoteFunc then return remoteFunc end
		local folder = script:FindFirstChild("RemoteFunctions")
		if folder then
			local rf = folder:WaitForChild(name, 5)
			if rf and rf:IsA("RemoteFunction") then
				remoteFunc = rf
				return rf
			end
		end
		return nil
	end

	local function bindRemoteClient(re: RemoteEvent)
		if remoteHookedClient then return end
		remoteHookedClient = true
		remote = re
		disconnectAllConnections()
		table.insert(connections, re.OnClientEvent:Connect(function(...) fireSignal(true, nil, ...) end))
		re:FireServer(HANDSHAKE_TOKEN)
	end

	local function ensureRemoteHookedClient()
		if not isClient or remoteHookedClient then return end
		local existing = script:FindFirstChild(name)
		if existing and (existing:IsA("RemoteEvent") or existing:IsA("UnreliableRemoteEvent")) then
			bindRemoteClient(existing :: RemoteEvent)
			return
		end
		table.insert(connections, script.ChildAdded:Connect(function(child)
			if child.Name == name and (child:IsA("RemoteEvent") or child:IsA("UnreliableRemoteEvent")) then
				bindRemoteClient(child :: RemoteEvent)
			end
		end))
	end

	--// Network Binding
	if isServer then
		table.insert(connections, remote.OnServerEvent:Connect(function(player: Player, first: any, ...: any)
			if first == HANDSHAKE_TOKEN then
				hasAnyClientHooked = true
				return
			end
			if first == C2S_TOKEN then
				if not clientReplicationAllowed then return end
				fireSignal(true, player, ...)
				return
			end
		end))
	else
		ensureRemoteHookedClient()
	end

	--// Methods

	function self:Invoke(...: any): ...any
		if not isClient then
			error(`[Relay:{name}] Invoke can only be called on the client`, 2)
		end

		local rf = getRemoteFuncClient()
		if not rf then
			error(`[Relay:{name}] Attempted to Invoke but no RemoteFunction exists. Did the server call OnInvoke?`, 2)
		end

		return rf:InvokeServer(...)
	end

	function self:OnInvoke(handler: (player: Player, ...any) -> ...any)
		if not isServer then
			warn(`[Relay:{name}] OnInvoke called on client; ignoring`)
			return
		end

		if not remoteFunc then
			remoteFunc = Instance.new("RemoteFunction")
			remoteFunc.Name = name
			remoteFunc.Parent = functionsFolder
		end

		remoteFunc.OnServerInvoke = handler
	end

	-- Fires only local signal listeners, does not replicate over the network.
	function self:FireLocally(...: any)
		signal:Fire(...)
	end

	function self:Fire(...: any)
		fireSignal(false, nil, ...)
	end

	function self:FireSome(players: { Player }, ...: any)
		fireSignalWithSender(nil, ...) -- fire locally
		if not isServer then return end
		if hasAnyClientHooked then
			for _, player in players do remote:FireClient(player, ...) end
		end
	end

	function self:FireExcept(players: { Player }, ...: any)
		fireSignalWithSender(nil, ...) -- fire locally
		if not isServer then return end
		if hasAnyClientHooked then
			for _, player in Players:GetPlayers() do
				if table.find(players, player) then continue end
				remote:FireClient(player, ...)
			end
		end
	end

	function self:SetAllowClientReplication(allowed: boolean)
		if isServer then clientReplicationAllowed = allowed end
	end

	function self:Connect(handler: (...any) -> ())
		if isClient then ensureRemoteHookedClient() end
		return signal:Connect(handler)
	end

	function self:Once(handler: (...any) -> ())
		if isClient then ensureRemoteHookedClient() end
		return signal:Once(handler)
	end

	function self:Wait(): ...any
		if isClient then ensureRemoteHookedClient() end
		return signal:Wait()
	end

	function self:Destroy()
		signal:Destroy()
		disconnectAllConnections()
		if isServer then
			if remote then remote:Destroy() end
			if remoteFunc then remoteFunc:Destroy() end
		end
	end

	return self
end

return Relay
