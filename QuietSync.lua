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
		SlashCmdList.SPYGUILDKOS('push')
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

local function syncSettings()
	return SpyGuildKOSDB
end

local function spyProfile()
	return Spy and Spy.db and Spy.db.profile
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

	local optionChecks = {}
	local function addCheckbox(anchor, text, getSettings, key)
		local check = CreateFrame('CheckButton', nil, panel, 'UICheckButtonTemplate')
		check:SetPoint('TOPLEFT', anchor, 'BOTTOMLEFT', 0, -2)
		local caption = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
		caption:SetPoint('LEFT', check, 'RIGHT', 4, 0)
		caption:SetText(text)
		check:SetScript('OnClick', function(self)
			local db = getSettings()
			if db then db[key] = not not self:GetChecked() end
		end)
		optionChecks[#optionChecks + 1] = function()
			local db = getSettings()
			check:SetEnabled(db ~= nil)
			check:SetChecked(db and db[key])
		end
		return check
	end

	local syncLabel = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
	syncLabel:SetPoint('TOPLEFT', interval, 'BOTTOMLEFT', -5, -18)
	syncLabel:SetText('SpyGuildKOS')
	local sync = addCheckbox(syncLabel, 'Enable guild sync', syncSettings, 'enabled')
	local auto = addCheckbox(sync, 'Auto-apply incoming changes', syncSettings, 'autoApply')
	local announce = addCheckbox(auto, 'Show sync notices in local chat', syncSettings, 'announce')
	local credit = addCheckbox(announce, 'Credit kills by participation', syncSettings, 'killCredit')

	local soundLabel = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
	soundLabel:SetPoint('TOPLEFT', credit, 'BOTTOMLEFT', 0, -14)
	soundLabel:SetText('Spy alerts')
	local sound = addCheckbox(soundLabel, 'Enable alert sounds', spyProfile, 'EnableSound')
	local onlyKOS = addCheckbox(sound, 'Play sounds only for KOS alerts', spyProfile, 'OnlySoundKoS')
	local warn = addCheckbox(onlyKOS, 'Warn about KOS players', spyProfile, 'WarnOnKOS')
	local warnGuild = addCheckbox(warn, 'Warn about KOS guild members', spyProfile, 'WarnOnKOSGuild')

	local soundChannelLabel = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
	soundChannelLabel:SetPoint('TOPLEFT', warnGuild, 'BOTTOMLEFT', 4, -6)
	soundChannelLabel:SetText('Sound output')
	local soundChannel = CreateFrame('DropdownButton', nil, panel, 'WowStyle1DropdownTemplate')
	soundChannel:SetPoint('LEFT', soundChannelLabel, 'RIGHT', 8, 0)
	soundChannel:SetWidth(150)
	soundChannel:SetupMenu(function(_, root)
		for _, channel in ipairs({ 'Master', 'SFX', 'Music', 'Ambience' }) do
			root:CreateRadio(channel, function()
				local profile = spyProfile()
				return profile and profile.SoundChannel == channel
			end, function()
				local profile = spyProfile()
				if profile then profile.SoundChannel = channel end
			end)
		end
	end)

	panel:SetScript('OnShow', function()
		enabled:SetChecked(settings().scheduledPush ~= false)
		refreshInterval()
		for _, refresh in ipairs(optionChecks) do refresh() end
		soundChannel:SetEnabled(spyProfile() ~= nil)
		soundChannel:GenerateMenu()
	end)
	optionsCategory = Settings.RegisterCanvasLayoutCategory(panel, 'Densfix SpyGuildKOS')
	Settings.RegisterAddOnCategory(optionsCategory)
end

SLASH_DENSFIXKOS1 = '/dfkos'
SlashCmdList.DENSFIXKOS = function()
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
