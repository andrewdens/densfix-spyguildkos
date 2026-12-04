local comm = LibStub('AceComm-3.0')
local serializer = LibStub('AceSerializer-3.0')
local quiet = {}
comm:Embed(quiet)

local prefix = 'SGKQuiet'
local directedOps = { PONG = true, PULL = true, LIST = true }
local defaultPushMinutes = 10
local optionsCategory
local pushTicker

local function settings()
	DensfixSpyGuildKOSDB = DensfixSpyGuildKOSDB or {}
	return DensfixSpyGuildKOSDB
end

local function pushGuildList()
	if SpyGuildKOSDB and SpyGuildKOSDB.enabled and IsInGuild() then
		local originalPrint = _G.print
		_G.print = function(message, ...)
			if message == '|cff1784d1SpyKOS|r Pushed the full list to the guild.' then return end
			return originalPrint(message, ...)
		end
		local success, err = pcall(SlashCmdList.SPYGUILDKOS, 'push')
		_G.print = originalPrint
		if not success then error(err, 0) end
	end
end

local function updatePushTicker()
	if pushTicker then
		pushTicker:Cancel()
		pushTicker = nil
	end

	local db = settings()
	if db.scheduledPush ~= false then
		pushTicker = C_Timer.NewTicker((db.pushMinutes or defaultPushMinutes) * 60, pushGuildList)
	end
end

local function registerOptions()
	local panel = CreateFrame('Frame')
	local title = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormalLarge')
	title:SetPoint('TOPLEFT', 16, -16)
	title:SetText('Densfix SpyGuildKOS')

	local enabled = CreateFrame('CheckButton', nil, panel, 'UICheckButtonTemplate')
	enabled:SetPoint('TOPLEFT', title, 'BOTTOMLEFT', 0, -16)
	local enabledLabel = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
	enabledLabel:SetPoint('LEFT', enabled, 'RIGHT', 4, 0)
	enabledLabel:SetText('Automatically push the full KOS list to the guild')
	enabled:SetScript('OnClick', function(self)
		settings().scheduledPush = not not self:GetChecked()
		updatePushTicker()
	end)

	local label = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
	label:SetPoint('TOPLEFT', enabled, 'BOTTOMLEFT', 4, -12)
	label:SetText('Push interval in minutes')

	local interval = CreateFrame('EditBox', nil, panel, 'InputBoxTemplate')
	interval:SetSize(60, 24)
	interval:SetPoint('TOPLEFT', label, 'BOTTOMLEFT', 5, -6)
	interval:SetAutoFocus(false)
	interval:SetNumeric(true)
	interval:SetMaxLetters(4)

	local save = CreateFrame('Button', nil, panel, 'UIPanelButtonTemplate')
	save:SetSize(100, 24)
	save:SetPoint('LEFT', interval, 'RIGHT', 8, 0)
	save:SetText('Save Interval')
	local function refreshInterval()
		interval:SetText(tostring(settings().pushMinutes or defaultPushMinutes))
		interval:ClearFocus()
	end
	local function saveInterval()
		local minutes = interval:GetNumber()
		if minutes >= 1 and minutes ~= (settings().pushMinutes or defaultPushMinutes) then
			settings().pushMinutes = minutes
			updatePushTicker()
		end
		refreshInterval()
	end
	save:SetScript('OnClick', saveInterval)
	interval:SetScript('OnEnterPressed', saveInterval)
	interval:SetScript('OnEscapePressed', refreshInterval)

	panel:SetScript('OnShow', function()
		enabled:SetChecked(settings().scheduledPush ~= false)
		refreshInterval()
	end)
	optionsCategory = Settings.RegisterCanvasLayoutCategory(panel, 'Densfix SpyGuildKOS')
	Settings.RegisterAddOnCategory(optionsCategory)
end

SLASH_DENSFIXKOS1 = '/dfkos'
SlashCmdList.DENSFIXKOS = function(command)
	if strtrim(command or '') == 'debug' then
		local db = settings()
		db.syncDiagnostics = not db.syncDiagnostics
		print('Densfix KOS diagnostics ' .. (db.syncDiagnostics and 'on' or 'off'))
		return
	end
	if optionsCategory then Settings.OpenToCategory(optionsCategory:GetID()) end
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
	if not settings().syncDiagnostics then return applyQuietly() end

	local watched = {}
	local function watch(kind, name, incoming, read)
		if type(name) ~= 'string' or type(incoming) ~= 'number' then return end
		watched[#watched + 1] = {
			kind = kind, name = name, incoming = incoming, read = read, before = read(name),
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
			print(('Densfix KOS [%s] %s %s (local %s -> %s, incoming %s)'):format(
				sender, row.kind, row.name, tostring(row.before), tostring(after), tostring(row.incoming)))
		end
	end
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
			local function receiveWithDiagnostics(...)
				return receiveList(receive, ...)
			end
			sync:RegisterComm('SpyGuildKOS', receiveWithDiagnostics)
			register(receiveWithDiagnostics)
			updatePushTicker()
			return
		end
	end
end

local events = CreateFrame('Frame')
events:RegisterEvent('PLAYER_LOGIN')
events:SetScript('OnEvent', function()
	C_Timer.After(0, install)
	if Settings and Settings.RegisterCanvasLayoutCategory then registerOptions() end
end)
