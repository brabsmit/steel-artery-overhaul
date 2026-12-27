<p align="center">
  <img src="workshop/preview.jpg" alt="Steel Artery: Grand Rail-Empire Overhaul" width="840">
</p>

<h1 align="center">Steel Artery: Grand Rail-Empire Overhaul (v2.3.0)</h1>

<p align="center">
  <strong>Open-source community overhaul &amp; modding foundation for <em>Steel Artery: Train City Builder</em> (v1.0.6, LÖVE 11.5)</strong>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License"></a>
  <a href="CHANGELOG.md"><img src="https://img.shields.io/badge/Version-2.3.0-brightgreen.svg" alt="Version 2.3.0"></a>
  <img src="https://img.shields.io/badge/Base%20Game-Steam%20v1.0.6-orange.svg" alt="Base Game v1.0.6">
  <a href="CONTRIBUTING.md"><img src="https://img.shields.io/badge/PRs-Welcome-brightgreen.svg" alt="PRs Welcome"></a>
</p>

---

**Steel Artery: Train City Builder** has an unforgettable premise — build a living multi-species city *on a moving train* — but development stalled after v1.0.6, Steam Workshop UGC was never enabled, and Nexus Mods has no game page or mod support yet.

This project is an **open-source, clean-room community overhaul** that fixes the game's core friction points and expands it across **17 phases** into a deep steampunk rail-empire simulator inspired by *Songs of Syx*, *Frostpunk*, and *Railway Empire* — while giving the entire Steel Artery community a clean, automated modding toolkit to build on.

> **Clean-Room Mod Policy:** This repository distributes **zero** base-game assets or unmodified base-game files. It tracks only 100% original overhaul code/sprites (`overlay/`) and unified `.patch` diffs (`patches/`). A legitimately owned Steam copy of *Steel Artery: Train City Builder* (v1.0.6) is required to install or build.

---

## Play It (1-Click Standalone Installer)

Your original Steam installation is **never modified**, and overhaul saves live in a separate folder (`%APPDATA%\LOVE\Steel Artery Train City Builder`) so your vanilla saves stay completely safe.

