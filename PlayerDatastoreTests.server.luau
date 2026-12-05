--!strict

task.wait(3) -- // short yield to load player

-- ==========================
-- // UTIL
-- ==========================

local FirstCapturedPlayer = game.Players:GetPlayers()[1]

local ProfileTemplate = {
	int = 0,
	string = "",
	boolean = false,
	table = {
		nested = "",
	},
	s_table = {},
	g_table = {
		nested = "",
	},
	sg_table = {},
}

type Profile = typeof(ProfileTemplate)

type it_fn = { will: string, should: string, logic: () -> () }

local failed_tests: { [number]: string } = {}

local current_test = 0

-- it(): Test suite function
-- @param options: it_fn
local function it(options: it_fn): ()
	print(`TEST {current_test} - It will {options.will}; It should {options.should}`)
	local success, error_msg = xpcall(function()
		options.logic()
	end, function(err: string)
	local traceback = debug.traceback("dbtraceback:", 3)
	print(traceback)
	return `{err}\n{traceback}`
end)
if success then
	print(`🟩 {current_test} - PASSED`) -- // yes i use emojis in code
else
	failed_tests[current_test] = error_msg :: string
	error(`🟥 {current_test} - FAILED: {error_msg}`)
end
current_test += 1
end

-- waitForDataStore(): Yields so DataStore writes can propagate before the next read
local function waitForDataStore(): ()
	task.wait(1)
end

-- ==========================
-- // 1: CONFIG & INIT
-- ==========================

local Config = require(game.ServerStorage.PlayerDatastore.Utility.Config)
Config.DATASTORE.SHARD_BYTE_LIMIT = 100
Config.DATASTORE.AUTOSAVE_INTERVAL = 10

local Signal = require(game.ServerStorage.PlayerDatastore.Utility.Signal)
local signalNewCount = 0
local originalSignalNew = Signal.new

Signal.new = function()
	signalNewCount += 1
	return originalSignalNew()
end

local PlayerDatastore = require(game.ServerStorage.PlayerDatastore.PlayerDatastore)

PlayerDatastore.Init(ProfileTemplate, {
	ShardedFields = { "s_table", "sg_table" },
	GlobalFields = { "g_table", "sg_table" }
}, {
	OnRead = function(path: string)
		print(`Signal: OnRead fired for path: {path}`)
	end,
	OnWrite = function(path: string)
		print(`Signal: OnWrite fired for path: {path}`)
	end
})

Signal.new = originalSignalNew

--[[
print(`--- DELETING ALL DATA... ---`)

PlayerDatastore.DeleteGlobalData("g_table")
PlayerDatastore.DeleteGlobalData("sg_table")

PlayerDatastore.DeletePlayerData(FirstCapturedPlayer)

error("Data has been deleted.")
]]

-- ==========================
-- // 2: WRITE & READ TESTS (BASIC)
-- ==========================

-- INT
it({ will = "turn 'int' to 100", should = "be 100 when reading 'int'", logic = function()
	PlayerDatastore.Write(FirstCapturedPlayer, { path = "int", transform = function(currentValue)
		return 100
	end})

	local val = PlayerDatastore.Read(FirstCapturedPlayer, "int") :: any
	assert(val == 100, `Expected int to be 100, got {tostring(val)}`)
end})

-- STRING
it({ will = "turn 'string' to 'Hello, World!'", should = "be 'Hello, World!' when reading 'string'", logic = function()
	PlayerDatastore.Write(FirstCapturedPlayer, { path = "string", transform = function(currentValue)
		return "Hello, World!"
	end})

	local val = PlayerDatastore.Read(FirstCapturedPlayer, "string") :: any
	assert(val == "Hello, World!", `Expected string to be 'Hello, World!', got {tostring(val)}`)
end})

-- BOOLEAN
it({ will = "turn 'boolean' to true", should = "be true when reading 'boolean'", logic = function()
	PlayerDatastore.Write(FirstCapturedPlayer, { path = "boolean", transform = function(currentValue)
		return true
	end})

	local val = PlayerDatastore.Read(FirstCapturedPlayer, "boolean") :: any
	assert(val == true, `Expected boolean to be true, got {tostring(val)}`)
end})

