# Lethal Company: optimization mods installer

[Русская версия](README_RU.md)

Recent versions of Lethal Company can suffer from frequent stuttering, short freezes, and sudden FPS drops — even on powerful PCs. This project was created to make the game run more smoothly and improve performance without having to search for, download, and configure optimization mods manually.

A Windows script that installs a set of performance mods for Lethal Company (Steam version) with BepInEx. It downloads the mods from [Thunderstore](https://thunderstore.io) and sets them up in the game folder automatically.

## Requirements

- Windows with PowerShell 5.1 or newer (included in Windows 10 and 11)
- Lethal Company installed through Steam, or a copy in any other folder
- Internet connection

## Usage

1. Download the repository (Code → Download ZIP) and unzip it.
2. Double-click `LC-Optimize.bat`.
3. Choose an option in the menu:
   - `1` installs or updates the mods in the Steam copy of the game. This is the default, so you can just press Enter.
   - `2` disables the mods in the Steam copy.
   - `3` works with a game in another folder (a non-Steam copy). Paste the path to the folder that contains `Lethal Company.exe`, then choose install or uninstall.
4. If the Steam copy is not found automatically, the script asks for the path. In Steam: right-click the game → Manage → Browse local files.

Close the game before installing or uninstalling. The installer checks this and waits for you.

The script's messages are in Russian.

### Command-line options

Run from PowerShell in the script folder:

| Command | What it does |
|---|---|
| `.\LC-Optimize.ps1 -DryRun` | Shows what would be installed. Downloads and changes nothing. |
| `.\LC-Optimize.ps1 -Install` | Installs or updates the mods. |
| `.\LC-Optimize.ps1 -Uninstall` | Disables the mods. |
| `.\LC-Optimize.ps1 -GamePath "D:\Games\Lethal Company"` | Sets the game folder manually. |

## Mods installed

- **BepInExPack** (mod loader, a dependency of the others)
- LethalPerformance
- CullFactory
- PathfindingLagFix
- AsyncLoggers
- LethalSponge
- LightsOut

The script also pulls in any dependencies these mods need, and removes the obsolete mod AdiBTW-Loadstone if it is present.

## Uninstall

Run `LC-Optimize.bat` and choose `2` (or `3`, then `2`, for a game in another folder). The `BepInEx` folder is renamed to `BepInEx_backup_<date>` instead of being deleted, so you can remove it yourself later or restore it.

## Notes

- Mods are downloaded from Thunderstore. Each mod belongs to its author, so this repository does not include any mod files.
- Mods can change game behavior. If something breaks, uninstall with option `2` and check the mod pages for known issues.
- The first launch after installing can take longer than usual.
