# Native scenario cookbook

[Runner lifecycle and reports](README.md) · [Contribution guides](contributions/README.md) · [Development](../../docs/DEVELOPMENT.md)

Choose a suite with `python3 tools/check_action_queue.py matrix`, then read its acceptance contract below or its contribution guide. Run commands from the repository root. Preparation, desktop placement, resource admission, pack locks and report verdicts are shared; follow the runner guide before using these recipes.

- [Common behavior contracts](#common-behavior-contracts)
- [Muldraugh driving](#muldraugh-driving)
- [Startup and font loading](#startup-and-font-loading)
- [Registered contribution suites](#registered-contribution-suites)
- [Medical disconnect](#medical-disconnect)
- [Radio settings](#radio-settings)
- [P4-free book returns](#p4-free-book-returns)
- [P4-free wringing returns](#p4-free-wringing-returns)
- [P4-free floor book returns](#p4-free-floor-book-returns)
- [P4-free clothing and Fitness equipment](#p4-free-clothing-and-fitness-equipment)
- [Crafting and borrowed tools](#crafting-and-borrowed-tools)
- [Craft UI callbacks](#craft-ui-callbacks)
- [Fire and fuel](#fire-and-fuel)
- [Food and storage dependencies](#food-and-storage-dependencies)
- [Drinking after a backpack transfer](#drinking-after-a-backpack-transfer)
- [Quartermaster sorting and crafting](#quartermaster-sorting-and-crafting)
- [Inventory retention and classification](#inventory-retention-and-classification)
- [Inventory selection profiling](#inventory-selection-profiling)
- [Warehouse persistence](#warehouse-persistence)
- [Cart capture](#cart-capture)


## Common behavior contracts

For a suite, read `QueueTestSelection` for exact kind/mode/cases/port. Emit JSON after `[QUEUE_CHECK] `: one `setup`, one ordered `case` per selected ID, then `complete`. Events name suite/actor/kind/mode. Cases report passed/failed/skipped; skips require reasons. Setup proves the actual feature mode and native durations. Exact effects require authoritative receipts. Each MP suite must validate its own authoritative effects before being marked ready.

`tools/queue_checks/scenarios.py` declares the shared behavior requirements. An adapter's `scenario_actions` maps each action scope to native case IDs and exact required outcome fields. Equipment is the first mapped family: `equip-hands`, `pickup-bulk`, `tidy-hands`. A scope names the actual targets, entry points and setup tested; a family pass does not cover every item or menu variant.

```sh
python3 tools/check_action_queue.py matrix --scenarios --suite equipment
python3 tools/check_action_queue.py matrix /path/to/run/report.json --scenarios --suite equipment --kind mp
python3 tools/check_action_queue.py run /tmp/equipment-selected-fresh \
  --suite equipment --actions equip-hands --scenarios success-queued,cancel-waiting,move-independent \
  --kind mp --mode toolkit --mods selected --config /path/to/host-options.json \
  --game "$PZ_GAME" --jdk "$PZ_JDK" --workshop /path/to/workshop/content/108600
```

Host options contain `{"mp_host":true}`. Use the same action/scenario selection in a separate `--mode native` control, then pass its run directory with `--control`. `--scenarios` and `--cases` are mutually exclusive. Action IDs are suite-local; omitting `--actions` selects every mapped action and requires every requested pair to be implemented. Unknown, inapplicable or unimplemented requests fail before preparation; the runner never silently runs a partial selection. Required mods must be enabled.

Batch jobs accept `"actions":"equip-hands", "scenarios":"success-queued,cancel-waiting,move-independent"` instead of `"case"`. The existing `control_job`, named sets and `--jobs` selection still apply. Cases are deduplicated in canonical order and share one session per compatible job; SP, Host and queue-disabled controls remain separate jobs. Preview the resolved cases with `batch PLAN OUTPUT --dry-run`.

Every `coverage.json` includes a `scenarios` view alongside the original case rows. `matrix --scenarios` displays that view. States distinguish `unmapped` action families, `unimplemented` behavior, `not-applicable` with a reason, `not-run`, and `missing-evidence` from native pass/fail. A declaration, a unit test, `policyChecked`, or a native control cannot establish a Toolkit behavior pass. Required cases, actors, outcome types, mod presence, execution, provenance and overall log-audit verdict must all agree. Stored reports describe their own source snapshots; they are not fresh validation of subsequent source changes. Existing reports without the new move evidence remain `missing-evidence` for those scenarios.

To add an action, reuse `support/QueueScenarioChecks.lua` for queue edits and the suite's existing fixture/session lifecycle. Supply real action handles, preparation, exact effects, server verification and cleanup in that suite; register the helper in the adapter's `sources()` and `stage()`. Bind only behavior actually exercised. Explicitly justify inapplicable scenarios; leave the rest visible as unimplemented. A scenario may require several cases (for example occupied and empty hand restoration), all of which must pass. Do not add another scheduler or infer success from the queue becoming empty.

This first mapping does not implement the empty-queue, rapid repeated request, disappearing/replaced resource, return failure, network fault or physical input gaps. The vocabulary is an extensible checklist, not a claim that every possible game-state combination has been enumerated. Add concrete regressions and variants to the relevant action contract as they are identified.

## Muldraugh driving

Use `--suite vehicle-diagnostics --cases driving-muldraugh --kind mp --mode toolkit --language EN --exclusive` with the selected pack and `mp_host` enabled. For repeated measurements set `driving_traffic` to `controlled` when creating a disposable `driving_seed` and when restoring its saved world with `--world-template`. This disables random vehicles and their road stories, including extra story zombies. The SportsCar, natural population, migration, streaming and driving physics stay active. Omit the option for ordinary traffic. Never mix profiles or starting worlds in a comparison.

Read `functional.evidence.motion` in the report. An obstruction, time limit or slow finish can yield a valid partial capture. Use the fixed 50 to 200 tile section before comparing longer prefixes. It requires an entry and time-weighted mean speed of at least 60 km/h, no observed collision authority for another vehicle, and at least 95% coverage by complete swaps with both edges observed. Check actual speed exposure, visibility and viewport across runs. `long_overlap_fraction` includes the portion of long swaps crossing either edge. A missing section stays unavailable. Preserve the diagnostics and investigate the cause before scheduling another drive.

## Startup and font loading

For startup diagnostics, use `--suite startup --cases loaded --kind sp|mp`. This one-client smoke stops after native game start and a living player on a loaded square, without gameplay fixtures or animal/trailer actions. It retains the shared microphone/display preflight, source/snapshot checks, full log audit and owned-process cleanup. A functional load pass does not accept engine errors. MP supports compatible `--world-template` copies; SP currently requires a fresh world and rejects templates explicitly.

```sh
python3 tools/check_action_queue.py run /tmp/startup-vanilla-fresh \
  --game "$PZ_GAME" --jdk "$PZ_JDK" --suite startup --kind sp \
  --mode native --mods vanilla
python3 tools/check_action_queue.py run /tmp/startup-pack-fresh \
  --game "$PZ_GAME" --jdk "$PZ_JDK" --suite startup --kind mp \
  --pack-lock /tmp/selected-pack.lock.json --world-template /tmp/prepared-world
```

For the trusted local Java Patches font candidate, add `"preload_toolkit_fonts": true` to config/job options. This explicitly appends the documented `patches_jar=<sealed selected fonts JAR>:net.alexredby.pztoolkitbootstrap` option to the client's existing single ZombieBuddy agent; both mods must be selected and ordinary mod metadata and the separate font bootstrap manifest must match. It does not write an unsigned entry into the signed preload cache. Omit it for the ordinary-load control. Use a new prepared snapshot when changing this option.

`--mods vanilla` is restricted to startup/native and enables only the test helper, with no production mods or ZombieBuddy agent. Omitting `--mods` retains suite defaults. The pack plan's `startup` set runs only this load check; its gameplay sets remain independent.

Prepared MP worlds retain their original whitelist. Startup defaults to `client1` / `smoke-local-only`; supply the fixture's existing credentials through `--config` or job options as `{"startup_connection":{"username":"client1","password":"isolated-native-only"}}` for a world created by the grouped animal fixture. A single-case animal fixture instead uses username `animal-fixture`. This changes the test connection only; it does not reset the saved whitelist or character.

## Registered contribution suites

The `storage-profile` SP case `inventory-food-age` checks natural Apple expiry at 199/200 items in both CleanUI inventory modes. Run it with `--suite storage-profile --cases inventory-food-age --kind sp --mode toolkit` and the prepared CleanUI dependency source. It seeds a younger header and older tail only during setup, observes native world-time passage, requires exactly one freshness event and separate published rows, then hides/reopens the page and checks exact item conservation. This functional gate does not establish clipped-row expiry, physical input, live refrigeration/generator transitions or Host/server replication.

Registered stand suites are `crafting-plans`, `shared-wishlist`, `animal-trailer`, `video-recording`, `item-tags`, `quartermaster-presets`, `quartermaster-transfers`, `quartermaster-distribution`, `quartermaster-crafting`, `wooden_cart_motion` and `wooden_cart_multiplayer`. Compatible crafting cases can share a lifecycle in `ui -> crafting -> alternatives` order; Wishlist supports `visual -> standalone`, with a real separate process restart for `reload`. Select any crafting subset with `--cases ui,crafting,alternatives`; each selected case retains its assertions and requires joint cleanup before the next. Animals support the fixed-patch subset `equipment-fixed,ghost,timer-starved,combined-starved` or timer-fixed subset `timer-shared,combined-shared` in one-client MP; incompatible production/JAR environments and missing-patch controls stay separate. Other scenarios use fresh lifecycles; omitted `--cases` selects the first case. Kind, client count, language and mod defaults come from its adapter. `matrix` lists every supported case and unavailable queue controls. Readiness means an adapter is installed, not that a native case passed. The medical event/receipt contract remains unchanged; other suites verify their exact preserved markers and authoritative effects.

## Medical disconnect

Native-mode success means that the fixture observed and verified native behavior, not that native queues preserve later work. For `remoteRemoved`, a started native treatment can stall after the patient leaves. After 60 seconds, the fixture verifies the exact owned action and original books/supply, records `nativeStallObserved=true` and `queueDrained=false`, then stops that action for fixture cleanup. It still checks exact clinical/resource effects. Toolkit mode requires normal completion and the fully read tail, with no such cleanup workaround.

The minimal MP disconnect smoke can report a late native `BodyDamageUpdatePacket` NPE after the patient disappears. This runtime exception fails the run even when functional assertions pass or a matching control reproduces it. Investigate its timing and native packet handling before attributing it to queue behavior; the larger selected-mod baseline is still a separate gate.

## Radio settings

Radio settings use `--suite radio-settings --cases reorder,cancel,barrier --mods selected`, or an ordered subset, in one fresh SP/Host session. Native RWM callbacks enqueue unchanged-duration actions on two adjacent powered world radios. `reorder` moves repeated volume and independent microphone/channel setters; `cancel` removes pending volume/microphone commands; `barrier` rejects moving a channel setter after native power-off, then restores power and mutes in the original sequence. Queue-disabled controls execute the original order. Receipts require exact world identities, observed starts/progress, no effects from pending edits and completion of an unrelated tail. Host verifies volume/channel on the server; the native world-radio microphone setter changes only client-local state. The scenario matrix maps this bounded scope as `world-radio-settings`. These callback checks do not establish physical input, rendering, portable/vehicle radio behavior, active interruption or multi-client contention.

## P4-free book returns

`book-controls` supports the opt-in config `{"book_controls":true,"book_restoration_provider":"native-returns","require_native_requests":true}`. Choose a worn backpack (`worn-bag`) or a reachable shelf (`world`). Each source supports `move-volume`, `return-child-cancel` and `move-volume-capacity-lost`. Pass source-qualified case names in catalog order to run them in one game lifecycle. Use fresh SP and menu-Host native/toolkit pairs, adding `"mp_host":true` for Host.

Pass the current selected Mod IDs in their original order through `--mods` (or a batch plan's `mods` list), omitting only `P4TidyUpMeister`. Keep the repository INI unchanged. The profile rejects other removals, additions and case families; `--mods selected` and a full-selection pack lock describe a different set. Normal preparation still resolves, seals and checks every effective selected source; use identical explicit source overrides for each control/candidate pair.

The fixture verifies both loaded and selected P4 absence, exact original pickup/return identities, private loan preparation/earning/payment, pending-return Keep and blocked debt followed by the actual footer Keep. Queue-off controls require no owned loan. Existing independent server snapshots, native durations, progressed reading, real Panel handlers, native drain and full runtime auditing remain required. The capacity case lowers the owned container's native capacity after pickup; it does not claim physical filler-item coverage. The independent tail includes a pen, TV and book. The restoration profile measures the real reading and return. Use the performance profile for the separate synthetic queue benchmark.

## P4-free wringing returns

Select suite `wring-clothing`, an ordered subset of `worn-bag,worn-bag-keep,worn-bag-full,worn-bag-unavailable,worn-bag-intent,worn-bag-cancel,worn-bag-cancel-toggle,worn-bag-toggle-off,worn-bag-toggle`, with `options.wring_restoration_provider="native-returns"` and the exact ordered selected Mod IDs excluding only `P4TidyUpMeister`. The normal selected INI and default suite remain unchanged. Use fresh SP/menu-Host queue-off/on pairs with identical candidate sources and settings; a different selection cannot use the full-selection pack lock.

The native producer supplies approach/fetch/wring. Toolkit inserts one optional return only after its exact pickup is earned. Receipts prove provider absence, prepare/active/completed loan states, a single generated return identity, untouched native durations, exact source/root counts, server wetness and completion before the independent wring tail. With the editor disabled before startup, the P4-free profile expects each borrowed garment to return once when its source is available. Check the editor setting at load, action start and completion. The Keep control in this mode exercises the default return without a gesture. A blocked return retains its exact garment and debt without a footer command. Single actual-item and ordinary singleton UI-row inputs qualify; bulk input is not partially enrolled.

`worn-bag-keep` cancels only the generated pending return through the public queue command after the native wring body has started and progressed. `worn-bag-full` lowers the owned source container's real native capacity on the authority after pickup, requires the completed wring and independent tail with the exact garment retained, then uses the public footer Keep on the blocked debt. The authority receipt is independently bound to the client observation. Capacity is lowered to zero without adding filler items; this does not establish physical filler-item or shared-contention coverage. `worn-bag-unavailable` detaches only the fixture-owned source bag on the authority after an earned pickup, retains its exact contents, waits for canonical client removal and keeps the blocked debt through the public footer. `worn-bag-intent` uses the native primary-hand equip menu while wringing runs; it requires the original body and independent tail to complete, the exact garment to be held, and only the matching earlier debt to retire after the authenticated native effect. It never calls Keep. These cases retain native durations and callbacks and use fresh items in the same game lifecycle. Action labels reuse captured references bound to the exact objects, since native Kahlua table strings change after action allocation.

`worn-bag-cancel` cancels the active wring after pickup. The garment stays wet in the actor's main inventory. The editor keeps the independent tail. The queue-off control calls native Stop All, which clears that tail. In `worn-bag-cancel-toggle` the actor disables the editor after requesting cancellation. This leaves a historical notice for the borrowed garment without starting a return. In `worn-bag-toggle-off` and `worn-bag-toggle`, changing the setting during work allows the wring and the independent tail to finish. A disposable JVM probe observes the native stop callback. The verifier checks the garment's identity, wetness and location against the SP or Host authority. See the [P4 migration plan](../../docs/design/P4_RESTORATION_MIGRATION.md).

If a later case fails setup or remains unfinished, `evidence.completedPrefix` retains the longest validated prefix of completed case DTOs, its queue-idle/authority boundaries and any required profile cleanup. The verifier checks whole-log ordering and duplicates, exact client/server receipts and loan samples before preserving a case. Uncompleted suffix outcomes have no positive effect/edit flags. The session remains failed; the common coverage matrix still requires successful session, source, execution and log acceptance. This metadata supports diagnosis and manual retry planning, not independent qualification or automatic omission of cases.

## P4-free floor book returns

Use `floor-book` with the selected pack minus P4, grouping `return-success` and `out-of-range` in SP and menu Host with each queue-editor setting. The inventory menu reads a specific book beside another copy on the floor. The success case requires its original cell, offsets, three rotations and placement flags before the next book starts. The out-of-range case inserts a native walk after reading and checks that the borrowed book stays in the actor's inventory. Both cases verify the independent reader, the untouched second copy and the authoritative item locations.

## P4-free clothing and Fitness equipment

Run `clothing-transform` with the selected pack minus P4. The inventory Open command replaces a worn jacket. Both queue-editor settings must preserve the selected variant, the new worn slot and the other equipment. In menu Host the server independently identifies the replacement.

For `fitness`, select `fitness_restoration_provider=native-returns` with the same pack. Group `active-cancel-restore` and `empty-restore` in each profile. With `fitness_switch_off_during_pickup=true` the actor switches off the original torch through its inventory menu during the dumbbell transfer. With `fitness_competing_worn_choice=true` the actor chooses another backpack while automatic rewear is pending. Check the final worn item, original bag and dumbbell, torch power and unrelated book. Repeat with queue editing on and off.

## Crafting and borrowed tools

Craft uses `--suite craft --cases borrowed-tools,cancel-pickup,missing-input`, or an ordered subset, in one fresh SP/Host session. `borrowed-tools` retains its synthetic late-callback stress hook, which adds real native returns after base.perform; it does not claim physical crafting UI coverage. The two abort cases use native manual selections and pickup/craft/return/read actions without changing their callbacks or durations. `cancel-pickup` requests operation cancellation during the second real pickup, after the first tool arrived. `missing-input` removes the exact unspent Plank on the authority while a normal reading action between pickups and craft runs, allowing replication before the native manual start. Receipts distinguish that removal from recipe consumption and require zero outputs, conserved exact tool IDs/condition/uses, committed container endpoints and an independent completed reader in Toolkit mode. Native controls keep their actual lost-reader or late-return failures. Input-loss preservation is limited to queued manual crafts before native action allocation; later input changes follow the native recipe lifecycle.

For active checks use `--suite craft --cases borrowed-tools,cancel-craft,late-input`. `cancel-craft` and `late-input` select active-stage checks: they wait for native craft progress (and a matching server started receipt in Host), then request cancellation or remove the exact still-unspent Plank on the authority. Receipts record the removed input separately from the recipe's input count on each new output, preserve spare Planks and prior outputs, and correlate real started/terminal State messages; completed means the native action settled, not that a recipe necessarily produced an output. In the B42.21 fixed manual fixture, removing the Plank after start still produces one native output from the retained selected object; the same result is verified with the queue disabled. This does not authorize skipping or replaying an already started craft. All cases wait for real native queue quiescence before final authority verification; the sources remain sealed while the session runs.

## Craft UI callbacks

For the reported workstation hang use `--suite forge --cases handcraft,forge,forge-shift --kind mp --mode toolkit --mods selected --config <host-config.json> --ports <first> <second>`. The config must contain `{"mp_host":true}` and may pin pre-fix/candidate Java mods through `mod_sources`. It uses the real Saw Logs handcraft control and Forge Simple Blade at a factory-created native Primitive Forge, then repeats the forge recipe after a real earlier-object removal on its square. The selected UI's actual craft button and native durations remain unchanged. Server receipts independently record exact input IDs, new output IDs and tool conservation; the client records action/owner quiescence and any sustained 100% stall. Cleanup of a failed action happens only after recording its failure. A pre-fix reproduction remains failed, including its runtime exceptions; do not waive it as background or treat decoder-only checks as this gameplay gate. The fixture is programmatic UI dispatch, not physical mouse input.

Use `--suite craft-ui --cases context,vanilla-batch,neat-batch,cook-batch` for an ordered subset in one fresh SP/Host session. The context case selects the real menu option; batch cases use actual vanilla, Neat and Project Cook controls and their button dispatch. The `*-batch` cases pin explicit material selections and execute two native crafts with unchanged durations. The fixture dispatches the installed completion/cancellation callbacks without replacing them.

Select `vanilla-auto,neat-auto,cook-auto` to exercise automatic batch selection through the same real buttons. These cases leave manual selection disabled, require absent manual-input fields, and check the exact tools selected by native action allocation. Toolkit normalizes only the native automatic `false` sentinel to an absent value at construction, preserving automatic selection and the constructor parameter names used by Host serialization. An unfixed B42.21 control can produce both outputs while still flooding its logs with Java queued-item accounting errors; that run remains failed.

The fixture equips its tool bags with native actions and verifies they appear in the real UI source list. Authority receipts check consumed IDs, new outputs, exact tools and endpoints, and an independent reader. Client telemetry separately checks unchanged callbacks, real craft progress, shared completion ownership, return order and the owner's final busy/batch state. An output alone does not prove that the owner is idle. Native control failures remain visible. This is programmatic UI dispatch, not physical mouse or controller coverage.

The four `context-cancel-active`, `vanilla-cancel-active`, `neat-cancel-active` and `cook-cancel-active` cases cancel the first real UI craft at `0 < progress <= 0.25`, after its native Host `started` acknowledgement. Toolkit cancels the operation; the native control calls `forceStop`. Exact material metadata and unrelated Planks must survive with no new output; the independent reader and actual owner idle/batch state remain separate checks. Neat and Project Cook use tools in their source bags, so these cases check unchanged endpoints and do not claim late tool returns. Unknown callbacks and unsupported resource shapes retain the guarded native path; removing the family completion fallback remains a separate migration.

The `vanilla-missing-batch-pool`, `neat-missing-batch-pool` and `cook-missing-batch-pool` cases keep each real action's full identical two-Plank selection pool. During first-craft native progress, after its Host `started` acknowledgement, the authority removes both exact Planks. An unrelated Plank is introduced only after enqueue, outside both unchanged selections. The removal receipt, both selected IDs absent and the spare present must be observed before the second native action is allocated. Authority records actual outputs and their `Base.Plank` accounting separately from exact removed materials; removed items are never reported as normally consumed. The verifier demands one retained-cache output, no second native allocation, original tool endpoints and the independent reader in Toolkit mode. Native extra outputs, absent first output or a second action allocation remain visible failures. The availability guard accepts only source-verified UI owners, callback-free recipes and fixed, unscaled ordinary inputs with one live use each. It counts unique selected IDs without splitting the shared pool or substituting unrelated items; unknown resource shapes keep the native safeguards.

Between grouped cases, the fixture waits for the real UI owner to finish, unequips its two source bags through native actions, and removes only the previous authority-verified fixture items after validating every ID, endpoint and metadata field. Baseline outputs and unrelated items survive. The client observes all removed IDs absent before preparing the next case, preventing accumulated fixture weight from dropping later outputs at the player's feet.

## Fire and fuel

Fire uses `--suite fire --cases fuel,missing-target-after-expansion` (or either case alone) for SP/MP, native/toolkit. Both cases share one fresh session and use real campfire, adjacent borrowed Log, transfers and reading durations. The source crate is created before the campfire so removing the target cannot shift the pickup source's network object index. The missing target is removed during native pickup, after expansion. Toolkit must return the exact unspent Log before reading. Native controls retain their actual failures: missing target remains red with its stock exception and unread tail; MP fuel also fails if its independent reader is lost, even when fuel consumption succeeds. These are reproduction evidence, not passing controls for waiving runtime errors. Native missing-target controls intentionally leave the stock queue failed: run that case alone or after `fuel` in its own fresh session, and run ignition controls separately.

Additional selectable Fire cases are `literature,petrol,last-match,bbq-fuel,bbq-literature,bbq-petrol,kindle-retry`; they can share the same session with the fuel cases. For `kindle-retry`, passive observers require one shared `perform` and flush per real attempt, plus one `complete` per attempt in SP (none on the Host client). Flush must follow native action removal and precede the independent reader. Queue-disabled controls report zero active shared boundaries; their original outcome remains visible. The producer still validates/registers each retry and places it before exact tool returns; absent native hooks retain the completion fallback. Receipts correlate exact consumed/returned IDs, starter uses, petrol debit, first ignition fuel, native charcoal BBQ state and the independent reader. Read-only OnTick and OnTickEvenPaused observers capture the effect before the next native fuel burn, including MP completion after OnTick. Petrol stays in the player's inventory through the independent reader according to the native callback. Before taking the final receipt, the fixture observes P4TidyUpMeister's unchanged diagnostic log through a forwarding print observer and waits for native OnPlayerUpdate quiescence and restore completion. The public P4 table contains registration methods; its session tables are private. A later petrol return is accepted only with exact original-container/session provenance, real native transfer progress after the reader, unchanged operation ownership, committed client location and a matching authoritative endpoint; it is recorded separately from the native callback returns. `kindle-retry` samples up to eight valid, naturally randomized trials within one session until a real retry runs before returns; missing retry evidence fails coverage. Exhausting every tracked stick can finish unlit with unchanged fuel. Queue-disabled controls also retain cancelled, unlit trials with unused reserves and exact unchanged fuel/resources; these require an observed functional failure and cannot become a PASS. Native durations retain their normal moodle adjustment, sound/VOIP remain disabled, and runtime errors remain visible.

`bbq-kindle,fireplace-fuel,fireplace-literature,fireplace-petrol,fireplace-kindle` extend the same selectable session. Receipts identify actual campfire, charcoal BBQ or fireplace classes. The fireplace uses native `IsoFireplace` and `ISBBQ*` callbacks; its petrol case consumes the last match. BBQ/fireplace Kindle uses one borrowed plank and stick with native duration and RNG. It has no automatic retry: lighting, breaking the stick, or finishing unlit with an intact stick are native terminal outcomes. An unlit outcome must leave fuel unchanged, surviving tools must return before reading, and MP still requires a valid completed operation. SP can stop normally after lighting/breaking; this is distinct from the campfire `kindle-retry` contract, which still requires real retries and may finish unlit only after exhausting every tracked stick.

## Food and storage dependencies

`food` includes `food-custom-weight-move-portions` and `food-custom-weight-cancel-first-portion`, which can run together in one SP/Host session with matched native controls. The fixture sets native per-item weight on `Base.CannedPeachesOpen` before publication, then dispatches real half/quarter commands. Client and server must retain the exact food ID, unchanged empty-can count and native constant custom actual weight; ordinary replacement-food cases separately check decreasing weight. These cases exclude evolved ingredients, full depletion, active cancellation and physical input.

`food-full-replacement-move-independent`, `food-full-replacement-cancel-pending` and `food-full-replacement-after-quarter` cover root `Base.PanFriedVegetables2` and its native plain `Base.RoastingPan` output. Matching `food-full-fluid-replacement-*` cases cover `Base.CannedPeachesOpen` and `Base.TinCanEmpty` with exactly one initially empty native FluidContainer. They share a real drink anchor and independent water tail. Compare SP/menu-Host queue-on/off receipts for exact original deletion or untouched cancellation, retained and newly created output IDs, component identity and empty-fluid ownership, native consumption/durations and start/completion order. Full-before-quarter remains dependent. This gate excludes other or nonempty components, evolved/custom food, transfer-capacity prefixes and active cancellation.

`food-extra-weight-move-portions` and `food-extra-weight-cancel-first-portion` test a settled native `Base.Salad` with one `Base.Tomato` extra, prepared before publication. Both modes retain native half/quarter durations; receipts check the exact ingredient list, hunger/thirst, decreasing weight and unchanged bowl/ingredient counts. The fixture tests eating and pending edits, not the ingredient-application producer, transfer capacity, full depletion or physical input.

`food-extra-weight-bag-edit-pickup-return` and `food-extra-weight-bag-capacity` extend that settled dish through native pickup/eat/return in a worn army bag. The first moves an already-destination return before pickup; the second retains a near-capacity, exact-ID weighted Nails filler and rejects that move without crediting a future release. Every extra-food case compares pure food/bag/root upper and lower bounds with native reference weights. Controls preserve native execution and exact final dish/filler identities and loads; this does not cover world-container ancestry or ingredient application.

`food-world-edit-pickup-return` and `food-world-tight-capacity` use an adjacent native crate, Cereal and one exact Nails filler. The first moves the already-destination return before pickup; the second retains the original order when the conservative capacity bound fails. Receipts cover exact object/container coordinates and indexes, combined root/world item counts, unchanged filler and native storage loads in SP/Host with queue-off controls. The actor stays beside the crate; walking and object mutation are outside this live gate and retain separate guards. `food-world-cooked-edit-pickup-return`, `food-world-raw-cookable-tight-capacity` and `food-world-cooking-replacement-edit-pickup-return` reuse the same SP/Host gate with cold cooked ChickenFillet, raw Cabbage and BreadSlices with dormant Toast replacement. Both endpoint receipts retain outer crate temperature 1, custom temperature 0, all thermal flags false, unchanged cooked/cooking-time state and exact native food weights; Cabbage includes native thirst and BreadSlices preserves the combined Toast count.

`food-world-bag-edit-pickup-return` and `food-world-bag-tight-capacity` add an exact Schoolbag inside that crate in SP. The first checks the same return-before-pickup edit; the second fills the ancestor crate while leaving room in the bag. Receipts include bag identity/membership, bag and crate loads and conserved food IDs. These cases reject MP selection before staging: B42.21 item transactions cannot address a bag inside a world-object container. The queue keeps that Host endpoint protected. `food-world-bag-cooked-edit-pickup-return` reuses the SP-only Schoolbag ancestry gate with cold cooked ChickenFillet and the same outer crate thermal receipts; it retains the MP exclusion.

## Drinking after a backpack transfer

Use `--suite fluid --cases fluid-bag,fluid-root,fluid-bag-favorite,fluid-root-favorite` for ordinary/favorite Half controls, or an ordered subset from `matrix`. Drinking cases equip `Base.Bag_ALICEpack_Army` on the back and create two plastic `Base.WaterBottle` items with one litre of pure water each. Favorite cases mark both bottles. The queue is idle when the first drink is selected; there is no reading action. Autodrink is disabled to distinguish explicit drinking from automatic hydration. `fluid-empty-move-independent`, `fluid-empty-cancel-waiting` and `fluid-empty-drink-dependency` reuse the same suite and verified-fixture cleanup with three exact root WaterBottles and a worn, unused army bag. They call raw native `ISDrinkFluidAction` and `ISFluidEmptyAction` behind a real drink from bottle A: move empty C before B, cancel waiting empty B, or deny empty B before its native half-drink. Matching controls keep native order. Receipts compare exact IDs/counts, root endpoints, clean-water amounts, native bottle weights and client/server effects; the dependency captures B at drink completion before discard, so discarded water never counts as hydration. Empty durations are captured from the real constructor and checked against native duration getters/settings and transfer rate, without changing timing. The direct `fluid-empty-direct-independent-tail` case starts raw native emptying of A with a truly empty queue, then selects native menu Half on independent B only after A has started with positive progress. `fluid-root-all-independent-tail` selects native menu All for A from the empty queue through the same menu producer, then menu Half on B after A starts. Both direct cases use two exact root bottles and the same worn-bag lifecycle. They require the owned completion guard to be available, explicit start and completion order, full depletion of A, B remaining at 0.49 to 0.5001 litres, unchanged constructor/effective timing when the tail is added, and matching client/Host receipts. Starting thirst is 0.8; final thirst is approximately 0.55 after emptying A or 0.05 after drinking A. `empty-water/success-empty` binds only the direct empty case; the separate `drink-all-tail` scope binds only the concrete All/Half case for initial-empty success and server authority. This gate makes no empty-menu/physical-input, active-cancellation, world-container or transfer-capacity claim.

Additional bag/favorite cases select All, Quarter, Drink Smart's `0% Thirst`, Sip, the second bottle, both bottles immediately, or the second after the first and any P4 returns finish. `fluid-bag-smart-low-favorite` covers low thirst. The `fluid-bag-full-favorite` and `fluid-root-full-favorite` pair sets the native food-health timer to 4000 and verifies FOOD_EATEN level 3 on both sides; it reproduces the native post-transfer water rejection before the fix. The fixture builds the actual inventory context menu and dispatches its matching submenu option. Sip and low-thirst options are enabled only in the corresponding test profile scenarios. Native constructor duration remains 460; the game may adjust it normally.

Host checks server receipts against client pickup/drinking progress and queue transitions. Smart portions are checked against thirst at menu dispatch, allowing natural thirst growth after fixture preparation. Exact bag and both bottle IDs, uniqueness, favorite state, fullness and endpoints must agree; an unselected bottle must remain unchanged. The measured amount is retained without rounding. The volume check allows at most 10 mL beyond the requested portion because native server drinking events can observe progress above 1 before completion; it rejects absent consumption and larger deviations. This is not exact portion-metering or physical mouse coverage. Grouped cases remove only the preceding verified fixture items after native bag unequip, preserving unrelated inventory.

## Quartermaster sorting and crafting

Quartermaster fixtures use the implementation included in Toolkit; the external `Quartermaster` Mod ID is not required. `quartermaster-presets` has two SP cases: `seed` creates two global presets and saves their all/any tag rules through the native editor's Save callback; `reload` requires `options.seed_run` (or a batch `seed_job`) pointing to that completed, stopped, clean seed. Reload copies the available `Lua/PZSTQuartermasterPresets_a.txt` and `Lua/PZSTQuartermasterPresets_b.txt` snapshot slots, plus optional legacy `Lua/QuartermasterPresets.txt` and `Lua/PZSTQuartermasterTagRules.txt`, into its fresh cache. At least one snapshot is required. It pins the seed evidence and files, and checks unchanged native generations/revisions, include/exclude rules, category resolution and byte-identical stores after a separate game process. It creates a fresh world because these SP stores are global to the cache. World templates and Host are unsupported for these cases; programmatic UI callbacks do not certify physical input.

`quartermaster-distribution` offers `sort` in SP/Host for the world-container toolbar route, and `backpack` in SP for the right-click route on Thread inside a worn bag while the inventory toolbar is visible. The latter verifies native menu dispatch and transfer into an adjacent crate designated with the Tailoring tag, retaining favorite/unmatched items, a Toolkit-protected Thread, and the separate main-inventory Thread. These are programmatic native UI checks, not physical mouse input.

`quartermaster-transfers` runs SP `manifest` in queue-disabled (`native`) and `toolkit` modes. Two designated world crates exercise successful, capacity-limited partial and rejected native transfers; a crate-to-player withdrawal changes the open Manifest aggregate. Assertions follow exact item IDs, per-square snapshots, dirty deferral until queue drain, live window totals, and denial reasons for real opaque Walk/Deposit/CraftTrigger actions without changing the queue. Cleanup respects the native designation grace period. Use the same pack lock for both modes; this covers programmatic callbacks and engine actions, not physical input or Host.

For basic end-to-end storage gameplay, use `--suite quartermaster-distribution --cases sort`
and `--suite quartermaster-crafting --cases vanilla,neat`, with `--mode toolkit --mods selected`.
Both support one-client SP and Host (`--kind mp`, with `mp_host: true` in the suite
config or batch job options).
Distribution saves designations through the owned picker and copy/paste, checking complete native fields and accepted rules on the actor and Host authority. It invokes the real loot-window button callback: haul from a world crate,
walk to two destinations selected by item and tag rules, and retain the unmatched
and favorite items. Exact item IDs must occur once in the expected containers,
with no leftover haul in the player's inventory.

Crafting invokes the Storage checkbox and craft buttons in the ordinary and Neat
interfaces. A designated crate outside ordinary crafting reach provides one Plank
for the native `QueueBorrowedTools` fixture recipe, producing one WoodenStick2
with a kept Hammer and Saw. The fixture requires actual walking, ingredient
pickup and craft progress, exact consumption/output IDs, and unchanged tools in
their source bags. Ordinary crafting physically borrows and returns the tools;
Neat uses them in their bags. Host requires matching authoritative server effects.
Select standalone `--cases uses` for native two-use DuctTape crafting: one full remote roll, sufficient carried supplies with no haul, and two partial rolls without touching a full spare. It verifies exact remaining uses, native put-back behavior and one output per craft through vanilla/Neat callbacks, with server receipts in Host. Large-batch planning is covered by the focused Lua regressions rather than this native case.
These cases cover basic gameplay through programmatic UI callbacks, not physical
mouse/controller input, every recipe, crafting batches or concurrent clients.


## Inventory selection profiling

Use `storage-profile/inventory-selection` for attributed synchronous refresh costs with 4,800 native Nails, an empty selection, both CleanUI renderers and collapsed/expanded stock:

```sh
python3 tools/check_action_queue.py run /tmp/selection-profile-fresh \
  --suite storage-profile --cases inventory-selection --kind sp --mode toolkit \
  --mods selected --exclusive --pack-lock "$PZ_PACK_LOCK" --config "$PZ_PROFILE_CONFIG" \
  --game "$PZ_GAME" --jdk "$PZ_JDK" --resource-wait 300 --timeout 480
```

Use a fresh lock for the current selected sources and the runner's normal config for explicit mod/resource paths. The collector modifies only disposable source snapshots, before callbacks are captured, and records original/observed hashes in `selection-observer-inputs.json`. It observes CleanUI and Better Containers mapper leaves, filter restoration, category splitting, priority, detail sorting and the presentation refresh. Phase scopes use the exact pane object; receipts attest the actual renderer/class, collapse state, empty selection, item population and cleanup.

Each of four cells contains seven samples; the first is explicitly first-measured after setup, not a cold game start. Other samples in the same process are correlated. Timing includes observer overhead; nested inclusive spans must not be added together. Missing executed mapper/presentation spans or mismatched identity fail evidence qualification. A successful capture establishes only costs for this generated stock and callback path, not FPS, input latency, a player-reported stall, optimization benefit or Host coverage. Registration, offline tests and compilation alone do not qualify a native capture; inspect the run's execution, runtime and source audit.

## Item catalogue test world

`item-catalog/browse` builds an SP world with one example of each eligible script item in labelled crates. The crate's native admission rules apply. The default mode leaves the world open for browsing.

Set `verify_browse` to `true` in the suite config to check connected aisles, walk to representative crates, open the loot pane, read its tags and exercise the item and crate copy actions. Review the inventory and menu screenshots for readability. The test captures the text passed to the clipboard callback and leaves the system clipboard untouched.

After a clean seed report, use `save-world` to export the stopped world. Run the same case with the same pack lock and `--world-template` pointing to the export. Compare the item and crate counts and persistence digest across the reports. The reopened world must retain each physical item ID, script type and crate assignment. Moveable items may acquire their world sprite's name at load time. The fixture checks their saved sprite and keeps their script ID in the index and copy action.

## Inventory retention and classification

`item-retention/trunk` uses two EN/RU menu-Host clients with `{"mp_host":true}` and the selected pack without organizedCategories. Both clients protect different exact truck items through actual context-menu callbacks. Authority and both clients check that Distribute Loot transfers only the ordinary screwdriver, that the protected screwdriver can be deliberately picked up and released, and that a legacy Stick-marked fuel can stays in the trunk. The fixture stages the manual pickup at the native trunk access area; it does not certify vehicle pathfinding. Inspect both saved menu screenshots. Export the completed, stopped run with `save-world RUN TEMPLATE`, then select `item-retention/reload` with `--world-template TEMPLATE` to verify the same item IDs and legacy/new protection after a real Host save and restart. Both cases require matching mods/settings; the user's profiles remain untouched.

`classification-baseline/parity` runs a separate SP reference with the full selected set plus organizedCategories. It compares every real ScriptItem classification against the old provider, representative native item factories, fuel/water/empty containers and recorded media; ScriptItem loot categories must remain unchanged. This baseline deliberately includes the old mod and cannot replace a no-OC candidate Host run. Offline `test_item_categories`, `test_legacy_item_categories`, `test_inventory_category_groups` and `test_item_retention` cover classification boundaries, saved overrides, selection and hostile/stale retention requests.

`container-configuration/edit` checks the unified world-container editor with Toolkit, Better Containers and CleanUI. It reads existing BC appearance, opens through native/CleanUI container-button menus, uses the real icon catalogue and native colour Save callback, then saves sorting and appearance once. Reopen/Cancel must preserve the accepted result. Host requires two EN/RU clients and `{"mp_host":true}`; owner, server and observer must agree on all fields and revision. SP supports one EN or RU client. The icon chooser, edited window and Host observer screenshots require visual review in addition to the automatic receipts; callback execution does not establish physical mouse/controller coverage.

## Warehouse persistence

`warehouse-manifest/snapshot` checks the read-only Warehouse in SP (one EN/RU client) or menu Host (two EN/RU clients with `{"mp_host":true}`). It verifies authoritative container contents, custom names, per-container appearance/coordinates, server-side mutations and an actual client withdrawal into pockets, then requires both open windows to converge. Search/sort must stay local. Review the three screenshots per client; callbacks are programmatic. This case does not cover restart/reconnect or unloaded-chunk persistence.

`warehouse-manifest/persist-seed` and `persist-reload` cover actual two-client menu-Host storage unload/return, native observer exit/rejoin and a saved-world restart, using the sealed workflow below. `legacy-seed` and `legacy-reload` are separate SP runs: seed with the actual pre-Host Toolkit source through `options.mod_sources`, export its world, then reload with the current Toolkit source. They require the original native crate/item IDs, a pre-migration disk-store receipt and retained unknown-age data for an unloaded legacy location. They do not manufacture a current-service reset as a restart or overwrite the installed mod.

For the Warehouse persistence fixture, use separate seed and reload processes:

```sh
python3 tools/check_action_queue.py run /tmp/warehouse-host-seed \
  --suite warehouse-manifest --cases persist-seed --kind mp --mode toolkit \
  --config /path/to/host-options.json --mods selected --pack-lock /tmp/selected-pack.lock.json \
  --game "$PZ_GAME" --jdk "$PZ_JDK" --workshop /path/to/workshop/content/108600
python3 tools/check_action_queue.py save-world /tmp/warehouse-host-seed /tmp/warehouse-host-template
python3 tools/check_action_queue.py run /tmp/warehouse-host-reload \
  --suite warehouse-manifest --cases persist-reload --kind mp --mode toolkit \
  --config /path/to/host-options.json --mods selected --pack-lock /tmp/selected-pack.lock.json \
  --world-template /tmp/warehouse-host-template \
  --game "$PZ_GAME" --jdk "$PZ_JDK" --workshop /path/to/workshop/content/108600
```

The config contains `{"mp_host":true}`; the adapter selects two EN/RU clients. Reload requires a passed, provenance-verified persistence seed with an acceptable native log audit, plus the ordinary game/mod/endpoint/settings checks above. Keep both source runs and the template unchanged while their evidence is needed. These commands document the saved-world workflow; a passing full-pack Warehouse persistence run has not yet been established. Accept restart, unloaded snapshots or client rejoin only from their corresponding native receipts, screenshots and final reports. A generic export/restore or runner unit-test pass establishes the copying/ownership contract, without establishing those gameplay outcomes.

## Cart capture

Cart SP cases are `sprint`, `reverse`, `reversal`, `stop`, `stationary`, `maneuvers`, `collision` and `footprint`; see the [cart scenario guide](contributions/wooden_cart_motion/README.md#common-runner) for one reusable resource config and case-specific evidence limits.

Cart suites report `captured` only after complete motion/render/identity and artifact coverage. Measurements and failed geometry/native/motion diagnostics remain in `functional.evidence`; `captured` is never an animation-equivalence PASS and keeps the overall result in review. Read-only probes attach only to this invocation's owned client Popen objects, after readiness; all executable probe inputs are frozen under client classes. Missing attachment, body/mesh data or render windows fails the capture.
