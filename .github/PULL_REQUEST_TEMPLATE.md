## Summary
<!-- Briefly describe what this PR fixes, adds, or improves. -->

## Verification Checklist
- [ ] Ran `scripts\export_patches.ps1 -VerifyRoundTrip` (0 mismatches, clean `overlay/` + `patches/` diff)
- [ ] Ran `scripts\verify_release.ps1 -Fast` (all syntax checks & probes PASS)
- [ ] Confirmed NO unmodified or proprietary base-game files (`game/`, `extracted/`, `dist/`, `tools/`) are included
- [ ] Added or updated a regression test in `overlay/dev/probe.lua` (if fixing a bug or exploit)
- [ ] Updated `CHANGELOG.md` (if user-facing)