-- TABLE
it({ will = "add a key-value pair to 'table'", should = "contain the key when reading 'table'", logic = function()
	PlayerDatastore.Write(FirstCapturedPlayer, { path = "table", transform = function(currentValue)
		currentValue.TestKey = "TestValue"
		return currentValue
	end})

	local val = PlayerDatastore.Read(FirstCapturedPlayer, "table")
	assert(val and val.TestKey == "TestValue", "Expected table.TestKey to be 'TestValue'")
end})

-- ==========================
-- // 3: UTIL FUNCTIONS
-- ==========================

it({ will = "test the utility function 'GetPlayerData'", should = "return a table with the correct keys", logic = function()
	local data = PlayerDatastore.GetPlayerData(FirstCapturedPlayer)
	assert(data ~= nil, "Expected player data to be loaded")

	local profile = data :: Profile
	assert(profile.int == 100, `Expected int to be 100, got {tostring(profile.int)}`)
	assert(profile.string == "Hello, World!", `Expected string to be 'Hello, World!', got {tostring(profile.string)}`)
	assert(profile.boolean == true, `Expected boolean to be true, got {tostring(profile.boolean)}`)
	assert(profile.table and (profile.table :: any).TestKey == "TestValue", "Expected table.TestKey to be 'TestValue'")
end})

it({ will = "test the utility function 'GetShardData'", should = "return the shard table and nil for a missing key", logic = function()
	local sharded_data = PlayerDatastore.GetShardData(FirstCapturedPlayer)
	assert(type(sharded_data) == "table", "Expected GetShardData to return a table")
	assert(PlayerDatastore.GetShardData(FirstCapturedPlayer, "definitely-missing-shard") == nil, "Expected a missing shard key to return nil")
end})

it({ will = "test the utility function 'GetGlobalData'", should = "return the reconciled global table", logic = function()
	local global_data = PlayerDatastore.GetGlobalData("g_table")
	assert(type(global_data) == "table", "Expected g_table to be a table")
	assert(global_data.nested ~= nil, "Expected g_table to keep its schema-defined 'nested' key")
end})

it({ will = "test the utility function 'GetMetadata'", should = "return a table with the correct keys", logic = function()
	local metadata = PlayerDatastore.GetMetadata(FirstCapturedPlayer)
	assert(metadata ~= nil, "Expected metadata to be a table")
	assert(metadata._SessionStart ~= nil, "Expected metadata to have a _SessionStart key")
end})

-- ==========================
-- // 4: SHARD & GLOBAL OPS
-- ==========================

it({ will = "write and read from a global field 'g_table'", should = "contain the updated global data", logic = function()
	local success = PlayerDatastore.WriteGlobal({
		path = "g_table",
		transform = function(currentValue)
			currentValue.GlobalKey = "GlobalValue"
			return currentValue
		end
	})
	assert(success, "Expected WriteGlobal to commit successfully")

	waitForDataStore()

	local val = PlayerDatastore.ReadGlobal("g_table")
	assert(val and val.GlobalKey == "GlobalValue", "Expected g_table.GlobalKey to be 'GlobalValue'")
end})

it({ will = "write and read from a sharded player field 's_table'", should = "persist and load sharded player data correctly", logic = function()
	PlayerDatastore.Write(FirstCapturedPlayer, {
		path = "s_table",
		transform = function(currentValue)
			currentValue.ShardKey = "ShardValue"
			return currentValue
		end
	})

	waitForDataStore()

	local val = PlayerDatastore.Read(FirstCapturedPlayer, "s_table")
	assert(val and val.ShardKey == "ShardValue", "Expected s_table.ShardKey to be 'ShardValue'")
end})

