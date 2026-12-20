# Reconnaissance — *Drunken Goddess Reflux* (`PUKEY_GODDESS_SHOT_TRICK`)

## Game & Environment

| Property | Value |
| --- | --- |
| Steam AppID | `4150720` |
| Install Path | `/mnt/data/SteamLibrary/steamapps/common/PUKEY_GODDESS_SHOT_TRICK/` |
| Shipping Binary | `PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/PUKEY_GODDESS_SHOT_TRICK-Win64-Shipping.exe` (145 MB) |
| Product Version | `1.0.2` |
| Unreal Engine Version | **UE 5.8** (`++UE5+Release-5.8`) |
| Proton Runtime | `GE-Proton11-17-x86_64` |
| Compatdata Path | `/mnt/data/SteamLibrary/steamapps/compatdata/4150720/` |
| Anti-Cheat | None (`EasyAntiCheat` and `BattlEye` not present) |

## Pak / IoStore Layout

Unencrypted Zen / IoStore archives (`utoc` v8, `5970` entries, `flags=0x00`, `encrypted=False`) alongside `pak` v12:

- `PUKEY_GODDESS_SHOT_TRICK/Content/Paks/global.utoc` (842 B) / `global.ucas` (3.4 MB)
- `PUKEY_GODDESS_SHOT_TRICK/Content/Paks/PUKEY_GODDESS_SHOT_TRICK-Windows.pak` (566 MB, pak v12)
- `PUKEY_GODDESS_SHOT_TRICK/Content/Paks/PUKEY_GODDESS_SHOT_TRICK-Windows.utoc` (830 KB, utoc v8)
- `PUKEY_GODDESS_SHOT_TRICK/Content/Paks/PUKEY_GODDESS_SHOT_TRICK-Windows.ucas` (373 MB)

## Steamworks & DLL Injection

- **Steamworks SDK:** `Engine/Binaries/ThirdParty/Steamworks/Steamv164/Win64/steam_api64.dll` (SDK v1.64, imported by shipping exe).
- **Compiled Online Modules:** `/Script/OnlineSubsystemSteam`, `/Script/SteamInputBridge`.
- **UE4SS Proxy DLL:** `dwmapi.dll` IS imported by `PUKEY_GODDESS_SHOT_TRICK-Win64-Shipping.exe` and is absent from `Binaries/Win64/`. `xinput1_3.dll` is NOT imported.
- **Launch Override:** `WINEDLLOVERRIDES="dwmapi=n,b"`

## Native Modules & Key Assets

- **Primary Game C++ Module:** `/Script/Bacchus`
- **Supporting Custom Modules:** `/Script/ChobiScript`, `/Script/LocalizeSystem`
- **Key Blueprints spotted in `.utoc`:**
  - `BP_MainGameDirector`
  - `BP_GameMode_MainGame`
  - `BP_PlayerController_MainGame`
  - `BP_Board`
  - `BP_Drink` / `BP_DrinkPlacementHandler`
  - `BP_Glass`
  - `BP_SkillCard` / `BP_SkillCardPlacementHandler`
  - `BP_SkillItemPlacementHandler`
- **Key Data Assets:**
  - `DA_MainGameRule`
  - `DA_Fam_SelectGrassAlgorithm`
  - `DA_FamSkillItem_Deck`

## Runtime UObject / `/Script/Bacchus` Class Dump

Successfully captured via UE4SS `v4.0.0-49-gb35c8f21` under `GE-Proton11-17-x86_64` (`HashTable` self-test passed: 5,236 classes with instances).

