# Release & Steam Workshop Distribution Guide — Steel Artery: Grand Rail-Empire Overhaul (v2.3.0)

## 1. Build the Fresh v2.3.0 Release & Workshop Artifacts
From the repository root, run:
```powershell
powershell -ExecutionPolicy Bypass -File scripts\package_workshop.ps1
```
This builds:
- `dist\SteelArtery-Overhaul-Setup-v2.3.0.exe` — **recommended single-file Windows GUI installer** (embeds verified overlay + LÖVE 11.5 runtime + custom icon, creates Desktop/Start Menu shortcuts and Add/Remove Programs uninstaller, zero `.bat` files).
- `dist\SteelArtery-Overhaul-v2.3.0.zip` — portable archive for power users / manual installs.
- `dist\SHA256SUMS.txt` — SHA-256 release checksums covering the Setup `.exe`, portable `.zip`, `manifest.json`, and preview banner.
- `dist\workshop_upload.vdf` — ready-to-submit SteamCMD VDF (defaults to `visibility "2"` Private for safe preview before publishing; preserves `publishedfileid` from `workshop\workshop_item.vdf`).

## 2. Primary Distribution Channel (GitHub Releases / Nexus Mods + Steam Community Guide)
> **Important:** As of v1.0.6, Steam AppID `3602030` (*Steel Artery: Train City Builder*) does **not** have Steam Workshop UGC enabled on Steam's store backend, and the fused `.exe` has no native mod loader.

Recommended publish workflow:
1. Upload `dist\SteelArtery-Overhaul-Setup-v2.3.0.exe`, `dist\SteelArtery-Overhaul-v2.3.0.zip`, and `dist\SHA256SUMS.txt` to **GitHub Releases** (and/or **Nexus Mods**).
2. Post a **Steam Community Guide** on the `3602030` Steam Hub using `workshop\preview.jpg` as the guide cover and `workshop\STEAM_DESCRIPTION.bbcode` as the guide body (linking to your GitHub Release / Nexus download).
3. Players download and double-click **`SteelArtery-Overhaul-Setup-v2.3.0.exe`** — it locates their Steam copy via the registry / `libraryfolders.vdf`, verifies the base `.exe` hash, installs into `%LOCALAPPDATA%\Steel Artery - Overhaul` without modifying Steam, and keeps overhaul saves separate in `%APPDATA%\LOVE\Steel Artery Train City Builder`.

## 3. Steam Workshop Upload via SteamCMD (If Publisher Enables UGC for App 3602030)
If Crytivo enables Steam Workshop on `3602030`:
1. Download [SteamCMD](https://developer.valvesoftware.com/wiki/SteamCMD) and run:
   ```bat
   C:\steamcmd\steamcmd.exe +login YOUR_STEAM_USERNAME +workshop_build_item "<REPO_ROOT>\dist\workshop_upload.vdf" +quit
   ```
2. On first upload, SteamCMD assigns a `publishedfileid` and writes it into `dist\workshop_upload.vdf`. Copy that ID into `workshop\workshop_item.vdf` so future `package_workshop.ps1` runs update the same item instead of creating duplicates.
3. Verify the private item (`visibility "2"`) on Steam, replace `<THIS_ITEM_ID>` in the description, then flip visibility to Public (`0`).
