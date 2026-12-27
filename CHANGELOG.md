# Changelog — Steel Artery: Grand Rail-Empire Overhaul

All notable changes for this community overhaul mod targeting **Steel Artery: Train City Builder v1.0.6**.

## [2.2.1] — Dynamic Night Lighting & Launch Polish

### Atmospheric Dynamic 2D Lighting (All 24 Superstructure & Locomotive Buildings)
- **Dreadnought Bridge Searchlights (`cabin_t3`):** Added twin night searchlight cones (1,350 px golden prow headlamp + 900 px high-angle navigation beam) plus warm interior lighting across the glass Observation Bridge, Captain's War Room, Machinery Deck, and Crew Quarters (`19:00–05:00`).
- **Engine & Industrial Glows:** Electric cyan aether core & copper coil lighting on **Leviathan Engine IV (`engine_t4`)**, twin blazing amber fireboxes on **Engine III (`engine_t3`)**, crackling cyan Tesla arcs on **Imperial Dynamo Generator**, glowing hearth/furnace lighting on **Automaton Foundry**, **Charcoal Kiln**, and **Small Forge**, and turquoise thermal pool illumination on the **Steaming Bathhouse**.
- **Nighttime Civic & Monument Atmosphere:** Custom-placed warm chandeliers, stained-glass glows, stage footlights, conservatory lanterns, and cabin lamps across all 6 Grand Monuments and service buildings.

### Gameplay, UX & Packaging Polish
- **Journey Event Modal Safety:** Blocked speed hotkeys (`1`–`4`, `Space`) while a Rail Journey Event modal is open so time cannot be accidentally unpaused behind an encounter (`game_events.lua`).
- **Engine Fuel Bar Overflow Fix:** Clamped the Engine inspector fuel drawbar max to `math.max(base_time, current_time)` so Pioneer/buffed fuel tanks never overflow past 100% (`UI/building/engine.lua`).
- **Immediate Viceroy Edict Cap Enforcement:** Dropping below Grand Viceroy now trims the most recently enacted 3rd edict immediately (on the next hour check or toggle) instead of waiting until midnight (`train/governance.lua`).
- **Cross-Platform Portable ZIP:** `package_workshop.ps1` now builds release `.zip` archives with POSIX forward-slash (`/`) paths for clean extraction on Steam Deck, Linux, macOS, and 7-Zip.
- Fixed a duplicated `elseif` branch in the `sandfilter` dev probe (`dev/probe.lua`).

---

## [2.2.0] — Handcrafted Steampunk Art Overhaul

### Complete Visual Overhaul (All 25 Modded Buildings)
- **100% Original Handcrafted Cutaway Pixel Art (`16 px/tile`):** Replaced all 25 programmatic placeholder building sprites with detailed, side-view cross-section steampunk pixel art tailored to match *Steel Artery*'s native dark-indigo steel, warm mahogany, brass, and glowing hearth/cyan palette:
  - **Dreadnought Locomotive Stack:** 6-story **Dreadnought Sovereign Bridge (`cabin_t3`)** with glass observation nose, imperial golden eagle prow, war room, spiral stairs & armored cowcatcher; 8-wheel heavy **Dreadnought Chassis III (`chassis_t3`)**; twin-boiler **Engine III (`engine_t3`)**; and glowing cyan **Leviathan Electric Engine IV (`engine_t4`)**.
  - **Grand Monuments & Civic Halls:** **Cathedral of the Iron Rail** (gothic stained-glass rose window & pipe organ), **Imperial Observatory** (domed brass telescope & star charts), **Grand Rail Amphitheater** (velvet curtain stage & balconies), **The Verdant Dome** (arched glass botanical conservatory), **Imperial Pleasure Palace**, **Grand Rail Bazaar**, **Hall of Law and Justice**, and **Imperial Tax Office** (vault door & ledger hall).
  - **Endgame Industry & Starters:** **Imperial Dynamo Generator** (crackling cyan Tesla coils), **Automaton Foundry** (clockwork brass gantry), **Steaming Bathhouse**, **Steam Distillation Plant**, **Imperial Apothecary**, **Charcoal Kiln**, **Small Forge**, **Sand Filter**, **Grand Restaurant**, **General Store**, **Grand Sleeper Suite**, **Capsule Cabin**, and **Compact Warehouse**.
- **UI Polish:** Fixed Train Directory viewport height clamping (`panel_directory.lua`) to use `C.runtime_UIscale` so tall tabs clamp accurately at every UI scale.

---

## [2.1.0] — The Living Empire & Standalone Installer

### Gameplay & Endgame Depth
- **Living Continental Crises (`train/wonder.lua`):** Crises now actively erupt during mid/late-game (Day 10+, 1+ Rail Depot, or Wonder Stage I+) with 5-day deadlines, real empire-wide pressures (*Great Frost* cold chill, *Provincial Famine* Commons unrest, *Iron Embargo* +15% buy prices, *Railhead Uprising* -20% depot tribute), crimson top-bar HUD alerts (`[CRISIS 5d]`), and **+25% Hero Bonus** rewards when resolved in time!
- **8-Language Community Localization Pack (`locale/overhaul_i18n.lua`):** Native translations for core overhaul UI menus, Directory tabs, Trade/Contracts, Production Controls, Runway, Governance, Empire, and Endgame panels across **German, Spanish, French, Japanese, Polish, Portuguese, Russian, and Chinese** — verified 1:1 on printf format specifiers.
- **Wonder Research Prerequisite Labels:** `Directory -> Endgame` now explicitly names the required late-game research (with `[OK]` / `[REQUIRED]` badges) for each Wonder Stage.
- **Balance & Performance Hardening:**
  - Replaced per-call building loops in `districts`, `factions`, `governance`, and `veterancy` caches with O(1) `T.building_structure_revision` tracking in `runtime_lists.lua` (instant cache hits + zero same-minute swap staleness).
  - Capped Tax Office bonus at 3 offices (`+60%` max) and added a once-per-day tax tier change guard to prevent midnight tax-flipping.
  - Dynamically clamped Train Directory scroll height to the current viewport & UI scale so Close/tabs never clip off-screen in windowed mode.
  - Fixed `frost_refugee_convoy` cold biome keys (`ice_desert`, `taiga`, `tundra`, `mountains`) and updated Freeplay F2 hotkey help text.

