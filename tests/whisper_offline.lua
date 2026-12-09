-- Run from the add-on directory with: lua tests/whisper_offline.lua
local now = 0
local onLogin
local chatFilter
local queued
local receive
local expire
local lastMessage
local originalPrint = print
local output = {}
function print(message)
	lastMessage = message
	output[#output + 1] = message
end
local comm = { callbacks = { events = { SpyGuildKOS = {} } } }

function comm:SendCommMessage(channel, message, distribution, target, priority, callback, arg)
	assert(channel == 'SpyGuildKOS' and distribution == 'WHISPER' and (priority == 'BULK' or priority == 'NORMAL'))
	queued = { message = message, target = target, callback = callback, arg = arg }
end

local sync = { SendCommMessage = comm.SendCommMessage, RegisterComm = function(_, _, handler) receive = handler end }
comm.callbacks.events.SpyGuildKOS[sync] = function() end

SlashCmdList = { SPYGUILDKOS = function(input) return input end }
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
C_Timer = { After = function(delay, callback)
	if delay == 0 then callback() else expire = callback end
end }

function LibStub(name)
	if name == 'AceComm-3.0' then return comm end
	assert(name == 'AceSerializer-3.0')
	return {
		Deserialize = function(_, message) return true, message end,
		Serialize = function(_, probe)
			assert(probe.v == 'densfix-offline-test' or (probe.op == 'PING' and probe.v == 2))
			return probe
		end,
	}
end

function CreateFrame()
	return {
		RegisterEvent = function(_, event) assert(event == 'PLAYER_LOGIN') end,
		SetScript = function(_, script, callback)
			assert(script == 'OnEvent')
			onLogin = callback
		end,
	}
end

function ChatFrame_AddMessageEventFilter(event, filter)
	assert(event == 'CHAT_MSG_SYSTEM')
	chatFilter = filter
end

function GetTime() return now end
function GetBuildInfo() return nil, nil, nil, 16001 end
function IsInGuild() return true end
function strtrim(value) return value:match('^%s*(.-)%s*$') end

local function hidesOfflineError(target)
	return chatFilter(nil, 'CHAT_MSG_SYSTEM', ERR_CHAT_PLAYER_NOT_FOUND_S:format(target))
end

dofile('QuietSync.lua')
local cachedSlashHandler = SlashCmdList.SPYGUILDKOS
onLogin()

local recipient = 'Guild Mate'
local message = ('LIST:'):rep(100)
local chunkSize = 250
local progress = {}
sync:SendCommMessage('SpyGuildKOS', message, 'WHISPER', recipient, 'BULK',
	function(arg, bytesSent, totalBytes)
		assert(arg == recipient and totalBytes == #message)
		progress[#progress + 1] = bytesSent
	end, recipient)
assert(queued.target == recipient and queued.message == message)

-- AceComm reports progress for the first chunk while the recipient is online.
queued.callback(queued.arg, chunkSize, #message)
assert(progress[1] == chunkSize)

-- The next chunk is delayed. The recipient logs off before it is sent.
now = 6
assert(not hidesOfflineError(recipient), 'the first chunk’s suppression window should have expired')
queued.callback(queued.arg, #message, #message)
assert(progress[2] == #message, 'the caller should still receive progress callbacks')
assert(hidesOfflineError('Guild-Mate'), 'the offline error for the interrupted transfer should be hidden')
assert(not hidesOfflineError('Other Player'), 'another player’s offline error should stay visible')
assert(not chatFilter(nil, 'CHAT_MSG_SYSTEM', 'An unrelated system message.'))

now = 12
assert(not hidesOfflineError(recipient), 'the same error should be visible after the transfer window')
SlashCmdList.DENSFIXKOS('testoffline Offline Alt')
assert(queued.target == 'Offline Alt' and #queued.message.padding > 255)
assert(hidesOfflineError('Offline Alt'), 'the in-game test should use the whisper error filter')
assert(lastMessage:find('not received', 1, true))
expire()
assert(lastMessage:find('not received', 1, true))

SlashCmdList.DENSFIXKOS('testoffline Online Alt')
local probe = queued.message
receive('SpyGuildKOS', probe, 'WHISPER', 'Online Alt')
assert(queued.message.op == 'ACK' and queued.message.id == probe.id)
receive('SpyGuildKOS', queued.message, 'WHISPER', 'Other Player')
assert(lastMessage:find('sending', 1, true))
receive('SpyGuildKOS', queued.message, 'WHISPER', 'Online Alt')
assert(lastMessage == 'Densfix KOS test [Online Alt] received.')

SlashCmdList.DENSFIXKOS('testoffline No Reply')
expire()
assert(lastMessage:find('delivery unconfirmed', 1, true))
Spy = { AddKOSData = function() end }
SpyPerCharDB = { KOSData = { Example = 100 } }
SpyGuildKOSDB = { enabled = true, reasonsAt = { Example = 110 } }
function GetUnitName() return 'My Character' end
function GetNumGuildMembers() return 1 end
function GetGuildRosterInfo() return 'Guild Mate', nil, nil, nil, nil, nil, nil, nil, true end
function date() return nil end

assert(SlashCmdList.SPYGUILDKOS('status') == 'status')
cachedSlashHandler('test')
assert(queued.message.op == 'PING' and queued.target == 'Guild Mate')
receive('SpyGuildKOS', { op = 'PONG', v = 2, n = 1, t = 110, ver = 1 }, 'WHISPER', 'Guild Mate')
receive('SpyGuildKOS', { op = 'PONG', v = 2, n = 2, t = 100, ver = 1 }, 'WHISPER', 'Other Player')
expire()
local report = table.concat(output, '\n')
assert(report:find('Guild Mate (v1) - in sync', 1, true))
assert(report:find('Other Player (v1) - 2 entries, newest unknown', 1, true))
assert(report:find('You: 1 entries, newest unknown.', 1, true))
SlashCmdList.DENSFIXKOS('test')
assert(queued.message.op == 'PING')
expire()
local nextFrame = {}
C_Timer.After = function(delay, callback)
	assert(delay == 0)
	nextFrame[#nextFrame + 1] = callback
end
SlashCmdList.DENSFIXKOS('debug')
local outputBefore = #output
local function sendBatch(distribution, target, batch)
	sync:SendCommMessage('SpyGuildKOS', batch, distribution, target, 'BULK')
	assert(queued.message == batch)
end
sendBatch('WHISPER', 'Guild Mate', { op = 'LIST', entries = {} })
sendBatch('WHISPER', 'Guild-Mate', { op = 'LIST', tombs = {} })
sendBatch('WHISPER', 'Other Player', { op = 'LIST', rules = {} })
assert(#output == outputBefore + 2)
assert(output[outputBefore + 1] == '[Guild Mate] LIST (outgoing)')
assert(output[outputBefore + 2] == '[Other Player] LIST (outgoing)')
for _, callback in ipairs(nextFrame) do callback() end
sendBatch('WHISPER', 'Guild Mate', { op = 'LIST', entries = {} })
assert(#output == outputBefore + 3 and lastMessage == '[Guild Mate] LIST (outgoing)')

function GetNumGuildMembers() return 2 end
function GetGuildRosterInfo(index)
	return index == 1 and 'Guild Mate' or 'Other Player', nil, nil, nil, nil, nil, nil, nil, true
end
sendBatch('GUILD', nil, { op = 'LIST', entries = {} })
sendBatch('GUILD', nil, { op = 'LIST', tombs = {} })
assert(#output == outputBefore + 4 and lastMessage == 'Sending list to online guild members')
sendBatch('GUILD', nil, { op = 'SCORES', scores = {} })
sendBatch('GUILD', nil, { op = 'SCORES', scores = {} })
assert(#output == outputBefore + 5 and lastMessage == 'Sending scores to online guild members')
for _, callback in ipairs(nextFrame) do callback() end
sendBatch('GUILD', nil, { op = 'SCORES', scores = {} })
assert(#output == outputBefore + 6 and lastMessage == 'Sending scores to online guild members')
originalPrint('PASS: offline whisper, delivery results, sync test, and outgoing announcements')
