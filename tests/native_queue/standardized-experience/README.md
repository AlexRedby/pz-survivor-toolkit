# Standardized Experience native qualification

This test-only suite requires the unchanged complete selected pack and upstream Standardized Experience defaults. Use the common runner's normal desktop/resource policy and a fresh profile. A declared case or compiler pass is not gameplay coverage.

```sh
uv run --locked python tools/check_action_queue.py run /tmp/stexperience-sp-fresh \
  --suite standardized-experience --kind sp --mode toolkit --mods selected \
  --game "$PZ_GAME" --jdk "$PZ_JDK" --pack-lock "$PZ_PACK_LOCK" \
  --config "$PZ_NATIVE_CONFIG"
```

SP cases share one fresh world:

- `defaults`: source-derived sandbox and SP Mod Options values, including native save/load.
- `movement`: stationary overweight control followed by ordinary `ISWalkToTimedAction` traversal, physical distance and actual Strength/Lightfoot XP.
- `locomotion`: native running with Fitness/Sprinting rewards, actual aiming movement with Nimble rewards, and sneaking past a real visible non-chasing zombie. A guarded test-only input mod uses the existing CartLab logical keyboard-advice pattern in this disposable SP process. Aim coordinates are projected from the owned scene through native camera getters; no OS cursor/input/focus changes occur. It never replaces actions, XP, RNG or visible/chasing counters, and requires input release at completion.
- `aiming-shot`: normal native `IsoPlayer.DoAttack`, finite ammo, an owned passive zombie, target health loss, the actual native hit event and replacement XP below/above the threshold. Reward-only evidence cannot satisfy this case.
- `reload`: actual native gun loading, loose-magazine loading and magazine insertion below/above level 5. Physical ammo/item effects are required. The fixture leaves `ZombRand` unchanged; a short run does not estimate probability. Reward ceilings apply only to its fresh unboosted actor.

For two-client menu Host, provide `mp_host: true` in the native config and use `--kind mp`. The supported Host bank is `defaults,movement`: native settings-panel population/save/reopening, actual server/client sandbox agreement, independent EN/RU players and server-checked native walking XP. The menu witness names the panel/model callbacks used; it does not claim a physical Save-button click or visual inspection. SP-only locomotion, projectiles and reload cases do not establish Host behavior.

World continuation and arbitrary player boosts remain separate gates. Retain the common sealed reports and audit the complete startup/gameplay/cleanup logs. A failed session cannot be converted into a passing reduced-selection report from its printed prefix.

SP accepts an ordered `--cases` subset for a fresh targeted retry. Setup still verifies upstream defaults; only selected cases produce effect receipts. Reusing an old failed prefix is unsupported.

Only SP selections containing `locomotion` or `aiming-shot` stage a controlled target scene. The adapter checks the common startup anchor before replacing its copied sandbox initialization with `Zombies=5`, `ZombieConfig.PopulationMultiplier=0` and `ZombieConfig.PopulationStartMultiplier=0`. Runtime witnesses require those native and Lua values and ordinary non-debug spawning. They log the cell count and nearest distance, reject foreign zombies within 32 tiles or actually visible at any distance, and require the exact owned target while active. Shooting also bounds the equipped gun's range below 20 tiles; Sneak requires that the owned target is visible and the native visible count is exactly one. Other selections retain the common initialization.

Native house or zone stories may still create zombies with zero population multipliers. The fixture searches connected loaded floor squares for a quiet clear lane, leaves all foreign zombies intact, and stages through an ordinary `ISWalkToTimedAction`. Its placement receipt includes measured physical distance and endpoints; position jumps and interference reject the session.

Input-enabled SP preparations first weave the real installed keyboard/mouse classes in a headless child JVM. The checks exercise inactive fallback, exact int descriptors and native String/KeybindId aliases, inline helper access, return writeback and text-entry/UI-capture guards. Only that child's scene guard and screen projection are substituted to exercise active advice without a world; this does not establish gameplay coverage. The exact checked input class files become the staged fixture JAR. A failed check rejects preparation before GUI launch.