- **Dump Summary:** `618` classes, `114` structs, `61` enums, `1,316` functions (saved locally to gitignored `dumps/bacchus_dump.txt`; symlinked mod folder writes directly to `mods/DrunkenGoddess1v1/bacchus_dump.txt`).
- **Central Game State Subsystem:**
  - `Class /Script/Bacchus.BCS_MainGameSubsystem` (super: `BCS_GamePhaseSubsystem`)
    - `Properties`: `Player`, `Bartender`, `MainGameDirector`, `Board`, `DrinkDeck`, `PlayerDrinkHand`, `PlayerDrinksPlayedThisRound`, `CurrentPhase`, `CurrentTurn`, `bWonCoinFlip`, `bIsReverseGlassSelect`, `DrinkPlacementHandler`, `GlassPlacementHandler`, `SkillItemPlacementHandler`, `CurrentFamSkill`, `CurrentFamSkills`, `FamRuleGauge`
    - `Functions`: `Start`, `End`, `AddCurrentTurn`, `ResetCurrentTurn`, `RestartRoundForDraw`, `InitDrinkDeck`, `SetupDrinkDeck`, `ShuffleDrinkDeck`, `TakeDrinkFromDeck`, `AddDrinkToPlayerHand`, `PlayPlayerDrinkToBoard`, `AddGlassToBoard`, `SelectRandomFamSkillItem`, `ApplyFamSkill`, `NotifyTrickUsed`
- **Key Turn / AI / Action Targets Discovered:**
  - `Class /Script/Bacchus.BCS_BartenderSelectGlassAlgorithmDataAsset`
    - `Functions`: `SelectGlass`, `ShouldPickAmaretto`, `ShouldPickCenterGlassOnLowDegree`, `WillExceedLimitWithCenterGlass`, `IsFamNearLimit`
    - Prime hook point to replace Femme Soule's AI glass choice with the remote player's choice.
  - `Class /Script/Bacchus.BCS_ChobiCommand_WaitSelectGlass`
    - `Properties`: `Remove`, `PlacementHandler`, `SelectionSubsystem`, `GlassSelectInputOwner`, `CandidateGlasses`
    - `Functions`: `HandleGlassSelected`, `HandleCandidateDestroyed`
  - `Class /Script/Bacchus.BCS_Drinker` (base `Pawn`)
    - Subclasses: `BCS_Drinker_Player`, `BCS_Drinker_Bartender`
    - Components: `BCS_DrinkerStatusComponent` (`Drink`, `SetCurrentAlcohol`, `SetAlcoholMax`, `SetTotalTP`, `Bust`, `Reset`), `BCS_DrinkerSkillComponent` (`ActivateSkillItem`, `AddActiveSkill`, `AddBuffSkill`, `Reset`)
  - `Class /Script/Bacchus.BCS_MainGameDirector`
    - `Properties`: `AbilitySystem`, `AbilitySet`, `HandCardsWidget`
    - `Functions`: `GetCameraMode`
  - Core Blueprints: `BP_MainGameDirector_C`, `BP_Drinker_Player_C`, `BP_Board_C`, `BP_DrinkBoard_C`, `BP_Drink_C`, `BP_Glass_C`, `BP_GameMode_MainGame_C`, `BP_PlayerController_MainGame_C`.
  - Newly Loaded In-Match Blueprints (from `F9` dump):
    - `BP_SkillCard_C`: `Change Card`, `Flip`, `Selected`, `UnSelected`, `ReceiveActorOnClicked`
    - `BP_SkillCardPlacementHandler_C`: `ChangeSkillDatas`, `Select Card`, `Show`
    - `BP_SkillItem_C`: `ReceiveActorOnClicked`, `RequestSetReady`, `Set Ready`, `GetIsReady`, `Send Event`, `Start Can Use KeepSkill Timing`, `End Can Use KeepSkill Timing`, `ForceCanUseKeepTrick`
  - Round/Turn Chobi conditions & commands: `BCS_ChobiCondition_CurrentRound`, `BCS_ChobiCondition_CurrentTurn`, `BCS_ChobiCommand_AddGlass`, `BCS_ChobiCommand_ArrangeGlassesSymmetric`, `BCS_ChobiCommand_RemoveRandomGlass`, `BCS_ChobiCommand_RunSkillEffect`.

*Note: Press `F9` during an active match to refresh `bacchus_dump.txt`, and `F8` to log a live `BCS_MainGameSubsystem` state snapshot to `trace.log`.*
