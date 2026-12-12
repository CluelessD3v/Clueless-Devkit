--!strict
--[[
    ProfileLoader (Server)
    ======================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/12

    A player can leave between two autosaves. If your shop keeps its
    own balance and only copies it back on leave, an autosave can miss
    the purchase. Give the shop the table ProfileStore already saves.

        const data = PlayerData.getData(player)
        if data then
            data.coins += 10
        end

    Pass the loader to Devkit.bootstrap to open one session per player.
    Each service gets that same table in onPlayerLoaded. The game owns
    the template, migration list and any fields it sends to the client.
]]

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")
const TableUtil = require(script.Parent.TableUtil)

type Save = { [string]: any }
export type MigrationCallback = (data: Save) -> ()
export type ProfileLoaderInfo<T> = {
    read name: string,
    read template: T,
    read migrations: { MigrationCallback },
    read mock: boolean?,
}

const ProfileLoader = {}

--[=[
    @server

    new
    ===

    Put the template and migrations under your game's Service. Version
    is the number of upgrades a new save can skip. Use 0 and an empty
    list to start from scratch.

        const profiles = Devkit.ProfileLoader.new({
            name = "PlayerData",
            template = require(script.Template),
            migrations = require(script.Migrations),
        })

    @param info -- Set mock to true to keep sessions in server memory.
]=]
function ProfileLoader.new<T>(info: ProfileLoaderInfo<T>)
    assert(RunService:IsServer(), "[ProfileLoader] Profiles can only be opened on the server")
    assert(type(info.template) == "table", "[ProfileLoader] Expected a table template")
    const template = TableUtil.deepCopy(info.template :: Save)
    const version = template.Version
    assert(type(version) == "number" and version >= 0 and version % 1 == 0, "[ProfileLoader] Invalid template Version")
    const migrations = table.clone(info.migrations)
    local count = 0
    for index, migrate in migrations do
        assert(type(index) == "number" and index % 1 == 0 and index >= 1 and index <= version
            and type(migrate) == "function", `[ProfileLoader] Invalid migration at {index}`)
        count += 1
    end
    assert(count == version, `[ProfileLoader] Expected migrations 1 through {version}, got {count}`)

    const ProfileStore = require(script.Parent.Parent.Vendor.ProfileStore)
    const store = ProfileStore.New(info.name, template :: any)
    const source = if info.mock then store.Mock else store
    type Profile = ProfileStore.Profile<T>
    type Session = { profile: Profile?, ended: (() -> ())? }
    const sessions: { [Player]: Session } = {}
    const loader = {}

    --[=[
        @private

        prepare
        =======

        Reconcile would give an unversioned save the latest Version
        and skip every upgrade. Run the migrations first. Work on a
        copy so EndSession can't save half of a failed upgrade.
    ]=]
    const function prepare(profile: Profile, userId: number)
        const saved = profile.Data :: Save
        const current = if saved.Version == nil then 0 else saved.Version
        assert(type(current) == "number" and current % 1 == 0 and current >= 0 and current <= version,
            `[ProfileLoader] Unsupported save Version {current}, expected 0 through {version}`)

        if current < version then
            const draft = TableUtil.deepCopy(saved)
            for index = current + 1, version do
                migrations[index](draft)
                draft.Version = index
            end
            profile.Data = draft :: any
        end
        profile:Reconcile()
        profile:AddUserId(userId)
    end

    --[=[
        @server
        @yields

        load
        ====

        Bootstrap calls this once per join. A player can leave before
        StartSessionAsync returns. In that case, release any late
        profile and skip their hooks.

        @param ended -- Called when a loaded session ends, even if another
            server took it before the player left.
        @return T? -- The live data, or nil if no session was acquired.
    ]=]
    function loader.load(player: Player, ended: (() -> ())?): T?
        assert(not sessions[player], `[ProfileLoader] Already loading or loaded for {player.UserId}`)
        const session: Session = { ended = ended }
        sessions[player] = session
        const function cancelled(): boolean
            return sessions[player] ~= session or player.Parent ~= Players
        end

        const ok, result = pcall(function()
            return source:StartSessionAsync(tostring(player.UserId), { Cancel = cancelled })
        end)
        if not ok or not result then
            if sessions[player] == session then
                sessions[player] = nil
            end
            if not ok then
                error(result, 0)
            end
            return nil
        end

        const profile = result :: Profile
        const original = profile.Data
        const prepared, reason = pcall(function()
            if not cancelled() and profile:IsActive() then
                prepare(profile, player.UserId)
            end
        end)
        if not prepared or cancelled() or not profile:IsActive() then
            if sessions[player] == session then
                sessions[player] = nil
            end
            if profile:IsActive() then
                profile.Data = original
                profile:EndSession()
            end
            if not prepared then
                error(`[ProfileLoader] Unable to prepare {player.UserId}: {reason}`, 0)
            end
            return nil
        end

        session.profile = profile
        profile.OnSessionEnd:Connect(function()
            if sessions[player] ~= session then
                return
            end
            sessions[player] = nil
            if player.Parent == Players and not ProfileStore.IsClosing then
                player:Kick("Your data session ended. Please rejoin.")
            end
            if ended then
                ended()
            end
        end)
        return profile.Data
    end

    --[=[
        @server

        getProfile
        ==========

        Use this for ProfileStore-specific operations. Bootstrap owns
        the session. Close it with unload so a normal leave isn't
        mistaken for a lost session.
    ]=]
    function loader.getProfile(player: Player): Profile?
        const session = sessions[player]
        const profile = if session then session.profile else nil
        return if profile and profile:IsActive() then profile else nil
    end

    --[=[
        @server

        getData
        =======

        Returns nil while loading and after release. Check again after
        yielding before you spend or grant anything.
    ]=]
    function loader.getData(player: Player): T?
        const profile = loader.getProfile(player)
        return if profile then profile.Data else nil
    end

    --[=[
        @server

        reset
        =====

        Restore a fresh copy of the template in place. Services holding
        the root table see the reset too. Read nested tables again.
    ]=]
    function loader.reset(player: Player)
        const data = loader.getData(player) :: Save?
        assert(data, `[ProfileLoader] Cannot reset an unloaded profile for {player.UserId}`)
        const defaults = TableUtil.deepCopy(template)
        table.clear(data)
        for key, value in defaults do
            data[key] = value
        end
    end

    --[=[
        @server

        unload
        ======

        Forget the session before calling EndSession. ProfileStore
        fires OnSessionEnd for normal saves as well as lost sessions.
        Also safe during a load or after the player has left.
    ]=]
    function loader.unload(player: Player)
        const session = sessions[player]
        if not session then
            return
        end
        sessions[player] = nil
        if session.profile then
            session.profile:EndSession()
            if session.ended then
                session.ended()
            end
        end
    end

    return loader
end

return ProfileLoader
