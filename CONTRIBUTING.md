# Contributing to Steel Artery: Grand Rail-Empire Overhaul

Thank you for helping keep **Steel Artery: Train City Builder** alive and thriving!
Because the original developer left the game unfinished and there is no official
mod loader or Steam Workshop support yet, this repository serves as both the
**Grand Rail-Empire Overhaul** and an **open-source modding foundation** for the
entire Steel Artery community.

Whether you want to fix a bug, rebalance a recipe, translate the overhaul into
your language, draw new pixel-art sprites, add new buildings or Journey Events,
or fork the repo to build your own sub-mod — you are welcome here.

---

## Clean-Room Architecture (Important!)

To respect the original developer's IP and keep this repository 100% legal and
DMCA-safe on GitHub:
- **Never commit base-game files** (`extracted/`, `game/`, `build/`, `dist/`, `tools/` are all gitignored).
- Brand-new original files live in **`overlay/`** (our Lua modules, new building/research packages, custom pixel-art PNGs, dev probes).
- Modifications to base-game Lua files live in **`patches/`** as clean unified `.patch` diffs against the pristine Steam v1.0.6 baseline.

You never have to write `.patch` files by hand — our scripts handle everything automatically!

---

## 5-Minute Developer Setup (Windows)

**Prerequisites:**
- A legitimately owned Steam copy of **Steel Artery: Train City Builder (v1.0.6)**
- **Git for Windows** (`git` on `PATH`)
- Windows PowerShell 5.1+ (built into Windows)

**Steps:**
1. Fork **[brabsmit/steel-artery-overhaul](https://github.com/brabsmit/steel-artery-overhaul)** and clone your fork:
   ```powershell
   git clone https://github.com/<your-username>/steel-artery-overhaul.git
   cd steel-artery-overhaul
   ```
2. Run the one-command setup script:
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\setup_dev.ps1 -Verify
   ```
   This automatically locates your Steam install, extracts the pristine v1.0.6 baseline into `extracted/`, downloads LÖVE 11.5 into `tools/`, reconstructs your editable `game/` workspace from `patches/` + `overlay/`, builds `build/`, and runs `--probe smoke`.
3. Launch the game anytime with:
   ```bat
   run.bat
   ```

---

## Making Changes & Opening a Pull Request

1. **Edit files directly in `game/`** and test locally with `run.bat` (or `run.bat --probe <name>`).
   - Automated probes automatically save to an isolated `Steel Artery Overhaul Probe` directory, so your personal saves and settings are never touched.
2. **Export your clean-room diff & verify bit-for-bit round-trip fidelity:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\export_patches.ps1 -VerifyRoundTrip
   ```
   This updates `overlay/` and `patches/` and verifies every single modified & new file reconstructs with matching SHA-256 hashes.
3. **Run the automated release gate:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\verify_release.ps1 -Fast
   ```
   For major simulation/economy/save changes, run the full 21-probe suite without `-Fast`.
4. **Commit only `overlay/`, `patches/`, `scripts/`, and docs**, then open a Pull Request!

---

## Great Ways to Contribute (Good First Issues)

- **Translations (High Impact!):** All 9 base-game languages (`de`, `es`, `fr`, `ja`, `pl`, `pt`, `ru`, `zh`) currently fall back to English for new overhaul strings in `overlay/train/*.lua` and `patches/locale/en_interface.lua.patch`. Localization PRs are super welcome!
- **New Rail Journey Events:** Add new narrative encounters in `overlay/train/journey_events.lua` (with biome/season gating and at least one free choice).
- **New Buildings & Pixel Art:** Follow any package in `overlay/data/game_modes/campaign/buildings/` (e.g. `sand_filter` or `charcoal_kiln`) — each needs `building.lua`, `locale.lua`, `visual.lua`, and an original pixel-art `.png` sprite.
- **Balance Tuning & Regression Probes:** Add new test cases to `overlay/dev/probe.lua` (`qa_fixes` or dedicated probes) whenever you fix a bug or exploit.
- **Linux / Steam Deck Support:** Help port `install_overhaul.ps1` / `setup_dev.ps1` to bash/sh for Steam Deck & Linux players!

---

## Submitting Bug Reports

If you hit a crash, attach **`overhaul_crash.log`** from:
`%APPDATA%\LOVE\Steel Artery Train City Builder\overhaul_crash.log`
along with your save file (if reproducible) and steps to trigger the issue.
