local comm = LibStub('AceComm-3.0')
local serializer = LibStub('AceSerializer-3.0')
local quiet = {}
comm:Embed(quiet)

local prefix = 'SGKQuiet'
local directedOps = { PONG = true, PULL = true, LIST = true }
local pushInterval = 10 * 60

local function pushGuildList()
	if SpyGuildKOSDB and SpyGuildKOSDB.enabled and IsInGuild() then
		SlashCmdList.SPYGUILDKOS('push', true)
	end
end

local function sendDirected(payload, target, priority)
	local message = serializer:Serialize(target, payload)
	quiet:SendCommMessage(prefix .. priority, message, 'GUILD', nil, priority)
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

local function isRecipient(target)
	local _, _, _, interface = GetBuildInfo()
	local name
	if interface >= 16000 and interface < 17000 then
		name = GetUnitName('player')
	else
		name = UnitName('player')
	end
	if issecretvalue and issecretvalue(name) then return false end
	return type(name) == 'string' and nameKey(target) == nameKey(name)
end

local function register(receive)
	local function onQuietMessage(_, message, distribution, sender)
		if distribution ~= 'GUILD' then return end
		local ok, target, original = serializer:Deserialize(message)
		if not ok or type(target) ~= 'string' or type(original) ~= 'string' then return end

		if not isRecipient(target) then return end

		local valid, payload = serializer:Deserialize(original)
		if not valid or type(payload) ~= 'table' or not directedOps[payload.op] then return end
		receive('SpyGuildKOS', original, distribution, sender)
	end

	for _, priority in ipairs({ 'NORMAL', 'BULK', 'ALERT' }) do
		quiet:RegisterComm(prefix .. priority, onQuietMessage)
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
				if channel == 'SpyGuildKOS' and distribution == 'WHISPER' then
					local ok, payload = serializer:Deserialize(message)
					if not ok or type(payload) ~= 'table' then return end
					-- The base addon already accepts full lists broadcast to the guild.
					if payload.op == 'LIST' then
						return send(self, channel, message, 'GUILD', nil, priority, ...)
					end
					-- A native guild PULL would make older clients whisper their lists.
					if directedOps[payload.op] then
						return sendDirected(message, target, priority or 'NORMAL')
					end
					return
				end
				return send(self, channel, message, distribution, target, priority, ...)
			end
			register(receive)
			C_Timer.NewTicker(pushInterval, pushGuildList)
			return
		end
	end
end

local events = CreateFrame('Frame')
events:RegisterEvent('PLAYER_LOGIN')
events:SetScript('OnEvent', function()
	C_Timer.After(0, install)
end)
