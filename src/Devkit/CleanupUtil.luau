--!strict
--[[
    CleanupUtil (Shared)
    ====================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/02

    CleanupUtil lets you clean up connections, instances, threads, and
    functions together. You put them in a table, which we call a bin,
    then call empty() when you're done with them.

    For example, a menu might create connections and start animations when
    it opens. Keep those in a bin and empty it when the menu closes.

    Bins can contain other bins. Use clean() if you want to keep those nested
    tables for reuse. empty() runs the same cleanup and clears the outer
    table as well.

    I prefer this approach to Maids or Janitors because there's very little
    going on internally: walk the table recursively and clean each value.
    Bins are easy to inspect and nest, and you can work with them using
    ordinary table operations.

    You do have to handle things like cleaning an old entry before replacing it.
]]

export type RCleanupBin = { [any]: any }
export type Scope = RCleanupBin

const CleanupUtil = {}

--[=[
	@private

	disconnect
	==========

	A bin can own several kinds of resource. This is the shared disposal path
	used by whole-bin and keyed cleanup. Canceling the running thread is deferred
	so that it can finish the current cleanup pass.
]=]
const function disconnect(connection: any)
	if
		typeof(connection) == 'RBXScriptConnection'
		or type(connection) == 'table' and type(connection.Disconnect) == 'function'
	then
		const disconnectableConnection = connection :: RBXScriptConnection
		disconnectableConnection:Disconnect()
	elseif typeof(connection) == 'thread' then
		if connection == coroutine.running() then
			task.defer(task.cancel, connection)
		else
			pcall(function()
				task.cancel(connection)
			end)
		end
	elseif typeof(connection) == 'Instance' then
		const instance = connection :: Instance
		if instance:IsA 'Tween' then
			instance:Pause()
		end
		if instance:IsA 'AnimationTrack' then
			instance:Stop()
		end
		pcall(instance.Destroy, instance)
	elseif typeof(connection) == 'function' then
		(connection :: () -> ())()
	end
end

--[=[
	@tag Cleanup
	@yields

	clean
	=====

	Dispose of every owned resource recursively, retaining nested bin tables
	for reuse. Tables exposing Disconnect are treated as resources, not bins.
	Tweens are paused and animation tracks stopped before destruction.

	Cleanup functions run inline. Their errors propagate and stop this pass;
	their yields delay it. Instance destruction and cancellation of other threads
	remain best-effort. Unsupported leaf values are removed without disposal.

	@param connections -- Mutated in place; nested bin entries are retained.
]=]
function CleanupUtil.clean(connections: RCleanupBin)
	for key, connection in connections do
		if type(connection) == 'table' and type(connection.Disconnect) ~= 'function' then
			CleanupUtil.clean(connection)
		else
			disconnect(connection)
			connections[key] = nil
		end
	end
end

--[=[
	@tag Cleanup
	@yields

	empty
	=====

	Clean the bin, then clear all of its entries, including nested bins.
	Keep the same table reference if you intend to populate it again.
	Cleanup callbacks can yield or interrupt the pass by raising an error.

	@param connections -- Mutated in place; cleared after cleanup succeeds.
]=]
function CleanupUtil.empty(connections: RCleanupBin)
	CleanupUtil.clean(connections)
	table.clear(connections)
end

--[=[
	@tag Cleanup
	@yields

	cleanKeys
	=========

	Clean only the selected entries. Nested bins are cleaned but kept in place;
	missing keys are ignored. Other entries are left alone.
	Cleanup callbacks run inline and can yield or raise.

	@param connections -- Bin that owns the selected entries.
]=]
function CleanupUtil.cleanKeys(connections: RCleanupBin, ...: any)
	-- Walked by index rather than iterated: table.pack also carries an `n` field,
	-- and generalized iteration hands that count over as if it were a key, which
	-- cleans whatever the caller happens to be holding at that array position.
	const keys = table.pack(...)
	for index = 1, keys.n do
		const key: any = keys[index]
		const connection = connections[key]
		if type(connection) == 'table' and type(connection.Disconnect) ~= 'function' then
			CleanupUtil.clean(connection)
		elseif connection then
			disconnect(connection)
			connections[key] = nil
		end
	end
end

--[=[
	@tag Cleanup
	@yields

	emptyKeys
	=========

	Clean the selected entries and remove their keys, including nested bins.
	Missing keys are ignored. Cleanup callbacks run inline and can yield or raise.

	@param connections -- Bin that owns the selected entries.
]=]
function CleanupUtil.emptyKeys(connections: RCleanupBin, ...: any)
	CleanupUtil.cleanKeys(connections, ...)

	const keys = table.pack(...)
	for index = 1, keys.n do
		connections[keys[index]] = nil
	end
end

--[=[
	@tag Cleanup

	extend
	======

	Attach a child bin whose cleanup also removes its entry from the parent.
	Use this when a shorter lifetime can end independently of its owner.

	@return RCleanupBin -- Child owned by connections; cleaning it detaches it.
]=]
function CleanupUtil.extend(connections: RCleanupBin): RCleanupBin
	const newConnections = {}

	connections[newConnections] = newConnections
	table.insert(newConnections, function()
		connections[newConnections] = nil
	end)

	return newConnections
end

--[=[
	@tag Cleanup

	nest
	====

	Attach a child bin for a lifetime contained within the parent's lifetime.
	Unlike extend(), cleaning the child leaves its parent entry in place.

	@param key -- A truthy key stores the child by name; otherwise it is appended.
	    An existing entry at that key is overwritten without cleanup.
	@return RCleanupBin -- Child owned by connections.
]=]
function CleanupUtil.nest(connections: RCleanupBin, key: any?): RCleanupBin
	const newConnections = {}
	if key then
		connections[key] = newConnections
	else
		table.insert(connections, newConnections)
	end
	return newConnections
end

return CleanupUtil
