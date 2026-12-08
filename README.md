# densfix – SpyGuildKOS

A World of Warcraft companion add-on for **SpyGuildKOS**. It routes sync replies through the guild addon channel so responses are not lost when a guildmate logs out.

## Requirements

- [Spy](https://www.curseforge.com/wow/addons/spy)
- [SpyGuildKOS](https://www.curseforge.com/wow/addons/spy-guild-kos)
- The companion add-on enabled in WoW

## Installation

### WowUp (WoW Forever)

1. Install **Spy** and **SpyGuildKOS** for WoW Forever.
2. In WowUp, select **WoW Forever** and open **Get Addons → Install from URL**.
3. Paste `https://github.com/andrewdens/densfix-spyguildkos` into **Addon URL** and confirm the install.
4. In WoW, enable **Spy**, **SpyGuildKOS**, and **densfix – SpyGuildKOS** in the AddOns list.

WowUp uses the repository URL to check for future releases. [WowUp installation guide](https://wowup.io/guide/get-addons/overview)

### Manual installation

1. Install and enable **Spy** and **SpyGuildKOS**.
2. Download this repository and extract the folder as `densfix - SpyGuildKOS`.
3. Place it in `Interface/AddOns/densfix - SpyGuildKOS`.
4. Keep `densfix - SpyGuildKOS.toc` and `QuietSync.lua` in the folder.
5. Enable **densfix – SpyGuildKOS** in the AddOns list.

The add-on declares interface versions `16001` and `20506` and loads `SpyGuildKOS` as a dependency.

## Scheduled Sync

Open **Options > AddOns > Densfix SpyGuildKOS** or run `/dfkos` to:

- Enable or disable scheduled full-list pushes
- Set the push interval

The default is every 10 minutes. Each client with the companion can push the current SpyGuildKOS list while in a guild and sync is enabled.

## How It Works

- Full-list replies are broadcast to the guild instead of sent only to the requesting player.
- Guild KOS entries, removals, rules, and exemptions remain compatible with normal SpyGuildKOS sync handling.
- `PULL` and `PONG` requests are sent to their intended guildmate through a hidden guild addon channel.
- Existing guild sync traffic, including incremental updates and `/spykos push`, continues using the normal SpyGuildKOS channel.
- Guildmates with only SpyGuildKOS can receive broadcasts and incremental updates. Automatic addressed requests require the companion on the responding client.

Run `/dfkos debug` to enable or disable sync diagnostics in chat. Diagnostics include applied incoming list changes and outgoing sync updates, including individual changes, manual and scheduled pushes, and replies to list requests. Full lists can span several outgoing messages.

## License

See [LICENSE](LICENSE) if one is added to the repository.