it({ will = "write and read from a sharded global field 'sg_table'", should = "persist and load sharded global data correctly", logic = function()
	local success = PlayerDatastore.WriteGlobal({
		path = "sg_table",
		transform = function(currentValue)
			currentValue.ShardedGlobalKey = "ShardedGlobalValue"
			return currentValue
		end
	})
	assert(success, "Expected WriteGlobal for sharded field to commit successfully")

	waitForDataStore()

	local val = PlayerDatastore.ReadGlobal("sg_table")
	assert(val and val.ShardedGlobalKey == "ShardedGlobalValue", "Expected sg_table.ShardedGlobalKey to be 'ShardedGlobalValue'")
end})

-- ==========================
-- // 5: VERSIONING & SNAPSHOTS
-- ==========================

it({ will = "create a snapshot of the 'int' path", should = "successfully create and list the snapshot", logic = function()
	PlayerDatastore.CreateSnapshot("test-snapshot", "int", FirstCapturedPlayer)
	waitForDataStore()
	local snapshots = PlayerDatastore.ListSnapshots(FirstCapturedPlayer)
	assert(snapshots and snapshots["test-snapshot"] ~= nil, "Expected 'test-snapshot' to exist in player snapshots")
end})

it({ will = "restore a snapshot of 'int' after mutating it", should = "revert 'int' back to its snapshotted value", logic = function()
	-- Mutate 'int'
	PlayerDatastore.Write(FirstCapturedPlayer, {
		path = "int",
		transform = function(currentValue)
			return 999
		end
	})
	assert((PlayerDatastore.Read(FirstCapturedPlayer, "int") :: any) == 999, "Expected int to be updated to 999")

	-- Restore snapshot
	PlayerDatastore.RestoreSnapshot("test-snapshot", FirstCapturedPlayer)
	local val = PlayerDatastore.Read(FirstCapturedPlayer, "int") :: any
	assert(val == 100, `Expected int to be restored back to 100, got {tostring(val)}`)
end})

it({ will = "delete the created snapshot", should = "remove the snapshot from the player's snapshot list", logic = function()
	PlayerDatastore.DeleteSnapshot("test-snapshot", FirstCapturedPlayer)
	waitForDataStore()
	local snapshots = PlayerDatastore.ListSnapshots(FirstCapturedPlayer)
	assert(snapshots == nil or snapshots["test-snapshot"] == nil, "Expected 'test-snapshot' to be deleted")
end})

-- ==========================
-- // 6: NESTED TABLE PATHS
-- ==========================

it({ will = "read and write from the nested table", should = "successfully read and write nested values", logic = function()
	PlayerDatastore.Write(FirstCapturedPlayer, {
		path = "table.nested",
		transform = function(currentValue)
			return "NestedValue"
		end
	})
	waitForDataStore()
	local val = PlayerDatastore.Read(FirstCapturedPlayer, "table['nested']") :: any
	assert(val == "NestedValue", "Expected nested value to be 'NestedValue'")
end})

it({ will = "read and write from the global nested table", should = "successfully read and write nested values", logic = function()
	PlayerDatastore.WriteGlobal({
		path = "g_table.nested",
		transform = function(currentValue)
			return "NestedValue"
		end
	})
	waitForDataStore()
	local val = PlayerDatastore.ReadGlobal('g_table["nested"]')
	assert(val == "NestedValue", "Expected nested value to be 'NestedValue'")
end})

-- ==========================
-- // 7: TIER 1 REGRESSION TESTS
-- ==========================

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")

local PlayerMetaDataStore = DataStoreService:GetDataStore(Config.DATASTORE.PLAYER_METADATA_STORE_NAME)
local GlobalDataStore = DataStoreService:GetDataStore(Config.DATASTORE.GLOBAL_DATASTORE_NAME)
local SessionLockStore = DataStoreService:GetDataStore(Config.DATASTORE.LOCK_DATASTORE_NAME)
local SnapshotDataStore = DataStoreService:GetDataStore(Config.DATASTORE.SNAPSHOT_DATASTORE_NAME)

