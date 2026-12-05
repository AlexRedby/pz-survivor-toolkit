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

For two-client menu Host, provide `mp_host: true` in the native config and use `--kind mp`. The full bank is `defaults,movement,locomotion,aiming-shot,reload`. To retry a subset in a fresh Host, keep `defaults,movement` first and append the selected reward cases in that order. The short bank covers native settings-panel save/reopen, sandbox agreement and overweight walking XP. The settings witness uses the panel callbacks directly.

Extended Host cases run first for the owner and then for the joining player in the same session. They use independent server XP receipts tied to each actor and phase. Sneak and projectile targets are created and removed on the server. Shooting also requires finite ammo spent by the actor and the server's hit event for that target. Reload requires actual queued actions and agreement on the consumed rounds or inserted magazine and the XP delta. The fixture leaves the upstream defaults and RNG intact.

World continuation and arbitrary player boosts remain separate gates. Retain the common sealed reports and audit the complete startup/gameplay/cleanup logs. A failed session cannot be converted into a passing reduced-selection report from its printed prefix.

SP accepts an ordered `--cases` subset for a fresh targeted retry. Setup still verifies upstream defaults; only selected cases produce effect receipts. Reusing an old failed prefix is unsupported.

Selections containing `locomotion` or `aiming-shot` stage a controlled scene with zombie spawning enabled and both ambient population multipliers set to zero. The adapter checks the common startup anchor before replacing the copied SP initialization. Host sets those values and disables randomized building, vehicle and zone stories in the disposable server sandbox. Both Host clients start on an open road outside the range of the independent indoor spawner. Their load-control walks use native keyboard movement in opposite directions. The short Host bank uses `ISWalkToTimedAction`. Runtime verifies both native and Lua sandbox values, rejects foreign nearby or visible zombies, and tracks the exact owned target.

Native house or zone stories may still create zombies with zero population multipliers. The fixture searches connected loaded floor squares for a quiet clear lane, leaves all foreign zombies intact, and stages through an ordinary `ISWalkToTimedAction`. Its placement receipt includes measured physical distance and endpoints; position jumps and interference reject the session.

Input-enabled preparations first weave the installed keyboard/mouse classes in a headless child JVM. The checks exercise inactive fallback, exact int descriptors and native String/KeybindId aliases, inline helper access, return writeback and text-entry/UI-capture guards. Only that child's scene guard and screen projection are substituted to exercise active advice without a world. The resulting input classes become the staged fixture JAR. A failed check rejects preparation before GUI launch.
