local comm = LibStub('AceComm-3.0')
local serializer = LibStub('AceSerializer-3.0')
local updateOps = { DELTA = true, GUILDKOS = true, FORGET = true, REASONS = true, SCORES = true }
local whisperErrorWindow = 5
local recentWhispers = {}
local outgoingBatches = {}
local syncSender
local runSyncTest
local offlineTests = {}
local nextTestID = 0
local testVersion = 'densfix-offline-test'

local function settings()
	DensfixSpyGuildKOSDB = DensfixSpyGuildKOSDB or {}
	return DensfixSpyGuildKOSDB
end

local function nameKey(name)
	local _, _, _, interface = GetBuildInfo()
	if interface >= 16000 and interface < 17000 then
		local separators = Constants and Constants.CharacterNameSeparatorConsts
		local separator = separators and separators.CHARACTERNAME_SURNAME_SEPARATOR or ' '
		if separator ~= ' ' then name = name:gsub(separator:gsub('%W', '%%%0'), ' ') end
		return (strtrim(name):gsub('%s+', '-'))
	end
	local realm = GetNormalizedRealmName and GetNormalizedRealmName()
	if issecretvalue and issecretvalue(realm) then return name end
	if realm and realm ~= '' and not name:find('-', 1, true) then
		return name .. '-' .. realm
	end
	return name
end

local function whisperKey(name)
	return nameKey(name):lower()
end

local function finishTest(key, result)
	local test = offlineTests[key]
	if not test then return end
	offlineTests[key] = nil
	print(('Densfix KOS test [%s] %s.'):format(test.target, result))
end

SLASH_DENSFIXKOS1 = '/dfkos'
SlashCmdList.DENSFIXKOS = function(command)
	command = strtrim(command or '')
	if command == 'debug' then
		local db = settings()
		db.syncDiagnostics = db.syncDiagnostics ~= true
		print('Densfix KOS diagnostics ' .. (db.syncDiagnostics and 'on' or 'off'))
		return
	end
	if command == 'test' then return runSyncTest() end
	local target = command:match('^testoffline%s+(.+)$')
	if target and syncSender then
		local key = whisperKey(target)
		if offlineTests[key] then
			print(('Densfix KOS test already pending for %s.'):format(target))
			return
		end
		nextTestID = nextTestID + 1
		local test = { id = nextTestID, target = target }
		offlineTests[key] = test
		-- A separate protocol version keeps the probe out of normal sync handling.
		local probe = serializer:Serialize({ op = 'PROBE', v = testVersion, id = test.id, padding = string.rep('x', 700) })
		print(('Densfix KOS sending multipart offline test to %s.'):format(target))
		syncSender:SendCommMessage('SpyGuildKOS', probe, 'WHISPER', target, 'BULK', function(_, _, _, result)
			local offline = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.TargetOffline
			if offline and result == offline and offlineTests[key] == test then
				finishTest(key, 'not received (WoW reported the character offline)')
			end
		end)
		C_Timer.After(15, function()
			if offlineTests[key] == test then finishTest(key, 'delivery unconfirmed (no reply)') end
		end)
		return
	end
	if target then
		print('Densfix KOS sync is unavailable.')
		return
	end
	print('Use /dfkos debug, /dfkos test, or /dfkos testoffline <character>.')
end

local function filterWhisperError(_, _, message)
	if issecretvalue and issecretvalue(message) then return end
	local template = ERR_CHAT_PLAYER_NOT_FOUND_S
	if not template or type(message) ~= 'string' then return end

	local pattern = template:gsub('%%%d+%$s', '%%s'):gsub('%p', '%%%0')
	local name = message:match('^' .. pattern:gsub('%%%%s', '(.+)') .. '$')
	if not name then return end
	local key = whisperKey(name)
	local expires = recentWhispers[key]
	if expires and GetTime() <= expires then
		finishTest(key, 'not received (WoW reported the character offline)')
		return true
	end
end

local function announceBatch(key, message)
	-- SpyGuildKOS queues all batches of a list or score update synchronously.
	if outgoingBatches[key] then return end
	outgoingBatches[key] = true
	C_Timer.After(0, function() outgoingBatches[key] = nil end)
	print(message)
end