local function makeFakePlayer(userId: number, name: string): Player
	local fake = {
		UserId = userId,
		Name = name,
		Kick = function() end,
	}
	return (fake :: any) :: Player
end

it({ will = "initialize signal handling", should = "create exactly one read signal and one write signal", logic = function()
	assert(signalNewCount == 2, `Expected exactly 2 signals during Init, got {signalNewCount}`)
end})

it({ will = "declare releaseSessionLock as a local", should = "not leak it into the module environment", logic = function()
	local env = getfenv(PlayerDatastore.Init)
	assert(rawget(env, "releaseSessionLock") == nil, "Expected releaseSessionLock not to be a module global")
end})

local function clearFakeUser(userId: number, clearSnapshots: boolean?): ()
	PlayerDatastore._releaseSessionLock(userId)

	if clearSnapshots then
		pcall(function()
			PlayerDatastore._updateSnapshots(userId, function(_snapshots)
				return {}
			end)
		end)

		pcall(function()
			SnapshotDataStore:RemoveAsync(`snapshot:{userId}`)
		end)
	end

	pcall(function()
		PlayerMetaDataStore:RemoveAsync(`meta:{userId}`)
	end)
	pcall(function()
		SessionLockStore:RemoveAsync(`session:{userId}:lock`)
	end)

	PlayerDatastore.PlayerData[userId] = nil
	PlayerDatastore.MetaData[userId] = nil
	PlayerDatastore.Committed[userId] = nil
	PlayerDatastore.DirtyData[userId] = nil
	PlayerDatastore.SessionLockLost[userId] = nil
	PlayerDatastore.LoadingPlayers[userId] = nil
	PlayerDatastore.WriteQueues[userId] = nil

	waitForDataStore()
end

it({ will = "save metadata more than once in a session", should = "not compound TotalPlaytime and persist the advancing session start", logic = function()
	local userId = -910001
	local now = os.time()

	PlayerDatastore.PlayerData[userId] = {}
	PlayerDatastore.MetaData[userId] = {
		LastSaved = now - 50,
		ServerId = "old-server",
		SaveCount = 3,
		FirstJoined = 123,
		TotalPlaytime = 100,
		DataVersion = PlayerDatastore.CurrentVersion,
		_SessionStart = now - 50,
	}

	assert(PlayerDatastore._saveMetaData(userId, "MetaPlaytime"), "Expected first metadata save to succeed")
	local first = PlayerDatastore.MetaData[userId]
	assert(first.TotalPlaytime >= 150 and first.TotalPlaytime <= 151, `Expected TotalPlaytime near 150, got {first.TotalPlaytime}`)

	waitForDataStore()
	local raw = PlayerMetaDataStore:GetAsync(`meta:{userId}`)
	local persisted = raw and HttpService:JSONDecode(raw)
	assert(persisted and persisted._SessionStart == first._SessionStart, "Expected _SessionStart to be persisted")

	assert(PlayerDatastore._saveMetaData(userId, "MetaPlaytime"), "Expected second metadata save to succeed")
	local second = PlayerDatastore.MetaData[userId]
	assert(second.TotalPlaytime - first.TotalPlaytime <= 2, "Expected TotalPlaytime not to compound across saves")
	assert(second.SaveCount == first.SaveCount + 1, "Expected SaveCount to increment once per save")

	clearFakeUser(userId)
end})

