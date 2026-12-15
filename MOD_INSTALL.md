# Install the selected mod set

For the Steam edition of **Project Zomboid B42.23.0**, in single-player or **Host** from the game menu. The Host and all players need the same game build, local mod files and Workshop selection. Java Patches are experimental. Support for this build is partial. Check the [startup flags](JavaPatches/README.md#verify-activation) before using an existing world.

| Your task | Start here |
|---|---|
| I received the prepared `SurvivorQoL` folder | [Client setup](#client) |
| I host the game | [Client setup](#client), then [server profile](#server) and [Host loader/approvals](JavaPatches/README.md#host-save-approvals-first) |
| I need to create the folder for everyone | [Prepare once](#prepare-once), then distribute it |
| I already use an older version | [Update the set](#update-the-set) |
| The loader or a vehicle fix seems inactive | [Activation checks](JavaPatches/README.md#verify-activation) and [vehicle logs](JavaPatches/README.md#vehicle-authority-recovery-and-diagnostic-logs) |

The [server INI](SurvivorQoL-selected.ini) defines the selection. Toolkit and Java Patches have no Workshop download. All third-party mods, including CleanUI, NewMusic and that DAMN Library, come from Workshop. Toolkit controls the NewMusic compatibility changes without a separate NewMusic copy. [Current versions and changes](CHANGELOG.md) come from the component metadata linked in the [overview](README.md#components). Options are per player; see [features and controls](docs/FEATURES.md).

**Back up an existing world before changing its mods.** The Java patch gives one stock corridor a distinct persistent room key. Saving with this correction requires the matching patch afterward; disabling it or loading an unsupported game build loses that corridor's saved explored, lighting, spawning and roof flags. See [the save dependency](JavaPatches/README.md#included-fixes).

## Client

1. Close the game. Subscribe to [ZombieBuddy](https://steamcommunity.com/sharedfiles/filedetails/?id=3619862853) and wait for Steam to download it, then complete the [one-time loader setup](#zombiebuddy-loader).
2. Install the same prepared [local mod folders](#local-mods-server-and-every-player) used by the server.
3. Choose the client route: **joining a Host/server** downloads and enables its Workshop selection when you select **Install** at the join prompt. For **single-player or your first Host launch**, subscribe to the selected Workshop items using the [catalog](docs/MODPACK.md), wait for downloads and enable the selected client mods. Use the INI order; the Host server profile is configured [below](#server).
4. Approve **PeekAView**, **PZToolkitJavaPatches**, **AnimalTrailerSyncMPFix** and **AnimatedVehiclePartsFix** when ZombieBuddy asks; save each decision. A changed JAR may require approval again after an update. Before using Host, follow its [first-launch approval steps](JavaPatches/README.md#host-save-approvals-first). Test a changed single-player setup in a separate save before loading your gameplay world.
5. Configure features under **Options > Mods > PZ Survivor Toolkit**. The existing **Survivor Wishlist** settings section remains available. Inventory preferences are under **Toolkit Item Details** and **Toolkit: Container Capacity**; previous Item Details/CCI preferences are retained. **Toolkit: Planting information** retains Seed Season Indicator preferences. The action queue and prerequisite-crafting planner are optional and enabled on fresh profiles; TV and Navigator switches appear with their respective mods. Settings are local to each player and apply without restarting.
6. Set shortcuts: Toolkit highlight **F8**, Wishlist **K**, Peek a View **F9**, Better Containers Proximity Lock **F10**, Proximity Toggle **F11**, Corpse Only **F12**. Keep MP Fast Forward on **Numpad 0-4**. Disable Better Containers **Advanced Display Categories** because Toolkit supplies item classification. Enable **Nested Containers Player/Loot**, keeping its multiplayer restrictions. Each player applies these preferences; the INI does not distribute them.

## Local mods: server and every player

With the game/server stopped, copy **both complete folders inside the prepared `mods` folder** (`PZSurvivorToolkit`, `PZToolkitJavaPatches`) into `Zomboid/mods`. Keep every version and `common` subfolder. Both mods use `42/mod.info`. Check these metadata files; avoid double nesting such as `PZSurvivorToolkit/PZSurvivorToolkit`.

| Platform | Zomboid directory |
|---|---|
| Windows | `%USERPROFILE%\Zomboid` |
| macOS | `~/Zomboid` |
| Dedicated server | `Zomboid` in the home directory of the account running the server; use the specified directory when launching with `-cachedir` |

The prepared folders **do not download when joining**. Distribute the same two local mod folders to everyone. Download every third-party dependency, including CleanUI, NewMusic and that DAMN Library, from Workshop; do not install separate patched copies of those dependencies.

## ZombieBuddy loader

Install **ZombieBuddy 2.3.4+** on every client and in the server process. A Workshop subscription alone does not install the loader.

- **Windows client/Host:** use the official [ZombieBuddyInstaller.exe](https://github.com/zed-0xff/ZombieBuddy/releases/tag/windows_installer), select **Install or update ZombieBuddy**, then **Both** for normal and alternate launches. Review and apply its changes.
- **macOS client:** copy `ZombieBuddy.jar` from `steamapps/workshop/content/108600/3619862853/mods/ZombieBuddy/libs/` into `Project Zomboid.app/Contents/Java/`. Add `-javaagent:ZombieBuddy.jar --` to the game's Steam launch options. The final two hyphens are required. Follow the [author's installation guide](https://github.com/zed-0xff/ZombieBuddy/blob/master/doc/Installation.md) for launch variants.
- **Host:** with Java Patches 0.1.58+ enabled in the client and Host profile, launch normally through Steam. Toolkit supplies ZombieBuddy to Host's separate server process automatically. Save JAR approvals before hosting and check [both processes](JavaPatches/README.md#server-loader); special Host/vehicle-trace launchers are no longer required. Diagnostics are controlled in-game.
- **Dedicated server:** follow the [server JVM and approval steps](JavaPatches/README.md#server-loader). Check the server log as well as the client log.

After launching the client, check for **ZombieBuddy ... loaded** in the upper-left corner. Java approval is per machine/account and JAR content; distribute the built mod folders, not another person's approval file.

## Server

1. Stop the server. Back up the world and an existing profile's INI. Include `Zomboid/mod_storage/pzsurvivortoolkit/` and the legacy `Zomboid/Lua/PZSurvivorWishlist/` in backups. Shared lists live outside the world under its encoded save path. Keep that save path when restoring.
2. Install both [local mod folders](#local-mods-server-and-every-player).
3. For a **new profile**, copy the prepared `Server/SurvivorQoL-selected.ini` into `Zomboid/Server`. For an **existing profile**, copy only the `Mods=` and `WorkshopItems=` lines into its existing INI; keep its other settings.
4. Keep the supplied order. ZombieBuddy comes first, Java Patches immediately after it, libraries before their dependants, CleanUI before Toolkit, Toolkit before MP Fast Forward/Better Containers, and Realistic Dashboard before Navigator. All local IDs are already included; do not add them to `WorkshopItems=`.
5. Set up the [server Java loader](JavaPatches/README.md#server-loader). **Host owners must complete the client steps too**, then follow [Host: save approvals first](JavaPatches/README.md#host-save-approvals-first) before opening Host through Steam. Dedicated servers also need the loader for VHS, build cancellation and vehicle authority recovery.
6. Choose `SurvivorQoL-selected` in **Host**, or start the dedicated server with `-servername SurvivorQoL-selected`. Use your existing profile name if you updated it. The Steam server downloads `WorkshopItems=` automatically; Host owners must finish client subscriptions and saved approvals before their first Host launch. Separate SteamCMD Workshop downloads are unnecessary. Approve the local Java JAR for the server and check its loader log as described in the Java guide.

The INI does not transfer sandbox settings or keybindings. When moving an existing world, also copy `<profile-name>_SandboxVars.lua` under the same profile name. The supplied INI sets `SleepAllowed=true` and `SleepNeeded=false`. When copying only the mod lists, change sleep settings separately if wanted.

Third-party dependencies, settings and limitations are in the [selected mod catalog](docs/MODPACK.md). The INI supplies load order, not per-player shortcuts or sandbox settings. Archery and several recent additions still require full-pack SP/Host checks; selection alone does not establish compatibility.

## Prepare once

The server owner prepares one copy for everyone. Players receiving it do not need Python, a JDK or a Kotlin installation. The patch targets Java 25, provided by the supported B42.23 game runtime; its private Kotlin runtime is bundled in the mod JAR.

1. Clone or download [this repository](https://github.com/AlexRedby/pz-survivor-toolkit). Install **Python 3.10+**, **JDK 25+** and unpack the [Kotlin 2.4.21 compiler distribution](https://github.com/JetBrains/kotlin/releases/tag/v2.4.21) on the build machine; preparation builds Toolkit and Java Patches. Point `KOTLIN_HOME` to the distribution root containing `lib/` (not `bin/`); the build prefers `--kotlin-home`, then `KOTLIN_HOME`, then `kotlinc` on `PATH`.
2. Install the [ZombieBuddy loader](#zombiebuddy-loader) there. The game Java directory must contain both `projectzomboid.jar` and `ZombieBuddy.jar`.
3. From the repository root run `python3 tools/prepare_install.py` on macOS, or `py -3 tools/prepare_install.py` on Windows. Preparation builds and copies only Toolkit and Java Patches; it requires no third-party source folders. For a custom installation add `--game "/path/to/folder-containing-both-jars"`; to choose a JDK add `--jdk "/path/to/jdk-25"`. To select Kotlin explicitly add `--kotlin-home "/path/to/kotlin-distribution"`. The build requires compiler and stdlib version 2.4.21 and downloads nothing; a missing or mismatched compiler fails preparation. Add `--check` to run the native JVM regression checks too.
4. Give every player the generated **dist/SurvivorQoL** folder. It contains `mods/PZSurvivorToolkit`, `mods/PZToolkitJavaPatches`, `Server/SurvivorQoL-selected.ini`, this installation guide and `JavaPatches/README.md`. Workshop supplies all third-party dependencies. Generated output is ignored by Git, uncompressed, and safely replaced on the next successful preparation. Live game files and profiles are untouched.

## Vehicle diagnostics

Before driving, open **Options > Mods > PZ Survivor Toolkit > Vehicle diagnostics**. The Host owner enables both **Record traces on this client** and **Record traces on the Host server**, then waits for **Recording is active** for both sides. Each other affected player enables their own **Record traces on this client**. Both switches work during play without Java flags or restarting; guests cannot control server recording. A server timeout means its recording state is unknown. Follow the [complete Host/client collection steps](JavaPatches/README.md#vehicle-authority-recovery-and-diagnostic-logs).

Recording continues until manually stopped or the process exits. Files rotate at 5 MiB with four backups (25 MiB per side), under the current profile's `Logs/PZToolkitVehicleTrace/client`, `server` or `sp` folder. The field below each switch shows its exact file path. Preserve the current `vehicle-sync.log` and its `.1` to `.4` backups from all affected sides; the oldest history is discarded during rotation. Samples are no longer duplicated to console/DebugLog. See the [vehicle trace guide](JavaPatches/README.md#vehicle-authority-recovery-and-diagnostic-logs) for errors and collection details. Install matching updated Toolkit/Java mods on every side first; that JAR update follows the normal restart/approval procedure.

## Update the set

1. Stop the server and all clients. Back up the world, `Zomboid/mod_storage/pzsurvivortoolkit/` and `Zomboid/Lua/`, including Wishlist data, `QuartermasterPresets.txt`, `PZSTQuartermasterPresets_a.txt`, `PZSTQuartermasterPresets_b.txt` and `PZSTQuartermasterTagRules.txt` when present. Keep these files and both mods' existing settings; they preserve lists, sorting presets and preferences. Container designations stay in the world save.
2. Delete the old installed `Zomboid/mods/PZSurvivorWishlist` folder from every client, Host and dedicated-server installation. In the game's Mods menu, remove the old `PZSurvivorWishlist` Mod ID from each saved single-player profile's mod list; leave `PZSurvivorToolkit` enabled. Never load the old Wishlist folder and integrated Toolkit version together. Do not delete `Zomboid/Lua/PZSurvivorWishlist/` or the Wishlist Mod Options.
3. Update the repository and repeat preparation. Replace both owned local mod folders on the server and clients with this matching prepared version; do not merge old and new files. If an earlier prepared set supplied local CleanUI, NewMusic or `damnlib` overrides, remove those overrides so the Workshop copies load.
4. Copy only `Mods=` and `WorkshopItems=` from the prepared INI into an existing server profile. Disable the separate mods listed below in server and single-player profiles; Toolkit now includes their features. Keep saved preferences and data.
5. After fully stopping the game and Host, disable `P4TidyUpMeister` in each existing single-player save and remove it and Workshop `2769706949` from existing Host selections. Keep its saved Mod Options; Toolkit now owns supported equipment and borrowed-item restoration.
6. Keep the selected third-party mods subscribed through Workshop. The prepared set updates only Toolkit and Java Patches. Reapprove changed Java JARs when prompted on clients and the server.
7. Start and join, checking the server Java loader as above. For version mismatches, compare both owned local folders and Workshop updates. Keep `DoLuaChecksum=true`.


If migrating from older versions, remove these separate copies:

| Separate mod to disable | Workshop ID | What to keep |
|---|---|---|
| Quartermaster | `3761216758` | Presets, container designations and options |
| ContainerCapacityIndicator | `3789660055` | Existing display preferences |
| BravoItemDetails | `3477237184` | Existing display and sorting preferences |
| HasResearch | `3567695139` | Existing indicator preferences |
| SeedSeasonIndicator | `3734639991` | Existing planting preferences |
| organizedCategories_core | `3370707195` | Existing Stick protection marks; Toolkit recognizes them |

Keep `MedicineMoodlesB42`, `TakeAnyAmount` and `TVRadioReinventedFix4220` disabled as well. Keep **Moodle Framework** and the main **TV & Radio ReInvented** mod enabled. Never run both a separate copy and its integrated Toolkit replacement.

## TV & Radio ReInvented

The INI includes the main `TVRadio_ReInvented` mod. Toolkit fixes device recognition on EN/RU clients and the native macOS video path; do not enable the separate `TVRadioReinventedFix4220`.

- **macOS:** install the complete TV mod, including `.bik` files in `42/media/videos/`. A matching Toolkit Java Patches build resolves requests from the active mod directory before native caching, so no separate `Project Zomboid.app/workshop` symlink is needed.
- **Linux/SteamOS:** the former external fix describes a `steamapps/common/workshop` link in its [path instructions](https://steamcommunity.com/sharedfiles/filedetails/?id=3796050675). Toolkit's automatic path fix targets macOS; playback on Linux/SteamOS and Windows/Proton was not verified in that scenario.

## Standardized Experience

Subscribe to [MVXIVY utils](https://steamcommunity.com/sharedfiles/filedetails/?id=3630174904) and [Standardized Experience](https://steamcommunity.com/sharedfiles/filedetails/?id=3792836384) on the gaming PC and every Host/client. Enable `MVXIVY_UTILS` before `STEXPERIENCE_B42`; both are included in the selected INI. Disable the legacy `STFITNESS_B42` mod if present. No new local mod folder or Java approval is required for these Workshop additions.

For an existing Host profile, copy only the updated `Mods=` and `WorkshopItems=` lines into its INI. Preserve the rest of the INI and its existing `_SandboxVars.lua`. For single-player, add both mods to the intended save's mod selection before loading it.

Use **all seven features at upstream defaults**: Fitness/Strength, Aiming, Lightfooted, Nimble, Reloading, Sneaking and Sprinting. In single-player use **Options > Mod Options**; in Host use the **Standardized Experience** sandbox page. New mod settings already use these defaults. If the earlier Fitness/Strength-only setup was applied, re-enable the other six features and restore any changed amounts, intervals and chances to the defaults below. The selected INI supplies neither these options nor XP rates; check the settings before loading the gameplay world and after reopening Host settings.

These are the complete upstream 1.1.2 Host defaults. Set these fields in the existing `SandboxVars.STEXPERIENCE_B42` group; add the group inside the existing `SandboxVars` table if absent. Patch only this mod's fields, preserving other world settings; do not replace the complete file or duplicate an existing group.

```lua
STEXPERIENCE_B42 = {
    AimingEnabled = true,
    AimingXPPerHit = 3,
    FitnessEnabled = true,
    FitnessRunXP = 1,
    FitnessRunIntervalSeconds = 10,
    FitnessSwingXP = 1,
    StrengthCarryXP = 1,
    StrengthCarryIntervalSeconds = 10,
    StrengthHitXP = 1,
    StrengthTreeXP = 2,
    StrengthTreesNeedWeapon = true,
    LightfootEnabled = true,
    LightfootXPPerPulse = 5,
    LightfootMinIntervalSeconds = 10,
    NimbleEnabled = true,
    NimbleXPPerPulse = 10,
    NimbleMinIntervalSeconds = 10,
    ReloadingEnabled = true,
    ReloadingMagazineXP = 1.0,
    ReloadingMagazineChance = 2,
    ReloadingMagazineKeepVanillaCut = true,
    ReloadingGunXP = 1.0,
    ReloadingGunChance = 1,
    ReloadingGunKeepVanillaCut = true,
    SneakEnabled = true,
    SneakXPPerPulse = 5,
    SneakMinIntervalSeconds = 10,
    SprintingEnabled = true,
    SprintingXPPerPulse = 5,
    SprintingMinIntervalSeconds = 10,
},
```

Single-player uses Mod Options instead of the sandbox switches. Enable the seven options below and use the matching default XP amounts, real-second intervals and one-in-X chances shown above. Keep both Reloading level-5 reductions enabled and require a weapon for tree XP. Change only Standardized Experience preferences; preserve other mods' settings.

| Mod Options namespace | Enable option | Selected value |
|---|---|---|
| `STFITNESS_B42` | `ST_Fitness_Enabled` | `true` |
| `STAIMING_B42` | `ST_Aiming_Enabled` | `true` |
| `STLIGHTFOOT_B42` | `ST_Lightfoot_Enabled` | `true` |
| `STEXPERIENCE_NIMBLE_B42` | `ST_Nimble_Enabled` | `true` |
| `STRELOAD_B42` | `ST_Reloading_Enabled` | `true` |
| `STSNEAK_B42` | `ST_Sneak_Enabled` | `true` |
| `STSPRINT_B42` | `ST_Sprinting_Enabled` | `true` |

`STFITNESS_B42` here is an option namespace retained by the current mod, not an instruction to enable the legacy mod with that ID. Fitness/Strength and movement modules add awards alongside native XP; Aiming and Reloading replace their affected native awards. Configured amounts are not a cap on total XP. The selected defaults retain Nimble at 10 XP per 10 real seconds and both Reloading level-5 reductions; no custom balance values are applied.

The author declares B42.20+ SP/MP support. Full-pack B42.21 gameplay and persistence of Host settings remain unverified; see the [catalogue entry](docs/MODPACK.md#61-standardized-experience--mvxivy-utils).

## Third-party setup and troubleshooting

- **Continuing a B42.21 world on B42.22:** preserve a complete untouched backup and test a copy first. The native stock map changed: saved room/building metadata whose IDs no longer exist is skipped and disappears on the next save. Our copied Host check retained the character, item identities, equipment and position, but exposed this map-state loss; complete old-world preservation remains unqualified. Toolkit does not remap deleted rooms or suppress these diagnostics.
- Toolkit's client-setting migrations keep a verified recovery copy in `PZSurvivorToolkitModOptionsRecovery.ini` before saving shared preferences. After an interrupted save, Toolkit restores the original settings on the next start before upstream options load. If recovery is deferred because files cannot be read or written, keep this recovery file and resolve that access problem before retrying; an unfinished migration is not marked complete.
- For dependency IDs, load order, controls and known caveats, use the [selected mod catalog](docs/MODPACK.md). The supplied INI already selects the required modules.
- **Peek a View on B42.23** requires the Java Patches rendering fix for Peek a View 3.0.0. Check the client log for `Peek a View FBO render correction applied=true`. Toolkit automatically applies a client preset on its first boot with Peek a View enabled: **Tree fade > Active in vehicles** (`treeFadeActiveInVehicle`) **off**, and **Fix B42 Wall-Hiding Bug** (`fixB42Adjacency`) **off**. This uses the game's driving fade and avoids an obsolete native API. The preset preserves all other preferences, including wall cutaway's separate vehicle option and Stair view. Each player's Toolkit saves it locally in `ModOptions.ini`; the server INI does not distribute client preferences. After verified saving, `PZSurvivorToolkitPeekAView.ini` records completion so later manual changes survive restarts. Keep the adjacency workaround off on this game version. If Toolkit reports that the preset was not persisted, check these options manually under Options > Mods > Peek a View; it retries on the next boot. The mod remains useful for walls, doorways and stair-floor visibility; its latest release was last tested by the author on B42.21. [Compatibility and validation limits](docs/MODPACK.md#10-peek-a-view).
- **Winter, lights and Jeep:** the INI selects Immersive Snow (`3810071828`, `ImmersiveSnow`), JB's Bugs In Lights (`3717902500`, `JB_BugsInLights`), that DAMN Library (`3171167894`, `damnlib`) before the main Jeep (`3287727378`, `92jeepYJ`), and Furniture Push & Pull (`3781319724`, `FurniturePushPull`). Install these Workshop items on Host and clients. Optional `92jeepYJJP18` only enables Jurassic Park variant spawns and requires the main Jeep; it and Immersive Snow's Viewpoint addon remain disabled. The downloaded B42 metadata confirms that the main Jeep needs only `damnlib`. Existing sandbox settings are preserved; full-pack SP/Host behavior remains unverified.
- **Before moving valuable furniture**, check filled-container conservation and Quartermaster designations in a disposable save: recent mixed-mod reports describe disappearing crates despite an upstream B42.21 fix. See [Furniture Push & Pull](docs/MODPACK.md#61-furniture-push--pull).
- **New Music:** subscribe to Workshop `3739256725` on Host and clients and enable `NewMusic`. The INI keeps the base player and its Zomboid OST; no additional song packs are selected. Remove the unavailable ABBA Gold (`3784065691`, `NMBJABBA`), Queen (`3777937059`, `NMBJQ`) and Fleetwood Mac (`3751236222`, `NMBJFM`) entries from existing Host and single-player selections, keeping `NewMusic`. Back up existing saves first; media supplied by the removed packs will no longer be available. Toolkit disables NewMusic vanilla CD/player conversion and its associated inventory observer at runtime, even if an existing save enables conversion. Use the Workshop NewMusic copy; no separate NewMusic archive or local override is distributed. Base media/device loot and player volume preferences are preserved. See [playback and compatibility limits](docs/MODPACK.md#56-new-music); full-pack B42.21 SP/Host audio and TV & Radio ReInvented coexistence remain unverified.
- **Open Jackets:** subscribe to Workshop `2812326159` and enable both `SpnOpenClothBase` then `SpnOpenCloth`. The supplied INI includes both modules. Fluffy Hair for open hoodies is optional and not selected. See [clothing limits](docs/MODPACK.md#54-spongies-open-jackets); full-pack clothing behavior remains unverified.
- **Climb Ladders is retired:** remove `SubirEscaleras` and Workshop `3774776279` from existing Host selections and disable it in the mod list of existing SP saves. B42.22 supplies ladder climbing through **E** and the ladder tile's context menu; the mod author recommends removal to avoid overlapping handlers. Previously moved ladders remain in place according to the native update notes. [Details](docs/MODPACK.md#55-climb-ladders).
- **Fridges and freezers** use the built-in B42.23 controls. Remove `NicksTurnOffFridges` and Workshop item `3778868211` from existing selections. See the [save compatibility note](docs/MODPACK.md#51-nicks-turn-off-fridges) for appliances previously switched off by the mod.
- **Before salvaging a whole vehicle**, empty its containers, remove occupants and animals, disconnect towing and uninstall wanted parts. [Vehicle Repair Overhaul limits](docs/MODPACK.md#54-vehicle-repair-overhaul).
- For stuck animals, preserve the save and collect client/server logs around one Grab attempt before deleting or replacing the animal. Check `animal=true`, `equipment=true` and their actual transformations in the [Java activation guide](JavaPatches/README.md#verify-activation). B42.22 handles null hutch entries natively; Toolkit no longer patches that cleanup. The selected Workshop timer fix is complementary; it does not restore lost animals.
