# densfix - SpyGuildKOS

Quiet Sync 1.0.7 is a World of Warcraft companion for SpyGuildKOS. It routes outgoing sync replies over the hidden guild addon channel so a guildmate signing out during sync cannot cause your client to report “No player named…” for that reply.

## Installation

1. Install and enable Spy and SpyGuildKOS.
2. Put the `densfix - SpyGuildKOS` folder in your client's `Interface/AddOns` directory, alongside those addons. Keep the TOC and `QuietSync.lua` directly inside the folder.
3. Enable the companion in the AddOns list and use `/reload` if you're already logged in.

The TOC declares interface versions `16001` and `20506` and loads SpyGuildKOS as a dependency. Guild membership and the base addon's sync settings still apply. Run `/spykos` to check your settings. The `/spykos auto` command toggles whether incoming lists and changes are applied.

## Outgoing messages

| SpyGuildKOS message | What Quiet Sync sends | Who can process it |
| --- | --- | --- |
| `LIST` full-list reply originally destined for one player | The original payload on the normal `SpyGuildKOS` guild addon channel | Any guildmate running a compatible SpyGuildKOS version with auto-apply enabled |
| `PULL` request for a newer list | An addressed message on the Quiet Sync guild addon channel | The named guildmate with Quiet Sync 1.0.2 or newer |
| `PONG` reply to `/spykos test` | An addressed message on the Quiet Sync guild addon channel | The named guildmate with Quiet Sync installed |
| Existing guild addon traffic, including `HELLO`, `PING`, incremental changes, and `/spykos push` | The original message on the original channel | The same clients as in base SpyGuildKOS |
| Malformed or unrecognized `SpyGuildKOS` whisper | Dropped | None |

A full-list reply becomes a guild-wide broadcast. It can include KOS entries, deletion records, guild KOS rules, and exemptions. Guildmates' copies of SpyGuildKOS merge the data using their usual rules. The traffic does not appear as text in guild chat.

## Scheduled catch-up

Quiet Sync runs the base addon's `/spykos push` every 10 minutes while your client is logged in, you are in a guild, and SpyGuildKOS sync is enabled. The first scheduled push is 10 minutes after login or `/reload`. Each push sends the full list over the guild addon channel. The patched SpyGuildKOS on the sending client omits the local success message for both scheduled and manual pushes. Guildmates who missed updates can catch up on the next push they receive while online with auto-apply enabled, including guildmates who only have the base addon. Each client running Quiet Sync 1.0.4 runs its own timer.

## Syncing with guildmates who only have SpyGuildKOS

- **They can receive your data.** They can apply your full-list broadcasts and normal incremental updates. Use `/spykos push` to broadcast your current list on demand.
- **You can receive their data.** Their normal incremental updates and `/spykos push` broadcasts still reach you. The base addon's original receive handler also continues to accept incoming sync whispers.
- **Automatic requests have a compatibility limit.** During normal sync, SpyGuildKOS compares the list count and newest change timestamp advertised in `HELLO`. When your client has the newer state and prepares a full-list reply, Quiet Sync broadcasts it. When your client needs a newer list, it sends an addressed `PULL` that requires the companion on the other end. A guildmate with only the base addon can send the newer list using `/spykos push`.
- **Each installation controls its own outgoing traffic.** A guildmate running the base addon by itself can still send sync whispers from their client.

## KOS kill credit

When SpyGuildKOS records a new world-PvP kill credit for a player marked KOS in your Spy list, Quiet Sync announces it in the chat you select. The default is local chat with the message `KOS kill credited: {target}`. Duplicate reports for the same recorded kill and incoming guild score updates do not generate announcements. The feature requires the densfix hook in SpyGuildKOS's `KillCredit.lua`.

Open **Options → AddOns → Densfix SpyGuildKOS** or run `/dfkos options`. Select a channel from the dropdown and use **Save Text** to apply your message.

- `/dfkos` shows your current settings.
- `/dfkos channel guild` switches to guild chat. Choices are `off`, `local`, `say`, `yell`, `party`, `raid`, `guild`, and `instance`.
- `/dfkos message Avenged! {target} is down.` changes the text. The addon replaces `{target}` with the enemy's name.
- `/dfkos reset` restores the local channel and default text.

Settings persist across sessions. Group and guild announcements are skipped when you lack the corresponding membership. The game client controls whether automated chat is allowed in a given channel.

## Implementation

After `PLAYER_LOGIN`, Quiet Sync schedules a zero-delay callback to locate the registered `SpyGuildKOS` AceComm listener and wrap that instance's `SendCommMessage` method. The wrapper intercepts only outgoing whispers on the `SpyGuildKOS` prefix. If it cannot find a matching listener using AceComm's send method, it leaves the base addon running without the wrapper.

For an addressed message, the companion uses AceSerializer to package the target name and original serialized payload. It sends the package over `GUILD` on `SGKQuietNORMAL`, `SGKQuietBULK`, or `SGKQuietALERT`, according to the original send priority. The default priority is `NORMAL`.

On receipt, the companion checks that the message came over `GUILD`, the envelope contains two strings, and the target matches the local character. On Forever it normalizes surname separators and whitespace. On other clients it qualifies an unqualified name with the local normalized realm when available. It then checks the payload operation and forwards `PULL`, `PONG`, and addressed `LIST` messages to the original SpyGuildKOS receive handler with the original sender and payload. Accepting addressed `LIST` preserves compatibility with Quiet Sync 1.0.2. SpyGuildKOS still handles protocol version checks and applies data using its own settings.
