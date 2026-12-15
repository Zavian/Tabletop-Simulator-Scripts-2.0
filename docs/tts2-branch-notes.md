# Branch `tts2-fixes`: TTS 2.0 migration notes

Running log of what changed on this branch and why, for the merge into `master`.
Newest entries at the bottom of each section.

## TTS 2.0 behaviour changes that affect our code

| Change in 2.0 | Effect on us | How we handle it |
|---|---|---|
| **Nested-script protection.** Global is stopped if it *copies* (clone, infinite bag refill) an object whose script contains the text `setLuaScript`. Reloading doesn't restart it, and neither does Keep Stopped; only loading a save does. Allow (Unsafe) crashed the game once. | Infinite bags stopped working, and so did everything else in Global. | No token, notecard or bag-template script contains `setLuaScript`. Test: `global.lua` › "no copyable object contains setLuaScript". |
| **`UI.getXmlTable()` is empty for about a frame after `UI.setXmlTable()`.** | Clicking Link errored (`grid is nil`): the HP bar redraw emptied the table before the stress bar read it. | The checker caches the last table it set (`getXml`/`setXml` in `player_injector.lua`). |
| **`UI.getAttribute()` returns the old value until the next frame after `UI.setAttribute()`.** | Anything that reads UI state back miscounts when two changes land in the same frame. | Keep state in Lua and only write to the UI. The mini's pips come from `data`, and monster conditions from a `conditions` table. |
| **Script autoplay (`local.ide.autoplay`, default on).** When it is off, a script that another script writes (`setLuaScript` + `reload`) waits for the on-screen **Play · Script** button. Objects that are already running keep running. It is a local preference. The CLI cannot change it, and pressing Play does not turn it back on. | After Link, the mini's script did not run (`getHP` nil) until Play was pressed. A save load can come up the same way. | Turn autoplay back on in the TTS script editor. Until then `tests/run.mjs` and `tools/deploy.mjs` press Play when it shows. |
| **The Steam cloud URL host was rewritten** (`cloud-3.steamusercontent.com` → `steamusercontent-a.akamaihd.net`). | Only a diff between the stored Global script and our bundle. | Nothing needed. |

## Fixes

- **Hitches when turning the camera** (`monster_ui`): every token re-sent its panel attributes on every camera turn, and each send re-lays out the whole panel. Now it only sends values that changed, rounds the angle to 5°, and waits for the camera to settle. Measured with an 8 s camera sweep: 31 ms average with 32 frames ≥150 ms before, 12 ms with 0 after.
- **Unused `Utils.setLuaScript`** removed (`utils.lua`). It was the only reason token and notecard scripts tripped the protection.
- **Infinite containers:** any `infinite_container` bag rejects drops unless it is being searched, so bags hold mixed objects and only change on purpose (`main.lua` `tryObjectEnterContainer`).
- **Player checkers:**
  - Link no longer errors (see the `getXmlTable` row above).
  - Collisions that are not a player's drop are ignored. That removes the nil-concat error and the "We have a token saved…" chat spam on load.
  - The mini's suffer/heal now update from data, so two hits in one frame mark two pips.
- **Monster tokens:** conditions are tracked in Lua, so a max-HP change (panel rebuild) in the same frame keeps bloodied and the others.
- **NPC Commander:**
  - `debug` was a global, which replaced Lua's built-in `debug` library; it is local now.
  - The Update-token dialog passes a default text before its callback.

## Tooling

- `themes/`: Candlelight, Lantern, Slate and Nightwatch clarity themes, generated from Dark by `themes/build.mjs` with WCAG contrast checks.
- `.mcp.json`: official TTS MCP server (`tts.exe mcp`).
- `tools/tts.mjs`: CLI wrapper shared by the scripts below.
- `tools/deploy.mjs <bundle...> [--save file]`: pushes `dist/` bundles to every object running them, including templates inside infinite bags, then reloads. After a `player_injector` deploy it clicks Link on each checker.
- `tests/run.mjs [filter] [--keep]`: live test suite. It snapshots the table, runs `tests/cases/*.lua`, fails on new script errors in chat, then restores the table.

## Table and save changes (not in git)

- `TS_Save_106.json` is the current table (renamed from the cleaned copy). The old `TS_Save_105.json` is in `archive/` (gitignored). A backup of the earlier saves is in `Documents/My Games/Tabletop Simulator/SaveBackups_2026-12-15`.
- Stored notecards in the props bag (11) and every bag template had the unused helper stripped. The rest of their code is unchanged. Notecards still run an older `clever_notecard` script than the one in `dist/`.
- Checker 3d77e1 now runs the current player injector.

## Known gaps / follow-ups

- Not covered by tests yet: flying, movement measurement, garden, fog controller, diorama stacker.
- Read-after-write audit (2026-12-16): no live code reads UI state back in the same frame. The remaining `getXmlTable`/`getAttribute` reads are in `src/deprecated/` and `src/modules/injected/player.lua`, and neither is bundled. Garden's `UI.getXml()` runs 2+ frames after loading.
- `src/modules/injected/player.lua` looks unused (the injected mini script lives inside `player_injector.lua`).
- The TTS static checker flags about 60 possible nil values in `board_mirror`; most are probably false positives.