1. Download **`SteelArtery-Overhaul-Setup-v2.3.0.exe`** from **[GitHub Releases](https://github.com/brabsmit/steel-artery-overhaul/releases/latest)** and double-click it.
2. Confirm your auto-detected Steam folder and click **Install Overhaul**.
   - Automatically verifies your Steam v1.0.6 base `.exe` SHA-256 hash, applies and verifies all 268 overhaul files into `%LOCALAPPDATA%\Steel Artery - Overhaul`, bundles LÖVE 11.5, copies `sa_path_native.dll` from your Steam install for full-speed C++ pathfinding, and creates clean **Desktop & Start Menu shortcuts** (no `.bat` files or console windows).
3. Click **Launch Overhaul** (or double-click the **Steel Artery - Overhaul** Desktop shortcut)!

To uninstall anytime, use **Windows Settings → Installed Apps** (or run the **Uninstall Overhaul** Start Menu shortcut / re-open the setup `.exe` and click **Uninstall**). A portable `.zip` archive is also provided on GitHub Releases for manual/scripted installs.

---

## Screenshots (v2.3.0 In-Game — Integrated Train Art & Dynamic Night Lighting)

| Full 3-Story Integrated Train Metropolis (Day) | Dreadnought Prow & Dynamic Night Lighting (22:30) |
|---|---|
| ![Full Integrated Train](workshop/screenshots/01_grand_train.png) | ![Dreadnought Night](workshop/screenshots/06_dreadnought_night.png) |

| Dreadnought Bridge III, Chassis III & Leviathan Engine IV (Day) | Governance, Standing & Factions (`F2`) |
|---|---|
| ![Dreadnought Prow](workshop/screenshots/05_dreadnought_prow.png) | ![Governance](workshop/screenshots/02_governance_directory.png) |

| Sovereign Wonder & Living Continental Crises | 18 Handcrafted Rail Journey Events |
|---|---|
| ![Endgame Crises](workshop/screenshots/03_endgame_crises.png) | ![Journey Event](workshop/screenshots/04_journey_event.png) |

---

## Major Overhaul Highlights

- **25 New & Revived Buildings with Handcrafted Cutaway Pixel Art + 19 Unlocked Research Lines:** Compact Warehouse, Small Forge, Sand Filter, Charcoal Kiln, Capsule Cabin, Steaming Bathhouse, Grand Restaurant, General Store, Grand Sleeper Suite, Imperial Apothecary, Steam Distillation Plant, **The Verdant Dome**, **Imperial Tax Office**, **6 Grand Monuments** (Imperial Observatory, Cathedral of the Iron Rail, Grand Rail Amphitheater, Hall of Law and Justice, Grand Rail Bazaar, Imperial Pleasure Palace), **Dreadnought Tier III Trio** (Chassis III, Engine III, Bridge III), and the **Endgame Pinnacle** (Automaton Foundry, Imperial Dynamo Generator, Leviathan Electric Engine IV at 32,000 power) — all featuring 100% original dark-indigo cutaway steampunk pixel art crafted to match the core game's exact visual style.
- **The Grand Endgame (`Directory -> Endgame`):** Electrify your train, construct the 5-stage **Imperial Sovereign Wonder** (research-gated with clear prerequisite labels) to trigger **Golden Age Ascension**, climb infinite **Prestige Ranks**, and survive **Living Continental Crises** that actively erupt with 5-day deadlines, top-bar crimson alerts, empire-wide pressures, and **+25% Hero Bonuses**.
- **Living World & 4-Season Climate:** Spring Thaw, High Summer, Autumn Harvest, and The Long Frost (mitigated by warming buildings & electrification), plus **Dynamic Supply/Demand City Markets** (piecewise curve pricing with zero exploit loops) and rotating 3-day **Continental Market Waves**.
- **Songs of Syx-Inspired Governance & Factions:** Sign 1 of **4 Rail Baron Founding Charters** (Origins), balance **Multi-Species Civic Harmony** (Humans, Elves, Orcs), enact **Imperial Rail Edicts** & **4 timed Frostpunk-style Emergency Protocols**, manage **3 Political Factions**, climb **5 Imperial Standing Tiers** (*Outlaw → Grand Viceroy* with a 3rd Edict slot & daily stipend), spend reputation on **5 Imperial Favors**, collect daily Taxes & Depot Tribute, dispatch **Off-Map Expeditions**, and read your **Imperial Chronicle**.
- **The Living Train:** **Spatial Carriage Specializations** (Districts), **Citizen Skill Veterancy** (*Apprentice → Grandmaster*, immune to rich-resignation), **6 Innate Citizen Traits**, **Rail Depot Tier I–III Upgrades & Passenger Express**, Standing Auto-Trade (with treasury reserve), Regional City Contracts, and **18 Handcrafted Rail Journey Events**.
- **QoL, Pacing & Stability:** ~35-minute first departure, first-class **Freeplay** mode, declining quests costs `-100` rep instead of Game Over, Copy/Paste/Apply-All settings, Warehouse Smart Assign, **Train Directory (`F2` / `Ctrl+F`)** with Live Top-Bar Telemetry, production pause/caps/dismiss, atomic saves, automatic `overhaul_crash.log`, and 60 FPS on 300-agent / 1,000+ building trains.

> **Language Note:** All 9 base-game languages (`de`, `en`, `es`, `fr`, `ja`, `pl`, `pt`, `ru`, `zh`) now include native translations for core overhaul UI menus, tabs, trade, contracts, governance, and endgame panels (`overlay/locale/overhaul_i18n.lua`), with safe English fallback for narrative events — **further community translation PRs are very welcome!**

---

## Contribute or Build Your Own Sub-Mod (5-Minute Dev Setup)

Because Steel Artery has no official mod loader yet, this repo gives modders a complete, repeatable workflow with **21+ headless regression & performance probes**!

### Prerequisites
- Legitimately owned Steam copy of **Steel Artery: Train City Builder (v1.0.6)**
- Windows PowerShell 5.1+ & **Git for Windows**

### Setup
```powershell
git clone https://github.com/brabsmit/steel-artery-overhaul.git
cd steel-artery-overhaul
powershell -ExecutionPolicy Bypass -File scripts\setup_dev.ps1 -Verify
```
`setup_dev.ps1` extracts your local Steam copy into `extracted/`, fetches LÖVE 11.5 into `tools/`, reconstructs the editable `game/` tree from `patches/` + `overlay/`, builds `build/`, and runs `--probe smoke`.

### Daily Modding Loop
```powershell
# 1. Edit files inside game\ and test interactively
.\run.bat

# 2. Run targeted headless probes (auto-isolated in "Steel Artery Overhaul Probe" save dir)
.\run.bat --probe qa_fixes
.\run.bat --probe perfB

# 3. Export clean-room overlay/ + patches/ and prove 100% SHA-256 bit-for-bit round-trip
powershell -ExecutionPolicy Bypass -File scripts\export_patches.ps1 -VerifyRoundTrip

# 4. Run the full release gate (1,111-file Lua syntax check + probes + ZIP + installer verify)
powershell -ExecutionPolicy Bypass -File scripts\verify_release.ps1 -Fast
```

See **[CONTRIBUTING.md](CONTRIBUTING.md)** for guides on adding buildings, research lines, journey events, translations, and regression probes, plus **Good First Issues**!

---

## Repository Layout

| Path | Tracked in Git? | Purpose |
|---|---|---|
| `overlay/` | Yes | Brand-new original overhaul Lua modules, building/research packages, probes, and 25 handcrafted pixel-art PNG sprites |
| `patches/` | Yes | Unified `.patch` diffs applied cleanly to the Steam v1.0.6 baseline |
| `scripts/` | Yes | Dev setup (`setup_dev.ps1`), patch exporter (`export_patches.ps1`), builder (`build.ps1`), packager (`package_workshop.ps1`), release gate (`verify_release.ps1`), and end-user installer/uninstaller |
| `workshop/` | Yes | Banner art, Steam Community Guide BBCode, release & SteamCMD VDF guide |
| `extracted/` | Ignored | Local pristine unpack of your Steam `.exe` (never edit) |
| `game/` | Ignored | Local editable workspace reconstructed from `extracted/` + `patches/` + `overlay/` |
| `build/` | Ignored | Assembled playable directory run by `run.bat` |
| `dist/` | Ignored | Built distributable package, release ZIP, and `SHA256SUMS.txt` |

---

## Community & Credits

- **Original Game:** *Steel Artery: Train City Builder* by SoulAge23 / Crytivo ([Steam Store Page](https://store.steampowered.com/app/3602030/Steel_Artery_Train_City_Builder/)).
- **Overhaul Code, Scripts & Custom Art:** Licensed under the **[MIT License](LICENSE)** — fork freely, build sub-mods, share translations, and open PRs!
- **Full Version History:** See **[CHANGELOG.md](CHANGELOG.md)**.
