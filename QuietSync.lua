local comm = LibStub('AceComm-3.0')
local serializer = LibStub('AceSerializer-3.0')
local quiet = {}
comm:Embed(quiet)

local prefix = 'SGKQuiet'
local directedOps = { PONG = true, PULL = true, LIST = true }
local pushInterval = 10 * 60
local defaultKillMessage = 'KOS kill credited: {target}'
local killChannels = { off = true, ['local'] = true, say = true, yell = true, party = true, raid = true, guild = true, instance = true }
local optionsCategory

local function killSettings()
	DensfixSpyGuildKOSDB = DensfixSpyGuildKOSDB or {}
	return DensfixSpyGuildKOSDB
end

local function registerOptions()
	local panel = CreateFrame('Frame')
	local title = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormalLarge')
	title:SetPoint('TOPLEFT', 16, -16)
	title:SetText('Densfix SpyGuildKOS')

	local label = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
	label:SetPoint('TOPLEFT', title, 'BOTTOMLEFT', 0, -20)
	label:SetText('KOS kill announcement channel')

	local dropdown = CreateFrame('DropdownButton', nil, panel, 'WowStyle1DropdownTemplate')
	dropdown:SetPoint('TOPLEFT', label, 'BOTTOMLEFT', 0, -6)
	dropdown:SetWidth(180)
	dropdown:SetupMenu(function(_, root)
		for _, channel in ipairs({ 'local', 'say', 'yell', 'party', 'raid', 'guild', 'instance', 'off' }) do
			root:CreateRadio(channel, function()
				return (killSettings().killChannel or 'local') == channel
			end, function()
				killSettings().killChannel = channel
			end)
		end
	end)

	local messageLabel = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
	messageLabel:SetPoint('TOPLEFT', dropdown, 'BOTTOMLEFT', 0, -18)
	messageLabel:SetText('Announcement text ({target} inserts the enemy name)')

	local message = CreateFrame('EditBox', nil, panel, 'InputBoxTemplate')
	message:SetSize(360, 24)
	message:SetPoint('TOPLEFT', messageLabel, 'BOTTOMLEFT', 5, -6)
	message:SetAutoFocus(false)

	local save = CreateFrame('Button', nil, panel, 'UIPanelButtonTemplate')
	save:SetSize(100, 24)
	save:SetPoint('TOPLEFT', message, 'BOTTOMLEFT', -5, -10)
	save:SetText('Save Text')
	local function refresh()
		local settings = killSettings()
		dropdown:GenerateMenu()
		message:SetText(settings.killMessage or defaultKillMessage)
	end
	local function saveMessage()
		local value = strtrim(message:GetText())
		if value ~= '' then killSettings().killMessage = value end
		message:SetText(killSettings().killMessage or defaultKillMessage)
		message:ClearFocus()
	end
	save:SetScript('OnClick', saveMessage)
	message:SetScript('OnEnterPressed', saveMessage)
	message:SetScript('OnEscapePressed', function()
		message:SetText(killSettings().killMessage or defaultKillMessage)
		message:ClearFocus()
	end)
	panel:SetScript('OnShow', refresh)
	optionsCategory = Settings.RegisterCanvasLayoutCategory(panel, 'Densfix SpyGuildKOS')
	Settings.RegisterAddOnCategory(optionsCategory)
end

SLASH_DENSFIXKOS1 = '/dfkos'
SlashCmdList.DENSFIXKOS = function(input)
	local command, value = strtrim(input):match('^(%S*)%s*(.*)$')
	local settings = killSettings()
	if command == 'options' and optionsCategory then
		Settings.OpenToCategory(optionsCategory:GetID())
	elseif command == 'channel' and killChannels[value:lower()] then
		settings.killChannel = value:lower()
		print('KOS announcement channel set to ' .. settings.killChannel .. '.')
	elseif command == 'message' and value ~= '' then
		settings.killMessage = value
		print('KOS announcement message saved. Use {target} for the enemy name.')
	elseif command == 'reset' and value == '' then
		settings.killChannel, settings.killMessage = nil, nil
		print('KOS announcement settings reset.')
	else
		print('KOS announcement channel: ' .. (settings.killChannel or 'local'))
		print('KOS announcement message: ' .. (settings.killMessage or defaultKillMessage))
		print('/dfkos channel off|local|say|yell|party|raid|guild|instance')
		print('/dfkos message <text with {target}>, /dfkos options, or /dfkos reset')
	end
end

local function pushGuildList()
	if SpyGuildKOSDB and SpyGuildKOSDB.enabled and IsInGuild() then
		SlashCmdList.SPYGUILDKOS('push')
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

function _G.DensfixSpyGuildKOS_OnKill(name)
	local db = _G.SpyPerCharDB
	local kos = db and db.KOSData
	if not kos or not (kos[name] or kos[nameKey(name)]) then return end

	local settings = killSettings()
	local channel = settings.killChannel or 'local'
	if channel == 'off' then return end
	local message = (settings.killMessage or defaultKillMessage):gsub('{target}', function() return name end)
	if channel == 'local' then
		print(message)
		return
	end

	if channel == 'guild' and not IsInGuild() then return end
	if channel == 'party' and not IsInGroup() then return end
	if channel == 'raid' and not IsInRaid() then return end
	if channel == 'instance' and not IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return end

	local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
	if send then send(message, channel == 'instance' and 'INSTANCE_CHAT' or channel:upper()) end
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
	if Settings and Settings.RegisterCanvasLayoutCategory then registerOptions() end
	C_Timer.After(0, install)
end)
