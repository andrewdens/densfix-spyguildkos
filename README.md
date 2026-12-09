# densfix – SpyGuildKOS

A World of Warcraft companion add-on for **SpyGuildKOS**. It sends sync traffic through addon whispers and hides player-not-found chat messages associated with recent sync whispers.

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

## How It Works

- Addressed sync messages use the standard SpyGuildKOS whisper protocol, including with guildmates running only SpyGuildKOS.
- Guild-wide operations, including incremental updates and `/spykos push`, send individual addon whispers to online guildmates.
- A guildmate who logs out during a transfer can catch up through the normal SpyGuildKOS login sync.
- Chat diagnostics are off by default. Run `/dfkos debug` to toggle them. Direct list sends show one announcement per recipient. Guild-wide list and score sends each show one announcement for all online guild members.

## License

See [LICENSE](LICENSE) if one is added to the repository.
