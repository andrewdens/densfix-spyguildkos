local comm = LibStub('AceComm-3.0')
local serializer = LibStub('AceSerializer-3.0')
local updateOps = { LIST = true, DELTA = true, GUILDKOS = true, FORGET = true, REASONS = true, SCORES = true }
local whisperErrorWindow = 5
local recentWhispers = {}

local function settings()
	DensfixSpyGuildKOSDB = DensfixSpyGuildKOSDB or {}
	return DensfixSpyGuildKOSDB
end

SLASH_DENSFIXKOS1 = '/dfkos'
SlashCmdList.DENSFIXKOS = function(command)
	if strtrim(command or '') == 'debug' then
		local db = settings()
		db.syncDiagnostics = db.syncDiagnostics == false
		print('Densfix KOS diagnostics ' .. (db.syncDiagnostics and 'on' or 'off'))
		return
	end
	print('Use /dfkos debug to toggle sync diagnostics.')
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

local function filterWhisperError(_, _, message)
	if issecretvalue and issecretvalue(message) then return end
	local template = ERR_CHAT_PLAYER_NOT_FOUND_S
	if not template or type(message) ~= 'string' then return end

	local pattern = template:gsub('%%%d+%$s', '%%s'):gsub('%p', '%%%0')
	local name = message:match('^' .. pattern:gsub('%%%%s', '(.+)') .. '$')
	if not name then return end
	local expires = recentWhispers[whisperKey(name)]
	return expires and GetTime() <= expires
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
	if updateOps[op] then print(('[%s] %s (outgoing)'):format(target, op)) end
	return send(sync, channel, message, 'WHISPER', target, priority, function(arg, ...)
		-- AceComm calls back for each chunk, including chunks delayed by throttling.
		remember()
		if callback then return callback(arg, ...) end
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
	if settings().syncDiagnostics == false then return applyQuietly() end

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
				if settings().syncDiagnostics ~= false then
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
				for index = 1, GetNumGuildMembers() do
					local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(index)
					if not (issecretvalue and (issecretvalue(name) or issecretvalue(online)))
						and online and type(name) == 'string' and whisperKey(name) ~= playerKey then
						sendWhisper(send, self, channel, message, name, priority, op, ...)
					end
				end
			end
			sync:RegisterComm('SpyGuildKOS', function(...)
				return receiveList(receive, ...)
			end)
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