local function sendWhisper(send, sync, channel, message, target, priority, op, callback, callbackArg)
	if type(target) ~= 'string' or target == '' then
		return send(sync, channel, message, 'WHISPER', target, priority, callback, callbackArg)
	end
	local key = whisperKey(target)
	local function remember()
		local now = GetTime()
		for name, expires in pairs(recentWhispers) do
			if expires < now then recentWhispers[name] = nil end
		end
		recentWhispers[key] = now + whisperErrorWindow
	end
	remember()
	if op == 'LIST' then
		announceBatch('WHISPER:' .. key, ('[%s] LIST (outgoing)'):format(target))
	elseif updateOps[op] then
		print(('[%s] %s (outgoing)'):format(target, op))
	end
	return send(sync, channel, message, 'WHISPER', target, priority, function(context, ...)
		-- AceComm calls back for each chunk, including chunks delayed by throttling.
		remember()
		if callback then return callback(context, ...) end
	end, callbackArg)
end

local function receiveList(receive, channel, message, distribution, sender)
	local db, spy = SpyGuildKOSDB, SpyPerCharDB
	if not db or not spy or not db.autoApply then
		return receive(channel, message, distribution, sender)
	end

	local ok, payload = serializer:Deserialize(message)
	if not ok or type(payload) ~= 'table' or payload.op ~= 'LIST' then
		return receive(channel, message, distribution, sender)
	end

	local function applyQuietly()
		local announce = db.announce
		db.announce = false
		local success, err = pcall(receive, channel, message, distribution, sender)
		db.announce = announce
		if not success then error(err, 0) end
	end
	if settings().syncDiagnostics ~= true then return applyQuietly() end

	local watched = {}
	local function watch(kind, name, incoming, read)
		if type(name) ~= 'string' or type(incoming) ~= 'number' then return end
		watched[#watched + 1] = {
			kind = kind, name = name, read = read, before = read(name),
		}
	end
	local function kosStamp(name)
		return spy.KOSData and spy.KOSData[name]
	end
	local function reasonStamp(name)
		return db.reasonsAt and db.reasonsAt[name]
	end
	for _, entry in pairs(type(payload.entries) == 'table' and payload.entries or {}) do
		if type(entry) == 'table' then
			watch('KOS entry', entry.name, entry.added, kosStamp)
			watch('KOS reasons', entry.name, entry.reasonsAt, reasonStamp)
		end
	end
	for _, entry in pairs(type(payload.tombs) == 'table' and payload.tombs or {}) do
		if type(entry) == 'table' then
			watch('KOS removal', entry.name, entry.removed, kosStamp)
		end
	end
	local function watchRules(kind, incoming, field)
		if type(incoming) ~= 'table' then return end
		local function stamp(name)
			local row = db[field] and db[field][name]
			return row and row.at
		end
		for name, row in pairs(incoming) do
			if type(row) == 'table' then watch(kind, name, row.at, stamp) end
		end
	end
	watchRules('Guild rule', payload.rules, 'guildKOS')
	watchRules('Guild exemption', payload.exempt, 'guildExempt')

	local received = db.received or 0
	applyQuietly()
	if (db.received or 0) <= received then return end

	for _, row in ipairs(watched) do
		local after = row.read(row.name)
		if row.before ~= after then
			print(('[%s] %s %s (incoming)'):format(sender, row.kind, row.name))
		end
	end
end

local function formatSyncStamp(stamp)
	if not stamp or stamp == 0 then return 'never' end
	local ok, text = pcall(date, '%d %b %H:%M', stamp)
	return ok and type(text) == 'string' and text or 'unknown'
end

local syncProtocol, replyWindow = 2, 5
local replies

runSyncTest = function()
	local db = SpyGuildKOSDB
	if not (Spy and Spy.AddKOSData and SpyPerCharDB and SpyPerCharDB.KOSData) then
		print('SpyKOS: Spy is not loaded.')
	elseif not IsInGuild() then
		print('SpyKOS: You are not in a guild.')
	elseif not (db and db.enabled) then
		print('SpyKOS: Sync is disabled. Run /spykos on first.')
	elseif not syncSender then
		print('SpyKOS: Companion sync is unavailable.')
	elseif replies then
		print('SpyKOS: A sync test is already running.')
	else
		replies = {}
		print(('SpyKOS: Pinging the guild, collecting replies for %d seconds...'):format(replyWindow))
		syncSender:SendCommMessage('SpyGuildKOS', serializer:Serialize({ op = 'PING', v = syncProtocol }), 'GUILD', nil, 'NORMAL')
		C_Timer.After(replyWindow, function()
			local count, newest, peers = 0, 0, 0
			for _, stamp in pairs(SpyPerCharDB.KOSData) do
				count = count + 1
				if type(stamp) == 'number' and stamp > newest then newest = stamp end
			end
			for _, stamps in ipairs({ db.tombstones or {}, db.reasonsAt or {} }) do
				for _, stamp in pairs(stamps) do
					if type(stamp) == 'number' and stamp > newest then newest = stamp end
				end
			end
			for sender, reply in pairs(replies) do
				peers = peers + 1
				local summary = reply.n == count and reply.t == newest and 'in sync'
					or ('%d entries, newest %s'):format(reply.n, formatSyncStamp(reply.t))
				local aliases = db.aliases or {}
				local displayName = aliases[nameKey(sender)] or aliases[sender] or sender
				print(('  %s (v%s) - %s'):format(displayName, tostring(reply.ver), summary))
			end
			replies = nil
			print(('SpyKOS: You: %d entries, newest %s.'):format(count, formatSyncStamp(newest)))
			print(('SpyKOS: %d guildmates replied.'):format(peers))
		end)
	end
