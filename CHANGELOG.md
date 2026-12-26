# Changelog — Steel Artery: Grand Rail-Empire Overhaul

All notable changes for this community overhaul mod targeting **Steel Artery: Train City Builder v1.0.6**.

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