### Standalone Windows Installer (`SteelArtery-Overhaul-Setup-v2.1.0.exe`)
- **Single-File Windows GUI Installer:** Zero `.bat` files or `.zip` extraction — embeds the verified overhaul overlay, LÖVE 11.5 runtime, custom steampunk `overhaul.ico`, and pixel-art banner header right inside one ~5 MB `.exe`.
- **Built-In Update Checker & Quick Links:** Check GitHub Releases for newer versions right inside the installer, open your Save & Crash Log folder in 1 click, create clean Desktop & Start Menu `.lnk` shortcuts, and uninstall anytime from Windows Settings → Installed Apps.

---

## [2.0.0] — Grand Rail-Empire Overhaul (Production Release)

### Major Gameplay Overhaul (Phases 1–17)
- **25 New & Revived Buildings:** Tier III–IV locomotive & carriage stack (`chassis_t3`, `engine_t3`, `engine_t4`, `cabin_t3`), early-game compact starters (`warehouse_compact`, `small_forge`, `sand_filter`, `charcoal_kiln`), services & workshops (`capsule_cabin`, `bathhouse`, `tavern_restaurant`, `general_store`, `luxury_cabin`, `apothecary_clinic`, `steam_distiller`), Grand Monuments (`iron_cathedral`, `rail_amphitheater`, `grand_observatory`, `verdant_dome`), Imperial Governance buildings (`tax_office`, `hall_of_justice`, `grand_bazaar`, `pleasure_palace`), and Endgame Powerups (`dynamo_generator`, `automaton_foundry`).
- **19 Unlocked Research Lines:** Full dependency arrows and balanced progression from early filtration & charcoal through Electricity and Leviathan Drive IV.
- **City Economy, Trade & Depots:** 20-resource city trading with integrated market-pressure pricing, Standing Auto-Trade rules (with treasury reserve), Rail Depot Tier I–III upgrades, Passenger Express fares, and 3-day Regional City Contracts.
- **4-Season Continental Climate & Dynamic Markets:** 7-day seasonal rotation (Spring Thaw, High Summer, Autumn Harvest, The Long Frost) affecting water collection, train physics speed, fuel burn, production, and winter commodity pricing, plus rolling continent-wide Market Waves.
- **Songs of Syx-Inspired Civic Depth:** Multi-species Civic Harmony (Humans, Elves, Orcs), 6 Imperial Rail Edicts, 8 Mayor's Titles, 3 Political Factions (Industrial Guild, Merchant Syndicate, Commons Assembly) with Loyalty Boons & Discontent penalties, Citizen Skill Veterancy (Novice → Grandmaster) and 6 Innate Citizen Traits.
- **The Living Train:** Spatial Carriage Specializations (Industrial Foundry, Residential Quarters, Civic Quarters, Research Lab, Trade Vault Car), 4 Frostpunk-style Emergency Protocols, and 4 Rail Baron Founding Charters.
- **Grand Endgame:** 5-Stage Sovereign Wonder (culminating in a permanent Golden Age), infinite Prestige Ranks, 4 Continental Crises, and Imperial Standing tiers (Outlaw → Grand Viceroy) with 5 spendable Imperial Favors.
- **18 Handcrafted Journey Events** with meaningful choices, biome/season gating, and full save/load modal persistence.
- **Live Top-Bar Empire Telemetry & Directory (`F2` / `Ctrl+F`)** with 7 dedicated tabs, real-time supply runway, and Freeplay / Sandbox mode.

### Quality Assurance & Production Hardening
- Fixed Day-8 Summer crash (`'drinks'` need key) and added nil-safe need mutation guards.
- Unified reward delivery (`train/delivery.lua`) using real deck drops (`IT.add`) on walkable tiles, partial coin crediting, weight tracking, and live research-badge refreshes so rewards never silently vanish.
- Closed all same-city economy & favor exploits (integrated curve pricing, decoupled buy/sell spread, contract completion deduplication, 3-day favor & appeasement cooldowns, 10 km arrival gating, outgoing slot-lock respect, and multi-warehouse buy splitting).
- Wired speed multipliers into train physics (`moving.lua`), scaled time-based production recipes, fixed Martial Law dirt recount, fixed Grandmaster rich-resignation immunity, and added fingerprinted caching for high-population performance (`300+` agents, `1,000+` buildings, `0` sim lag).
- Fixed save/load edge cases (Journey Event modal recovery, Quest 1 decline + reload preserving Glory chain, tutorial step 42 & starter-building unlocks, final quest decline guard, legacy pre-v2.0 Founding Charter grace window).
- Added isolated probe save directory (`Steel Artery Overhaul Probe`), automatic crash logging (`overhaul_crash.log`), single-command release verification (`scripts/verify_release.ps1`), SHA-256 checksums (`dist/SHA256SUMS.txt`), and hardened installer/uninstaller safety guards with native pathfinding DLL support (`sa_path_native.dll`).