end

-- Register during file loading, before the client can cache the base slash handler.
local baseCommand = SlashCmdList.SPYGUILDKOS
SlashCmdList.SPYGUILDKOS = function(input, ...)
	if (input or ''):lower():match('^%s*(%S*)') == 'test' then
		return runSyncTest()
	end
	return baseCommand(input, ...)
end

local function collectSyncReply(payload, sender)
	if replies and payload.op == 'PONG' and payload.v == syncProtocol and type(payload.n) == 'number' then
		replies[sender] = payload
	end
end

local function install()
	local handlers = comm.callbacks and comm.callbacks.events
	local listeners = handlers and rawget(handlers, 'SpyGuildKOS')
	if not listeners then return end
	for sync, receive in pairs(listeners) do
		if type(sync) == 'table' and sync.SendCommMessage == comm.SendCommMessage then
			local send = sync.SendCommMessage
			function sync:SendCommMessage(channel, message, distribution, target, priority, ...)
				if channel ~= 'SpyGuildKOS' or (distribution ~= 'GUILD' and distribution ~= 'WHISPER') then
					return send(self, channel, message, distribution, target, priority, ...)
				end

				local op
				if settings().syncDiagnostics == true then
					local ok, payload = serializer:Deserialize(message)
					if ok and type(payload) == 'table' then op = payload.op end
				end
				if distribution == 'WHISPER' then
					return sendWhisper(send, self, channel, message, target, priority, op, ...)
				end

				if not IsInGuild() then return end
				local player = GetUnitName('player', true)
				if issecretvalue and issecretvalue(player) then return end
				if type(player) ~= 'string' then return end
				local playerKey = whisperKey(player)
				local guildAnnouncement
				if op == 'LIST' then
					guildAnnouncement = 'Sending list to online guild members'
				elseif op == 'SCORES' then
					guildAnnouncement = 'Sending scores to online guild members'
				end
				local whisperOp = op
				if guildAnnouncement then whisperOp = nil end
				for index = 1, GetNumGuildMembers() do
					local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(index)
					if not (issecretvalue and (issecretvalue(name) or issecretvalue(online)))
						and online and type(name) == 'string' and whisperKey(name) ~= playerKey then
						if guildAnnouncement then
							announceBatch(op, guildAnnouncement)
							guildAnnouncement = nil
						end
						sendWhisper(send, self, channel, message, name, priority, whisperOp, ...)
					end
				end
			end
			sync:RegisterComm('SpyGuildKOS', function(channel, message, distribution, sender)
				local ok, payload = serializer:Deserialize(message)
				if ok and type(payload) == 'table' then
					collectSyncReply(payload, sender)
					if distribution == 'WHISPER' and payload.v == testVersion then
						if payload.op == 'PROBE' and type(payload.id) == 'number' then
							local reply = serializer:Serialize({ op = 'ACK', v = testVersion, id = payload.id })
							sync:SendCommMessage(channel, reply, 'WHISPER', sender, 'NORMAL')
						elseif payload.op == 'ACK' then
							local key = whisperKey(sender)
							local test = offlineTests[key]
							if test and test.id == payload.id then finishTest(key, 'received') end
						end
						return
					end
				end
				return receiveList(receive, channel, message, distribution, sender)
			end)
			syncSender = sync
			ChatFrame_AddMessageEventFilter('CHAT_MSG_SYSTEM', filterWhisperError)
			if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
				C_GuildInfo.GuildRoster()
			end
			return
		end
	end
end

local events = CreateFrame('Frame')
events:RegisterEvent('PLAYER_LOGIN')
events:SetScript('OnEvent', function()
	C_Timer.After(0, install)
end)