it({ will = "perform a metadata-only save while another server owns the lock", should = "refuse the save and keep the dirty flag", logic = function()
	local userId = -910002
	local fake = makeFakePlayer(userId, "MetaLock")

	PlayerDatastore.PlayerData[userId] = {}
	PlayerDatastore.MetaData[userId] = {
		LastSaved = os.time(),
		ServerId = game.JobId,
		SaveCount = 0,
		FirstJoined = os.time(),
		TotalPlaytime = 0,
		DataVersion = PlayerDatastore.CurrentVersion,
		_SessionStart = os.time(),
	}

	assert(PlayerDatastore._saveClaimingDirty(fake, userId), "Expected metadata-only save to succeed while holding the lock")
	assert(not PlayerDatastore.DirtyData[userId], "Expected a successful metadata save to stay clean")

	SessionLockStore:SetAsync(`session:{userId}:lock`, HttpService:JSONEncode({
		JobID = "another-server",
		Timestamp = os.time(),
	}))

	waitForDataStore()

	PlayerDatastore.MetaData[userId].SaveCount = 7
	PlayerDatastore.SessionLockLost[userId] = nil

	assert(not PlayerDatastore._saveClaimingDirty(fake, userId), "Expected metadata-only save to fail after losing the lock")
	assert(PlayerDatastore.SessionLockLost[userId] == true, "Expected the lost lock to be recorded")
	assert(PlayerDatastore.DirtyData[userId] == true, "Expected the failed metadata save to remain dirty")
	assert(PlayerDatastore.MetaData[userId].SaveCount == 7, "Expected SaveCount not to advance after a lost lock")

	clearFakeUser(userId)
end})

it({ will = "flush a dirty player whose save handler throws", should = "requeue the key and survive the flush", logic = function()
	local userId = 900000000003
	local savedDirty = table.clone(PlayerDatastore.DirtyData)

	table.clear(PlayerDatastore.DirtyData)

	PlayerDatastore.PlayerData[userId] = { bad = function() end }
	PlayerDatastore.Committed[userId] = {}
	PlayerDatastore.DirtyData[userId] = true

	local flushed = PlayerDatastore._flushDirty()
	assert(flushed >= 1, "Expected the dirty key to be processed")
	assert(PlayerDatastore.DirtyData[userId] == true, "Expected a throwing save to requeue the key")

	table.clear(PlayerDatastore.DirtyData)
	for key, value in savedDirty do
		PlayerDatastore.DirtyData[key] = value
	end

	clearFakeUser(userId)
end})

it({ will = "write to a sharded field whose shard encoding throws", should = "release the write lock", logic = function()
	local userId = -910004
	local fake = makeFakePlayer(userId, "ShardEncode")
	local transforms = 0

	PlayerDatastore.PlayerData[userId] = {
		s_table = { __sharded = true, count = 0 },
	}

	PlayerDatastore.Write(fake, {
		path = "s_table",
		transform = function(currentValue)
			transforms += 1
			currentValue.bad = function() end
			return currentValue
		end,
	})

	assert(transforms == 1, "Expected the write transform to run")
	assert(PlayerDatastore.WriteQueues[userId] == nil, "Expected the write lock to be released after sharding threw")

	clearFakeUser(userId)
end})

it({ will = "run migrations that cycle or return nil", should = "abort and preserve the original data", logic = function()
	local userId = -910005
	local fake = makeFakePlayer(userId, "MigrationGuard")
	local originalVersion = PlayerDatastore.CurrentVersion

	PlayerDatastore.CurrentVersion = "test-cycle-b"
	PlayerDatastore.Migrations["test-cycle-a"] = {
		To = "test-cycle-a",
		Fn = function(data)
			return data
		end,
	}

	local cycleData = { value = 1 }
	local cycleResult, cycleOk = PlayerDatastore._runMigrations(fake, cycleData, "test-cycle-a")
	assert(cycleOk == false, "Expected a migration cycle to abort")
	assert(cycleResult == cycleData, "Expected the original data table to be returned on a cycle")

	PlayerDatastore.CurrentVersion = "test-nil-b"
	PlayerDatastore.Migrations["test-nil-a"] = {
		To = "test-nil-b",
		Fn = function(_data)
			return nil :: any
		end,
	}

	local nilData = { value = 2 }
	local nilResult, nilOk = PlayerDatastore._runMigrations(fake, nilData, "test-nil-a")
	assert(nilOk == false, "Expected a nil migration result to abort")
	assert(nilResult == nilData, "Expected the original data table to be returned when migration returns nil")

	PlayerDatastore.Migrations["test-cycle-a"] = nil
	PlayerDatastore.Migrations["test-nil-a"] = nil
	PlayerDatastore.CurrentVersion = originalVersion

	clearFakeUser(userId, true)
end})

