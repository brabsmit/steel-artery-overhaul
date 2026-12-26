Steel Artery - Overhaul @MOD_VERSION@
======================================
An overhaul for Steel Artery: Train City Builder @GAME_VERSION@ (LÖVE 11.5).

What it changes
---------------
* First departure in about 35 minutes at 1x: rebalanced early
  construction, research costs, starter stock, and extraction.
* Freeplay as a first-class New Game mode (sandbox on, no quests,
  no tutorial) with instant building and free research, plus a
  pause-menu Sandbox mode button.
* Declining a quest costs -100 Emperor reputation instead of
  ending the game; the campaign chain continues.
* New content & revived cut tech tree (25 new/revived buildings + 19
  unlocked research lines): sand filter, small forge, compact
  warehouse, Charcoal Kiln, Capsule Cabin (3 sleepers in 2x2), Steaming
  Bathhouse (4 bathers), Grand Restaurant (6-guest banquets), General
  Store & Grand Sleeper Suite (coin sinks + happiness), Imperial
  Apothecary (tonics & salves), Steam Distillation Plant (90% water
  recovery), The Verdant Dome superproject (all-climate glass
  conservatory), Imperial Tax Office, 6 Grand Monuments (Imperial
  Observatory, Cathedral of the Iron Rail, Grand Rail Amphitheater,
  Hall of Law and Justice, Grand Rail Bazaar, Imperial Pleasure Palace),
  Dreadnought Tier III trio (Chassis III, Engine III, Bridge III), and
  the Endgame Pinnacle (Automaton Foundry, Imperial Dynamo Generator,
  and Leviathan Electric Engine IV at 32,000 power).
* Grand Endgame (Train Directory -> Endgame tab): Electrify the train
  (+30% prod/research, +15% power), construct the 5-stage Imperial
  Sovereign Wonder to enter a Golden Age (+50% all empire output) and
  climb Infinite Imperial Prestige Ranks, and resolve 4 Continental
  Crises for huge rewards and permanent bonuses.
* Rail Baron Founding Charters & Live HUD Telemetry: Choose 1 of 4
  Founding Charters by Day 3 (or anytime in Freeplay) in Directory ->
  Governance (Iron Syndicate, Grand Merchant League, Imperial Academy,
  Sovereign Pioneer Guild) for unique starting kits and permanent
  empire perks; track live Season, Imperial Standing, Market Wave, and
  Emergency Protocols right on the top HUD bar; and encounter 18
  handcrafted Rail Journey Events while driving across the continent.
* The Living Train (Carriage Districts, Depot Upgrades, Emergency
  Protocols & Citizen Traits): Zoning matching buildings onto a chassis
  car specializes that carriage (Industrial Forge Car +20% local prod,
  Civic Quarters +2/hr morale, Academy Car +25% research/XP, Logistics
  Car -8% train weight, Engineering Car +10% power); upgrade City Rail
  Depots to Tier II Regional Hubs and Tier III Imperial Terminals (up
  to +400c, parts, gears & +10 rep/day) and operate the Imperial
  Passenger Express between depots; enact 4 timed 24h Frostpunk-style
  Emergency Protocols (Overclock, Rationing, Martial Law, Full Steam
  Ahead); and nurture citizens with 6 innate personal Traits.
* Living World & Civic Depth: 4-Season Continental Climate Cycle
  (Spring/Summer/Autumn/Winter affecting water, train speed, fuel burn,
  production, contracts, and cold morale mitigated by warming/power),
  Dynamic Supply-and-Demand City Markets with local scarcity/glut +
  rotating 3-day Continental Market Waves, Citizen Skill Mastery &
  Veteran Ranks (Apprentice -> Journeyman -> Master Artisan ->
  Grandmaster at +50% output and immune to rich-resignation), and 3
  Internal Political Factions (Guild of Iron & Steam, Merchant
  Syndicate, Civic Commons) with Loyal boons, Discontent penalties, and
  appeasement concessions.
