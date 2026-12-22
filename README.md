# UWP & XBOX Library Sync for Millennium

Automatically adds your Xbox app (Microsoft Store) games to Steam, with official artwork and store info.

> Windows only. This is a fork of [xwxfox/millennium-uwp-library-sync](https://github.com/xwxfox/millennium-uwp-library-sync).

<img width="1874" height="909" alt="image" src="https://github.com/user-attachments/assets/d14bb11f-da53-4cff-8702-20173a1b6fef" />

## Features

- **Games only** - Finds installed Xbox app games and leaves out ordinary Store apps such as Camera, Paint and Outlook.
- **Steam artwork** - Downloads the official box art, wide cover, background and logo for games that are also sold on Steam.
- **Store info on game pages** - Shows the Steam description, review summary, release date, developer, publisher, genres and screenshots, with buttons for the store page, guides and discussions.
- **No account or API key** - Artwork and store info come from Steam's public store.
- **Sync on startup** - Runs each time Steam loads. Can be turned off.
- **Per-game control** - Turn individual games on or off in a searchable list.
- **Leaves your other shortcuts alone** - Only entries the plugin created are changed, and `shortcuts.vdf` is backed up before each write.

## Installing

You need [Millennium](https://steambrew.app/) on Windows. This fork is not in the Millennium plugin store.

1. Download `uwp-library-sync-<version>.zip` from the [latest release](https://github.com/JoeysRetroHandhelds/millennium-uwp-library-sync/releases/latest). Don't use the "Source code" downloads: they aren't built and won't work.
2. Extract it into `<Steam folder>\millennium\plugins`, so that `plugin.json` ends up at `<Steam folder>\millennium\plugins\uwp-library-sync\plugin.json`.
3. Restart Steam, then enable the plugin under Steam menu -> Millennium -> Plugins.
4. Restart Steam again so the new shortcuts appear in your library.

To update, download the new ZIP and extract it over the old folder, then restart Steam.

### Building from source

For development, or to run the latest code (needs [Node.js](https://nodejs.org)):

1. Run `npm install --ignore-scripts`, then `npm run build`. This creates `.millennium/Dist/index.js`.
2. Copy `.millennium`, `backend` and `plugin.json` into `<Steam folder>\millennium\plugins\uwp-library-sync\`.
3. Follow steps 3 and 4 above.

## Usage

Settings are in Steam -> Millennium Library Manager -> UWP & XBOX Library Sync:

- **Resync Library** - Scan for games and update the Steam shortcuts now.
- **Managed Games** - Search, filter and choose which games are added.
- **Relaunch Steam** - Restart Steam, which is needed before new shortcuts appear.
- **Default DisableList** - Turn the built-in blocklist on or off.
- **Auto Resync on Startup** - Turn syncing at startup on or off.

To remove a game, turn it off in **Managed Games** and restart Steam.

<img width="1874" height="909" alt="plugin_settings" src="https://github.com/user-attachments/assets/e173fab8-4d93-4d96-9303-ec0a689c5952" />

## How it works

### Which games are added

An app is added when it is in the Start menu and its install folder contains `MicrosoftGame.config`, the file that ships with games built using Microsoft's GDK. Older or simpler Store games may not have this file and are skipped. Microsoft Solitaire Collection is one example.

A small default blocklist and your own **Managed Games** choices are applied on top of that.

### Artwork

Games are matched to Steam by exact title, so a game never gets another game's art. Images are saved to Steam's `userdata\<id>\config\grid` folder. Only missing images are added, so artwork you set yourself is never replaced. Each game is checked again after a week if something is still missing.

### Store info

Details are fetched the first time you open a game's page, then saved in `millennium\config\uwp-library-sync\store_info.json` and refreshed after a week. If Steam can't be reached, the saved copy is used.

### Launching

Each shortcut runs a small PowerShell script that starts the game through Windows' `IApplicationActivationManager`.

## Notes and limitations

- Steam must be restarted after a sync before new shortcuts appear.
- Games that aren't on Steam, or are listed there under a different title, get no artwork or store info.
- Store info is requested in English for the US store.
- Steam treats these as non-Steam games, so Steam achievements, cloud saves and trading cards are not available.
- The Steam overlay and controller settings may not work in every game.
- The store info panel depends on Steam's page layout, so a Steam update can hide it until the plugin is updated. It has not been tested in Big Picture.
- Games that need specific command-line arguments may not launch.

### Privacy

Game titles are sent to Steam's store search to find a match. Nothing else about your library is sent.

## File overview

| File | Purpose |
|------|---------|
| `backend/main.lua` | Plugin entry point and startup sync. |
| `backend/backend.lua` | Functions the interface can call. |
| `backend/sync.lua` | Runs a sync: reads and writes `shortcuts.vdf`, then fetches artwork. |
| `backend/uwp_discovery.lua` | Finds installed games and merges them into the shortcuts. |
| `backend/steam_store.lua` | Steam store lookups. |
| `backend/artwork.lua` | Downloads missing artwork. |
| `backend/store_info.lua` | Fetches and saves store details. |
| `backend/steam_user.lua` | Finds the current Steam user from `loginusers.vdf`. |
| `backend/vdf.lua` | Reads and writes binary VDF files. |
| `backend/client_manager.lua` | Writes the launcher script and reads app icons. |
| `backend/config.lua` | Saved settings. |
| `frontend/SettingsUI.tsx`, `frontend/ManageGamesModal.tsx` | Settings page and game list. |
| `frontend/storePanel.ts` | Store info panel on game pages. |

## License

[MIT](LICENSE)