it({ will = "call GetShardData with a missing shard key", should = "return nil instead of the full shard table", logic = function()
	local userId = -910006
	local fake = makeFakePlayer(userId, "ShardLookup")

	PlayerDatastore.PlayerData[userId] = {}
	PlayerDatastore.ShardData["test-shard-key"] = { value = 42 }

	local missing = PlayerDatastore.GetShardData(fake, "test-shard-key-missing")
	assert(missing == nil, "Expected a missing shard key to return nil")

	local found = PlayerDatastore.GetShardData(fake, "test-shard-key")
	assert(found and found.value == 42, "Expected an existing shard key to return its data")

	local all = PlayerDatastore.GetShardData(fake) :: { [string]: any }
	assert(all and all["test-shard-key"] and all["test-shard-key"].value == 42, "Expected no key to return every shard")

	PlayerDatastore.ShardData["test-shard-key"] = nil
	clearFakeUser(userId)
end})

it({ will = "call Write with an empty path", should = "drop the write without running its transform", logic = function()
	local userId = -910007
	local fake = makeFakePlayer(userId, "EmptyPath")
	local transforms = 0

	PlayerDatastore.PlayerData[userId] = { value = 1 }

	PlayerDatastore.Write(fake, {
		path = "",
		transform = function(currentValue)
			transforms += 1
			return currentValue
		end,
	})

	assert(transforms == 0, "Expected an empty-path write not to run its transform")
	assert(PlayerDatastore.PlayerData[userId].value == 1, "Expected an empty-path write not to change data")
	assert(PlayerDatastore.WriteQueues[userId] == nil, "Expected an empty-path write not to hold the write lock")

	clearFakeUser(userId)
end})

it({ will = "read a sharded path containing regex-special characters", should = "resolve the remaining path literally", logic = function()
	local userId = -910008
	local fake = makeFakePlayer(userId, "SpecialPath")
	local presets = PlayerDatastore.Presets
	assert(presets ~= nil, "Expected presets to be initialized")

	local shardedFields: { string } = presets.ShardedFields :: { string }
	table.insert(shardedFields, "special+path")

	PlayerDatastore.PlayerData[userId] = {
		["special+path"] = { __sharded = true, count = 1 },
	}
	PlayerDatastore.ShardData[`{userId}:special+path:shard:1`] = { value = 42 }

	local value = PlayerDatastore.Read(fake, "special+path.value") :: any
	assert(value == 42, `Expected special shard path to resolve to 42, got {tostring(value)}`)

	local whole = PlayerDatastore.Read(fake, "special+path") :: any
	assert(whole and whole.value == 42, "Expected the shard root to return the combined table")

	table.remove(shardedFields)
	PlayerDatastore.ShardData[`{userId}:special+path:shard:1`] = nil
	clearFakeUser(userId)
end})

it({ will = "evict snapshots that share a timestamp", should = "evict deterministically and keep the newest entry", logic = function()
	local userId = -910009
	local fake = makeFakePlayer(userId, "SnapshotTie")
	local originalLimit = Config.DATASTORE.MAX_SNAPSHOTS_PER_KEY
	local timestamp = os.time()

	Config.DATASTORE.MAX_SNAPSHOTS_PER_KEY = 2

	local function entry(name: string, path: string): any
		return {
			Path = path,
			Timestamp = timestamp,
			Version = PlayerDatastore.CurrentVersion,
			Key = `snapshot-data:{name}`,
		}
	end

	assert(PlayerDatastore._updateSnapshots(userId, function(snapshots)
		snapshots["snap-a"] = entry("snap-a", "value")
		snapshots["snap-b"] = entry("snap-b", "value")
		return snapshots
	end), "Expected the first snapshot update to succeed")

	waitForDataStore()

	assert(PlayerDatastore._updateSnapshots(userId, function(snapshots)
		snapshots["snap-c"] = entry("snap-c", "value")
		return snapshots
	end), "Expected the second snapshot update to succeed")

	waitForDataStore()

	local snapshots = PlayerDatastore.ListSnapshots(fake)
	assert(snapshots ~= nil, "Expected to load snapshots")
	assert(snapshots["snap-b"] ~= nil, "Expected 'snap-b' to survive the tie")
	assert(snapshots["snap-c"] ~= nil, "Expected the newest 'snap-c' to survive the tie")
	assert(snapshots["snap-a"] == nil, "Expected the deterministic tie-break to evict 'snap-a'")

	Config.DATASTORE.MAX_SNAPSHOTS_PER_KEY = originalLimit
	clearFakeUser(userId, true)
end})