* Imperial Standing & Reputation Favors (Train Directory -> Governance
  tab): Emperor reputation now drives 5 live standing tiers from
  Imperial Outlaw (< -50 rep: worse trade, +50% depot costs, -20%
  contracts) up to Grand Viceroy (700+ rep: 3rd active Edict slot,
  -15% buy / +15% sell, +35% contracts, 50% expedition cost, +50%
  depot tribute, and +150c/day stipend), plus 5 flat-cost repeatable
  Imperial Favors (Supply Drop, Express Expedition Dispatch, Free Royal
  Depot Charter, +2 RP Royal Grant, and Purchase Imperial Pardon).
* Imperial Rail-State Governance & Empire (Train Directory -> Governance
  & Empire tabs): Multi-Species Civic Harmony for Humans, Elves, and
  Orcs, 6 Imperial Rail Edicts, 8 earnable Mayor's Titles, 4-tier Daily
  Civic Taxation, daily Regional Depot Tribute (+100c & +20 coal/depot),
  4 dispatchable Off-Map Rail Expeditions, and a timestamped Imperial
  Chronicle logging your rail-state's history.
* Living World, Auto-Trade & Rail Depots: unlock City trade for bulk
  buying/selling (x10/x50/x100/Max) with Cheap/High regional arbitrage
  tags, per-resource Standing Auto-Trade rules on city arrival, city
  exports/imports intel on the Map Route tab, direct city recruitment,
  endless regional City Contracts, and permanent City Rail Depots
  (800 coins: better prices, half-price recruitment, +25% contracts,
  and free +100 coal / +250 dirty water arrival refueling).
* Rail Journey Events: 18 handcrafted mid-trip rail encounters
  (including biome-specific & deep-system events) every 12-20 km while
  driving with meaningful choices and automatic pause/resume.
* Colony-sim QoL & Smart Logistics: Copy/Paste/Apply-All building
  settings (Ctrl+C / Ctrl+V / All), Warehouse Smart Assign, cycle
  prev/next building ([ / ] or < / >), and a Train Directory (F2 /
  Ctrl+F / top-bar alert) with Blocked buildings, Citizens, Vital
  Supply Runway, and active City Contracts.
* Production controls & diagnostics: non-destructive pause,
  train-wide output caps, per-slot employee dismiss buttons with
  a 60-minute re-hire cooldown, and building-panel "Blocked: ..."
  status reasons.
* Rich-resignation transparency: workers who quit because their
  coins hit the cap now notify you with the reason instead of
  disappearing silently.
* Engines can burn logs as an alternative to coal (without
  hoarding logs when coal is available).
* Stuck-worker fixes: upper-story workplaces are reachable again,
  failed paths retry instead of freezing, and a stuck engine driver
  is replaced automatically (pause-safe).
* Tutorial polish: jump-to-departure button, fixed step 40 order,
  and relaxed toilet placement pins.
* Save robustness & performance: atomic temp+rename writes,
  update-path save serialization, frame-sliced loading, and 60 FPS
  / full 5x speed on large cities.

Install
-------
Run Install Overhaul.bat (or: powershell -ExecutionPolicy Bypass
-File install_overhaul.ps1). It extracts the game from your Steam
installation into a separate folder (by default %LOCALAPPDATA%\Steel
Artery - Overhaul), applies the overhaul, and drops in a standalone
LÖVE 11.5 runtime. The original Steam installation is never
modified, and Steam updates will not affect the overhaul copy.

Launch with "Play Steel Artery - Overhaul.bat" in the installed
folder. Add -Force to reinstall over an existing installation and
-Verify to run a built-in smoke test after installing.

Uninstall
---------
Run Uninstall Overhaul.bat. Only the overhaul folder is removed;
the Steam installation is untouched.

Notes
-----
* Requires owning Steel Artery on Steam (the installer extracts
  graphics, audio, and base assets from your own copy of the game).
* Built for game version @GAME_VERSION@ only. If Steam updates the
  game, the installer will refuse unless you pass -IgnoreBaseHash
  and accept the risk.
* New overhaul UI text (events, factions, edicts, endgame) is in
  English and falls back safely in all other game languages.
* The overhaul runs as an unfused LOVE copy, so its saves live in
  %APPDATA%\LOVE\Steel Artery Train City Builder — kept separate from
  your vanilla Steam save folder so your vanilla saves stay safe.
* To update to a newer overhaul version, re-run Install Overhaul.bat
  (add -Force to overwrite your existing overhaul folder cleanly).
