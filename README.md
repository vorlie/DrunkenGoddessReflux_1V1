# Drunken Goddess Reflux — 1v1 Multiplayer Mod (Proof of Concept)

> **Status: Archived / Proof of Concept.**  
> This repository documents an exploratory, unofficial fan prototype for 1v1 multiplayer in *Drunken Goddess Reflux* (`PUKEY_GODDESS_SHOT_TRICK`, Steam AppID `4150720`). While runtime hooking, turn-waiting, and TCP glass-selection sync are technically feasible via UE4SS, retrofitting full, bug-free multiplayer onto an asymmetric, Blueprint/GAS-driven single-player game requires extensive trial and error. Proper 1v1 multiplayer is best implemented natively by the original developers.

---

## What Was Proven / Works

- **UE 5.8 + Proton Injection:** `zDEV-UE4SS_v4.0.0` injects cleanly via `dwmapi.dll` proxy under Linux/Proton (`GE-Proton11-17-x86_64`) with `WINEDLLOVERRIDES="dwmapi=n,b"`.
- **Runtime Reflection & Tracing:**
  - `inspector.lua` (`F9`) dumps **630 classes, 114 structs, 61 enums, and 1,357 functions** from `/Script/Bacchus` and runtime-loaded Blueprints.
  - `tracer.lua` (`F8`) logs live calls across 24 core turn, deck, glass, drink, trick, and state-machine functions.
- **Complete Turn State Machine Mapped:**
  ```
  GA_MainGameState_Start_C
    -> GA_MainGameState_PlayDrinkToBoard_C     (SetupDrinkDeck, ShuffleDrinkDeck, AddGlassToBoard x3)
    -> GA_MainGameState_ShuffleDrinksOnBoard_C (GlassPlacementHandler:Shuffle)
    -> GA_MainGameState_SelectTrickCard_C      (optional NotifyTrickUsed)
    -> GA_MainGameState_SelectGlassPlayer_C    (Glass:Select(Player))
    -> GA_MainGameState_SelectGlassBartender_C (Glass:Select(Bartender))
    -> GA_MainGameState_SelectedGlassBoth_C    (TakeSelectedGlass, DrinkerStatus:Drink, AddCurrentTurn)
    -> GA_MainGameState_DrawCard_C
    -> GA_MainGameState_SuggestChangeRules_C   (SelectRandomFamSkillItem, ApplyFamSkill)
  ```
- **Mirror-Perspective Networking Plumbing (`native/dg_net/`):**
  - Standalone C++17 length-prefixed TCP library and JSONL IPC bridge (`dg_net.dll` + `dg_net_bridge.exe` for Windows x64 via MinGW-w64, plus native Linux `dg_net_bridge`).
  - Verified end-to-end with `scripts/mock_peer.py`.
- **Visual L/C/R Glass Ordering & Non-Blocking Turn-Waiting:**
  - Orders table glasses via `BCS_GlassPlacementHandler:GetGlassLeft()` / `GetGlassCenter()` / `GetGlassRight()` (`disp=1, 0, -1`).
  - Cancels `GA_MainGameState_SelectGlassBartender_C` via `K2_EndAbility()` to pause without freezing the game thread, and resumes via `K2_GiveAbilityAndActivateOnce()`.

---

## Scope, Limitations & Known Issues

1. **Asymmetric Single-Player Game Design:**
   - The base game is not symmetric: the Player uses trick cards/items with a lower alcohol limit, while Femme Soule has a higher alcohol limit and proposes "Fam Rules" (`DA_FamSkillItem_*`).
   - Supporting full 1v1 parity would require equalizing stats and writing per-card hooks for every `BP_SkillEffect_*`, coin flip, multi-drink effect, and rule proposal.
2. **Blueprint / GAS Visual & Double-Drink Desyncs:**
   - `GA_MainGameState_SelectGlassBartender_C:Random Choice ` was not invoked as expected in the Blueprint graph, so post-hoc swapping inside `BCS_Glass:Select` caused Femme Soule to visually point at a different glass—and because `TakeSelectedGlass` loops for multi-drink skills, calling `Deselect()` + `Select()` could cause her to drink **both** glasses.
   - Switching to direct injection (`K2_EndAbility()` → `target:Select(bartender)` → `GA_MainGameState_SelectedGlassBoth_C`) avoids AI double-selection, but bypasses her native pointing animation and still needs full live playtesting across edge cases.
3. **Trick-Card Glass Targeting:**
   - Trick cards that target a glass also trigger `BCS_Glass:Select(Player)` during `SelectTrickCard`. The prototype gates this using `BCS_MainGameStateAbility:TransitionToNextState` tracking.
4. **Local TCP Only (No Steamworks P2P Yet):**
   - `dg_net` implements the `ITransport` interface with Winsock2/POSIX loopback TCP. Steamworks P2P (`ISteamMatchmaking` + `ISteamNetworkingMessages` / `ISteamNetworkingSockets`) against the game's bundled `Steamv164` SDK was not implemented.
