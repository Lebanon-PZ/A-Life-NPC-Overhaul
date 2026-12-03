# A-Life NPC Overhaul - Viewpoint add-on (sub-mod)

Ships inside the main Workshop item (3827364142) as its own entry in the mod list. Optional, client-only
ZombieBuddy Java mod. Exposes `ALifeViewpoint` to Lua; the main mod's `ALifeView.screen` / `project3D` / `pixel`
(shared/ALifeNPCOverhaul/ALifeView.lua) uses it to place overlays and floor marks in Viewpoint 3D. Without it the
main mod hides them in 3D (look-to-talk, prompt, compass, look orders, reactions work without it).

- Hook: `viewpoint.game.WorldText.screen` (WorldToScreen) `.pixel(x, y, z, riseMetres, float[2])`, by reflection.
  Checked against Viewpoint 0.1.7. One level = 2.4494896 m. Renamed in a Viewpoint update = logs once, overlays hide.
- Lua API: `ALifeViewpoint.pixel(x,y,z,rise)` -> bool, `pixelX()`, `pixelY()`, `ok()`, `version()`.
- Built `--release 17`; game JRE is 25.

## Build + sign
```
.\build\build.ps1           # compile, jar (fixed timestamps = same bytes), sign -> .jar.zbs
.\build\build.ps1 -NoSign   # unsigned dev build
.\build\build.ps1 -KeyGen   # only if the key is lost: new key + new JavaModZBS line on the Steam profile
```
- Signing = ZombieBuddy ZBS: Ed25519 over `ZBS:<SteamID64>:<jar sha256>`, `.jar.zbs` beside the jar.
- SteamID64 76561198218796747 (Lebanon) must be the Workshop uploader.
- Public key on the Steam profile summary: `JavaModZBS:a4a56ed1241a1350261e2e4398590b2410ca9f76d82c444d665a25d59beb19b4`
- Private key: `%USERPROFILE%\.signing\ed25519-private.der`. Never in git or a zip. Back it up.
- Re-sign after every rebuild (build.ps1 does). Dec 1: shipped UNSIGNED for now (ZombieBuddy could not fetch the key: Steam profile HTTP 429); sign again once the authors.json PR is merged. release_check warns while unsigned, fails if a .zbs does not match.
- More: docs/PLAN-VIEWPOINT.md (main repo, not shipped).