it({ will = "treat PlayerData left from an earlier session as stale", should = "reach the lock/staleness check and kick instead of silently returning", logic = function()
	local userId = FirstCapturedPlayer.UserId
	local realData = PlayerDatastore.PlayerData[userId]
	local realMeta = PlayerDatastore.MetaData[userId]
	local wasLoading = PlayerDatastore.LoadingPlayers[userId]
	local kicked = false

	local fake = ({
		UserId = userId,
		User = FirstCapturedPlayer.User,
		Name = "StalePlayer",
		Kick = function()
			kicked = true
		end,
	} :: any) :: Player

	PlayerDatastore.PlayerData[userId] = { stale = true }
	PlayerDatastore.MetaData[userId] = nil
	PlayerDatastore.LoadingPlayers[userId] = nil

	PlayerDatastore._onPlayerAdded(fake, { stale = "" }, {}, {})

	assert(kicked, "Expected stale PlayerData to be detected and kicked")

	PlayerDatastore.PlayerData[userId] = realData
	PlayerDatastore.MetaData[userId] = realMeta
	PlayerDatastore.LoadingPlayers[userId] = wasLoading
	PlayerDatastore.SessionLockLost[userId] = nil

	local reacquired = PlayerDatastore._acquireSessionLock(userId)
	assert(reacquired, "Expected to restore the real player's session lock after the stale-session test")
end})

it({ will = "load global setup with corrupt global metadata", should = "abort without overwriting cached metadata", logic = function()
	local metaKey = `{Config.DATASTORE.GLOBAL_DATASTORE_KEY}:meta`
	local previousMeta = PlayerDatastore.MetaData[Config.DATASTORE.GLOBAL_DATASTORE_KEY]
	local original = GlobalDataStore:GetAsync(metaKey)
	local sentinel = {
		LastSaved = 1,
		ServerId = "sentinel",
		SaveCount = 9,
		FirstJoined = 1,
		TotalPlaytime = 0,
		DataVersion = PlayerDatastore.CurrentVersion,
		_SessionStart = 0,
	}

	assert(PlayerDatastore._onGlobalSetup({}, {}, {}), "Expected baseline global setup to succeed")

	waitForDataStore()

	GlobalDataStore:SetAsync(metaKey, "not valid json")
	PlayerDatastore.MetaData[Config.DATASTORE.GLOBAL_DATASTORE_KEY] = sentinel

	waitForDataStore()

	local ok = PlayerDatastore._onGlobalSetup({}, {}, {})

	assert(ok == false, "Expected global setup to fail when global metadata cannot be decoded")
	assert(PlayerDatastore.MetaData[Config.DATASTORE.GLOBAL_DATASTORE_KEY] == sentinel, "Expected cached global metadata to stay untouched")

	if original then
		GlobalDataStore:SetAsync(metaKey, original)
	else
		GlobalDataStore:RemoveAsync(metaKey)
	end

	if previousMeta then
		PlayerDatastore.MetaData[Config.DATASTORE.GLOBAL_DATASTORE_KEY] = previousMeta
	else
		PlayerDatastore.MetaData[Config.DATASTORE.GLOBAL_DATASTORE_KEY] = nil
	end
end})

print(`--- ALL TESTS PASSED ---`)