5. **UE4SS Lua IPC Tradeoff:**
   - `UE4SS.dll` statically links Lua 5.4 without exporting `lua_*` C API symbols, and UE4SS C++ mods require MSVC ABI rather than MinGW-w64. To stay cross-platform without MSVC dependencies, Lua talks to `dg_net_bridge` through append-only JSONL files (`ipc_in.jsonl` / `ipc_out.jsonl`) polled every 50 ms via `LoopAsync`.
6. **Untested Multi-Instance & Round-End Flows:**
   - The prototype was tested against `scripts/mock_peer.py` rather than two live game instances. Win/loss/draw (`GA_MainGameState_Bust*`) and full match restarts were not synced.

---

## Architecture & Repository Layout

```
docs/
  RECON.md              # Verified UE 5.8, IoStore, Steamworks v164, and /Script/Bacchus notes
  PROTOCOL.md           # Draft host-authoritative, mirror-perspective JSON frame protocol
mods/DrunkenGoddess1v1/
  enabled.txt
  scripts/
    config.lua          # Mode ("inspect" | "host" | "client"), IPC/tracer/wait flags
    main.lua            # Mod entrypoint
    inspector.lua       # F9 runtime UObject/Blueprint dumper
    tracer.lua          # F8 state snapshot + 24 /Script/Bacchus hooks -> trace.log
    json.lua            # Minimal pure-Lua JSON encoder/decoder
    net.lua             # LoopAsync(50ms) JSONL IPC client
    sync.lua            # L/C/R glass pool sync & direct remote-pick injection
native/dg_net/
  include/dg_net.h      # C ABI for dg_net
  src/transport.h       # Transport abstraction
  src/tcp_transport.cpp # Non-blocking TCP framing (4-byte LE length prefix)
  src/dg_net.cpp        # C ABI wrapper
  src/bridge_main.cpp   # Standalone JSONL <-> TCP bridge executable
  CMakeLists.txt        # Linux & Windows x64 (MinGW-w64 static) build
scripts/
  build_native.sh       # Builds Linux + Windows x64 targets into build/
  install_ue4ss.sh      # Downloads & configures zDEV-UE4SS_v4.0.0-49-gb35c8f21
  deploy_mod.sh         # Symlinks mods/DrunkenGoddess1v1 into ue4ss/Mods/
  launch_proton_test.sh # Automated Proton smoke-test launcher
  mock_peer.py          # Interactive / --auto-pick TCP mock peer for solo testing
```

---

## Building & Running the Prototype

### 1. Build `dg_net` and `dg_net_bridge`
Requires CMake, Ninja, a C++17 compiler, and `mingw-w64-gcc` (for Windows x64):
```bash
./scripts/build_native.sh
```
Produces:
- `build/linux/dg_net_bridge` + `libdg_net.so`
- `build/win64/dg_net.dll` + `build/win64/dg_net_bridge.exe`

### 2. Install UE4SS & Deploy the Mod
```bash
./scripts/install_ue4ss.sh
./scripts/deploy_mod.sh
```
Add the following to Steam Launch Options for *Drunken Goddess Reflux*:
```
WINEDLLOVERRIDES="dwmapi=n,b" %command%
```

### 3. Run the Loopback Mock-Peer Test
```bash
# Terminal 1: Start the TCP <-> JSONL bridge
./build/linux/dg_net_bridge --mode host --port 27420 --ipc-dir mods/DrunkenGoddess1v1

# Terminal 2: Start the mock peer (interactive or --auto-pick 1|2|3|random)
./scripts/mock_peer.py --port 27420
```

### In-Game Hotkeys
| Key | Action |
| --- | --- |
| `F6` | Manual fallback: inject the first unclaimed glass and advance `SelectedGlassBoth` |
| `F7` | Log current sync state and L/C/R `disp=` glass ordering to `UE4SS.log` |
| `F8` | Log live `BCS_MainGameSubsystem` snapshot to `trace.log` |
| `F9` | Refresh `bacchus_dump.txt` with currently loaded classes & Blueprints |
| `Ctrl+R` | Hot-reload UE4SS Lua scripts |

---

## Legal / Disclaimer

- **Unofficial Fan Proof of Concept:** Not affiliated with or endorsed by the developers/publishers of *Drunken Goddess Reflux*.
- **No Redistributed Game Assets:** This repository contains only original mod code, scripts, and documentation—never game executables, `.pak`/`.ucas`/`.utoc` archives, art, or audio.
- **Legitimate Copy Required:** Intended solely for use with a legitimate Steam copy of *Drunken Goddess Reflux* (AppID `4150720`). AppID `480` / Spacewar workarounds are not used.
- Licensed under the [MIT License](LICENSE).
