# Changelog

Player-visible changes and fixes, grouped by component. For current behavior and limits, see [features](docs/FEATURES.md) and the [Java guide](JavaPatches/README.md).

- [Selected mod set](#selected-mod-set)
- [PZ Survivor Toolkit](#pz-survivor-toolkit)
- [Survivor Wishlist](#survivor-wishlist)
- [Toolkit Java Patches](#toolkit-java-patches)

Version labels come from component metadata. Parallel branches sometimes reused a label; consolidation entries describe the combined behavior. These headings are version references, not publication dates. Third-party mod selection and compatibility notes are in the [catalog](docs/MODPACK.md).

## Selected mod set

- Removed New Music (`NewMusic`, Workshop `3739256725`). Back up existing saves before changing the mod list. See the [migration steps](MOD_INSTALL.md#third-party-setup-and-troubleshooting).

- Removed Nick's Turn Off Fridges from the B42.23 set. Use the built-in switch for fridges and freezers. Automatic unplugging of empty units is no longer included.

- **Removed** P4 Tidy Up Meister from the selected pack. Toolkit handles automatic item returns. Disable P4 in existing worlds and Host profiles before starting the updated game.

- **Removed:** Climb Ladders (`SubirEscaleras`, Workshop `3774776279`) from the B42.22 selection. Use the game's native ladder interaction; the mod author recommends removing the overlapping handlers. Open Jackets remains selected.
- **Configuration:** Keep Peek a View for wall cutaways and stair-floor visibility, with its vehicle tree fade disabled in favor of B42.22's native driving policy. Toolkit automatically applies a one-time client preset disabling vehicle tree fade and the optional B42 adjacency workaround, whose installed JAR references an obsolete native getter. Other preferences and later manual changes are preserved; the server INI does not apply client preferences.

- **Changed:** Standardized Experience setup now uses all seven features at upstream defaults. Existing profiles using the earlier Fitness/Strength-only setup should re-enable the other six features and restore default values using `MOD_INSTALL.md`; unrelated world/mod preferences are preserved.

- **Added:** Standardized Experience (`STEXPERIENCE_B42`, Workshop `3792836384`) with required MVXIVY utils (`MVXIVY_UTILS`, `3630174904`), bringing the selection to 65 Mod IDs / 60 Workshop items. Use the setup in `MOD_INSTALL.md`; the INI selects mods but does not apply SP options or Host sandbox settings.

- **Removed:** The unavailable ABBA Gold (`NMBJABBA`, Workshop `3784065691`), Queen (`NMBJQ`, `3777937059`) and Fleetwood Mac (`NMBJFM`, `3751236222`) packs from the active selection (63 Mod IDs / 58 Workshop items). Keep base New Music (`NewMusic`, `3739256725`), its devices and Zomboid OST, and Toolkit's existing conversion compatibility.

- **Deferred:** Custom Light Switch is no longer in the active selection (66 Mod IDs / 61 Workshop items). Its background world scan runs even without built switches; retain its catalog entry for possible future use.

- **Changed:** Distribute only Toolkit and Java Patches. NewMusic, CleanUI, that DAMN Library and other third-party dependencies stay on Workshop; preparation no longer requires or ships modified dependency copies.

- **Earlier experiment, replaced:** A prepared DAMN Library copy removed the obsolete Plastic Welding Gun battery recipe pair, including the duplicate removal recipe that created a full battery without draining the gun. Java Patches now excludes this reviewed pair during native script registration; distribution contains no modified DAMN Library copy.

- **Earlier experiment, replaced:** A prepared CleanUI copy corrected freshness beyond the first 50 items in visible collapsed stacks. Java Patches now supplies this correction at runtime; distribution contains no modified CleanUI copy.

- **Added:** Immersive Snow, JB's Bugs In Lights, the main '92 Jeep YJ Wrangler with required that DAMN Library, and Furniture Push & Pull (67 Mod IDs / 62 Workshop items). The library loads before the Jeep and vehicle repair/salvage remain last. Downloaded B42 metadata confirms the main Jeep requires only `damnlib`; optional JP18 adds Jurassic Park spawns and requires the main Jeep. JP18/Viewpoint modules stay disabled; existing sandbox settings are preserved. Full-pack SP/Host visuals, performance, vehicle behavior and filled-furniture/Quartermaster conservation remain unverified.

- **Added:** Three New Music packs with songs released before 1993: ABBA Gold (`NMBJABBA`, Workshop `3784065691`), Queen (`NMBJQ`, `3777937059`) and Fleetwood Mac (`NMBJFM`, `3751236222`), after `NewMusic` (62 Mod IDs / 57 Workshop items). Published album lists span 1975-1992 and the packs total approximately 633 MB. Existing sandbox settings are preserved; full-pack SP/Host playback remains unverified.

- **Added:** New Music (`NewMusic`, Workshop `3739256725`) to the B42.21 selection (59 Mod IDs / 54 Workshop items), for audible cassette/CD/vinyl playback. The base includes a Zomboid OST recording; additional song packs are selected separately. Full-pack SP/Host playback, performance and TV & Radio ReInvented coexistence remain unverified.

- **Added:** Spongie's Open Jackets (`SpnOpenClothBase` before `SpnOpenCloth`, Workshop `2812326159`) and Climb Ladders (`SubirEscaleras`, Workshop `3774776279`) to the B42.21 selection (58 Mod IDs / 53 Workshop items). Adds open/rolled clothing variants and world-ladder climbing. Optional Fluffy Hair and Build Ladders remain unselected; full-pack SP/Host behavior is unverified.

- **Added:** Vehicle Repair Overhaul and its B42 Vehicle Salvage Overhaul module from Workshop `2757712197`, loaded base-first after the other vehicle mods (55 Mod IDs / 51 Workshop items). Adds repair options and whole-vehicle salvage; full-pack SP/Host behavior and the upstream sandbox-setting controls remain unverified.

- **Added:** Vehicle Aim Roof Fix (`CarRoofFix`, Workshop `3781616141`) after the VVA pair in the B42.21 selection (54 Mod IDs / 51 Workshop items), to keep visible occupants seated during right-mouse look-around/aiming. Full-pack SP/Host behavior remains unverified.

- **Added:** Nick's Turn Off Fridges to the B42.21 selection (53 Mod IDs / 50 Workshop items), with appliance unplug/replug controls and optional per-appliance automation. Full-pack SP/Host behavior remains unverified; plug appliances back in before removing the mod.

- **Added:** Detailed Skill Tooltips, Foraging Tooltip Extended and Custom Light Switch to the B42.21 selection (52 Mod IDs / 49 Workshop items). Adds skill-level explanations, foraging-radius information and buildable room-light switches. Author version/MP claims are documented in the catalog; full-pack SP/Host behavior remains unverified.

- **Added:** Archery Nexus with Wilderness Progression: Archery Nexus to the B42.21 selection (49 Mod IDs / 46 Workshop items), with the base loaded before its companion. Includes crafting/progression, arrow recovery and draw endurance/strain; full-pack and Host behavior remain unverified. Existing sandbox settings are unchanged.
- **Added:** Vanilla Vehicles Animated and its ZombieBuddy-based Animated Vehicle Parts Fix to the B42.21 selection (47 Mod IDs / 44 Workshop items). Optional VVA submods and the outdated multiplayer synchronization addon remain disabled. SP visuals, lighting coexistence and Host animation synchronization are not yet verified.

## PZ Survivor Toolkit

### 0.2.256

- Shortened action queue hints in English and Russian. Hover a control to see what it does. Blocked drops explain the restriction beside the queue, including when you point at a step inside a group.
- Highlighted the current action and indented steps under their task. Expanded groups no longer repeat the current step. Hover a shortened name to read it in full.
- Item transfer hints now identify your inventory and carried bags without showing missing translation keys.

### 0.2.255

- Restore supported equipment moves in the action queue with ImmersiveSnow 0.7.0.
- In single-player, the queue now blocks moving equipment ahead of reading a borrowed book if another mod has replaced a transfer function needed to return it. The original reading and return stay in order.

### 0.2.254

- Restore queue controls and automatic item returns for actions started from the CleanUI 2.11.2 inventory menu, including reading, equipping, repairs and crafting.
- In single-player, you can again move a pending equip action for an ordinary item from your main inventory ahead of reading a skill book when both hands are free. Reading resumes from your saved page and a borrowed book still goes back to its source.
- Keep the Better Containers highlight color when hovering over a container button after switching CleanUI inventory layouts.

### 0.2.253

- In Host games, a full WashFix body wash now removes the washed-off makeup from the player's inventory on the client as well as the server. Partial washes keep it equipped.
- Restore a waiting sheet-rope craft selected from the inventory menu. If the selected sheet disappears before crafting starts, skip that craft and continue independent actions.
- Cancel an inventory craft only when it still owns the pending action. A copied completion callback can no longer stop another craft.
- Keep a waiting Neat Crafting batch in place when an input in the player's main inventory disappears or is replaced.
- Reduce temporary memory use when previewing cancellation, dragging an action or checking whether it can take priority.
- In single-player, continue the queue when an equip request finds the exact tool already in the requested hand.
- Ignore late completion results from a previous action when the game reuses its Lua table.

### 0.2.252

- Reuse recent drag hints when moving between queue rows. Dropping an action still checks the current queue.
- Keep existing sorting and Wishlist category keys when classifying more items. No additional mod is required.
- Bind vehicle repairs to the original installed part. Count usable thread after spools merge before skipping a waiting craft.
- Recheck soap and bag space during WashFix actions. Match clean bandages to their creation event and leave them in inventory if the return bag disappears or fills up.
- Recover eligible, untouched food and drink actions and directly queued sheet ropes. Leave started crafts and unknown callbacks alone.
- Preserve eligible independent work after a confirmed pickup refusal or a missing pending magazine without repeating paid rounds.
- Refresh queue support for Neat Crafting and Project Cook, including checks for changing recipe inputs and required cleanup.

### 0.2.251

- Stop updating the initially hidden pause menu after loading a world. Escape, controller input and Toolkit settings still reopen it.
- Keep a ground highlight cursor only for unfinished piles. Skip stack splitting for single items while preserving selection.
- Wait for Realistic Dashboard's wear textures to load before reading their dimensions. Build the headlight tooltip on hover.
- Avoid temporary lists for empty areas when checking outdoor cart spawns. Parking range and spawn rules are unchanged.

### 0.2.250

- Haircuts and beard trims now honor a pending manual selection of belt scissors. They no longer repeat the equip and drop the following command. If the selection is withdrawn, grooming still takes the scissors and restores the previous hand.

### 0.2.249

- Fishing tackle changes now keep a rod already selected from the Back slot in the primary hand without equipping it twice. The hotbar icon stays in place, and the original secondary item can return after the work finishes.

### 0.2.248

- Reduced the cost of moving and canceling pending actions in long queues. Each decision still checks every action and operation token, but skips redundant walks through already verified classes.

### 0.2.247

- Ordinary VRO repairs now respect an earlier command to take or equip the selected work gear, including a welding mask or the primary blowtorch. Both the mechanics menu and detached-part repairs still require the original material costs and the actual repair result before returning borrowed tools.

### 0.2.246

- Heater repair and vehicle salvage now respect an earlier Grab, Wear or Equip command for a welding mask or blowtorch. Tools you fetched stay in your inventory. Toolkit keeps the gear you chose equipped and returns gear borrowed for the job, even with the queue editor off.

### 0.2.245

- Move or cancel a waiting CleanUI repair even when it uses up the selected roll of tape or bottle of glue. Toolkit rechecks the material before pickup and waits for the repair and removal of the spent item before returning the repaired part.

### 0.2.244

- Single-can vehicle refuelling and siphoning now reuse a queued can or hose. Siphoning keeps the hand you selected, including when Host replaces the can during pickup, and still respects an explicit Unequip.

### 0.2.243

- Retired the New Music conversion and disassembly hooks. Toolkit no longer requests the missing NMRuntimeConfig module at startup.

### 0.2.242

- Cleaning, tree chopping and mowing now respect equipment selected while the cursor is opening. They skip a duplicate pickup and keep the item you chose in hand, while returning tools and cleaners borrowed for the job.

### 0.2.241

- Fertilizing, shearing and butchering now keep supplies and tools that you just equipped from a bag. These jobs no longer interrupt later actions with a second pickup.

### 0.2.240

- Tire inflation now uses a pump you have just equipped without fetching it again or interrupting later actions. Direct plumbing and ground work requests also respect pending tool choices, including two-handed grips.

### 0.2.239

- Fishing and vehicle part jobs no longer interrupt the queue by fetching a tool you just equipped from a bag. If you put it back before the job starts, the character still fetches it and returns it afterwards.

### 0.2.238

- Fishing and tool jobs now check the actual grip after a queued manual equip. They skip a duplicate equip that could interrupt later actions on Host, and still equip the requested tool if your hands changed. Cancelling the queue no longer hides a new equip request made immediately afterwards.

### 0.2.237

- After tool work or fishing, restoring a free hand no longer puts away a newly held pistol, two-handed weapon or heavy item. Compatible pairs still return normally.

### 0.2.236

- Automatic equipment returns after tool work, fishing or grooming skip a queued action if its target hand, activation setting or hotbar binding changed before it started.

### 0.2.235

- After fishing or using a tool, automatic restoration leaves an item in the hand you moved it to. A rod or scythe held in both hands for the job can still return to its original one-handed grip.

### 0.2.234

- When you change what you are holding after tool work, fishing or a trim with belt scissors, a queued hand restoration rechecks your choice before it starts.

### 0.2.233

- After you take off a welding mask, restoring your previous helmet now respects caps and other incompatible headwear you chose. Toolkit rechecks the slot just before putting clothing back on.

### 0.2.232

- Generator Add All and pump Fill All skip a can if its original bag has been replaced. Cancelling the batch while a can is being selected no longer starts another fuel action.

### 0.2.231

- Vehicle work, generator refuelling and petrol ignition now share a check that borrowed tools and cans return only to the exact shelf or crate they came from.

### 0.2.230

- Borrowed tools stay in your inventory if the original shelf moves or its container is replaced while the game looks up the return destination.

### 0.2.229

- Tool pickups now recheck both containers after inventory checks. Fishing, cleaning, vehicle refuelling and other tool actions share checks for repeated pickup requests while keeping their own item selection rules.

### 0.2.228

- Fishing now uses the same bag pickup and grip checks as other tools. Fishing and compost collection share the check that a newly created lure or filled sack is the exact item reported by the game and is in the main inventory.

### 0.2.227

- Shaving and haircuts now share the checks for taking tools from carried bags and respecting later hand choices. The game still selects the razor or scissors.

### 0.2.226

- Hair and beard dyeing now use the same inventory checks as other equipment returns to verify the selected dye. Headwear still returns only after the dye is spent and the new color is visible.

### 0.2.225

- Grave filling, ground cover removal, raking dung and animal slaughter now share the tool and hand checks used before restoring equipment. Each action keeps its existing grip requirements.

### 0.2.224

- Generator refuelling and fuel pumps now use the same inventory checks to identify the selected can before restoring gear. Fuel amounts and return rules are unchanged.

### 0.2.223

- Waiting weapon attachment changes and CleanUI repairs now skip stale items or detached bags before fetching supplies. Later independent actions stay in the queue.
- Weapon attachment changes recheck the selected items and command after the final attachment or removal check.

### 0.2.222

- Queue moves and cancellations now check all allowed resource states, including entries after a false value. Invalid edit declarations no longer cause an error or bypass dependency checks.
- The internal cancellation check no longer counts a replacement item return when the original return is still queued.

### 0.2.221

- If the next vehicle part now requires a different work area, the previous job no longer keeps a borrowed tool in hand for the outdated approach.

### 0.2.220

- If a fruit or vegetable is used up while the feeding menu is open, clicking that old option no longer adds an invalid action that can clear later commands.

### 0.2.219

- In single-player with the queue editor off, feeding a carried animal from a worn bag now finishes before the next meal starts. A full animal skips the second meal without playing the feeding sound or holding up the next command.

### 0.2.218

- When you select another tire while holding a borrowed pump, the pump stays in hand for the next inflation and returns to its original bag after the last use.

### 0.2.217

- In Host games, a small amount of milk left in a feeding bottle no longer makes a carried animal look thirsty after the server has given it enough to drink.

### 0.2.216

- The action queue now shows translated names for Build 42.23 actions including climbing ladders, chambering a round and plugging in devices. Quartermaster steps and inserting or ejecting media in a vehicle radio also use translated names.

### 0.2.215

- Feeding an animal held in both hands now uses the fruit or vegetable you chose from a worn bag. If that food disappears while the meal is queued or the animal is already full, the meal is skipped and the rest of the queue continues.
- In Host games, the carried animal’s owner now sees the paid portion of food or grain and the correct hunger and thirst when a feed bag or bottle runs out.

### 0.2.214

- WashFix’s top-level Wash All now uses the remaining soap for clothing and spare bags from worn bags, even when there isn’t enough for the entire batch. Later items use the longer wash once the soap runs out.

### 0.2.213

- With WashFix, finishing a wash no longer spends soap that left the character’s reach while washing clothing or a bag. The running timer stays the same.

### 0.2.212

- Keep Eat Smart goals alongside standard portions in the inventory menu when the queue editor is enabled. Selected food still has its own serving commands.
- In single-player, eat the requested percentage after opening supported cans with Eat Smart. The game used to queue a zero portion for nonstandard percentages.

### 0.2.211

- When washing a batch of clothes from equipped bags with WashFix, use the remaining soap and continue without it once it runs out or disappears. Each garment uses the wash time for the soap available when it starts.

### 0.2.210

- With the queue editor on in single-player, the next independent command continues after milking runs out of milk or fills the available containers. A real yield is required. Manual stops and startled cows still interrupt the queue.

### 0.2.209

- Stopped the queue's source cache from keeping Neat Crafting panels and finished tool returns in memory after a transfer.

### 0.2.208

- Restored the WashFix safeguard on Build 42.23. If washing fails, later washes use their own water requirements again.

### 0.2.207

- Restored the queue controls for keeping a placed tool or moving its active return after crafting with Neat Crafting on Build 42.23.

### 0.2.206

- Fixed Host keeping unrelated clothing actions locked after swapping clothes through CleanUI. Toolkit waits for both server confirmation and the matching change in worn items before allowing those queue edits.

### 0.2.205

- Fixed queue checks keeping completed actions and their items in memory after bulk unloads, attachment changes, repairs and automatic returns.
- Restored queue controls for removing worn clothes before wringing and automatic clothing restoration after work that requires a welding mask.

### 0.2.204

- Fixed repeated bulk unloads clearing the remaining queue when the same firearm stays in hand while unloading a magazine or when Host refreshes the selected weapon before the first equip.

### 0.2.203

- Fixed consecutive bulk unloads of the same firearm clearing later actions. The second request reuses the existing grip when the first leaves the gun empty and held.

### 0.2.202

- Fixed cancelled bulk unloads starting the next item when you began walking during the current unload. The current unload finishes and separately queued actions keep their order.

### 0.2.201

- Bulk unloading now checks the selected weapon or magazine and ammunition type before starting. On Host, a pickup can still replace the local copy of the same item.

### 0.2.200

- Fixed a queue edit that could leave a gun queued for pickup and equip after cancelling only its bulk unload. The queue also protects the order of conflicting hand changes, ammunition use and carried transfers.

### 0.2.199

- Separated loose ammunition checks from magazine validation. Bulk unloading now records which equip action belongs to each firearm, including repeated requests for the same weapon.

### 0.2.198

- Unified how the action queue checks one-handed and two-handed equipment in single-player and Host. Temporary tool actions now share the checks for restoring previously held items.

### 0.2.197

- Fixed the Toolkit sidebar shortcut opening an invisible Mods tab after closing the Esc menu.

### 0.2.196

- On Host, if the server refuses to return a firearm to its bag, a waiting Equip or Unload command can use that same firearm in the main inventory. The queue keeps independent actions without retrying the transfer.

### 0.2.195

- Fixed inventory commands clearing the queue when a borrowed firearm was already moving back to its bag. Equip now retrieves the selected gun after the transfer. Unloading a two-handed shotgun restores both previous hand items and returns the shotgun to its bag.

### 0.2.194

- Restored makeup previews and queue controls on Build 42.23.0. Trying a style leaves the character and the kit unchanged until Apply. Host now uses the game's own item and supply synchronization. Update Java Patches to 0.2.47 for the preview.

### 0.2.193

- Fixed borrowed firearms staying in hand after reloading from the inventory menu. Toolkit now tracks both hands for shotguns and waits for the native chambering action, the extra round it consumes and its own Host confirmation. A separate rack command queued during the reload keeps the gun in hand.

### 0.2.192

- Separated firearm handoffs from general tool returns. A regression test checks that inserting an unrelated action between queued magazine changes returns the borrowed firearm and restores both hands before that action starts.

### 0.2.191

- Separated Host confirmation and resource checks from the queue that returns borrowed tools. A new regression test covers graffiti replaced during cleaning. A late server reply cannot restart the canceled queue or return the tools automatically.

### 0.2.190

- Moved tool selection for queued cutting, cleaning and shoveling into a shared module. A new regression test checks that repeated clicks on a cleared ash pile leave the next sweep waiting for its turn and the broom returns to its original container.

### 0.2.189

- Separated menu compatibility checks for New Music, Vehicle Repair Overhaul, Vehicle Salvage Overhaul and CleanUI from the queue that returns borrowed gear. If another mod takes over screwdriver selection, New Music still handles disassembly without Toolkit moving the tool afterward.

### 0.2.188

- Moved hand and clothing preparation for borrowed tools into a separate module. The queue still checks whether the tool or clothing is equipped when its turn arrives, so earlier actions can change what the character needs to put on.

### 0.2.187

- Restored automatic generator pickup after grooming on Build 42.23.0 with Java Patches 0.2.46. Only the generator put down for the tool is eligible. Choosing a different primary item leaves the generator on the ground.

### 0.2.186

- Restored queue editing for pending equipment actions on Build 42.23.0. Eligible actions that fetch an item from a carried bag can again be moved or cancelled as a group. Started actions and commands already sent to the server remain protected.

### 0.2.185

- Fixed a queue reset when a reachable shelf moves before a generator fuel pickup. With the queue editor and automatic restoration enabled, a confirmed single-can pickup now leaves the can in inventory and skips the invalid refueling steps. Independent reading queued behind them continues if the books are already in the main inventory.

### 0.2.184

- Moved borrowed item pickup tracking out of the world action queue. Pickup and return now share the same check for the original container and its location. New generator tests cover moving a shelf before and after the player picks up a fuel can.

### 0.2.183

- Separated borrowed item returns from the checks for consecutive jobs using the same tool. A new regression test verifies that a wrench stays in hand while connecting several sinks and goes back into its original bag once.

### 0.2.182

- Separated clothing restoration from the world action queue. New tests cover choosing a different helmet after welding, choosing a cap during a haircut and returning a canteen to its original slot after firefighting.

### 0.2.181

- Separated hand restoration after borrowed tool use from the world action queue. A new regression test covers choosing a different item for the second hand after the first hand has been restored.

### 0.2.180

- Consolidated the checks for actions that borrow tools. Toolkit now verifies the source of the action's validation function before calling it. If another mod replaces that function during a queued pump or generator batch, Toolkit leaves the remaining cans untouched and keeps unrelated actions queued.

### 0.2.179

- Separated ash clearing and vegetation work from shared tool restoration. Queued tree, bush and vine cuts still check the original target before choosing a cutter. Mowing keeps the selected scythe and area.

### 0.2.178

- Moved dirt, sand and gravel collection into a separate module. Queued clicks keep the selected terrain and still let the game choose the fullest compatible sack with room for another scoop. Shoveling and ash clearing now share the final queue check after the approach.

### 0.2.177

- Blood and graffiti cleaning now use a separate module to check the selected tool, cleaning fluid and target. Queued cleaning still skips replaced graffiti and checks the fuel left in the selected can even when a full spare is available.

### 0.2.176

- Vehicle refueling and siphoning now use a separate module to track cans and the hose. The game still selects each next can, and Toolkit keeps the original hose in hand until the last siphon finishes.

### 0.2.175

- Pump Fill All and generator Add All now share a separate queue module. Each step still checks the original container and the previous fuel transfer before using the next selected can.

### 0.2.174

- Toolkit now records which borrowed items the game returns itself at fuel pumps and when lighting fires with petrol. Fill All still leaves a filled can in the main inventory if it no longer fits in its bag, then continues with the next can.

### 0.2.173

- CleanUI and Vehicle Repair Overhaul now tell the shared return code which materials or detached parts a later repair still needs. Items borrowed from fixed storage still return only when the original container is accessible and has room.

### 0.2.172

- CleanUI repairs now use Toolkit’s shared item checks when picking up the damaged item and confirming the repair. Waiting commands still require the original item and material in their selected containers.

### 0.2.171

- Reloading and attachment changes now share the same checks for the selected weapon, its parts and their carried containers. Ammo handling and attachment effects remain with the game.

### 0.2.170

- Finished or cancelled repairs, weapon attachment changes and compost collection no longer keep old queue actions and inventory items in memory.

### 0.2.169

- Finished and cancelled grooming queues no longer leave the character, scissors or razor referenced by the shared-tool tracker.

### 0.2.168

- Consecutive applications to nearby plants keep the same borrowed fertilizer package in hand while it has enough doses to survive the next use. The return waits for each crop update and the matching dose, including on Host.

### 0.2.167

- Connecting another sink with the same borrowed pipe wrench now keeps the wrench equipped until the queued connection finishes. A later manual choice still takes effect.

### 0.2.166

- Automatic tool restoration now checks that the primary hand holds the current item from the original inventory across construction, ground work, crop care, animal work and tire inflation. Fixed targets retain their own approach rules.

### 0.2.165

- Consecutive stock vehicle part jobs can keep the same borrowed tool in hand when the next job only queues a walk and the work itself. Removing that job before the walk lets the tool return normally. A full queue reset during the walk leaves it in hand.

### 0.2.164

- Vehicle Repair Overhaul and Vehicle Salvage Overhaul now use Toolkit’s shared item checks for automatic returns. Each mod still determines which materials and torch charges the job consumes.

### 0.2.163

- When installing or removing a vehicle part, Toolkit now checks the tool in each hand against the original selection. A stale Host item reference can no longer make a different tool qualify for automatic restoration.

### 0.2.162

- Consecutive grooming actions now recheck the borrowed tool before delaying its return. Switching hands or moving the scissors during an inventory check no longer lets the next action postpone the return.

### 0.2.161

- Queued CleanUI repairs recheck the selected item and remaining supplies after looking up the recipe. If the action queue resets during setup, the old repair can no longer add transfers or repair actions to the new queue.

### 0.2.160

- The queue editor now blocks moving or cancelling a pending equipment pickup if the item is missing from its operation record or a dependent action no longer matches the queue.

### 0.2.159

- Reading, wringing clothes, drying off, emptying containers and crafting pinned recipes now share the same pickup checks. If a handler changes while Toolkit checks a container, the game handles the transfer and Toolkit skips automatic return for that pickup.

### 0.2.158

- Mini Health Plus now keeps a supply in your inventory if a later action selects it or its remaining quantity changes during the return check. Other supplies still go back to their own bags.

### 0.2.157

- After you silence an alarm through Smart Radial Menu, the queue rechecks your next action before putting the clock back. It keeps the clock in your inventory if you select it during the return check or close the shelf it came from.

### 0.2.156

- Fishing, grooming, first aid, radial alarms and world actions now share the same pickup checks. If the source or destination changes during validation, the queue skips automatic return for that pickup.

### 0.2.155

- Fishing and world actions now share the check for items needed later in the queue. If another action selects fishing gear while the game looks up its bag, that gear stays in your inventory. Other items can still go back.

### 0.2.154

- Fishing now rechecks your choice before restoring each hand. Choosing another item while the first hand is being restored no longer puts the old item back in the second hand. Fishing and world actions also skip automatic re-equipping when they cannot verify your choice.

### 0.2.153

- Recheck queued world actions before sending borrowed items back to their bags. If a later action selects the same item while the game checks its bag, that item stays available without blocking other returns.

### 0.2.152

- Queued grooming actions that share scissors now recheck their positions after looking up the tool. A queue change during that lookup can no longer drop an intervening action or duplicate a haircut when moving the return.

### 0.2.151

- Construction, ground work, farming and tire inflation now share checks that the tool equipped is the one selected for the job. Each action retains its own grip requirements and completion checks.

### 0.2.150

- Fishing, world actions, trough filling, firefighting and vehicle part work now share inventory checks for restoring gear. Single-player still requires the original item. Host can restore a matching replica only while it is in the main inventory.

### 0.2.149

- Lamp conversion, corpse burning and wreck removal now share checks for the selected items, their original containers and their equipment slots. Each action still confirms its own outcome before returning gear.

### 0.2.148

- Grouped item returns now use the same check for an active queue command before starting transfers. If the queue command stops adding actions during inspection, it can no longer start the transfers or consume the pending returns.

### 0.2.147

- Keep required cleanup with the operation that earned it. If a callback changes the active command or moves a child to another operation during inspection, that child can no longer inherit the return.

### 0.2.146

- Restore borrowed tools and prior grips on B42.23 after farming, construction, plumbing, animal care and vehicle work.
- Restore automatic returns for lamp conversion, firefighting and corpse cleanup.
- Prevent a second unequip after returning a fuel can at the pump. Keep the native release when automatic restoration is off.

### 0.2.145

- Share menu compatibility checks across world tool returns so a game update cannot leave chopping and cleanup using different menu versions.

### 0.2.144

- Restore queue support for dyeing, fishing, equipment upgrades, reloads and generators with the B42.23 inventory menus and CleanUI.
- Restore borrowed tools and prior grips after chopping, clearing vegetation, cleaning, repairing and dismantling.
- Return the hose and fuel cans after siphoning through either vehicle menu. Prevent a second unequip from clearing a restored hand.

### 0.2.143

- Restore feeding an animal held through a Host save and reload. The owner checks the same animal in both hands against the server on entry. Requires Toolkit Java Patches 0.2.39 on the client.

### 0.2.142

- Restore queue tracking for hand feeding, watering, shearing and collecting manure on B42.23. Keep the held animal and the selected food protected while feeding.

### 0.2.141

- Restore treatment and bandaging actions from the health panel, Mini Health Plus and the inventory menu on B42.23. Wait for the server to confirm supply use before returning items and continuing the queue.
- Recognize the updated Better Containers inventory filter when looking up treatment supplies and campfire fuel.

### 0.2.140

- Restore automatic returns for items taken from bags with Better Containers on B42.23, including razors after grooming.
- Recognize the B42.23 and CleanUI inventory menus when returning books, clothes and towels. Keep later manual equipment choices in effect during automatic returns.

### 0.2.139

- Restore queue checks for fitness equipment, shaving and haircut steps, and wringing clothes from a carried container on B42.23.
- Let the game load the warehouse manifest service with its server scripts to avoid a missing-module warning at startup.

### 0.2.138

- Preserve the selected can and the remaining batch when siphoning fuel on B42.23. Keep an already equipped can in hand for single-can operations.
- Load vehicle repair actions from their new location and restore queued inventory repairs for the B42.23 CleanUI menu.

### 0.2.137

- The queue now explains why feeding a carried animal is protected from edits. It checks the animal held in both hands and the selected food in the main inventory.

### 0.2.136

- The queue now explains why feeding and shearing can be protected from edits. The game can hold the animal in place as soon as the approach is queued.

### 0.2.135

- Keep leftover food and shears in the main inventory when another queued animal care action needs the same item. Returning it to a bag too early could cancel the next action.

### 0.2.134

- Farming and animal care now share the checks for picking up and equipping tools. Farming still tracks the exact item selected by the game and checks the remaining supply before returning it.

### 0.2.133

- Animal care, hutch cleaning, luring and butchering now share the checks that identify the selected item and its queued pickup and equip steps. Each action keeps its existing rules for earning a return.

### 0.2.132

- Block moving or cancelling a queued equipment request when its pickup records conflict. This prevents a cancelled request from leaving the item reserved and blocking a retry.

### 0.2.131

- Restore automatic equipment returns with the current Vehicle Salvage Overhaul. The torch and mask stay with the player if the server refuses to remove the vehicle.

### 0.2.130

- Restore reordering of pending grooming actions with the current Better Containers text resolver. Unknown translation wrappers still block edits.

### 0.2.129

- Share dependency checks across queue cancellations, group analysis and recovery after failed actions. Moves keep their existing priority for reporting conflicts.

### 0.2.128

- Cancelling a meal batch puts the original mask back on if it is still available and the player has not selected a replacement.

- Report the first source mismatch or queue observer failure for the affected integration in the game log.

- Clear interrupted vehicle door animations on disconnect so a new session can start fresh.

- Restore automatic equipment and borrowed tool returns after shaving and haircuts when automatic restoration is enabled.

### 0.2.127

- Move a waiting single weapon-part installation ahead of independent reading or cancel it before it starts. On completion, the selected part fits its slot and the borrowed screwdriver returns to its bag.
- Move or cancel a waiting CleanUI carried inventory repair that uses one material with uses left over. A completed repair returns the item and remaining material to their original bags.

### 0.2.126

- Move a waiting single weapon-part removal ahead of independent reading or cancel it before it starts. When removal completes, the detached part stays in the inventory and the borrowed screwdriver returns to its original bag.

### 0.2.125

- Restore reordering and cancellation for supported waiting equipment and wringing actions, including items in a carried bag. Preserve explicitly equipped items after wringing.

### 0.2.124

- Stop supported meals and water emptying from the action queue after pickup. Keep the remaining item and let independent queued work continue after the native stop.

### 0.2.123

- Move supported waiting Neat Crafting jobs past independent actions, including borrowed book reading. A moved Create All batch keeps its new queue position for the whole series.
- Preserve Smart Store and ground output when moving or stopping supported crafts. Finished crafts stay finished, and output stays with the character if the chosen destination becomes unavailable.
- Allow supported PutBack steps to be moved or canceled for placed items, nested bags and parked vehicle cargo. Host keeps submitted transfers protected until their result is known.

### 0.2.122

- Move a waiting Neat Crafting recipe that uses liquid from one selected container ahead of or behind independent waiting skill-book reading. The craft uses the original container and the recipe's dose.

### 0.2.121

- Cancel supported Neat Crafting batches before crafting begins or after the current craft or pickup finishes. Keep completed crafts and transfers, including when a pickup comes from nearby storage.
- Allow supported waiting Neat crafts to move ahead of reading across stationary TV controls. Allow cancellation of supported waiting crafts with routed output, fluid inputs or placed tools.
- Reorder or cancel supported tool returns to their original placement. In single-player, an active return can wait until independent reading finishes. In Host, cancellation uses the confirmed server outcome.

### 0.2.120

- Let Smart Deposit use another equally suitable container when the item is already in one of the matches.
- Reuse translated category matches during each inventory search pass.

### 0.2.119

- Check the selected VHS when inserting it without rebuilding the tape list.
- Count available alternatives in one pass when opening the crafting-chain ingredient menu.
- Resolve the occupied door once per dashboard update and again when the button is clicked.

### 0.2.118

- Separate the seated door-close command from vehicle entry and exit animation handling.

### 0.2.117

- Context menus now build their layout separately from applying it to the game's menu.
- Vanilla and Neat Crafting windows now share the close handling for manual ingredient selection and crafting-chain previews.

### 0.2.116

- Preview item and item-type tag assignments using the same rules as saved tags, including aliases and legacy tags.

### 0.2.115

- Separate vehicle beam integrations from local spill lighting and share lamp placement geometry.
- Use one transition handler for rotary, push, and rocker headlight controls while preserving native power acknowledgements.

### 0.2.114

- Enable custom multiplayer cart controls after the server confirms movement support. Use standard controls when the required patches are unavailable.

### 0.2.113

- Show Nutritionist food stats according to the trait of the player who owns each inventory pane in local co-op.

### 0.2.112

- Share inventory refresh and selection handling across categories, filters, retained items, Better Containers pins and Smart Deposit feedback.
- Apply retained and pinned row priority together while preserving the selected item and Shift-selection anchor in both CleanUI modes.

### 0.2.111

- Use one inventory refresh path for preparing drag selection, sorting stacks and restoring the Shift-selection anchor in the native and CleanUI panes.

### 0.2.110

- Select TV & Radio ReInvented panels, backgrounds and VHS/CD controls by device type, even when two devices share a display name. Other item names remain translated while the radio window draws.

### 0.2.109

- Keep Survivor Wishlist lists and highlights current when replies arrive late. Restore editing after a successful resync without resending the edit that timed out.

### 0.2.108

- Keep the requested recipe, ingredient choices and crafting surface when a Quartermaster storage craft is waiting for ingredients, even if the player changes recipes in the crafting window.
- Store new exact Quartermaster designations by item type so items with the same name can be routed separately and assignments survive language changes. Existing name-based rules and older presets remain usable.

### 0.2.107

- Adapt the Project Cook ingredient and return integration to 1.4.15, including exact item selection in expanded ingredient slots.
- Restore the reviewed CleanUI inventory selection hooks for tool and clothing restoration on 2.10.9.
- Bind CleanUI Wear validation to the originating action and require the live root item for Wear effect checks.

### 0.2.106

- Add Action Queue controls for reviewed Neat Crafting steps, including input pickup, pending jobs and stopping an ordinary batch after its current craft.
- Let supported Neat crafts move ahead of skill-book reading while preserving progress and the original book return.
- Show waiting PutBack steps so players can reorder them or keep a tool. In single-player, let an active carried-tool return wait until independent reading and adjacent TV volume changes finish.

### 0.2.105

- Create the usage-tag variation table only for script previews.

### 0.2.104

- Remove inactive P4 compatibility hooks and cancellation fallback.

### 0.2.103

- Retire the P4 restoration adapter. Toolkit keeps the saved restoration preferences and returns borrowed items after normal completion. Interrupted actions retain the equipment they already took and the effects they already applied.

### 0.2.102

- **Fixed:** Inserting and ejecting a CD on the Realistic Dash premium radio uses the game’s authoritative timed action in Host.

### 0.2.101

- Hide reviewed debug-only items in the container item picker and keep saved item selections editable.

### 0.2.100

- **Fixed:** Sauced Carts can repair a cart with the exact material selected from a backpack. It consumes the material directly from that bag in single-player and in Host.

### 0.2.99

- Return the repaired glove box to its original nearby crate after Vehicle Repair Overhaul completes the repair and consumes the tape. Leave it in the inventory if the crate is unavailable.

### 0.2.98

- After a paid CleanUI repair of an ordinary item picked up from the floor, return the same item to its original tile and pose. If placement is unavailable or the player explicitly moves it, keep that inventory choice.

### 0.2.97

- After CleanUI repairs an item taken from a nearby crate or shelf without P4, return it to that same container if it remains accessible and has room. If the origin is unavailable, the repaired item stays in the player's inventory.

### 0.2.96

- After a completed CleanUI inventory repair without P4, return the borrowed item and any remaining borrowed repair supply. A forced stop leaves the actual items where they are, and a later explicit transfer takes precedence.

### 0.2.95

- With the queue editor disabled, campfire kindling retries now run before borrowed tools return and later actions start. A forced stop leaves the actual items where they are.

### 0.2.94

- In single-player with the queue editor disabled, successful charcoal grill or fireplace kindling now completes normally and returns the borrowed notched plank and stick to their original containers.

### 0.2.93

- In a P4-free game, a completed native haircut or dye action puts back the headwear it removed. An interrupted action leaves it in the inventory, and a later clothing choice takes precedence.
- Restore the native razor and scissors menu binding after the queue operation update.
- After native wreck dismantling without P4, restore the borrowed torch, welding mask and displaced equipment once the selected wreck is removed and the torch is debited.

### 0.2.92

- Return borrowed fuel and a surviving starter after the stock corpse-burning action lights its target. Restore the previous grip after the verified payment. A stopped action keeps the actual equipment.

### 0.2.91

- Restore the previous grip and return a borrowed screwdriver after successfully converting a lamp to battery power. A stopped conversion leaves the tools in their actual places.

### 0.2.90

- Preserve the native unequip step when a later manual transfer still needs the temporarily held tool. The queued transfer moves the tool to the selected container after the paid action.

### 0.2.89

- After temporarily using a worn stowed knapsack sprayer to put out a ground fire, restore the previous grip and rewear the sprayer. A sprayer already in use stays in hand and on the back.

### 0.2.88

- After extinguishing a ground fire, restore the previous grip and rewear the same canteen or hydration pack. The pack keeps its contents. An early stop leaves the water source in hand.

### 0.2.87

- Restore the previous grip after extinguishing ground fires with carried water or a sand, dirt or gravel sack. A depleted sack becomes the native empty sack before the grip returns.

### 0.2.86

- Restore the previous grip after the stock extinguisher puts out a ground fire and spends its charge, including the last charge. Early stops and fire already put out leave the extinguisher in hand.

### 0.2.85

- Process pump Fill All and generator Add All one can at a time. Restore the grip and return each borrowed can before taking the next. A filled can that no longer fits stays in the player's main inventory, and the remaining actions continue.
- Let a paid single-player pump action finish when its last native transfer drains the station.

### 0.2.84

- Restore the previous grip after filling one petrol can at a fuel pump or refueling a generator. A borrowed can returns to its bag after completion. Early stops keep the can in hand and retain the fuel already moved.

### 0.2.83

- Return the borrowed petrol can after a completed campfire, charcoal barbecue or fireplace ignition spends fuel. The native starter return still runs. Early cancellation leaves the borrowed items in the main inventory.

### 0.2.82

- Complete single-player kindling actions when they light a charcoal barbecue or fireplace, allowing the queue to return the borrowed tools before the next action.

### 0.2.81

- Restore the previous grip after completing the world-menu slaughter action with a temporarily equipped tool. Early cancellation leaves the tool in hand.

### 0.2.80

- Restore the previous grip after an animal approaches and consumes the selected bait. Stopping early leaves the bait in hand.

### 0.2.79

- Restore the previous grip after pouring from a carried vessel into a feeding trough. Return a borrowed mop after the character finishes cleaning a hutch. Interrupting either action preserves the work and supplies already used.

### 0.2.78

- At the butcher hook, Toolkit can return the borrowed knife after starting a drain or finishing blood collection. Interrupting collection keeps the knife in hand and preserves the blood already collected.
- Returning the knife after removing meat also works with the selected Wilderness Progression archery mod, which recovers arrows from butchered animals.

### 0.2.77

- Stopping an unfinished workout with the queue editor off leaves the dumbbell in hand and the dropped bag on the ground. Finishing the selected workout duration still restores eligible gear.

- When Toolkit manages tool returns, interrupting unfinished work leaves items in their current containers and hands. Partial consumption, tool wear and produced items keep their native results. Old ForceReequip preferences no longer trigger a return.
- Stopping an unfinished action after picking up an item no longer shows a failed return just because the item stayed in your inventory. Switching the queue editor off and on keeps a single notice for a return that actually failed.
- Animal care and butchering can return the exact surviving tool after a confirmed normal result.

### 0.2.76

- Tools borrowed for ground clearing, filling a grave, plumbing, demolition and removing barricades can return to their original bag after the work completes. The previous grip is restored when the player has not selected another item.

### 0.2.75

- Vehicle mechanics returns a borrowed tool after an explicit ground removal or a completed Host installation attempt that leaves the part undamaged. A tool borrowed from an adjacent crate or shelf can return to that same storage while it remains accessible.

### 0.2.74

- A flashlight held only in the secondary hand keeps its previous power setting after exercise when the queue editor is off.

### 0.2.73

- Stopping tire inflation partway now restores the previous grip when forced re-equipping is enabled. The pump stays in the character's inventory and the tire keeps the pressure already added.

### 0.2.72

- Installing or removing a vehicle part through the Mechanics window now returns borrowed tools to their bag and restores the previous grip. The game still decides where the removed part goes when pockets are full.

### 0.2.71

- After inflating a tire from the Mechanics window, the character returns the borrowed pump to its bag and restores the previous grip. A queued command to keep the pump in hand takes precedence.

### 0.2.70

- Bulk attachment removal shares the screwdriver and returns borrowed gear after the last selected part. Interrupting attachment work keeps the actual part and inventory changes. ForceReequip restores the hands changed by completed preparation.

### 0.2.69

- Consecutive inventory commands on the same firearm keep it in hand until the last command finishes. An intervening equipment choice keeps its place.

### 0.2.68

- ForceReequip can restore the previous hand items after interrupting a firearm action or its queued chambering step. Items already taken from a bag stay in pockets, and any ammunition changes made by the game are kept.

### 0.2.67

- Keep a borrowed firearm in hand across consecutive eject and insert commands, including SmartRadial reload. Restore the original grip and bag after the last native action. An explicit equipment change between commands keeps its place and the remaining queue continues.

### 0.2.66

- Return firearms temporarily taken from a carried bag for inventory-menu magazine and ammunition actions. Finish native chambering before restoring the grip and returning the gun.

### 0.2.65

- After fitting or removing a weapon attachment, restore the previous grip and return the borrowed firearm and screwdriver to their bags. The fitted attachment stays on the firearm and the removed attachment stays in pockets.
- Recognize the CleanUI inventory pane update with Has Been Read marks so the existing automatic-return hand checks continue to work.

### 0.2.64

- Borrowed digging tools and remaining compost return to their original bags. In Host the composter publishes the remaining compost charges after applying the native dose.
- Crop care restores the previous grip after the last charge while the empty container created by the game stays in the main inventory. ForceReequip can restore the grip after interrupted watering. Applied water and later manual equipment choices are preserved.

### 0.2.63

- Returning from crop care restores the previous grip and puts remaining borrowed fertilizer, compost, spray or tools back in their original bags. Native actions apply the crop changes and spend the selected item.

### 0.2.62

- When a fishing tackle action stops after preparation, ForceReequip restores the previous hand items. Fetched gear stays in the main inventory and the interrupted action leaves the tackle untouched.

### 0.2.61

- After bait or tackle changes, automatic restoration returns the borrowed rod and remaining supplies to their original bags and restores the previous hand items. Detached artificial lures go into the main inventory.

### 0.2.60

- When a borrowed towel uses its last charge during drying, the queue returns the wet towel to its original bag and continues with the next action.
- Mini Health Plus treatment continues after Host inventory transfers replace a borrowed medical item with its synchronized copy. Exact remaining supplies return to their original bags.
- In Host, Vehicle Repair Overhaul now returns the borrowed blowtorch and welding mask after a part repair even when equipping the torch replaces its inventory object with a synchronized copy.

### 0.2.59

- Toolkit returns borrowed tools after Vehicle Repair Overhaul repairs and whole-vehicle salvage. For ordinary part repairs, heater repairs and salvage, it waits for the repair or removal and the corresponding fuel or material use. Manual equipment choices take precedence.

### 0.2.58

- After a Vehicle Repair Overhaul lightbar repair, automatic restoration puts the borrowed screwdriver back in its original carried bag. A screwdriver already held or chosen for a later equip keeps its native grip.

### 0.2.57

- Automatic restoration returns the wrench or ratchet borrowed from a carried bag for a Vehicle Repair Overhaul engine rebuild. A later equip request keeps the tool available in the main inventory.

### 0.2.56

- With Toolkit automatic restoration, silencing a ringing clock through Smart Radial Menu returns it to its carried bag or open source container after the timed action completes. Setting the alarm time or toggling it leaves the clock in the main inventory.

### 0.2.55

- After extracting glass or a bullet through Mini Health Plus, automatic restoration returns the selected tool to the carried bag it came from.

### 0.2.54

- After stitching with Mini Health Plus, automatic restoration returns the borrowed sewing needle and any remaining thread to their respective carried bags. The game still consumes a single-use suture needle.

### 0.2.53

- After disinfection through Mini Health Plus, automatic restoration returns the remaining disinfectant or alcohol wipes to the carried bag they came from. On Host the return waits for the server result and the updated quantity.

### 0.2.52

- With Toolkit automatic restoration enabled, dismantling a New Music device returns the screwdriver borrowed from a carried bag. Choosing to equip the screwdriver afterwards keeps it in hand.

### 0.2.51

- Drying with a bath towel or dish cloth borrowed from a carried bag returns it after use or cancellation. The remaining uses are preserved. When the game turns it into a wet towel, Toolkit Java Patches identifies the replacement for return to the same bag.

### 0.2.50

- Filling sacks with dirt, sand or gravel restores the previous grip and returns borrowed equipment. Toolkit Java Patches can identify the filled sack created from an empty one and return it to the original bag.

### 0.2.49

- Clearing ashes returns borrowed tools and restores the previous grip. If the selected pile disappears before arrival, the queue skips it and continues with the next task.

### 0.2.48

- Cleaning stains or graffiti returns borrowed cleaning tools and fluid containers to their original bags and restores the previous grip. An empty bottle or can also goes back in its bag.

### 0.2.47

- Chopping trees from the world menu returns a borrowed axe and restores the previous grip. Queued chops use the selected tree and skip it if it has been removed or replaced.

### 0.2.46

- Mowing from the gardening menu returns a borrowed scythe to its bag and restores the previous hand items. With a hand scythe, an item held separately in the other hand stays there.

### 0.2.45

- Cutting wall vines now returns a borrowed cutter and restores the previous grip. Queued bush and vine cuts can share the same cutter.

### 0.2.44

- Without P4 Tidy Up Meister, Toolkit carries over restoration settings and lets each character enable or disable automatic item returns from the world context menu.
- Turning off automatic returns during furniture dismantling in Host now preserves the next queued action when the server removes the object.

### 0.2.43

- Vehicle Add All and Fill All return borrowed petrol cans to their carried bags and restore the original grip after the batch.

### 0.2.42

- Siphoning petrol into a single can restores the previous grip and returns the can and any hose borrowed by the radial menu to their carried containers.

### 0.2.41

- Refuelling a vehicle with a single borrowed petrol can returns it to the original carried bag and restores the previous grip after the fuel transfer.

### 0.2.40

- Automatic restoration returns a borrowed cutting tool after removing a bush and restores the previous grip. Queued cuts select their tool after earlier returns settle.

### 0.2.39

- Without P4, repairing furniture now returns borrowed tools and welding gear and restores the previous equipment after a completed attempt. The game still determines repair costs and the chance of success.

### 0.2.38

- Without P4, dismantling furniture can return tools to the bag they came from, restore the previous grip and put displaced headwear back on after using a welding mask. Later equipment choices take priority. If the bag fills up, blocked returns keep the tools with the character and allow the next independent action to run. The new cancellation option restores hands only.

### 0.2.37

- A queued dismantle request rechecks the original world object before walking or equipping tools. It skips an object that can no longer be dismantled or that the menu would resolve to a different target.

### 0.2.36

- Return the actual contents of water ration cans, unlabeled cans and dented cans after opening. Knife recipes keep their native effects on the tool and character. Returned unlabeled and dented cans retain their inventory icons in Host.

### 0.2.35

- Recipe outputs can return to the spot on the floor where the character picked up the input. If the spot is out of reach, the outputs stay in inventory.

### 0.2.34

- Recipe outputs can return to the original nearby crate or shelf. If that storage becomes inaccessible, the remaining items stay with the character. When unpacking several items, cancelling one waiting return keeps that item with the character while its siblings finish.

### 0.2.33

- In single-player, choosing half or a quarter when opening canned food now consumes the selected portion.
- Without P4, opening and dismantling have independent settings for returning crafted items to the carried bag that supplied their materials. Both are off by default. Mixed sources leave the results with the character.

### 0.2.32

- Without P4, return an emptied vessel to its carried bag. When collecting compost with a borrowed empty sack, return the filled sack produced by that action to the same bag.
- In single-player with P4 absent and the queue editor disabled, finishing food from a bag now preserves the next queued action. A surviving portion still returns to its bag.

### 0.2.31

- When another grooming action is queued with the tool already borrowed and held for the first, keep it in hand for the second action, even if the first is cancelled. Then restore the previous grip and return the tool to its source when available.

### 0.2.30

- When reading an ordinary book from the floor without P4, return it to its original spot and facing. If the spot is out of reach, keep the book in inventory and continue the queue.

### 0.2.29

- After a workout, Fitness keeps the backpack the player most recently chose. If the player switches off their flashlight while fetching exercise equipment, returning it to their hand preserves that choice.

### 0.2.28

- With Vanilla Vehicles Animated, Toolkit aligns headlight and reverse beams with the lamp faces on supported models, including the raised headlights on the SportsCar.

- Without P4, cancelling only a book's return to a nearby shelf keeps it in inventory and lets the character finish reading.
- Without P4, garments borrowed from a worn bag for wringing return after use even with the queue editor disabled. Two different garments queued in succession can each return. Explicitly equipping a wrung garment keeps it in hand and clears its pending return notice once the equip completes.

### 0.2.27

- Without P4, running during tool collection for a pinned recipe returns tools already picked up to their original bags. In Host, a tool whose transfer was interrupted can also return once the server confirms the pickup and the tool arrives in inventory.

### 0.2.26

- Without P4, walking away from a pinned craft also returns borrowed tools when the queue editor is enabled. Choosing Keep on a tool leaves it in inventory while the remaining tools return to their own bags.

### 0.2.25

- With the queue editor off and P4 absent, walking away from a pinned craft returns borrowed tools to their carried bags once you stop moving. A full bag leaves its tool in inventory while other tools can return.

### 0.2.24

- In games without P4 Tidy Up Meister, grooming now automatically returns a borrowed razor or ordinary scissors to the bag they came from and restores the previous hand item. This also works with the queue editor disabled.

### 0.2.23

- Without P4 Tidy Up Meister, grooming with scissors from a belt slot restores the previous hand item after completion or cancellation. A later belt-slot choice takes precedence.

### 0.2.22

- In a P4-free game, cancelling a pinned craft can return its borrowed kept tools to their individual bags in pickup order. Each tool keeps its own return status if its original bag is unavailable.

### 0.2.21

- In games without P4 Tidy Up Meister, grooming with a borrowed razor or scissors can return a carried generator to both hands after use. A newer equipment choice or another player taking the generator takes precedence. Native pickup preserves condition and fuel and gives the generator a new item ID.

### 0.2.20

- **Action queue:** Added support for identifying the exact generator set down during an equipment change, even when another generator occupies the same tile. Automatic generator pickup is still pending.

### 0.2.19

- After grooming, opt-in restoration can pick up a stone anvil dropped when equipping the tool and return it to both hands. Choosing another item or losing access to the anvil suppresses recovery.

### 0.2.18

- After grooming, opt-in restoration can equip a carried item that requires both hands, such as a wood axe or small stone wheel. Choosing new equipment during grooming still takes precedence.

### 0.2.17

- Opt-in grooming restoration now returns an axe or another optional two-handed weapon to its original one-handed grip. An item held in the other hand stays there.

### 0.2.16

- Opt-in grooming restoration returns an axe held in both hands to the same grip after shaving or cutting hair, then returns the borrowed tool to its bag. Choosing another item for either hand takes precedence.

### 0.2.15

- In Craft Chains, you can cancel the pending return of an individual kept tool fetched from a carried bag. Other tools still return to their original bags after crafting. This integration applies with the queue enabled and P4 Tidy Up Meister absent.

### 0.2.14

- The action queue shows when automatic hand restoration is waiting for Host confirmation and when its outcome can no longer be confirmed. Keeping a borrowed item in inventory leaves that status visible until the hand action settles.

### 0.2.13

- When the primary hand starts empty, opt-in grooming restoration puts away the borrowed tool, leaves the secondary hand as it was, and returns the tool to its bag after the unequip is confirmed.

### 0.2.12

- Toolkit's opt-in grooming restoration now returns borrowed scissors after beard trimming and supports ordinary haircuts with a borrowed razor or scissors. The native haircut still applies its appearance changes before Toolkit restores the previous hand item and returns the tool.

### 0.2.11

- With Toolkit razor restoration enabled and P4 absent, shaving can restore the previous hand item and return the borrowed razor to its bag while the queue editor is turned off.

### 0.2.10

- **Fix:** In the opt-in tool restoration, a full bag after restoring the previous hand item could clear unrelated queued actions. The blocked tool now stays in inventory with an explicit Keep option.

### 0.2.9

- **Internal:** Added an opt-in native beard-trimming integration for testing automatic razor returns and later primary-hand equipment choices.

### 0.2.8

- **Fix:** When Host confirms that an interrupted restoration failed, the queue updates the existing item-return notice with the confirmed outcome.

### 0.2.7

- **Internal:** A retained cleanup command can take responsibility for returning a borrowed item when its group is canceled. This prevents an early duplicate transfer and records an unresolved return when the command finishes without scheduling its cleanup.

### 0.2.6

- **Internal:** Source-qualified cleanup can preserve independent queued work after a confirmed native failure or stop, retaining the exact unpaid loan and skipping its unissued return continuation. Unknown Host authority and full debt notices hold the ended head without replay; Keep waives location debt without earning hand restoration. Existing unqualified failures retain native handling. No additional automatic tool-restoration producer is enabled.

### 0.2.5

- **Compatibility:** Qualify the current Immersive Snow hand callback for ordinary SP equipment edits. Verify its captured ownership helper and live empty swap state, and keep nested or unsupported attachment ownership paths protected. Native snow restoration and Host scheduling retain their normal execution.

### 0.2.4

- **Internal:** Borrowed returns can require confirmed success of exact owned cleanup effects before constructing a native transfer. Cancellation honors the same dependency; unresolved attempts retain exact loan notices and cannot retry after late outcomes. Explicit Keep waives location debt without claiming a hand-restoration effect. Metadata reentry cannot enroll or issue the same return twice. No additional tool producer is enabled; native failure isolation and editor-disabled restoration remain qualification gates.

### 0.2.3

- **Internal:** Added shared one-use hand-restoration plans and receipt-backed observation of already-owned cleanup effects. Tool restoration remains gated until native admission, successful dependency, unresolved-debt and editor-disabled restoration checks are qualified; P4 stays selected and existing restoration behavior is preserved.

### 0.2.2

- **Fixed:** Client-setting migrations preserve a verified recovery copy before saving ModOptions. Interrupted or incomplete writes restore the original preferences before upstream options load; pending recovery prevents completion markers and another migration from replacing the original. Later manual changes survive a completed migration.
- **Development:** Restored-world startup checks can require the saved character and compare nested inventory and equipment identities, rejecting character-creation fallback during migration verification.

### 0.2.1

- **Fixed:** Source-proven active wringing of a garment borrowed through the own restoration producer can be cancelled after pickup. Native stop preserves its unpaid wetness; the earned return drains before independent work, including after disabling the editor. Cancellation retains its admitted stop choice when operation tokens are invalidated.
- **Fixed:** Switching the queue editor off or repeatedly back on preserves completion and authoritative acknowledgements for previously issued native work. Retired producers and optional returns remain revoked; this does not restore editing rights or replay completed effects. General P4 replacement remains incomplete.
- **Fixed:** An authoritative required return retires the corresponding revoked optional-return notice after editor disable. Failed, unconfirmed and unrelated return debts remain visible; moving an item manually does not settle its earlier operation.
- **Checks:** Matching macOS Build 42.22.2 SP/menu-Host native/Toolkit banks passed ordinary own wringing return, active cancellation, accepted cleanup after editor disable and repeated off/on transitions with the selected pack excluding P4. Runtime audits and source provenance are clean. These cases do not establish general P4 replacement, worn/bulk/world-storage restoration or physical UI/WAN behavior.

### 0.2.0

- **Changed:** Start the new minor-version series for the Project Zomboid 42.22.2 migration.
- **Fixed:** Inventory distribution controls recognize the native Tutorial game-mode object.
- **Fixed:** Inventory search resolves the current Better Containers category names supplied through CleanUI while preserving raw-category and combined search matches.
- **Fixed:** Cancelling a verified Fitness operation preserves its equipment restoration and unrelated queued work without applying ordinary equip-tail restrictions to that cleanup.
- **Compatibility:** Updated Neat Crafting and Project Cook producers keep native execution and protected queue edits pending their new ingredient/return contracts. Project Cook's verified craft start/stop balance repair remains active independently.

### 0.1.373

- **Fixed:** With P4 absent, completing a native explicit equipment request now retires the matching earlier optional-return debt for a garment borrowed for wringing, including through the selected CleanUI menu. Delayed Host acknowledgements cannot retire a newer loan; unconfirmed or rejected requests retain the debt. Keep, full/unavailable source bags and later equipment passed paired macOS SP/menu-Host checks with clean runtime audits. Native execution and capacity remain authoritative; general P4 replacement remains incomplete.

### 0.1.372

- **Added:** Source-proven optional return planning for a single unworn garment borrowed from a carried bag for native wringing when P4 is absent. Returns use earned pickup receipts, shared native admission and exact outcomes; pending Keep preserves the body, while failed qualification retains visible debt without falling back to a native transfer. Existing native returns and the selected P4 provider retain their paths. Normal returns and queue-off controls passed paired macOS SP/menu-Host full-pack-minus-P4 checks with clean runtime audits; live Keep and unavailable-source extensions remain separate coverage.

### 0.1.371

- **Fixed:** Distinguished read-only item-location dependencies from actual item use in queue editing. Equipping an unrelated item no longer blocks keeping a borrowed book, completing its native return or handling a full source container in single-player. Actual bag moves and shared-item conflicts remain protected. Native carried-book return, Keep and rejection of returns to full containers were verified in macOS SP/menu-Host with the selected pack excluding P4; the general restoration migration remains incomplete.

### 0.1.370

- **Changed:** With P4 absent from both loaded and selected mods, queue-enabled native reading from carried containers now records exact pickup loans before native allocation and keeps the game's existing optional return. Keep and failed-return handling use the shared ledger without adding a second return or marking it required. Direct inventory moves and other same-file callbacks do not acquire reading-loan authority; P4-selected and queue-disabled behavior stays with the existing producers. This is a limited migration path, not a complete P4 replacement.

### 0.1.369

- **Changed:** Fitness borrowed-item returns now use the shared Toolkit restoration producer while retaining their existing earned-loan checks, native transfers and recovery/equipment/return order. Batches retain their original handles through caller mutations, suppress duplicate scheduling and stop on changed producer bindings. Already-admitted cleanup remains available after disabling queue editing. P4 remains the general restoration provider during migration.

### 0.1.368

- **Changed:** Native transfer merging and receipt observation now have one shared owner independent of the automatic-restoration provider. Preparation, fitness and explicit grabs retain their native execution and source-bound observation; the current restoration provider remains active during migration.
- **Fixed:** Generic transfer lifecycle notifications also run when the legacy explicit-intent controller is absent. Listener failures remain isolated, and later source mutations invalidate prepared observation leases.

### 0.1.367

- **Fixed:** Pending ordinary equipment requested from a carried bag can move or cancel as a complete fetch/equip operation behind an active reader in SP and Host. Original native capacity, input checks and execution remain authoritative; shared inputs, started work and return-bearing groups retain their protections.
- **Fixed:** Whole-operation cancellation uses the validated operation span. Unstarted cancelled pickups and confirmed explicit equipment that keeps its item no longer leave stale P4 borrowing obligations; delayed pickup evidence does not consume an equipment confirmation twice.

### 0.1.366

- **Changed:** Pending Host equipment edits capture the shared queue structure and operation-token ownership once per decision. Private per-operation history and the final freshness checks remain enforced; supported edits and native execution are unchanged. The standalone ledger queries reuse the same validation helpers.

### 0.1.365

- **Fixed:** Behind an active reader, ordinary unstarted equipment actions from the main inventory can be reordered and cancelled in Host within a singleton root-item queue. The reader stays active; retained commands run through their original native checks and callbacks without predicting hand effects or spending future capacity. Borrowed/prepared groups, shared items, started commands and unsupported components remain protected.
- **Fixed:** Pending native schedule edits recheck callback fields and private operation/cleanup facts after metadata work and immediately before mutation. Operation lookup rejects replaced or copied seals before invocation, without retaining operation seals in the source-metadata cache. Plain-table field checks avoid enumerating global/module namespaces; inherited tables keep their own-field checks.

### 0.1.364

- **Development:** Equip fixtures validate their reviewed source pins against the selected candidate during preparation, so stale pins fail before launching a game. Explicit archived comparison profiles retain their own reviewed pins.

- **Changed:** Shared source verification hashes normalized text in one Lua loop, avoiding a nested Lua call for every code unit. Existing Adler/DJB checksums, reader dispatch, Unicode limits and read/close failures are preserved; no file-result cache or startup scan is added.

### 0.1.363

- **Changed:** Pending equipment checks avoid rebuilding discarded item dependencies and reuse private recipe data within each decision, while still rechecking current bindings, captures and item facts.

- **Changed:** Source-qualified pending native Equip actions in SP use the common hand/item projection for reordering and cancellation before a surviving queue suffix. Ordinary unchanged backpacks remain supported. Pickup dependencies, container capacity, active actions, items with additional native components, heavy/worn/activated items and unreviewed mod handlers keep their existing guards. Host reordering remains unavailable pending correlated native execution support.

### 0.1.362

- **Added:** Source-owned data recipes and opt-in planning observations for Snow, NeatUI, Carts and Fishing hand-event state, composed with exact current registry checks. Unknown callbacks remain partial; state predicates explicitly do not certify complete handler effects or grant new queue-edit permissions. Repeated handlers share work only inside one synchronous observation.

### 0.1.361

- **Added:** Read-only snapshots and exact ordered revalidation of the currently registered primary/secondary hand-event callbacks, including private mod handlers. Snapshots copy list storage; this observation does not grant queue-edit permissions or prove callback effects, queued dispatch or multiplayer freshness.

### 0.1.360

- **Added:** A source-owned, read-only observation of Archery Nexus Companion hand-event tracking. It distinguishes absent tracking from occupied or unavailable state and rereads resets without calling equip handlers. This is a building block for queue contracts; it grants no new reordering or cancellation permissions.

### 0.1.359

- **Fixed:** Wholly unstarted native equip operations at the end of the action queue can be cancelled as complete groups. The shared cancellation gate proves that removal executes only the empty native cancellation handler and preserves earlier work, operation ownership, required cleanup and continuation guards. Active equipment, surviving suffixes, producer-owned restoration and reordering retain their existing protections.

### 0.1.358

- **Added:** Internal data-only hand-assignment planning with first-match conditional resource effects and same-resource identity predicates. Transitions read the proposed state after preceding actions and preserve native already-equipped no-ops. All alternatives are validated, including inactive branches and removed work. This foundation does not enable new equip or integral-firearm unload edit permissions; native binding, side-effect, capacity and Host outcome proofs remain separate.

### 0.1.357

- **Fixed:** Queue cancellation, reordering and priority decisions validate lookup ancestry before reading inherited action metadata. Structural snapshots also retain their original ancestry for the commit recheck. Unsupported lookup shapes and failed native metadata queries produce unavailable edits; ordinary native and registered table inheritance remains supported. Existing action, resource and multiplayer authority checks remain separate.

### 0.1.356

- **Changed:** Pending ordinary clothing-removal groups can use shared item and worn-state contracts. Capacity checks accumulate the upper weight growth of removals and pickups in the proposed order and retain the native reserve that prevents clothing from dropping on the ground. These new Host removal permissions also require confirmed physical equipment outcomes, including displaced clothing, rather than relying on native Done alone. They do not spend forecast weight reductions; active, headwear, held, hotbar, heavy, overlapping or unresolved-identity variants keep their protected behavior.

### 0.1.355

- **Changed:** Pending wringing chains can use the shared item-location contract while clothing is still in a carried bag. A source-bound carried-container preparation contract keeps the real deferred approach queued, and the existing transfer must establish the required root-inventory location before wringing. Whole-chain edits retain native capacity checks, exact item ownership and automatic returns; capacity forecasts keep the current native weight bound without spending expected drying space.

### 0.1.354

- **Fixed:** Repeated bulk unloading of integral-magazine firearms no longer clears later queued work when an earlier unload has emptied the weapon. Menu selection and protected-item checks remain unchanged; empty retained actions use the original native animation, completion and multiplayer authority without producing or consuming ammunition again.

### 0.1.353

- **Fixed:** Repeated bulk magazine unloading no longer rejects a retained magazine solely because an earlier action emptied it, which could clear unrelated queued work. Menu selection remains loaded-only; execution preserves native empty-magazine completion, protected-item checks and exact-ID rebinding. The common queue contract now matches that native no-op.

### 0.1.352

- **Changed:** Pending native and owned bulk magazine unloading uses exact magazine/ammunition contracts for cancellation and reordering. Independent fresh ammunition outputs can commute; ammunition consumers, shared inputs, equipment changes and unknown active phases remain protected. Native incremental unloading, paid outputs, durations and capacity behavior are preserved.
- **Internal:** Reuse native class-chain validation and clean ammunition factory checks instead of duplicating them for the new queue family. Unsupported bulk inputs retain their existing unknown-output handling.

### 0.1.351

- **Internal:** Share correlated native-receipt waiting between promoted reading/media operations and ordinary device actions. Keep each operation's existing failure, cancellation and disabled-mode policy; do not renew deadlines or rebind replacement episodes.
- **Changed:** Pending native clothing wringing uses the common exact-item location and wetness dependency model. Preserve the actual vanilla body-location predicate, wetness caps, duration and external capacity checks; active interruption and cancellation-history reconstruction retain their existing limits.

### 0.1.350

- **Internal:** Keep solid-fuel and legacy alcohol reads inside the conditions that use them. Preserve live item classification, unknown metadata and script previews; this local cleanup does not claim a measured gameplay speedup.
- **Fixed:** Recognize Toolkit's own guarded tool returns when inserting native fire-lighting retries and retiring spent or broken supplies. Preserve retry-before-return order, the original operation, exact item identities and the independent queue tail; unknown callback or binding changes remain unsupported.

### 0.1.349

- **Fixed:** World TV/radio media and battery actions retain the selected device through native constructors instead of resolving the first device on its square. Queued target loss before native encoding is rejected, and missing battery inputs cannot create free charge. Native object-index reuse after packet encoding remains unqualified.
- **Changed:** Pending VHS insertion/ejection, TV playback and world-radio batteries use the common device/item dependency model for queue edits. Native item costs and external output-capacity checks remain authoritative.
- **Fixed:** Host battery actions wait for their correlated native completion and replicated item/device effects before continuing independent queued work.

### 0.1.348

- **Internal:** Remove the rejected eager active-reading projection and its diagnostic-only physical-validation branches. Preserve the original native edit checks, exact returns, paid reading progress and the qualified full observer. Prepared transfer-source descriptions remain in use; no persistent action graph or new edit permission is introduced.

### 0.1.347

- **Internal:** Prepare registered transfer-source descriptions once when their registry changes. Each decision still captures fresh source bindings, exact action/queue state and native facts; Host alias callbacks remain query-local. This removes repeated registry regrouping without caching edit permissions or changing transfer behavior.

### 0.1.346

- **Internal:** Recognize independent adjacent device promotion and reader demotion through a shared route over the unchanged native dependency checks. Keep original returns, paid progress and edit permissions. The more expensive projected candidate is available only through an explicit read-only diagnostic; ordinary edits do not reconstruct its physical return facts. Initialize its Settlement dependency correctly when compatibility modules load Policy first. No capacity exception or whole-group return reconstruction is enabled.

### 0.1.345

- **Internal:** Let opt-in active-reading plans reuse the existing source-bound native no-movement proof for exact adjacent device operations. Preserve the original borrowed-item return, reading checkpoint and explicit deferred fallback; ordinary edit authority and native capacity/admission remain unchanged. Reject masked intent metatables before reading their fields.

### 0.1.344

- **Fixed:** Reviewed deferred adjacent approaches bind to their exact current operation and recheck the loaded target and native reach before dependent work. Native walking must actually succeed; stalled or vanished walking steps retain earned cleanup and independent queued tasks. With the queue enabled, late completion callbacks cannot advance a replacement queue; disabled mode keeps native completion behavior. This execution correction preserves the current editor permissions.

### 0.1.343

- **Fixed:** Allow reviewed pending TV cancellation and radio volume reordering across source-owned approaches when fresh native actor/target proofs preserve the command dependencies.
- **Fixed:** Refuse reviewed pending TV/radio commands when their original world object, square or DeviceData binding has disappeared or moved. Reuse the operation ledger to preserve already-paid preparation and independent work without starting or replaying the rejected command. Unknown source/history, active actions and in-flight requests retain native handling.
- **Internal:** Keep private device-action provenance checks uncached to avoid retaining retired actions and world references in the callback-source memo.


### 0.1.341

- **Internal:** Describe source-owned deferred approaches as explicit native phases in read-only active-edit plans. A bounded one-use lease preserves the actor, requested target and command dependencies without computing a route or predicting native children. The phase invalidates every future resource forecast; subsequent limits stay within their own phase, and malformed declarations remain unsupported. Native resolution is required and this observer still grants no edit, capacity or outcome permission.

### 0.1.340

- **Internal:** Extend the read-only active-reading edit plan with the exact location effect of an existing pending borrowed-book return. Preemption and body-cancel observations retain that original action rather than constructing another transfer, with fresh source/native and private-loan checks. Add precise missing-contract diagnostics; deferred routing remains explicitly unresolved and this observer grants no edit, capacity or execution permission.

### 0.1.339

- **Internal:** Extend opt-in queue return-effect observations to detached Host singleton members through a native transaction-ID-resolution witness. Require exact native API/source semantics, supported detached leaf classes and the unique canonical root item plus earned private borrowing. Preserve the original queue, native admission/capacity/outcome checks and unknown fallbacks; no new cancel/reorder rights are enabled.
- **Tests:** Collect unsupported active return-effect qualifications through the remaining read-only checks and native case controls, retaining failed-case results instead of aborting the bank at the first missing effect.

### 0.1.338

- **Internal:** Extend opt-in queue return-effect observations to source-owned Toolkit base/Bulk/Compat/Tidy hooks and reviewed Better Containers, P4, fridge and cart wrappers. Immutable delegate/receipt provenance and query-local pure field watchers replace generic guard execution at the final facts boundary. Capture generic native holder, hand-container and sibling-container types so inactive fridge/cart branches can be proven without running their helpers. Keep unknown listeners, foreign wrappers, detached aliases and unsupported borrowing on the existing path; no new cancel/reorder/capacity permissions are enabled.
- **Verification:** Add an optional borrowed-book observation bank to the existing SP/menu-Host runner, with queue-disabled controls, exact native checkpoint/return-effect receipts, unchanged state and paired entrypoint diagnostics. These diagnostics distinguish resource-effect coverage from overall projection, edit authority and frame-performance qualification.

### 0.1.337

- **Fixed:** CleanUI category quick transfers now prepare fresh physical destination items before matching, including nearby containers, previews and the transfer menu. Items received from another player no longer require reopening or refreshing the loot window to match their carried counterparts. Native eligibility, saved item categories and the aggregate insertion restriction remain in effect.

### 0.1.336

- **Internal:** The opt-in active-edit observer can describe a single earned leaf-item return with a jointly checked native location effect. A bounded source-only transfer lease runs before one callback-free JVM facts read; private ownership and Lua bindings are checked afterward without more native getters. The old return action is never constructed or replayed. Adopted mod wrappers, Toolkit base/instance hooks, detached Host aliases, food and unsupported endpoints retain an unknown effect. This observation does not change cancellation/reordering permissions, native capacity/admission or transfer outcomes; full-pack SP/Host and complete-path performance qualification remain outstanding.

### 0.1.335

- Extend the opt-in active-edit plan with fresh private borrowed-item cleanup facts: distinguish settled debt, an exact future return and unresolved ownership, reconcile covered pickup hints and preserve cleanup-before-tail order. Keep synthetic return effects explicitly unknown until their native contract is qualified; this preparation changes no cancel/reorder permissions. Share endpoint resolution with the existing return executor and validate model sources before reading fresh facts.

### 0.1.334

- Allow cancelling a pending borrowed-item return in Host when native replication has replaced the queued item proxy with the same exact earned item in the character's main inventory. Preserve the active action, retain the carried item and commit Keep intent only after fresh identity/ownership checks; failed publication leaves the return and debt intact. Native transfer execution and capacity proofs retain their strict path.

### 0.1.333

- Add an opt-in structural forecast for editing active reading: distinguish the observed checkpoint, future resumed reader, pending actions and cleanup obligations. Read private obligation metadata without creating returns or updating receipts; unknown ownership stays explicit. This preparation adds no new cancel/reorder permissions and runs only when explicitly requested by development checks.

### 0.1.332

- Keep fishing chum and bait-only recipe inputs out of automatic cooking-ingredient tags. Determine evolved meal capability from the result item's cooking and nutrition metadata; B42.21 treats an evolved recipe's `Cookable=false` as true. Preserve cold meals, drinks and explicit tag overrides.

### 0.1.331

- **Fixed:** A fresh, confirmed multiplayer refusal to pick up a single borrowed item can discard its verified untouched read/equip/return dependants while preserving supported independent queued work. Unknown, partial, custom and previously earned operations retain the native fallback; no item transfer is replayed or treated as completed.

### 0.1.330

- Reduce inventory refresh work for large stacks by reusing live usage-tag membership during grouping. Keep current item-state reads, custom rules, retained-item grouping and preview/snapshot metadata behavior.
- Reduce work when grouping inventory stacks by projecting only tag membership, skipping unused preview/provenance copies and a duplicate signature calculation. Keep physical item state, custom tags and retention live.
- Refresh ingredient, disassembly, repair, smelting and wear-preview tags after native script reload or deferred input resolution, including changes that keep the same recipe lists and counts. Retain batching within each operation; unavailable native revision metadata permits operation-local cache reuse only.
- Reuse recipe catalogue reads within each inventory grouping, tag rendering, filter, tag-menu and distribution-planning pass, reducing repeated work in large visible stacks. Keep item categories, freshness, damage, retention and custom tags live for each physical item; refresh recipe reads on the next operation.

### 0.1.329

- Expose a fresh native-object match in explicit transfer diagnostics so tests can distinguish a live request from historical transaction data. Add paired native-stop probes before rejected transfers are removed; queue execution and edit permissions stay unchanged.
- Remove one temporary Lua result table from every common cancel/move decision, preserving callback results, errors, nested contexts and all source checks. This allocation reduction does not establish that live timing budgets pass.

### 0.1.328

- Preserve native request observations when Host replaces the carried Java item instance while retaining its original queue member. Reuse the existing exact-ID/type detached-member proof and fresh source checks without changing native arguments, transfers or queue permissions.

### 0.1.327

- Pair earned-return source observations only with their captured native transaction object and current actor request. Decline missing, replaced, nested or reused-ID evidence without changing native execution or editing permissions.

### 0.1.326

- Record fresh per-call native request observations for earned automatic returns, with advisory outcome links. Preserve native authority, exact physical outcomes and existing editing permissions; source observations do not promise capacity or trigger replay.
- Recheck exact earned-return items and container bindings after queue eligibility callbacks, before optional execution is bound. Decline stale, consumed or duplicated inputs and preserve a nested execution binding; native admission and transfer outcomes remain authoritative.
- Share exact-item outcome observation across native pickups and returns. Preserve partial effects, authoritative transaction evidence and retained-item failure checks; private cleanup ownership and existing queue permissions remain with their current owners.
- Reduce temporary allocations while comparing queued resources. Absent dependencies no longer create empty maps; static inspection fields are reused and boolean container checks avoid building unused ancestry lists. Keep live binding checks, full capacity ancestry and native transfer effects.
- Borrowed reading can cross independent equipment through a shared execution contract for a confirmed single automatic return. Native live capacity checks and exact item outcomes remain authoritative; unknown dependencies and merged transfers stay protected.
- A proven never-started refusal, explicit Host rejection or completed SP transfer with no item movement keeps the borrowed item carried and preserves an independent queue tail. The Actions window retains the failed return with an explicit Keep item control and fences the corresponding TidyUpMeister retry until the choice; reset notices can be forgotten without replaying transfers.

### 0.1.325

- Open container configuration and tag management immediately, preparing their tag catalogues in small steps between frames with a loading indicator. Reduce the remaining work by sharing recipe reads within each step, avoiding redundant script scans, and collecting chooser IDs without copying unused state metadata. Fresh windows and ordinary live item classification retain current data and tag order.
- Extend the native container scenario to create a real custom tag and verify its grouped rule through save/reopen/cancel and Host owner/server/observer agreement; require exclusive admission for opening measurements.

### 0.1.324

- Replace the tag-rule catalogue and match preview with visible condition rows, explicit Has/Not controls, AND conditions and OR groups. Add or replace tags through a searchable chooser without a duplicate expression header.
- Preserve legacy all/any rules, semantic and custom tags, saved filters, Quartermaster presets and context-menu profiles. Grouped rules round-trip through storage and Host authority.
- Build visible categories and tag projections in one fresh pass per container window, collapse duplicate chooser sources and avoid repeating list construction/layout on the first frame. Skip offscreen selection counting and drawing; keep live instance categories current.

### 0.1.323

- Reduce refresh work while the personal inventory window is fully hidden and idle. Keep container discovery and item categories current, and rebuild the visible contents when the window opens. Explicit refreshes and visible collapsed windows retain their normal behavior.


### 0.1.322

- **Added:** Restore an untouched native beard trim after cancelling the queue, when its exact tool is still held in the main inventory. Recovery revalidates the style, tool and action bindings and creates fresh actions once; started trims and operations with equipment preparation remain protected.

### 0.1.321

- Update Toolkit sidebar button geometry, visibility and availability only when their live values change, including screen-edge clamping, owner replacement, paused settings and tooltip cleanup.

### 0.1.320

- **Changed:** Pending hair styling can move around independent work with a reviewed gel or hairspray held in the main inventory, when enough charges remain for the whole style. Native late selection, repeated GreasedBack costs, tool preparation and hand restoration remain intact; potentially depleted or unsafe held supplies retain protection. Makeup and styling share the same native drainable-state proof.

### 0.1.319

- **Changed:** Pending Host makeup can move around independent work with a reviewed kit held in either or both hands in the character's main inventory. Remaining charges keep the grip; the final charge uses native matching-hand cleanup and preserves other held items. Attached, worn, automatically draining and non-root held supplies retain protection.

### 0.1.318

- Reduce ground-highlight Lua/Java calls through the Java Patches visibility and ownership helpers, retaining the single shared Toolkit/Wishlist scan, live visibility, discovery budgets and foreign highlights. Keep the Lua path when helpers are absent or unsupported.
- Skip native eligibility work for unwanted item types when only Wishlist ground highlighting is active.

### 0.1.317

- **Fixed:** In Host, consuming the final use of a reviewed makeup kit now sends its native removal to the client before detaching it from its container. Ordinary uses retain their native cost and packet path.
- **Changed:** Pending final-use makeup actions can move around independent work when the exact unheld kit is in the character's inventory or carried bags, or directly in a supported adjacent crate or ground bag. Shared supplies, appearance changes, allocated actions and uncertain replacement/removal paths remain protected; consumed space is not credited in advance.

### 0.1.316

- Allow moving supported unstarted Host makeup with a kit in adjacent ordinary storage or a ground bag. Track exact world ownership, access, position and nearby blockers; preserve native consumption and protect movement or access-changing dependencies.

### 0.1.315

- **Fixed:** Toolkit disables NewMusic vanilla CD/player conversion and removes its inventory-refresh and periodic scan callbacks on clients. Saved sandbox settings and debug probing cannot re-enable them. Normal music loot and playback remain provided by the unchanged Workshop mod.

### 0.1.314

- Allow moving supported unstarted Host makeup while its kit remains in a carried or nested bag. Track exact ancestor membership and shared container dependencies without extracting or reserving supplies; keep world sources, depletion, equipment writers and uncertain callbacks protected.

### 0.1.313

- Reduce native item reads when drawing a collapsed food stack's freshness indicator. Read every member's current freshness, then calculate the stale marker only for the least-fresh member; preserve ties, live changes and native food ageing.
- Skip freshness scans for stack headers that draw neither a bar nor a percentage, including unhovered percentage-only headers and bars below the minimum width. Preserve child percentages and existing pane ownership.

### 0.1.312

- Allow moving owned, unstarted Host makeup around independent queued work and before resumable reading. Track the exact root kit, current plain cosmetics and declared output type; keep prior resource changes, shared writers, capacity-sensitive transfers, depletion and unsupported producers protected.

### 0.1.311

- Extend Disassembly to native copper, gold, silver and aluminum salvage, plus clothing, sheets and belts that can be recovered into materials. Follow native item-state and equipment restrictions without adding XP or furnace roles.
- Add Empty for liquid vessels with no current contents. Update filters and container rules after filling or emptying, preserve coherent previews and manual corrections, and carry the state through warehouse snapshots without inferring it for older records.

### 0.1.310

- Synchronize paid makeup results when the kit remains in an accessible worn or nested bag, nearby container or ground bag. Reuse exact shared item access with bounded ancestor membership checks, preserving native creation, consumption and unsupported callbacks.

### 0.1.309

- Keep supported makeup previews on an isolated avatar instead of changing real clothing before Apply. Preserve SP instant application and native Host execution, prevent stale preview restoration, and allow cancellation only for owned unstarted Host actions.
- Send the exact paid makeup output before clothing synchronization in Host, fixing the native notification of the kit instead of its result without changing creation or consumption.

### 0.1.308

- Include jewelry accepted by the native gold, silver and gemstone scrapping recipes in Disassembly filters and container rules. Preserve recipe state checks and manual tag corrections; decorative pieces and kept tools remain excluded, and jewelry scrapping does not imply Smelting or skill experience.

### 0.1.307

- Allow moving unstarted hair/beard dye and supported gel/spray hairstyles around independent queued work. Preserve exact dye identity, native late styling selectors and costs, including GreasedBack double use; keep shared materials, unsupported replacements and active bodies protected.

### 0.1.306

- Add Broken from the current native item state, independent of partial wear, empty supplies and food spoilage. Show healthy/broken preview alternatives for native wear classes and tools degraded by crafting inputs without creating items or running callbacks.
- Allow broken tools into explicitly matching Broken or Smelting container rules, including combined rules and linked presets. Preserve ordinary usable-tool selections, exclusions, manual tag corrections and named-item precedence.
- Keep Broken separate from Sharpen in previews and store the current broken state in warehouse snapshots, retaining older snapshot formats and independent smelting eligibility.

### 0.1.305

- Add Sharpen for usable items with missing sharpness, including partly dulled blades. Read native attributes without modifying sharpness; fully sharpened and broken items are excluded, while favorite items remain eligible.
- Classify nonempty propane lantern refill bottles as Fuel instead of Lighting. Empty refill bottles lose Fuel, while actual refillable lanterns keep their lighting role.
- Include native sewing thread, including sinew and modded thread, in crafting/tailoring materials while preserving animal-origin and other roles.
- Carry sharpening state through filters, container rules and warehouse snapshots, preserving older formats and manual corrections. Script previews keep sharpness independent of stains and remaining supplies.

### 0.1.304

- Skip Smart Deposit's nearby storage scan when the selection contains no movable items. Preserve mixed-selection routing, favorite and retained-item rules, and fresh checks when dropping items.

### 0.1.303

- Allow moving unstarted plain haircuts, hair tie/untie and beard trims across independent queued work. Keep exact tool, appearance and equipment dependencies ordered, preserve native timing and P4 returns, and retain protection for gel/spray styling, dye, modified callbacks and started operations.

### 0.1.302

- Avoid rescanning a dropped radio's tile on every render of its open controls window. Reuse the matched item while its live list position and identity remain valid, and resolve again after pickup, replacement, list changes or rebinding. Late multiplayer arrivals remain discoverable; translated labels and native window controls are preserved.

### 0.1.301

- Separate dumbbells and barbells, including forged equipment, from Hygiene into Fitness. Equipment declared by additional fitness exercises gains the same role; toiletries retain Hygiene.
- Extend Dirty to currently stained, natively washable clothing and bags. Clean/dirty previews remain independent of remaining supplies, and washing removes the state without changing bandaging roles.
- Add Smelting for material subjects of verified native furnace recipes, including metal scrap, ore, broken glass and sand. Exclude accompanying fuel, tools and flux; partial sandbags need remaining material.
- Preserve current laundry and smelting states in filters, container rules and warehouse snapshots, including older snapshot formats and manual tag corrections.

### 0.1.300

- Derive fishing and trapping bait roles from native definitions and current food eligibility. Preserve food uses and distinguish cooked bait, trap-incompatible additions and usable supplies in filters and warehouse snapshots.
- Include genuine adhesive-repair supplies such as glue, adhesive tape and recipe-specific cloth in Repair, while keeping unrelated uses. Add Ignition for usable matches, lighters and firestarters; empty garden sprayers no longer count as plant treatments.
- Classify fully depleted ordinary batteries as Junk instead of crafting/electrical supplies. Fractional remaining charge and rechargeable vehicle batteries keep their roles; manual corrections still take precedence.
- Keep dynamic choices visible before those item states occur, use coherent preview combinations, and read older four-role warehouse snapshots alongside the expanded capability format.

### 0.1.299

- Keep fluid category previews from consuming game random numbers. Read configured starting amounts without sampling them; explicit empty containers stay empty and ranged defaults have stable preview categories. Existing items continue to use their current contents.

### 0.1.298

- Add Bandaging, Disinfection and Dirty tags from native medical properties. Dirty bandages and ripped sheets remain usable for bandaging; fluid disinfection follows the current alcohol concentration and remaining amount.
- Extend Fuel to propane and native fire fuels, including charcoal. Current contents and remaining uses distinguish usable fuel from empty containers, with coherent filter previews and captured warehouse states.
- Clarify Musical, For Liquids and Russian Feed labels while preserving saved tag identifiers and manual corrections.

### 0.1.297

- Rename the visible Experience tag to Learning while preserving saved rules and assignments; books and recordings retain their common training role without skill subdivisions.
- Derive Beverage and Alcohol from current fluid components, including diluted alcoholic drinks and empty containers. Water mixed with medical alcohol does not become an alcoholic drink; Beverage describes contents, not safe drinking. Warehouse snapshots preserve the observed role instead of assuming factory contents.
- Unify Condiment and Seasoning as one native cooking-additive role. Salt, sauces and oils remain Cooking Ingredients; ordinary beans no longer inherit the additive role. Migrate old tag selections and manual corrections, preserving restrictive legacy exclusions.

### 0.1.296

- Add Raw, Cooked and Burnt tags from each food item's current native state, independently of spoilage. Ordinary uncookable fruit is not labelled Raw; burnt food can still be Rotten.
- Support cooking-state choices and coherent rule previews in inventory and container filters, retaining manual tag corrections. Warehouse snapshots preserve captured cooking states and keep older, uncaptured states unknown until refreshed.

### 0.1.295

- **Added:** Container groups share a name, icon, color, sorting filters, tag rules and priority. Create a group from the container editor or select an existing one to inherit its settings. Save changes for the whole group or only the current container; a local edit detaches that container. Groups work with duplicate exclusion disabled and synchronize through the existing revisioned Host authority.
- **Added:** Optional **No duplicates** sorting reserves one copy of each item type across the whole batch, per container or across all discovered members of its group. Skill-book volumes remain distinct, and extra copies continue to other matching destinations in the existing priority order. The setting is included in copy/paste. Ordinary manual transfers are unchanged; concurrent Host transfers by different players still require coordination.

### 0.1.294

- Replace the visible broad Food tag with concrete, overlapping roles: Can Eat, Cooking Ingredient, existing meat/vegetable/fruit/beverage/alcohol tags, and Feed for pet food. Saved Food rules and manual assignments retain their previous membership without reappearing as new tag choices.
- Derive Cooking Ingredient from native meal additions, food bases and consumed cooking-recipe inputs. Include meat, vegetables, bread, flour, seasonings, peanuts and native milk powder; exclude utensils, fuel, mere can-opening steps and fishing chum. Unknown callback-only recipes stay unclassified.
- Classify liquid ingredients from their current contents, preserving empty and unsuitable-fluid negatives. Capture ingredient state in warehouse rows so filtering and grouping do not substitute a bottle's default contents; older snapshots keep unknown fluid state conservative.

### 0.1.293

- Allow canceling an already-started native haircut, beard trim or hair/beard dye without discarding subsequent queued work. Preserve borrowed-tool and equipment cleanup, cosmetic state and unspent styling/dye resources; Host requires the exact still-started server receipt.

### 0.1.292

- Derive Experience and Recipe tags independently from each recording. Combined lessons retain both tags, recipe-only recordings are supported, and container previews use real combinations without inventing content. Keep manual tag corrections and saved exact categories.
- Add Disassembly for the consumed subjects of supported native dismantling recipes and scrap furniture, with skill tags from their XP rewards. Exclude kept tools and unrelated craft inputs; inspect live item restrictions without executing recipes. Unknown recipe callbacks remain unclassified.
- Add Can Eat separately from Food using native Eat/Open and Eat behavior. Exclude Smoke/Drink and inedible ingredients; preserve Container and Liquid on fluid vessels regardless of their current contents.
- Project warehouse entries through an explicit snapshot API, preserving recorded content and manual assignments without passing snapshot tables to native InventoryItem predicates.

### 0.1.291

- Fixed: a native successful petting animation no longer clears unrelated queued work. The original animal effect and stop cleanup are retained; continuation waits for the exact native action to leave and for Host stop acknowledgement. Manual cancellation, invalid targets and unsupported handlers retain native behavior.
- Fixed: natural-stop preservation verifies the original base stop handler before suppressing its queue reset, including the existing Fitness path. Preinstalled foreign stop effects and replaced native action ownership remain protected.

### 0.1.290

- Fix Configure container filter fonts and control sizing. Select refined tags with one checkbox click, reflect active rules in checked rows and clear them with category selections; preserve explicit advanced conditions.
- Keep the advanced tag editor in front of its owner and stop scrolled rows painting beyond its lists. Clarify the electronic-furniture tag label.
- Remove the redundant General tag from ordinary containers while retaining saved filter behavior. Classify toy cap guns and their caps as toys in inventory tags and Quartermaster rules without changing native item properties.
- Use the native furniture cabinet icon for the Furniture tag.
- Rename the Surface tag to Table with the native whole-table icon. Keep Table alongside Storage and Container on the chestnut drawers, which also support native surface crafting; preserve exact legacy-category selections.
- Derive Wearable tags from native body slots and wearable metadata across clothing, medical items and bags. Combine Furniture and Container for storage furniture using native sprite properties; hand-carried containers stay outside Wearable. Java Patches provides exact script-preview equipment metadata without creating items.
- Use Readable for native reading and content-view actions, including photographs, newspapers, maps, learning materials and written notes. Reserve Literature for recreational books, magazines and comics; exclude blank writing materials, disabled reading and hollow-book containers. Reading filters remain item rules as content changes.
- Add live Fresh, Stale and Rotten food tags for inventory filters and container sorting. Use native expiry boundaries for all spoiled food, expose future state choices without assigning an age to script types, honor manual tag corrections in previews, and preserve per-item routing within mixed stacks. Replace empty-jar nonperishable/preserved icons with labelled food cans.
- Allow rotten worms to become compost while preserving native fresh-worm breeding, compost yield and other items' compost restrictions.
- **Development:** Add an isolated item catalogue with category crates and an exportable item index for manual classification review.

### 0.1.289

- **Performance:** Better Containers freshness indicators read only visible inventory rows and skip hidden panels and dragged rows. Visible stacks still use their least-fresh member with current values; bar/percentage options and the original inventory-mode scope are preserved. Partial rows are clipped to the inventory contents.

- **Performance:** Reuse unchanged action-queue rows and groups with matching Toolkit Java Patches, including expanded batches. Direct queue edits remain visible immediately; current action, progress, titles and controls stay live. Unsupported action tables and installations without the helper retain exact Lua scanning. Hidden panels no longer rebuild cleared snapshots and rows.

### 0.1.288

- Improved: queue move/cancel explanations distinguish required finishing steps, unreviewed action handlers and work that is still adding its next steps. Tooltips and rejected cancellation clicks identify the blocking action; existing item/state/capacity evidence and edit permissions are preserved.

### 0.1.287

- Fixed: waiting beard trimming and hair/beard dye actions can be cancelled without losing borrowed-item cleanup or independent queued work. Native shaving colours and dye fluid costs remain unchanged; active edits retain their resource protections.
- Fixed: unreviewed replacements of the base action constructor cannot inherit native grooming cancellation permissions.
- Fixed: ordinary equipment removal uses the shared verified native branch when SaucedCarts is loaded, so headwear preparation no longer blocks cancelling queued dye actions. Cart handling and required cleanup remain protected.

### 0.1.286

- Fixed: waiting native haircuts can be cancelled after tool preparation. Borrowed scissors retain their required return and independent queued work continues; native appearance changes and styling-item costs remain unchanged.

### 0.1.285

- **Fixed:** Cancelled-queue previews validate recovery without constructing actions or repeatedly searching inventories for every saved item. Restore still resolves and validates current state before creating fresh actions.
- **Fixed:** Empty and collapsed Wishlist windows avoid unused inventory counts and row rebuilds, refresh on expansion and reopening, and keep row actions bound to their displayed accessible list.

### 0.1.284

- **Fixed:** Better Containers proximity behavior survives CleanUI interface switches, preserving aggregate selections, shared hover highlights and container-page policies for both interface classes.
- **Fixed:** Ground highlighting keeps discovery progress while walking, so dense piles and items farther inside the radius do not remain undiscovered until the player stops. Normal and Wishlist highlighting retain the existing per-tick work limits.
- Development: native lifecycle observers can capture settled receipt/effect snapshots before queue advancement retires required cleanup; failed diagnostics cannot block paid native completion.
- Fixed: closing a deferred mod session after queue editing is disabled no longer drops a proven borrowed-item return from an already accepted cancellation. Closed sessions still reject new work; already-running transfers retain their exact observation handle, and the earned return can finish before the independent queue tail.

### 0.1.283

- **Fixed:** Collapsed loot windows defer unused item rows and container tooltips while keeping header counts and nearby contents current. Hover, pin and drag expansion restore fresh rows before input or drawing; active selections and marquee gestures retain immediate updates.

### 0.1.282

- **Fixed:** Wishlist storage uses bounded directory names, so long save paths no longer prevent lists from loading. Each journal verifies the full save identity; existing lists migrate with readback verification and their original files are retained.

### 0.1.281

- Fixed: disabling the queue editor after an accepted operation cancellation no longer discards the borrowed-item return or independent queued actions. The exact native step, server outcome and required cleanup finish once, including grounded fitness equipment; reset, replaced actions and unrelated asynchronous commands retain their existing cancellation protections.

### 0.1.280

- Fixed: disabling the action queue during an admitted native completion no longer drops its independent pending tail. The matching phases finish once; fresh disabled actions retain native handling, while resets and replaced native episodes revoke stale callbacks. Existing asynchronous media cancellation rules remain unchanged.

### 0.1.279

- Fixed: shared callback and instance-field ownership checks now use Kahlua's actual own-field semantics in queued approach and fluid-completion guards, medical validation and temporary callback restoration. Inherited fields cannot masquerade as required owned state; native costs and effects are unchanged.
- Development: action-queue checks can run as one offline group, collect all failures and explicit coverage gaps, and qualify the same behavior vectors against native Kahlua without launching the game.

### 0.1.278

- **Fixed:** The hidden loot window now skips unused row, count and tooltip work during nearby-container discovery in B42.21. Kahlua's inherited `rawget` lookup had prevented the existing optimization from attaching. Live contents, explicit refreshes, selected items and reopening retain their existing behavior.
- **Fixed:** Inventory tag drawing and generator completion restore inherited callbacks without pinning them to an instance. Queue editing/recovery now distinguishes genuinely owned action methods from inherited replacements when validating supported actions.

### 0.1.277

- Fixed: reviewed WashFix All commands keep their body, clothing and bandage steps together when the action queue is disabled. Transformation completion retains its existing edit protection and native resource costs.
- Fixed: a failed reviewed WashFix completion restores its temporary water rule before propagating the original error, without repeating item or resource effects.

### 0.1.276

- Fixed: WashFix All commands for body washing and ordinary clothing no longer discard the body step when clothing preparation requests another approach to the source. This also works with the action queue disabled, where the command still replaces prior work.
- Reviewed WashFix All commands combining body washing and ordinary clothing now use the common clothing completion boundary. Native body washing, soap and water costs, item returns and paid effects retain their behavior; transforming-item aggregates keep their existing safeguards.

### 0.1.275

- Fixed: the translucent inventory drag preview stays at its original offset from the cursor while earlier queued transfers remove rows. Applies to native and CleanUI inventory lists, including Shift-selected ranges and expanded stacks.

### 0.1.274

- Fixed: washing off makeup in Host now synchronizes its removal from the player inventory. Native washing costs, partial cleaning and interruption behavior are preserved with the action queue enabled or disabled.

### 0.1.273

- Reviewed WashFix clothing pickup, inventory-retry, washing and return chains now use the common action-completion boundary. Native resource costs, cancellation/reset ownership and ordinary item returns retain their behavior; body washing, mixed commands and transforming bandage recipes keep their existing handling.
- Clothing-only WashFix chains now retain queue integration after the reviewed late SaucedCarts transfer hook. Unknown transfer replacements and other washing branches retain their existing safeguards.

### 0.1.272

- Fixed: Project Cook permits the first ingredient when starting a new dish from a food base with inherited ingredients, including filled bread slices. Its first-addition step still allows only one new selection; native eligibility, portions, recipe limits, hunger and nutrition stay unchanged.

### 0.1.271

- Preserve cart steering and grip while limping. Use the native injury gait and speed, respect native Run/Sprint eligibility, and keep directional turns/reverse and moving healing synchronized between Host players.

### 0.1.270

- Fixed: Project Cook resolves the selected pot to its exact live inventory instance after pickup and refreshes ingredient availability when it enters the inventory, in SP and Host. A stale floor reference no longer hides usable ingredients or makes ingredient addition retry with “Not Available” after the ingredient has reached the inventory. Recipe checks, native costs, leftovers and the remembered return destination remain unchanged, with the action queue enabled or disabled.

### 0.1.269

- Fixed: In multiplayer, Tidy Up Meister no longer queues native clothing restoration for an original item that has left the character's inventory, such as an exercise bag left behind or taken by another player. Valid exact-ID replacements and unrelated restoration actions retain their normal behavior.

### 0.1.268

- Keep the retained-item mark when refilling a welding torch, including saved Stick marks. Context-menu refill returns the replacement torch to its original container after the authoritative result arrives. Replace the obsolete consumed-torch return so it cannot cancel the following propane-tank return in Host; native fuel costs remain unchanged.

### 0.1.267

- Fixed: Fitness measures earned active native frames instead of the synchronized world clock. Host clock corrections no longer shorten or extend a workout; preparation, repeated reads and the confirmation frame add no time. Native interruptions, effects and stop/cleanup ordering stay intact.

### 0.1.266

- Return accelerated time to normal when a nearby audible alarm starts. Uses MP Fast Forward's existing safety veto in multiplayer and native speed controls in single-player; adds no notifications or windows. Requires the matching Java Patches alarm bridge.

### 0.1.265

- **Fixed:** Native Fitness keeps its full selected duration after preparation, including with queue editing disabled. Natural completion retains the independent tail, waits for the original native stop/server receipt, and restores the exact borrowed gear before the next action. Explicit cancellation, movement, exhaustion and changed ownership still interrupt through the native path.

### 0.1.264

- **Fixed:** Native get-up continuations retain their place before later queued work, including Fitness and context-menu door/window callbacks with queue editing disabled. The original callback and native action admission still run; reset, cancellation or changed ownership revoke late continuation additions.

### 0.1.263

- **Shopping carts:** Replace the stiff procedural gait with body-leading turns built from native walking, retaining knee motion, heel/toe roll and a gently moving torso. Use phase-matched straight and turning clips with slight leg separation; stationary pivots and wheelbarrows retain their existing clips.

### 0.1.262

- **Vehicles:** Enter with a leading-foot step, bend and transfer weight over the planted foot, then bring the trailing leg inside. Use a separate exit motion with a foot planted outside before standing. Match the native driving seat and retain native action timing, cancellation and completion events. Requires Java Patches 0.1.55 for doorway position and foot contacts.

### 0.1.261

- **Fixed:** A completed Host action no longer discards the remaining queue while its matching server receipt is still in transit. The same cancellation and ownership checks apply with queue editing enabled or disabled; native effects are never replayed. Requires Java Patches 0.1.54.

### 0.1.260

- Declare the replaced standalone Survivor Wishlist, Quartermaster, Container Capacity Indicator, Item Details, HasResearch, Seed Season Indicator, organizedCategories, Medicine Moodles, Take Any Amount and TV & Radio ReInvented 42.20 fix mods incompatible with Toolkit, preventing accidental duplicate activation in the native Mods selector.

### 0.1.259

- **Fixed:** Native Fitness preparation with queue editing disabled now synchronizes its cleared secondary hand in Host and returns a prop borrowed from a placed bag to that exact recovered bag. Restoration requires the observed native pickup and, in Host, its completed item transaction; missing storage or changed bindings cannot select a replacement prop or bag.

### 0.1.258

- **Action queue:** Cancel a confirmed pending borrowed-item return separately to keep that item carried while its current action continues. Preserve later dependencies and capacity, exact item ownership and other required cleanup; later cancellation and P4 idle restoration do not recreate the deliberately removed return.
- **Action queue / Host:** Recognize a detached transfer-group copy of the same exact carried item after native inventory replication, retaining live source, item identity, callback and resource checks.
- **Action queue UI:** Show neutral crosses before a permission check, distinguish an unavailable hovered cancel, and retain the reason when a click is rejected. Group and child controls keep fresh validation at release.

### 0.1.257

- **Exercise:** Use continuous game time for queued workout progress and completion, counting Host training from its confirmed server start. Remove the extra whole-minute pause after 100% while retaining the full selected duration and confirmed equipment recovery.

### 0.1.256

- **Action queue:** Share the reconstruction and insertion of interrupted reading/building actions after their existing local-stop or server-cancellation checks. Preserve saved progress, operation ownership and authoritative result guards.
- **Performance:** Avoid unused queue snapshots for generator commands and unsupported medical producers; reuse the ordered child list when capturing replacement-bandage actions.
- **Action queue:** Share deferred expansion across native, Toolkit and reviewed mod commands. Close the native child-insertion scope before propagating a producer error, so later independent requests cannot be inserted into the failed operation. Preserve already-enqueued children, native error handling, successful empty expansion and existing edit/cleanup contracts.

### 0.1.255

- **Action queue / Host:** Let an exactly matched, server-completed native action finish its original client callback when the optional queue is disabled. Preserve explicit cancellation, movement, reset and stale-transaction guards; disabling queue controls no longer makes confirmed preparation clear unrelated queued work.

### 0.1.254

- Add a separate Host server recording switch beside local vehicle diagnostics. Authenticate the real Host connection, show confirmed server status and file paths, and handle delayed or missing replies without claiming success.

### 0.1.253

- Add a vehicle-diagnostics window under Toolkit Mod Options with a live recording checkbox and status. Start and stop bounded client logs during play without JVM flags or a restart; the checkbox is not saved between launches.

### 0.1.252

- **Inventory:** Keep Shift selection anchored to the same physical item when retained-item groups refresh in CleanUI, including repeated refreshes before the next render.

### 0.1.251

- **Action queue / Host:** Preserve the independent queue tail when cancelling an in-flight preparation step whose effect the server has already completed. Finish that exact native step before required equipment recovery; explicit movement, stop and reset still cancel normally.
- **Action queue / cleanup:** Scope the food-mask clothing contract to its own restoration actions so it cannot block bag restoration and borrowed-prop returns after exercising.
- **Action queue / fitness:** Restore hands, worn bags and borrowed exercise props only after their native preparation effects are confirmed, including grounded storage and its exact native pickup. Wait for Host transactions and exact item replication on normal completion and cancellation; share guarded prop returns so repeated cleanup cannot duplicate a return. Preserve native workout duration, costs, stop behavior and queue-disabled controls.

### 0.1.250

- **Performance:** Avoid duplicate nearby-container discovery after a simultaneous turn and tile change. Defer unused details rows and counts while the loot window is fully hidden and idle; rebuild on reopening while preserving reachable containers, Better Containers aggregates and live transfer/crafting inputs. Build CleanUI container-weight tooltips when the window is shown instead of during hidden discovery.
- **Performance:** Build filter-menu item snapshots only when needed and skip the extra empty-selection projection. Reuse capacity-bar weight readings for up to 200 ms, invalidating on container changes; transfer capacity checks remain immediate.

### 0.1.249

- **Inventory:** Allow deliberate transfers of several retained items through drag-and-drop, context menus, quantity commands and Smart Deposit. Keep protection during Take/Transfer All, automatic Move to Floor and loot distribution; manual moves keep their retained flags.

- **Inventory:** Replace the compressed Keep marker with a high-contrast lock drawn at up to 16 pixels. Put expanded-child markers in the empty icon gutter so they do not cover condition or fluid values. Use the same lock in the retention menu, with clearer EN/RU wording and a tooltip explaining mass-transfer protection and deliberate manual moves.

### 0.1.248

- **Changed:** Vehicle glass is replacement-only: remove Vehicle Repair Overhaul repairs for windshields, side/rear windows and military glass in both Lua and script-recipe modes. Keep glass removal/installation, other vehicle repairs and metal window armor/frame repairs.
- **Fixed:** Hide empty Repair submenus for installed and loose vehicle parts when Vehicle Repair Overhaul offers no repairs, including fully broken parts with their repair option disabled. Keep unavailable choices that explain missing materials or skills, and preserve sandbox repair rules.


### 0.1.247

- **Vehicle occupants:** Keep the character seated while entering or exiting a vehicle, preventing the native chair animation from raising their head and shoulders through visible roofs. Preserve the native animation completion events and 0.625-second duration; vehicle positioning, sounds, cancellation and Host action handling stay with the game.

### 0.1.246

- **Performance:** Skip ground discovery and the extra Wishlist search radius when no active goal has a concrete wanted item type. Authoritative list changes and new sessions update this idle gate without scanning membership on every tick.
- **Performance:** Reuse successful ground-item visibility and highlight checks within one tick when discovery overlaps maintenance. Keep next-tick visibility/ownership reads, movement discovery and dense-pile budgets.
- **Performance:** Reduce repeated native reads during vehicle-light updates: reject unlit cars before proximity work, read local-player positions once per update, and share each car's script and the live lamp-list reference. Keep the 100 ms cadence, source membership checks and lamp, power, movement and unload cleanup.

### 0.1.245

- **Exercise:** Put worn and held storage on the ground before exercising instead of carrying its full unequipped weight. Recover the same nearby bags and restore their worn/hand slots afterward, preserving contents and favourite flags. Applies with queue controls enabled or disabled; missing/distant bags and newly occupied worn slots are left alone. Native placement/pickup limits, workout duration, XP and fatigue remain unchanged. Full-pack SP/Host gameplay verification is pending.

### 0.1.244

- **Action queue / cancellation:** Keep preparation, work and required restoration in persistent operation records. Confirm mask removal before retaining its restoration; wait for Host outcomes and exact item replication before releasing independent work. Use confirmed P4 pickup/return episodes when returning borrowed tools, preserving shared ownership, native equipment restoration and explicit equipment choices. Repeated queue cancellation cannot discard already-required restoration, and completed effects are never replayed.

### 0.1.243

- Fix Host item retention and custom tag assignment rejecting accessible vehicle items when replicated vehicle grid squares differ. Match the exact item, vehicle and compartment while retaining live server range, floor, container, nested-bag and SafeHouse admission.
- Preserve the physical Shift-selection anchor when a dirty native/CleanUI redraw refreshes inventory rows with detail-column sorting disabled.

- Preserve the Shift-selection anchor across consecutive inventory refreshes before the next redraw, including Host item-state updates.
- Install category/tag/retention grouping after Better Containers finishes replacing inventory methods, preserving exact stack splits in both CleanUI inventory modes.
- Raise retained (Stick) physical items above ordinary and Better Containers type-pinned items in their inventory section. Separate mixed retained/unretained stacks, keep the selected column order within each group and preserve exact selection through Host updates and release.

- Add a shared world tag catalog with custom tags and editable names, colors and native icons. Catalog and assignment editors keep drafts until Save, support reset/cancel and preserve drafts on concurrent-edit conflicts.
- Add world-wide item-type and exact-instance tag overrides with Automatic / Assign / Remove states. Keep dynamic classification and native categories intact; apply effective tags to inventory chips, filters, context profiles, warehouse views and Quartermaster rules.
- Synchronize catalog and assignments through Host authority, reject stale/inaccessible edits atomically, and preserve deleted tag identities in saved rules so includes cannot match unrelated items.

- **Fixed:** Restore the retained-item marker omitted during the organizedCategories migration. Native/CleanUI inventory details mark mixed stack headers when any instance is protected and only the protected expanded children, including legacy Stick marks; drag previews and icon grids keep their original presentation.
- **Fixed:** Read CRLF legacy category/settings files and preserve an existing vanilla-defaults classification preference, including filled fluids and explicit manual category overrides.

### 0.1.242

- **Action queue / approach:** Queue native approach preparation through one shared mechanism and resolve its route from the actor's position when the operation reaches the front. Preserve native wall/floor/multi-tile route alternatives, selected cursor state and queue-disabled movement; native vegetation, destruction and moveable cursors use the same routing layer without replacing preceding queued work. Preserve the native fishing-net placement fallback and exact destroy-target selection. A positively identified path failure drops its dependent operation while keeping unrelated work.
- **Action queue / editing:** Keep deferred approach preparation transparent to whole-operation editing and reconstruct supported pending approach intent during cancelled-queue recovery. Cancel deferred command rows through the same whole-operation boundary used by validation, so required preparation cannot be detached from its body.

### 0.1.241

- Make the container editor easier to read with a larger icon preview, container identity, an opaque background, compact appearance/sorting sections, labelled searches and explicit tag-rule state. Localize its main controls in English and Russian, explain empty search/selection/preset lists, make the tag-rule dialog opaque with a labelled search, keep the scrollbar aligned through resizing and collapse duplicate icon images while retaining their search aliases.

### 0.1.240

- **Wishlist / vehicle mechanics:** Offer replacement-part wishes only for slots with a native installation operation. Fixed parts such as the vanilla glovebox no longer offer Add to wishlist; replaceable parts remain eligible when tools or skills are missing, including modded installable gloveboxes.

### 0.1.239

- **Added:** Toolkit now classifies items for tags and storage, including fluids and recorded media, while preserving native loot categories. The separate organizedCategories mod is no longer selected.
- **Added:** Protect items from mass transfer through the inventory context menu, including vehicle supplies during Distribute Loot. Single-row transfers still work, and existing Stick marks are preserved.

### 0.1.238

- **Action queue:** Recover the remaining work from the last cancelled queue in one step. Recovery keeps reading progress and skips work that is complete or unsafe to repeat; it checks that items and targets are still available.

### 0.1.237

- **Action queue / televisions:** VHS ejection syncing early in Host no longer drops the remaining queue. The queue waits for the cassette to return and keeps native TV effects intact.
- **Action queue / TV controls:** Reorder independent VHS, playback, volume, channel and mute actions. Power and mute requirements remain in effect; an unavailable TV action is skipped while unrelated work continues.

### 0.1.236

- **Fixed:** Host workouts stop when the selected duration ends, even if the server acknowledges their start late. Equipment restoration and following actions wait until the workout is settled; the queue shows workout progress separately from server confirmation.
- **Fixed:** Preparation and equipment restoration no longer look like extra exercise time in the queue.

### 0.1.235

- **Action queue / P4:** Battery flashlights can return to their hotbar after use even when their charge or light output changed. Flashlights that transform into another item and custom mod behavior remain protected.

### 0.1.234

- **Action queue / P4:** Portable battery radios without media can return to their hotbar after use while keeping their native settings, power and sound behavior.

### 0.1.233

- **Action queue / P4:** Ordinary non-weapon items can return to their hotbar after use, alongside weapons. Devices, items that transform while used, and equipment with uncertain behavior remain protected.

### 0.1.232

- **Action queue:** Returning temporary headwear keeps the game's normal Mohawk hair behavior. If the hair or headwear changes unexpectedly, cleanup is skipped without blocking unrelated queued work.

### 0.1.231

- **Action queue:** Ordinary clothing can be restored safely after replacement, including when another item occupies its slot. The queue preserves required returns and avoids dropping items when inventory capacity is tight. Special clothing, multi-item slots and modified callbacks remain protected.

### 0.1.230

- **Action queue:** Temporary wristwatch use can finish and clean up while its alarm continues or stops naturally. Conflicting equipment slots, watch conversions and modified callbacks remain protected.

### 0.1.229

- **Action queue:** Temporary wristwatch use can be reordered when the watch is worn and held in one or both hands. Its alarm and normal hand/worn restoration are preserved; conflicting slots, ringing watches and watch conversions remain protected.

### 0.1.228

- **Action queue:** Unheld, nonringing wristwatch cleanup can be reordered while preserving its alarm settings. Table clocks, conflicting slots and modified callbacks remain protected.

### 0.1.227

- **Action queue:** Plain headwear can be restored to an empty slot after temporary use when the hairstyle is unchanged. Conflicting slots and modified callbacks remain protected.

### 0.1.226

- **Action queue:** Temporary plain headwear can be removed when the hairstyle is unchanged. Mohawks and uncertain clothing slots keep their existing handling, and cleanup avoids capacity-related item drops.

### 0.1.225

- **Action queue:** Ordinary clothing that is both held and worn can be cleaned up after queued use. Special clothing and changed mod behavior remain protected.

### 0.1.224

- **Action queue:** Items borrowed from a hand can return to their original hotbar slot after queued use. Special equipment and modified hotbar behavior remain protected.

### 0.1.223

- **Craft plans:** Recalculating a crafting plan focuses on the selected recipe and its prerequisites, while keeping material and tool alternatives and checking current supplies before crafting.

### 0.1.222

- **Action queue:** Temporary ordinary clothing can be removed and returned before the queue continues. Held items, activated equipment, special clothing and heavy-item drops remain protected.

### 0.1.221

- **Action queue:** Ordinary clothing restoration waits until the game finishes equipping it before the queue continues. Special equipment and changed mod behavior remain protected.

### 0.1.220

- **Distribution:** Storage matching now handles item tags consistently across rules while preserving explicit-item priority, category filters, broken-tool exclusions and live capacity checks.

### 0.1.219

- **Action queue:** Queued firearm racking no longer blocks unrelated borrowed tools and equipment. The active racking action and items it depends on remain protected.

### 0.1.218

- **Action queue:** Native transfers continue to batch normally when the queue is disabled, including tool returns and supported cart transfers. Cancellation still performs required cleanup, and enabling the queue does not disrupt transfers already underway.

### 0.1.217

- **Cart animation:** Fixed unwanted shifts during cart movement and transitions while preserving the character's normal stride and body pose.

### 0.1.216

- **Settings:** Update only affected consumers after Mod Options commits all controls. Shortcut and unrelated option changes no longer clear ground highlights or refresh inventory, media windows and context menus. Preserve immediate ground-disable cleanup on pause, Wishlist ground settings, tag-dependent menus and live feature switches.

### 0.1.215

- **Action queue:** Borrowed tools now return to the operation that picked them up, even when transfers are combined. Ambiguous or outdated return information is ignored.


### 0.1.214

- **Wishlist:** Multiplayer updates avoid rebuilding unchanged wishlist entries while still applying edits promptly and removing access when membership changes.

### 0.1.213

- **Action queue:** Confirmed tool returns are kept even if a later return fails or times out, so cleanup does not misidentify which items made it back.

### 0.1.212

- **Context menu editor:** Menu examples and previews are prepared only while the editor is open. Newly captured items are selected automatically; saved rules continue to apply in ordinary menus.

### 0.1.211

- **Action queue:** When a group of borrowed items returns only in part, confirmed returns are kept and missing items are not treated as returned. A failed observation cannot stop or repeat the native transfer.

### 0.1.210

- **Action queue:** Cleanup now recognizes a borrowed item only after it reaches its saved destination. Missing, rejected or ambiguous transfers are not counted as successful returns.

### 0.1.209

- **Smart Deposit:** Drag feedback updates promptly when the selection, target or inventory changes, while the actual drop still checks current storage space and item protections.

### 0.1.208

- **Action queue:** Cancelled work returns items to their original destinations without confusing different items that happen to share an ID. Conflicting or outdated return information is skipped while unrelated queued work continues.

### 0.1.207

- **Compatibility:** P4 and ordinary transfers continue to work with the selected Nick's Turn Off Fridges and Better Containers mods.
- **Action queue:** In Host, equipment and pickup actions wait for the server's result before cleanup continues. Late, failed or repeated replies no longer apply to newer actions. Native single-player behavior is unchanged.

### 0.1.206

- **Craft from storage:** Crafting plans now count recipe quantities, partial supplies and tool uses correctly across a batch, while prioritizing carried and nearby items. The game still handles walking, transfers and final recipe checks.

### 0.1.205

- **Action queue:** Delayed equipment returns stay attached to the action that borrowed the item, while required cleanup can finish even if that action is cancelled. Uncertain item ownership remains protected.

### 0.1.204

- **Action queue:** Cancelling an operation still returns borrowed items and restores masks or fitness equipment when appropriate, without disturbing unrelated queued work.

### 0.1.203

- **Automatic distribution:** Each deposit checks current container capacity. A rejected Host transfer no longer prevents items destined for other containers from moving; uncertain results still stop the haul.

### 0.1.202

- **Action queue:** Queue edits now support ordinary food that is fully consumed and replaced by one empty fluid container. Uncertain or custom replacement behavior remains protected.

### 0.1.201

- **Action queue:** Pending ordinary food can be reordered or cancelled when fully eating it creates one plain replacement item. Custom food and uncertain replacement behavior remain protected.

### 0.1.200

- **Warehouse:** Unchanged storage no longer needs a full item-list refresh; changes to contents, containers or appearance still update the list.

- **Warehouse:** Keep the complete footer above the window's resize strip, wrap longer status text and size controls and item/location rows for the active font. Resizing reserves room for both scrolling lists.

### 0.1.199

- **Changed:** Retargeted metal wheelbarrow pickup/setdown to the corrected wrist angle with a closed fist, preserving the grounded approach and accepted body/cart stance.

### 0.1.198

- **Actions window:** Completed queue rows no longer appear clickable during the brief pause before the window refreshes.
- **Drinking water:** Finishing a water drink no longer discards the rest of the queue in single-player or Host. Portions, hydration and action timing remain native; missing or changed bottles remain protected.

### 0.1.197

- **Changed:** Retargeted the metal wheelbarrow pickup and setdown clip to its closer, lower held handles while preserving the grounded approach and shallow crouch.

### 0.1.196

- **Emptying water:** Emptying a bottle no longer interrupts the queue when its volume reaches zero before the native action ends.
- **Action queue:** Pending emptying of ordinary carried clean-water containers can be reordered or cancelled. Drinking from the same bottle, mixed fluids and world or resource containers remain protected.

### 0.1.195

- The Storage Manifest warehouse now works in menu Host as well as single-player. Open it from the sidebar tools menu or the Storage Manifest notebook to search items, view their configured storage locations, and check when each location was last sampled.
- Unloaded areas retain their last-known contents. Existing single-player storage snapshots are kept until that storage is visited again.

### 0.1.194

- Pending cold food in ordinary world storage can be reordered or cancelled in single-player when it cannot keep cooking. Hot food, appliances and custom-temperature storage remain protected; Host handling is unchanged.

### 0.1.193

- Quartermaster storage sorting avoids repeated work when matching named destinations, while preserving destination priority, capacity and category/tag fallback.

### 0.1.192

- In single-player, supported items can be moved to or from bags inside nearby ordinary world storage while queued. Required pickups and walking remain in order; Host does not support this nested-storage case.

### 0.1.191

- Large quantity transfers and bulk food preparation now find reachable containers more efficiently. Confirmation still checks current contents and native transfer rules.

### 0.1.190

- The action queue and medicine indicators do less work when their displayed state has not changed or both indicators are off. Queue grouping, selection and multiplayer readings are preserved.

### 0.1.189

- **Improved:** Pending pickups, food actions and returns can be reordered when using nearby ordinary crates or shelves. Required pickups and walking stay in order; favorite items, cookable food, special containers and uncertain mod behavior remain protected.

### 0.1.188

- Inventory category and tag menus load more quickly on large inventories, while item visibility, selection and native/CleanUI behavior are preserved.

### 0.1.187

- **Changed:** Shopping-cart ground actions approach the push bar and use their own standing acquisition/release clip, preserving native cart and cargo ownership.
- **Fixed:** Metal wheelbarrow setdown no longer briefly splays the feet before blending back into the normal idle stance.
- **Changed:** Metal wheelbarrow pickup and put-down use a separate body clip matched to its grounded handles, with a closer approach between the shafts, planted feet and continuous hand contact.
- **Changed:** Metal wheelbarrows now use the shared wheelbarrow pickup, put-down, cancellation/recovery and movement presentation, including native multiplayer ownership and observer animation.

### 0.1.186

- Context menus and editor previews now handle duplicate options more consistently, while preserving distinct commands and options supplied by mods.

### 0.1.185

- Food and firearm selection menus prepare large selections more efficiently, while rechecking selected items and tools when an action starts.

### 0.1.184

- **Improved:** Ingredient-based food no longer blocks otherwise safe queued transfers between carried containers. The queue still protects uncertain capacity changes and full food replacements.

### 0.1.183

- Queue cleanup for food, fire, generator and mod actions does less repeated work while preserving delayed equipment returns and retries.

### 0.1.182

- **Improved:** Some partial portions of ingredient-based food can be reordered or cancelled while the original dish remains. Empty-container state and unsupported ingredient behavior remain protected.

### 0.1.181

- Long labels fit more consistently in the UI and Storage Manifest, including narrow columns and Unicode text.

### 0.1.180

- **Improved:** Some partial food portions can be reordered or cancelled when the original food remains and the meal leaves an empty container. Custom callbacks, evolved ingredients and full-item replacements remain protected.

### 0.1.179

- **Fixed:** Wishlist highlighting and crafting alternatives update more efficiently on large inventories while preserving mixed-stack matching, filters and vehicle-part requests.

### 0.1.178

- **Fixed:** Wishlist crafting alternatives now account for ingredients already used by a recipe, including exclusive choices and partial items or fluids.

### 0.1.177

- **Fixed:** Large filtered and quantity transfers prepare selections more quickly while still checking current items, protections and destinations when confirmed.

### 0.1.176

- **Fixed:** Filtered transfers and inventory refreshes do less repeated work on large inventories while preserving visible-item selection and native transfer checks.

### 0.1.175

- **Fixed:** Multiplayer queue acknowledgements and floor-placement cleanup no longer retain completed records unnecessarily; late results remain associated with the right player and action.

### 0.1.174

- **Fixed:** Removed three obsolete modern police separator references from the reviewed Vanilla Vehicles Animated profiles after validating and applying their existing bars template. The missing references previously produced startup errors without changing the parsed vehicles. Vehicle parameters and the single existing bars model are preserved; unknown source versions and templates or profiles provided by other mods remain untouched.

### 0.1.173

- **Fixed:** Queue hints and reordering respond more efficiently on long queues while continuing to validate current prerequisites and item dependencies.

### 0.1.172

- **Fixed:** TidyUpMeister floor returns in Host work when they begin immediately after disabling the queue.
- **Fixed:** Updated the reviewed Vanilla Vehicles Animated ranger-car bars reference; unknown versions and profiles remain untouched. Three modern police separator references remain unresolved and visible in the logs.

### 0.1.171

- **Fixed:** A new multiplayer character reapplies the local auto-drink preference after the server connection reply, so respawning with auto-drink disabled no longer leaves the character enabled while the menu shows it disabled.

### 0.1.170

- **Fixed:** In Host, a VHS taken from a backpack can be moved ahead of active shelf reading without losing the insertion or dependent playback.
- **Fixed:** Queue move/cancel capacity checks no longer call the unavailable `next()` global in the game's Kahlua runtime. Shelf returns combined with backpack pickups retain their existing capacity checks without errors while drawing or editing the queue.
- **Fixed:** Corrected reviewed Vanilla Vehicles Animated StepVan trunk decor and police-car bars references. Other mod-provided profiles remain untouched; missing police-separator templates remain unresolved and visible in the logs.

### 0.1.169

- **Fixed:** Long queues and bulk transfers update more efficiently, keeping queue controls and operation labels responsive.

### 0.1.168

- **Changed:** Item Details reads the native Mod Options values directly instead of maintaining a second configuration synchronized on Apply and main-menu entry. Existing preferences, display settings and bounded stack sorting are preserved.
- **Fixed:** Toggling loose-item highlighting no longer refreshes unrelated inventory panes, TV controls or context menus. Applying the full Toolkit options still updates the affected features.

### 0.1.167

- **Fixed:** In Host, ordinary VHS insertion keeps its pending playback when the TV state or tape removal arrives before native completion. The exact started insertion waits for correlated server completion and both effects, including with the Toolkit queue disabled; explicit cancellation and native failure still clear ordinary pending work.

### 0.1.166

- **Changed:** Container configuration now uses the same reliable save path as other Quartermaster commands, preserving access checks and conflict handling.

### 0.1.165

- **Changed:** The sport dashboard headlight button cycles off, low, high and off on successive releases. It keeps the original bulb symbol, six-dot grip and momentary press effect, with the dashboard indicator showing the beam mode. Power steps retain native commands and acknowledgement handling; selecting high does not toggle headlight power.

### 0.1.164

- **Changed:** Quartermaster's storage controls and Mod Options now stay in sync across native and Neat crafting windows, including after a cancelled haul.

### 0.1.163

- **Changed:** Context-menu editor previews now match the live menus, including grouping, scoped rules and saved preferences.

### 0.1.162

- **Fixed:** Wooden wheelbarrow pickup now requires the player to reach the actual handle position before starting the lift. A path shortened by a nearby obstacle leaves the cart on the ground instead of starting from a misaligned stance.

### 0.1.161

- **Fixed:** CleanUI now keeps each inventory drag as one transfer operation, restoring native batching while preserving capacity and multiplayer checks.

### 0.1.160

- **Changed:** The standard dashboard headlight knob uses evenly spaced off/low/high positions: low sits halfway between off and the original on position, with high at the original on position. Matching soft grey faceplate symbols replace the previous layout at every dashboard scale. Clicking retains the native power acknowledgement path and High Beams selection.

### 0.1.159

- **Changed:** Pending portions of ordinary food that leaves an empty container can be reordered or cancelled when every retained portion preserves the original food. Native portion sizes and decreasing item weight remain intact; edits that would create a replacement, near-empty remnants, custom weights and callbacks keep their protection.

### 0.1.158

- **Changed:** Wishlist row highlights now use Toolkit's shared inventory presentation boundary, removing their separate pane and CleanUI mode-switch hooks. Mixed-stack matching, full-row clipping, drag exclusions and saved settings are preserved.

### 0.1.157

- **Fixed:** Inventory search, exact categories and tag filters now match each physical item before building visible stacks. Same-name items with different individual categories no longer disappear together or satisfy different parts of one search. Category choices, selection and outgoing bulk transfers follow the resulting view in native and CleanUI inventories.

### 0.1.156

- **Changed:** The heavy Realistic Dashboard replaces its pull knob and printed label with a Polaris-style three-position headlight rocker. Its upper/lower halves step between off, low and high; distinct raised edges and recess shadows show the selection at every dashboard scale. Native headlight power commands, pending acknowledgements and external hotkey/radial changes remain authoritative.

- **Fixed:** Vehicle beam origins follow the ground projections of the current model's lamp-mask surfaces, with native normalized coordinates and per-model scale/offset. Unknown or unsupported model geometry retains upstream origins. Removed the duplicate blue headlight-switch artwork in Realistic Dashboard.

- **Fixed:** High Beams now drives the existing Realistic Dashboard lamp using its original soft artwork, dimensions and layout: green sloping rays for low and blue horizontal rays for high. Keeps warning-light fading and native power handling; the standard rotary switch cycles off/low/high with a third position and matching marking. Includes a stock-dashboard fallback.

- **Added:** Optional approximate beam geometry separates broader low beams from focused high beams and places front/reverse beam origins at the vehicle ends. Preserves upstream High Beams power/range controls, lamp colour, activation and condition scaling; can restore the original geometry.

- **Added:** Adjustable short-range light spill around working vehicle lamps, using native occlusion and cleanup when lamps turn off, lose power or leave the loaded area.
- **Changed:** With Reverse Drive Lights enabled, reverse beams default to range 12 and intensity 0.3, below native low beams (36 / 0.75). Mod Options provides weaker and original-mod presets independently of surrounding spill.

### 0.1.155

- **Changed:** Pending portions of cold food with a native cooking replacement, such as bread slices that can become toast, can be reordered or cancelled while the carried food cannot keep cooking. Original item identity, portions and cooking metadata stay intact; hot food and consumption replacements remain protected.

### 0.1.154

- **Fixed:** Better Clothing Info's main tooltip and comparison now use one measured frame for context-menu, controller and anchored placement. Its clothing details, comparison and settings remain upstream. The native per-item “No Recipes” marker is visible again and disappears when cleared.

### 0.1.153

- **Fixed:** VHS skill and recipe details now participate in native tooltip measurement and placement through the same extension boundary as planting information. Long lines and additional rows fit the tooltip background and follow its visibility. Show VHS Skills in Tooltip still supplies its catalog and translations, while its unrelated clothing suppression and background-alpha changes are avoided.

### 0.1.152

- **Changed:** Pending portions of ordinary cookable food can be reordered or cancelled once the food and its carried outer inventory are cool enough to prevent further cooking. Native cooked hunger/fullness bonuses remain intact; hot food, dangerous raw food, fertilized eggs and callback/replacement effects keep their protection.

### 0.1.151

- **Fixed:** Single-player wooden-cart emergency release starts from the last displayed held pose and finishes a short cart-only settling transition. Native instant-drop, exact cart/cargo ownership and the existing Host request remain authoritative.

### 0.1.150

- **Fixed:** Smart Deposit drag feedback and execution now use the same allocation. Items that do not fit nearby storage remain visibly rejected when other selected items can be moved. Type/category/fallback routing, protected items and native transfer actions are preserved in both inventory modes.

### 0.1.149

- **Fixed:** Distribution checks which carry containers can hold each item before reserving destination space. Items rejected by all roomy carriers no longer block later items from being sorted or push them into lower-priority overflow boxes.

### 0.1.148

- **Fixed:** Better Containers pin markers now share the actual-icon presentation used by research and planting badges. Markers follow scaled native/CleanUI icons without a separate row renderer, stay on stack headers and avoid covering other Toolkit badges; pin settings, ordering and saved data are unchanged.

### 0.1.147

- **Changed:** Pending ordinary-food actions with a captured fork or spoon use the shared queue edit contract. Safe reorder and cancellation preserve the exact selected utensil, native portion, duration and benefits; selected-tool and carried-container dependencies remain protected.

### 0.1.146

- **Changed:** Research and planting indicators now use Toolkit's shared inventory presentation in both CleanUI modes. Research availability follows native character knowledge and skills; planting information is implemented from native farming data, retaining known-season badges, growth details, crop images and saved preferences without modifying item categories.
- **Changed:** Removed the separate HasResearch and SeedSeasonIndicator mods from the selected set. Disable them in existing profiles when updating; planting settings now appear under Toolkit.

### 0.1.145

- **Changed:** Pending ordinary-food actions with any valid native portion, including EatSmart-calculated amounts, can be reordered or cancelled when their remaining-food, location and fullness dependencies permit it. Captured portions keep their original-food meaning; depleted items and required returns stay protected.

### 0.1.144

- **Fixed:** Seed Season Indicator no longer replaces inventory categories or category sorting with seasonal labels. Toolkit tags retain their normal categories; planting-season icons and detailed tooltips keep the mod's existing knowledge checks and settings.

### 0.1.143

- **Fixed:** Crafting from storage counts each physical item once when ordinary reachable containers and designated boxes overlap. The quantity limit and fetch plan share one source snapshot, so aliases cannot inflate availability or reserve the same item twice. Crafting refreshes no longer append an already accessible designated container again.
- **Fixed:** When a handcraft depends on nearby world ingredients as well as fetched storage items, the haul returns to the starting location before crafting, restoring access to those original ingredients.

### 0.1.142

- **Changed:** EatSmart menu goals use short English/Russian outcome labels, with the estimated percentage of remaining food in parentheses. Numeric targets remain in tooltips beside existing unavailable reasons; native portions, settings and callbacks are preserved.

### 0.1.141

- **Changed:** Ordinary pending food portions use the shared queue edit model, allowing legal same-item reorder and cancellation while retaining native original-food fractions. Exact pickup, remaining-food and fullness requirements protect later actions; consuming a whole item cannot precede a dependent portion or return.
- **Fixed:** Food and nutritious drinks share the character's fullness dependency. Unknown food callbacks, cooking/replacement effects and required equipment remain protected; projected consumption never grants extra container capacity or replays native effects.

### 0.1.140

- **Changed:** A wooden wheelbarrow held against an obstacle uses a planted pushing stance with staggered feet, a slight forward body lean and smooth contact/release blends. The same pose is available to other players through the existing cart synchronization.

### 0.1.139

- **Fixed:** Quartermaster distribution respects organizedCategories' enabled Stick protection. Quantity transfers preserve the original selection's intent before filtering or limiting items, so a mixed selection reduced to one item cannot bypass Stick. Deliberate single-row/stack transfers and live Stick opt-out retain their existing behavior.

### 0.1.138

- **Added:** Close an open door from the occupied seat through the vehicle radial menu (`V`) or a dashboard button. The radial uses the selected blue-door icon with a red closing arrow and artwork inset within its 64x64 canvas. The dashboard uses the native door pictogram. The filled, rounded dashboard button matches the size and hover opacity of Realistic Dashboard seat/sleep shortcuts on driver and passenger panels; it is ochre when available and grey when closed or pending. Uses the native door action and synchronization without leaving or switching seats.

### 0.1.137

- **Fixed:** Quartermaster skips matching containers that cannot accept an item while planning the haul, so a restricted or unavailable destination no longer hides the next suitable box. Explicit-item precedence, priority and planned capacity are retained; transfers still recheck the destination when executed.

### 0.1.136

- **Changed:** Toolkit now owns Container Capacity Indicator and Item Details: capacity bars, magazine segments, expanded item values and bounded stack sorting share one presentation boundary for CleanUI and native inventories. Removed both separate Workshop mods from the selected set; existing display/sort preferences are retained.
- **Fixed:** Capacity indicators follow actual scaled or texture-sized icons, and a dirty inventory redraw retains the physical Shift-selection anchor while reordering an expanded stack. Expanded food details no longer overlap Better Containers freshness percentages.

### 0.1.135

- **Changed:** Pending clean-water drinking and single-item transfers between carried containers use the shared queue edit model. Legal return/pickup orders may change the final container; removing a pickup required by a later drink remains blocked.
- **Fixed:** Modeled queue edits retain a separate capacity check using full current item weights. Native SP drink endpoints and Host consumption uncertainty are preserved; edits do not reserve future resources, alter portions or replay native effects.

### 0.1.134

- **Changed:** Wooden-wheelbarrow standing pivots use broader authored leading/following steps with modest weight transfer. The lateral stride and root-motion budget increase together, reducing foot cadence while retaining turn speed, hand grip and wheel support. Other cart types and fast gait clips retain their existing selection.

### 0.1.133

- **Fixed:** Host presets save and synchronize categories, items and tag rules as one complete snapshot, preserving existing preset identities during automatic migration. Late replies cannot restore older state, and open preset editors keep a coherent draft until save/reopen.
- **Fixed:** Storage discovery no longer rewrites container data while removing obsolete preset links. The Host container editor excludes unresolved links from its selection and cleans them through ordinary Save; SP retains world links absent from the local preset library.

### 0.1.132

- **Fixed:** Pasting container sorting settings saves categories, items, preset links, priority and tag rules together through the editor's authority checks. Stale or denied pastes leave the destination unchanged; its name, icon and colour are preserved. Removed the separate client publication of container data.

### 0.1.131

- **Changed:** Bulk clothing, electronics and battery menus share one native recipe lookup per selected item and one reachable-container snapshot per menu build. Each command retains its own first viable recipe, exact selected items and toggle; clicking still revalidates inputs and tools before queuing native actions.


### 0.1.130

- **Changed:** Pending volume, channel and microphone settings for a fixed world radio/TV can be reordered or cancelled even when they share a device. Native commands still apply each effect; the chosen order may deliberately change the final setting. Power, playback and unverified dependencies remain protected.
- **Added:** A shared versioned resource-effect contract checks the proposed queue and its downstream prerequisites. Unsupported contracts retain conservative protection, with separate required-state, resource, capacity and unknown-effect explanations.
- **Fixed:** Queue commands revalidate current ownership, operation members, generation, conditions and callbacks immediately before changing the queue, rejecting stale UI decisions without removing work.

### 0.1.129

- **Fixed:** Toolkit refreshes dependent features once after Mod Options applies all new values. Removed early per-option notifications that repeated refreshes with stale or partially applied settings; the highlight hotkey still takes effect immediately.

### 0.1.128

- **Changed:** Canceling a wholly unstarted operation with the verified native no-effect cancellation handler no longer treats shared resources with preceding work as a conflict. Dependencies of following operations, required cleanup, started work and custom cancellation handlers remain protected.

### 0.1.127

- **Added:** The first sorting tag selected in the container editor fills empty name, icon and colour fields from that tag. An exact item supplies its own icon and its primary tag's colour, leaving the name empty. Existing values and subsequent manual edits are preserved; later selections do not change the suggestion.

### 0.1.126

- **Added:** Active reading can be dragged below waiting operations, preserving their order and continuing from saved pages before returning the book to its original container.
- **Changed:** Reviewed world-TV VHS insertion supports queue edits with exact tape/device dependencies. TV power, insertion and playback retain their required order; shelf-reading moves check capacity without relying on future freed space.
- **Fixed:** In Host, VHS insertion promoted above reading tolerates its expected media/tape replication arriving before native completion, then waits for the confirmed result before advancing. After native completion, unavailable media or a bounded replication timeout skips linked playback while retaining independent reading; an unconfirmed active action retains native cancellation.

### 0.1.125

- **Changed:** World containers have one **Configure container...** editor for sorting, name, icon and colour. It reuses Better Containers' existing appearance data and icon catalogue; supported container menus no longer offer separate rename/customize paths. Bags keep their existing controls.
- **Changed:** The editor saves sorting selections, tag rules and appearance together after the same authority checks. Cancel leaves all fields unchanged; existing per-player/global Better Containers appearance is retained.

### 0.1.124

- **Changed:** Quartermaster prepares its item/tag catalog once per editor window and shares it with rule previews. Search and selection filter prepared rows instead of rescanning every loaded item; reopening refreshes the catalog. Exact picks, partial-category rules and saved categories from missing mods retain their meaning.

### 0.1.123

- **Changed:** Wishlist and crafting-plan buttons share one owner for native crafting rows and Neat Crafting footers. Creation, visibility and reserved space no longer depend on nested layout hooks; action behavior, button order and embedded-plan controls are preserved.

### 0.1.122

- **Fixed:** Better Containers pin markers now follow the inventory's rendered rows, including hidden CleanUI equipment and expanded stacks. Toolkit draws the markers directly while BC retains pin settings, menus and assets; removed the global pane swap used to install BC's separate row renderer.

### 0.1.121

- **Fixed:** Restored the reviewed Project Cook 1.4.10 action-queue integration, including batch completion and automatic dish returns. The new return producer keeps its operation ownership; changed configuration helpers remain protected.

### 0.1.120

- **Changed:** Quartermaster's owned editor now creates and handles its tag controls directly. Removed per-window method replacements for layout, filtering and controller navigation while preserving exact categories, tag rules and Save behavior.

### 0.1.119

- **Fixed:** Inventory selection follows visible rows after refresh, filtering and sorting, including hidden equipment and expanded stacks beyond the render limit. Whole-stack selections remain groups across repeated refreshes instead of becoming a single item; selection and Shift anchors share one row projection.

### 0.1.118

- **Added:** Fitness requests show exercise-specific labels and elapsed workout time in the action queue. Waiting workouts can be reordered or canceled before preparation.
- **Fixed:** Workout timers start when exercise begins. Natural endings and queue cancellation retain independent actions and restore exact carried equipment even after closing the fitness window; Host waits for the authoritative stop before advancing.

### 0.1.117

- **Fixed:** Item Details sorting keeps the Shift-selection anchor on the same visible item or group when equipped rows are hidden. Item Details and Better Containers now share row mapping for collapsed equipment, virtual stack headers and clipped stacks.

### 0.1.116

- **Changed:** Quartermaster exposes distant storage only during crafting-panel container refreshes for the requesting player. Removed the render-time global availability window; ordinary inventory queries and fallback crafting keep their normal containers, while ingredients still travel through the existing physical haul.

### 0.1.115

- **Changed:** With item tags enabled, Quartermaster category and tag selections exclude broken tools, including carpentry tools. Explicit item assignments can still collect them.
- **Fixed:** The `drug` tag uses the native pill icon instead of a suture needle.

### 0.1.114

- **Fixed:** Tag choices and previews use organizedCategories inventory categories while preserving native loot categories. Quartermaster prepares item categories directly before sorting, inspecting container contents and recording the storage manifest, removing dependence on prior inventory-pane refreshes or external wrappers.

### 0.1.113

- **Fixed:** `Distribute Loot` remains available when right-clicking an item in the inventory or a worn bag, even when its toolbar button is visible. Explicit menu-profile hiding remains respected.

### 0.1.112

- **Fixed:** Walking no longer loses the queued action after an item finishes transferring from a carried bag. Belt attachment, drinking and other follow-up actions retain their native movement and cancellation rules.

### 0.1.111

- **Fixed:** Grab and Grab One work when organizedCategories and Tidy Up Meister are loaded. The compatibility guard now uses the shared closure check instead of calling a removed helper before the pickup starts.

### 0.1.110

- **Changed:** Quartermaster's owned editor and clipboard save complete container designations directly, without callback interception or temporarily replacing the clipboard. Native fields are published together after any tag-rule acceptance; existing save data and authorization are preserved.
- **Fixed:** Copy/paste preserves preset generations, preventing a copied link from silently attaching to a deleted-and-recreated preset with the same name.

### 0.1.109

- **Fixed:** Inspecting clothing from storage uses the item delivered to the player's inventory in Host/multiplayer, keeping the inspection window open after transfer. Delayed cart deliveries get a bounded wait; carried-item and single-player inspection retain the native window.

### 0.1.108

- **Fixed:** The action queue window remembers each local player's moved position when the native queue is replaced or disappears during the current game session.

### 0.1.107

- **Changed:** E picks up the nearest reachable cart or puts down the held cart. Accepted cart actions take priority over doors and windows for that key press; ordinary Interact remains available when no cart action starts. The old V default migrates once, preserving other custom bindings.

### 0.1.106

- **Changed:** Quartermaster preset commands use owned storage directly, saving presets and tag rules together without replacing global functions or publishing temporary drafts. Existing saved formats, legacy import and multiplayer commands are preserved; the unused duplicate parser is removed.
- **Fixed:** The multiplayer startup retry waits for both preset data and enabled tag rules, matching the sorting readiness check.

### 0.1.105

- **Fixed:** Waiting native drinks from independent inventory bottles can be cancelled or reordered, including verified SaucedCarts wrappers. Clean-water backpack operations retain conservative capacity checks. Active drinking, shared bottles and unknown callbacks remain protected; vanilla portion calculations are unchanged.

### 0.1.104

- **Changed:** Quartermaster is included in Toolkit with its storage designations, distribution, Manifest and crafting integration. Disable the separate Workshop mod when updating; existing assignments, options and presets keep their identifiers and formats.
- **Changed:** Container tag rules pass directly to sorting instead of temporarily replacing item categories. Craft-window layout and action-queue handoffs are integrated with the owned implementation.

### 0.1.103

- Register bounded cart locomotion and interaction snapshots for native multiplayer variable synchronization; every client renders cart poses locally.
- Align the final wooden wheelbarrow pickup approach with the center between its handles.

### 0.1.102

- **Fixed:** An updated Project Cook interface no longer prevents TidyUpMeister from preserving explicit equipment choices. Independently verified recipe modifiers load before compatibility snapshots; changed cooking interfaces and unknown modifiers remain protected.

### 0.1.101

- **Fixed:** Queue transfer controls recognize Better Containers 42.21 and its new stale-vehicle helper. Modified helpers remain protected, and transfers into stale vehicle containers retain the upstream rejection.

### 0.1.100

- **Changed:** Wishlist uses Toolkit's shared button styling and inventory-class integration, removing duplicate standalone paths while preserving existing controls and highlights when CleanUI switches views.
- **Fixed:** Better Containers pins remain first within their search and equipment sections across native, CleanUI and organizedCategories inventory views, preserving selection and the chosen column order. Added under this existing version label in `2dd301c`.

### 0.1.99

- **Fixed:** Wishlist, tag-rule, context-menu and craft-chain labels share Unicode-safe truncation. Long labels preserve whole characters in the game's native string format, and very narrow columns no longer show an overflowing ellipsis.

### 0.1.98

- **Fixed:** Closing the context-menu editor or tag-rule picker releases text-entry focus and its open dropdown, including when the feature is disabled or settings cannot be saved.
- **Fixed:** Window cleanup, including Wishlist, leaves another control's shared dropdown open.

### 0.1.97

- **Changed:** Audited TidyUpMeister cleanup of temporarily held items uses shared native completion, preserving empty hands, exact inventory returns and explicit equipment intent. Clothing, hotbar, heavy items and unverified callbacks retain their existing completion path.

### 0.1.96

- **Changed:** Wishlist sharing now searches and selects online players instead of accepting typed usernames. Existing offline members keep their access.

### 0.1.95

- **Fixed:** Server medicine throttles discard expired player entries, and Wishlist refreshes release disconnected players' snapshots and request buckets without relying on weak tables unsupported by Kahlua.

### 0.1.94

- **Fixed:** TidyUpMeister can return borrowed floor items in Host after the network replaces their inventory reference, preserving exact item identity, original placement and explicit pickup intent with the queue enabled or disabled.
- **Changed:** Audited TidyUpMeister hand and activation restores use shared native completion, preserving protected mixed-session cleanup. Equipment slot and floor placement fields are checked before granting queue permissions.

### 0.1.93

- **Changed:** Audited TidyUpMeister inventory returns retain their queue contracts after approved late transfer hooks and use shared native completion ownership, preserving exact destinations, explicit pickup/equipment intent and the unsupported-engine fallback.

### 0.1.92

- **Changed:** Audited medical expansion uses shared native completion ownership, retaining exact child treatment/resource proofs, bare-hands ordering and the unsupported-engine fallback.

### 0.1.91

- **Fixed:** Prepared mods and developer ZIPs retain the common/version animation and action-group directories required by native Host loading, avoiding missing-directory errors that the test snapshots previously masked.

### 0.1.90

- **Changed:** Generator repair chains use shared native completion ownership while preserving exact repair effects, continuation guards and the unsupported-engine fallback.

### 0.1.89

- **Changed:** Campfire kindling retries use the shared native completion boundary while retaining exact child validation and retry-before-tool-return ordering. Unsupported engines keep the existing completion fallback.

### 0.1.88

- **Fixed:** Context-menu preferences use alternating checked snapshots with readback verification, retain the legacy INI for import and refuse stale writes. Failed loads cannot overwrite saved settings; failed preference edits roll back without reporting success. Reopening the editor retries in the same profile object, and storage failure leaves ordinary menus usable.

### 0.1.87

- **Fixed:** Fullness no longer silently cancels water drinking after a backpack transfer. Empty containers remain invalid; nutritious drinks keep their native fullness restriction. Applies in single-player and Host, with or without the Toolkit queue.

### 0.1.86

- **Fixed:** Wishlist and named inventory tag filters refuse writes when the game cannot open/read/close their existing stores. Fresh empty slots initialize safely and failed loads retry without caching an empty replacement; Wishlist directory creation never truncates an existing slot.

### 0.1.85

- **Fixed:** Single-player Quartermaster presets and Toolkit tag rules save as one verified snapshot, alternating between two files. Interrupted or short writes retain the previous coherent pair; failed verification forces a fresh read before another save. Existing global files import automatically and remain untouched.
- **Fixed:** Preset snapshots preserve native generation, revision, creator and item full types across restarts. Strict parsing rejects malformed or trailing data; string quoting preserves backslashes, Unicode and control characters in the game's Lua runtime.

### 0.1.84

- **Fixed:** Server-side cart unequip and broken-cart drop finish without accessing the client action queue and return a Boolean based on the authoritative item result.

- **Fixed:** Server cart pickup reconstructs the selected action without querying client render models.
- **Fixed:** Cart pickup retains the constructor field names required by native multiplayer serialization, so Host/server actions receive the cart coordinates and ID for every cart type.
- **Fixed:** Repeated wooden-wheelbarrow pickup uses fractional stance distance rather than the integer-only distance overload, avoiding an unnecessary zero-length path and cancelled pickup.

- **Fixed:** Shopping carts and metal wheelbarrows approach an accessible adjacent tile before ground pickup when out of reach. Native pickup/equip, cargo and the wooden-wheelbarrow stance are preserved.

### 0.1.83

- **Fixed:** Quartermaster waits for both its presets and Toolkit tag rules before multiplayer sorting, and requests both again through its existing gather retry when either is missing. Disabling tags retains native readiness.
- **Fixed:** Failed single-player tag-rule reads no longer publish an empty cache or allow linked native preset changes before loading succeeds. Readers/writers close on exceptions; serialization finishes before opening the existing file for overwrite.

### 0.1.82

- **Added:** Wishlist requests for compatible vehicle parts from the mechanics window. All compatible variants of the requested vehicle class are highlighted in inventories and mechanics, with combined carried counts.
- **Changed:** Item context menus and the catalog switch between adding and removing requests. Compatible vehicle groups have their own removal actions, preserving separate exact-item requests and the selected list.

### 0.1.81

- **Fixed:** Better Generator Info queue integration accepts its reviewed source in the game as well as the test runtime. Source checks now share UTF16 normalization, bounded reads and reader cleanup across compatibility, fire, generator and medical adapters; changed or unverified sources remain protected.

### 0.1.80

- **Fixed:** Verified native crafting UI batches skip an exhausted pool of selected one-use items before the next craft starts, preserving tool cleanup and independent queued actions. A sufficient remaining pool continues normally.

### 0.1.79

- **Fixed:** Shared transfer guards preserve existing completion callbacks and their arguments. Reapplying the guard retains native stop provenance without granting unknown callbacks queue permissions.

### 0.1.78

- **Fixed:** Bulk clothing cutting includes belts, eligible holsters and empty bandoliers through the native recipe, including mixed selections with clothing. Native tools, outputs and protected-item checks are preserved.

### 0.1.77

- **Fixed:** Clicking inventory items during transfers follows the pressed item across row changes and stack sorting instead of selecting the replacement row on mouse release. Rapid clicks on different items no longer trigger a double-click action after a transfer.

### 0.1.75

- **Changed:** Lemongrass displays the native cooldown instead of estimating its maximum duration. Removed the separate Lua countdown and food-action hooks; unsupported readings hide only this indicator.

### 0.1.73

- **Added:** Authored wooden-wheelbarrow pickup and setdown clips, including the SaucedCarts setdown hotkey, cancellation recovery and exact world/held-item handoffs.
- **Fixed:** Brief transitions from Run/Sprint to walking retain cart momentum for smooth, cargo-dependent braking.
- **Changed:** Consolidated the cart integration with the current queue and shared Wishlist changes; remote cart-pose reconstruction and the remaining visual cases stay open.

### 0.1.72

- **Fixed:** Automatic batch crafting keeps automatic material selection without the B42.21 Java queued-item accounting exceptions. Manual selection and native multiplayer constructor fields are preserved.

### 0.1.71

- **Fixed:** Native crafting UI actions remain supported when Quartermaster or P4 wraps layout and craft-button entry points. Neat accepts only the two source-verified Quartermaster UI wrappers; completion, cancellation and their helpers retain identity guards.
- **Fixed:** Project Cook batch crafting releases its per-action busy counter after every completed craft, so its window becomes available again when the batch ends.

### 0.1.70

- **Fixed:** Before a queued manual craft starts, a missing selected input cancels only its operation and preserves safe tool returns and independent follow-up work. Started crafts and unknown callbacks keep their existing safeguards.

### 0.1.69

- **Fixed:** Queue reset and clear revoke pending callbacks through the shared native cancellation boundary, including after Quartermaster reloads its saved reset wrapper. Clearing only a command's generated actions preserves its parent and valid continuations.

### 0.1.68

- **Fixed:** A completed multiplayer fire ignition waits for its correlated server outcome before cancellation cleanup, preserving the original fuel container and queued follow-up actions.

### 0.1.67

- **Fixed:** Queue behavior lookup evaluates only handlers registered for an action's type; an unrelated handler failure no longer disables other families. Matching errors and ambiguous contracts still deny control.
- **Changed:** Move, cancellation and priority checks share lazy analysis within one decision and refresh resources and helper validation on the next decision.

### 0.1.65

- **Changed:** Wishlist is included in Toolkit, with one ground-item scanner and sidebar entry. Existing lists and settings retain their identifiers and format. Remove the old Wishlist mod folder and Mod ID when updating; keep its saved data.


### 0.1.61

- **Changed:** Added cargo-dependent cart acceleration/steering, distinct shopping-cart and wheelbarrow turns, and rolling wheel contact.
- **Changed:** Refined the wooden wheelbarrow's anchored grip, natural Walk/Run/Sprint legs, 7-degree turn lean, backward steps and forward/reverse transitions.
- **Fixed:** Smoothed heavy-item braking and the final return to the standing grip, preserving immediate input interruption and hand contact.
- **Note:** Remote cart-pose reconstruction, stationary turns and natural pickup/put-down remain unfinished; these local animation changes do not establish multiplayer equivalence.

### 0.1.58

- **Fixed:** Preserve the verified SP transfer chain when Quartermaster Manifest and SaucedCarts are both enabled.
- **Added:** Guarded native inventory bandaging, including carried-bag pickups, with exact selected items and self-treatment targets.
- **Added:** MiniHealthPlus bandage replacement is one queue operation across removal, pickup and application. Cancellation preserves completed effects and borrowed supplies; lost future materials stop replacement before removing the current bandage.

### 0.1.57

- **Fixed:** First drops of ready-made and handmade splints enqueue treatment with the exact dropped supplies, preserving native clinical restrictions and earlier handlers.
- **Added:** Guarded MiniHealthPlus treatment queue operations with a stable doctor/patient, cancellation and reordering. Bandage replacement and direct inventory-menu treatment remain protected.
- **Fixed:** Preserved reviewed container-getter chains after Quartermaster installs its crafting wrapper; active remote-storage availability scans remain protected.

### 0.1.56

- **Fixed:** Planting inputs such as sunflower seeds, potatoes and herbs gain Farming/Seed tags while preserving their food/medical roles; empty seed packets keep Farming without Seed. Roles come from native crop definitions and seed-packet recipes.
- **Fixed:** Inventory filters, previews and Quartermaster tag rules match individual items, including mixed-category stacks; unrelated items sharing a category or display name are not included. Partial-category tag selections use stable rules across UI languages; manual Quartermaster category/item selections remain additive.

### [0.1.55](https://github.com/AlexRedby/pz-survivor-toolkit/commit/7755743)

- **Added:** Native icons for all 209 defined tags, with shared caliber pictograms and a generic icon for custom categories.
- **Fixed:** Completed known installed category mappings, including the exact `FurnitureDoor` alias; preserved existing exact-category filters after semantic tags are added.
- **Added:** An explicit-source category coverage checker.

### [0.1.54](https://github.com/AlexRedby/pz-survivor-toolkit/commit/e689236)

- **Added:** Combined all/any tag filters with exclusions, grouped search, match previews and named local saved filters.
- **Added:** Persistent Quartermaster container/preset tag rules with server validation, stale-write rejection and peer synchronization; manual selections remain additive.

### [0.1.53](https://github.com/AlexRedby/pz-survivor-toolkit/commit/72b97cdba2399950e24bc76ab9d048519c560eef)

- **Added:** Native pictograms and consistent item-family colours for item tags, including Quartermaster tag choices and inventory chips.
- **Changed:** Combined tag visuals with the medical queue operations from the parallel 0.1.52 snapshot.

### [0.1.52](https://github.com/AlexRedby/pz-survivor-toolkit/commit/7e406a542f4ceff7ea17cba3c7e3eeab8b9836c0)

- **Added:** Localized item tags derived from organizedCategories, inventory tag chips/filters and tag-based Quartermaster selection while preserving exact legacy category IDs.
- **Added:** Guarded native medical queue operations with doctor/patient and wound identity, independent treatment reordering, supported active cancellation and borrowed-tool returns. [Medical source](https://github.com/AlexRedby/pz-survivor-toolkit/commit/1ea939076d6c96be6c1204c0f213486f435a585b).
- **Note:** The tag and medical changes used the same version label on parallel branches; their combined snapshot is 0.1.53.

### [0.1.51](https://github.com/AlexRedby/pz-survivor-toolkit/commit/cc2fb6744d857b23406c7bb43c70798c6447d5ae)

- **Added:** Capacity-aware reordering and cancellation of independent carried-cart transfers, including cart-to-cart routes; shared cargo and in-flight multiplayer transfers remain protected.
- **Changed:** Expanded generator fuel/pickup and fire-operation compatibility with reviewed equipment helpers; holding a cart retains conservative controls.

### [0.1.50](https://github.com/AlexRedby/pz-survivor-toolkit/commit/f2072566509dd919ab5a16adeebcd27d1baa157b)

- **Added:** Queue-aware Better Generator Info connection and power controls, preserving dependencies between shared power areas and buildings.

### [0.1.49](https://github.com/AlexRedby/pz-survivor-toolkit/commit/88590522d1d0dcad9af8bd99bdcfbe13c9eb8634)

- **Fixed:** Kept queued washing/drying attached to the correct live clothing and towel IDs when multiplayer replaces item objects.
- **Fixed:** Skipped returns of already-consumed fire inputs without losing borrowed tools or unrelated queued work.

### [0.1.48](https://github.com/AlexRedby/pz-survivor-toolkit/commit/a083a49a530d4f9eee6c499804d36e08fe161986)

- **Added:** Queued opening and eating for native OpenCannedFood/OpenCannedFood2 recipes, linking full/half/quarter portions to the exact created food item.
- **Fixed:** Prevented late or duplicate results from restarting cancelled eating or consuming unrelated food.
- **Fixed:** Released completed operation records and closed crafting UI owners/listeners instead of retaining them indefinitely.

### [0.1.47](https://github.com/AlexRedby/pz-survivor-toolkit/commit/f26fa4fc610f2842682fdf2ff91d8cd71fd0bee2)

- **Added:** Half and quarter portions for selected-food batches.
- **Changed:** Allowed independent washing and towel-drying operations to move or cancel safely; active native effects and resource use finish before cancellation of later steps.

### [0.1.46](https://github.com/AlexRedby/pz-survivor-toolkit/commit/70513065c473f762a2f61b0f0c26eb521aedac65)

- **Changed:** Matched cart body/hand animation speeds and transitions, and added load-dependent walking turns. Running/sprinting keep native steering; releasing the cart restores ordinary handling.

### [0.1.45](https://github.com/AlexRedby/pz-survivor-toolkit/commit/3bcc56fcab6c8b916fe18759cf38e511c7f686ce)

- **Changed:** Restricted shopping-cart spawns to appropriate retail/warehouse surroundings while retaining wheelbarrows around farm/shed storage. Existing carts and saved spawn decisions are preserved.

### [0.1.44](https://github.com/AlexRedby/pz-survivor-toolkit/commit/2b5d89843512e34e5e50048918189302fcad2d42)

- **Changed:** Combined the guarded cart queue controls and the unsupported-resource inspection fix from the parallel 0.1.43 snapshots.

### [0.1.43](https://github.com/AlexRedby/pz-survivor-toolkit/commit/8a6a28c437ba2dbe7f7856f9bc9fe48316a2e47b)

- **Added:** Guarded queue controls for carried-cart transfers and native single-player cart returns.
- **Fixed:** Restored recursive single-player generator repair across native completion/cleanup boundaries.
- **Fixed:** Stopped unsupported craft/repair inspection from emitting caught-assertion errors; unknown resources remain protected. [Inspection fix](https://github.com/AlexRedby/pz-survivor-toolkit/commit/ae3cb58d62855f5703d6ed353e2a5670f37e8a17).

### [0.1.42](https://github.com/AlexRedby/pz-survivor-toolkit/commit/6bc32bcf69ebe6275f24a831161ab94054547c82)

- **Changed:** Combined queued bulk eating with the Item Details and cart-equipment fixes from the parallel 0.1.41 histories.

### [0.1.41](https://github.com/AlexRedby/pz-survivor-toolkit/commit/8f6c44dcac8535d85278a4977879667ddf5e00de)

- **Added:** Eat selected batches for eligible ready-to-eat food, with exact item ownership, favourite-item exclusion and independent cancellation.
- **Changed:** A parallel snapshot combined the Item Details and cart-equipment fixes from 0.1.40. Both histories were combined in 0.1.42. [Integration source](https://github.com/AlexRedby/pz-survivor-toolkit/commit/ce52f5537cb897a88a8faebeeb68356dc1b02370).

### [0.1.40](https://github.com/AlexRedby/pz-survivor-toolkit/commit/433ef33fab238496318178b547c7d97a09b2c3fa)

- **Fixed:** Restored Item Details condition display/sorting for organizedCategories vehicle parts and preserved every item beyond the configured sorted prefix of large stacks.
- **Fixed:** Cleared stale cart hand slots after Tidy Up Meister cancellation and recognized server-completed multiplayer cart pickup/equip. [Cart fix](https://github.com/AlexRedby/pz-survivor-toolkit/commit/8aa02a9cebf16ae6d762ecb02622599b3c65167b).

### [0.1.39](https://github.com/AlexRedby/pz-survivor-toolkit/commit/a28ad9ccf454c9406c6977f2b3b6f083cc0a612a)

- **Fixed:** World-electronics dismantling no longer discards following work when multiplayer removes the target before the action completes.
- **Fixed:** Deduplicated the same physical vehicle part exposed through both proximity and real containers. [Vehicle fix](https://github.com/AlexRedby/pz-survivor-toolkit/commit/74b924028af5b4380a29d23a7feb7b5817024801).

### [0.1.38](https://github.com/AlexRedby/pz-survivor-toolkit/commit/02593124e27b4e184b334da1b8f914d963ee86be)

- **Added:** Guarded generator and camping/BBQ/fireplace fuel/lighting queue operations, including recursive generator repair, cancellation and borrowed-tool returns.

### [0.1.37](https://github.com/AlexRedby/pz-survivor-toolkit/commit/4a7c270d676ea243394d6172589fdcca7c21f57a)

- **Fixed:** Initialized SaucedCarts drop, unequip and forced-drop safety hooks on dedicated servers, preserving worn-cart cargo and preventing stale hand references from duplicating a ground cart.

### [0.1.36](https://github.com/AlexRedby/pz-survivor-toolkit/commit/ade2c97fc9d04823e694f6a0f1a4ee4e3c9b4581)

- **Added:** Independent transfers through nested carried bags with capacity checks across destination ancestors.
- **Changed:** Single-player capacity checks can account for space freed by a required earlier pickup; multiplayer and unknown capacity effects remain conservative.

### [0.1.35](https://github.com/AlexRedby/pz-survivor-toolkit/commit/ca7efdeb1165527f4254279f9e32304ef737f627)

- **Added:** Reordering/cancellation of independent carried-bag transfers when the proposed order fits available capacity.
- **Fixed:** Kept mixed Tidy Up Meister returns attached to the correct operation while preserving shared equipment cleanup.

### [0.1.34](https://github.com/AlexRedby/pz-survivor-toolkit/commit/c5e33f53e6216239a0458ceb3c4bfac5ba5b623a)

- **Changed:** Expanded safe queue controls to known future craft inputs and supported WashFix, Neat Equipment, Tidy Up Meister and Project Cook continuations; unknown callbacks retain protected controls.
- **Changed:** Stove power requests take priority at safe boundaries, preserve reading and revalidate the desired state instead of toggling twice.
- **Added:** Localized presentation for native action families, separate from their movement/cancellation permissions.

### [0.1.33](https://github.com/AlexRedby/pz-survivor-toolkit/commit/3a3675767f2b0ebe153a537f93030f1b4b0c0442)

- **Added:** Queued burnt/smashed vehicle dismantling without interrupting prior work, with tools/targets rechecked when execution begins.

### [0.1.32](https://github.com/AlexRedby/pz-survivor-toolkit/commit/ae35a65595b0f55a3793125cbc0645e06d62379a)

- **Fixed:** Vehicle refuelling and siphoning select containers and calculate amounts when their turn begins, allowing repeated requests to use the next eligible container without dropping later work.

### [0.1.31](https://github.com/AlexRedby/pz-survivor-toolkit/commit/6f4a3eb5be4f990c39f739cd1bbfe89c10d9d778)

- **Changed:** Grouped native/Neat multicraft and legacy Craft All batches with meaningful progress and cancellation of future continuations.
- **Fixed:** Appliance controls no longer discard unrelated queued work; approach and target validation are deferred until execution.

### [0.1.30](https://github.com/AlexRedby/pz-survivor-toolkit/commit/f7de4db558b526e0fe55e4e2457230016af33a2f)

- **Added:** Safe multiplayer construction interruption/resumption with server acknowledgements from Java Patches 0.1.3; completed builds are never replayed.
- **Changed:** Allowed waiting item repair to cross independent work while protecting matching future donors and shared dependencies.

### [0.1.29](https://github.com/AlexRedby/pz-survivor-toolkit/commit/b3eef8a4b957300e30e7c5f285e02a0bd6694e93)

- **Added:** Supported active operation cancellation and independent native/Neat handcraft reordering, preserving completed results and eligible borrowed-item returns.
- **Fixed:** Sidebar icons no longer intercept native Cooking flyout clicks. [Sidebar fix](https://github.com/AlexRedby/pz-survivor-toolkit/commit/2bfa133af39afda263fe67c1754cef87da460121).

### [0.1.28](https://github.com/AlexRedby/pz-survivor-toolkit/commit/c7cc5f17a49fa95d2bfe483e1c52006b13d6a47c)

- **Added:** Prerequisite crafting plans for native and Neat Crafting: reachable-stock accounting, reusable tools, intermediate chains, material choices and queueing as one operation.
- **Changed:** Combined crafting plans with whole-operation queue controls and the compact sidebar. This is the first retained source snapshot of the planner; the older README also calls it 0.1.27.

### 0.1.27 (documented label)

The older README associates prerequisite crafting with this label, but no separate 0.1.27 metadata snapshot is retained. See [0.1.28](#0128) for the committed planner changes.

### [0.1.26](https://github.com/AlexRedby/pz-survivor-toolkit/commit/07bbc747bc18a5fa0acf1a35762ea61048f2d773)

- **Changed:** Improved EN/RU task labels and target headings, preserving operation titles during preparation and returns.
- **Changed:** Extended whole-operation cancellation and deferred world-action preparation. [Operation source](https://github.com/AlexRedby/pz-survivor-toolkit/commit/2d2175936d7a1f32874552630148a9d4cc923a9d).
- **Changed:** Replaced sidebar squares with compact flashlight/tools icons, settings shortcuts and matching window controls. [Sidebar source](https://github.com/AlexRedby/pz-survivor-toolkit/commit/9c0dcb22e6444ccf7b289ac712c7b3bc9c413dac).

### [0.1.25](https://github.com/AlexRedby/pz-survivor-toolkit/commit/17aac2f10643ca5c8999df8048df3b36615951f6)

- **Added:** Collapsible operation groups with expandable native steps and whole-operation dragging/cancellation.
- **Fixed:** Prevented unsafe movement across shared world targets and dependent preparation/return steps.

### [0.1.24](https://github.com/AlexRedby/pz-survivor-toolkit/commit/a88007511440e3ec01857c98ab12eaa525191231)

- **Changed:** Ordered common context-menu actions by purpose and context, while preserving stable ties, unknown commands, manual placements and native selectors.

### [0.1.23](https://github.com/AlexRedby/pz-survivor-toolkit/commit/ec25437cf747e0bde37c877329687f12acc83b8d)

- **Fixed:** Removed exact repeated context-menu commands and duplicate bulk entries while preserving different targets, arguments and mod metadata.

### [0.1.22](https://github.com/AlexRedby/pz-survivor-toolkit/commit/d539d45b8eabc3a5d17654c181c8b0e6caf41de0)

- **Added:** Cut selected clothing for mixed cotton, denim and leather, using native recipes/tools and skipping favourites and worn/held garments.

### [0.1.21](https://github.com/AlexRedby/pz-survivor-toolkit/commit/eee693878b6bfe4ad1a420780ea7bac503c1ac7b)

- **Added:** Automatic context-menu groups and editable per-player rules for placement, hiding and restoring actions.
- **Changed:** Enabled the action queue on fresh profiles and allowed whole waiting operations to move ahead of reading and resume it afterwards. [Queue source](https://github.com/AlexRedby/pz-survivor-toolkit/commit/665ee8b973e2b3809a59e6cb4cf0824f4c57fca1).
- **Added:** Deferred door dismantling and selective cancellation without clearing unrelated work. [World-action source](https://github.com/AlexRedby/pz-survivor-toolkit/commit/3a0a88bc1304ebf6fd54fe77e24709bf6afb63f7).
- **Changed:** Added Wishlist-aware ground-highlight priority and preparation/distribution of the complete three-component set. [Wishlist integration](https://github.com/AlexRedby/pz-survivor-toolkit/commit/668b867e30ca174e7144ab944938923ee4aaa99c) and [distribution source](https://github.com/AlexRedby/pz-survivor-toolkit/commit/5808f1329403409f359abd2d6310f4e32d242933).

### [0.1.20](https://github.com/AlexRedby/pz-survivor-toolkit/commit/0ba9f52ad0ff19d658be3711ffdadc9616dc5f97)

- **Added:** Grab amount / Put amount with a whole-number budget across a selected batch.
- **Changed:** Provided medicine/herb indicators directly through MoodleFramework, removing the Medicine Moodles dependency and preventing duplicate indicators.
- **Fixed:** EN/RU TV device recognition, Better Containers category-filter integration and malformed MP Fast Forward speed commands.
- **Added:** Optional native action-queue window with icons, per-row cancellation and guarded drag reordering. [Initial queue](https://github.com/AlexRedby/pz-survivor-toolkit/commit/9756eccd63e8b4e9912c533522a80f126d7ab981) and [row controls](https://github.com/AlexRedby/pz-survivor-toolkit/commit/6ed594650371ee1b54af058bfe1077fbdd0c46a4).

### [0.1.19](https://github.com/AlexRedby/pz-survivor-toolkit/commit/74cb8b717dde00fa26522de03d75b5a062bd71a0)

- **Added:** Bulk battery removal, magazine/firearm unloading and weapon-attachment removal with native tools, outputs and item identities.
- **Changed:** Corrected server-derived medicine effects and added independent herbal indicators, including dried herbs. The older README refers to this medicine work as 0.1.16; this is its first retained source snapshot.
- **Changed:** Fitted Navigator to vanilla/Realistic Dashboard styles with a compact textured housing and live rollback.

### 0.1.16 (documented label)

The older README associates medicine indicators with this label, but no separate 0.1.16 metadata snapshot is retained. See [0.1.19](#0119) for the committed medicine changes. No distinct functional record for 0.1.17 or 0.1.18 is retained.

### [0.1.15](https://github.com/AlexRedby/pz-survivor-toolkit/commit/d9ebdf52419187ce4520cfac67074d7dd4882dc5)

- **Changed:** Combined vehicle-part removal to the ground with bulk electronics dismantling and contested-pickup protection.

### [0.1.14](https://github.com/AlexRedby/pz-survivor-toolkit/commit/449337180d795f94f747d20a0176d0c7c7050fac)

- **Fixed:** Preserved native dismantling recipe icons/submenus and stopped rejected bulk pickups from cancelling another client's same-numbered transaction.

### [0.1.13](https://github.com/AlexRedby/pz-survivor-toolkit/commit/8fbb425f1bd49bdbadd4cde81e5f3fe057fe3881)

- **Added:** Optional bulk dismantling of selected electronics with native recipes, tools, outputs and XP.
- **Added:** A parallel 0.1.13 snapshot added Uninstall to ground for removable vehicle parts, preserving native tools, duration and success/damage chances. Combined with bulk dismantling in 0.1.15. [Vehicle source](https://github.com/AlexRedby/pz-survivor-toolkit/commit/88ee47cc4a939eb99bd31a6b8ab2c0344d122d1f).

### [0.1.12](https://github.com/AlexRedby/pz-survivor-toolkit/commit/b5bdd893b273a2658e6e369aec5299794059f141)

- **Fixed:** Kept CCI item/container-button bars working across CleanUI enhanced/vanilla modes and icon views, including native icon alpha.

### [0.1.11](https://github.com/AlexRedby/pz-survivor-toolkit/commit/195b5bc82a4786243a1f4ebd34bc52fef1caf0bb)

- **Fixed:** Preserved manually selected Proximity Inventory loot containers across automatic source/destination selections without bypassing native container locks.

### [0.1.10](https://github.com/AlexRedby/pz-survivor-toolkit/commit/9b9f5410a9a7bf5e00443f6b374db7a201c1150d)

- **Fixed:** Preserved inventory marquee selection across refreshes.

### [0.1.9](https://github.com/AlexRedby/pz-survivor-toolkit/commit/a1efc520c0feeffa221faffd670cedcf2e89ec03)

- **Added:** Inventory category filters.
- **Fixed:** CleanUI inventory layout integration and Manage Containers controls in both enhanced and vanilla inventory modes.

### [0.1.8](https://github.com/AlexRedby/pz-survivor-toolkit/commit/896ff3526ce0ed8a12368aedc6f4f9dbab8a0b00)

- **Fixed:** Marked only fully watched VHS tapes as completed for the current character.

### [0.1.7](https://github.com/AlexRedby/pz-survivor-toolkit/commit/7a0fbcd204663f4bbdd3c00070fec86cd5de288d)

- **Added:** VHS selection from reachable containers/bags, drag insertion and direct click-to-eject using native inventory/device actions.

### [0.1.6](https://github.com/AlexRedby/pz-survivor-toolkit/commit/7b62819b8e758a4e9d15d19cba231a7559eebea6)

- **Added:** Independent switches for the sidebar highlight button and neutral clothing comparisons.

### [0.1.5](https://github.com/AlexRedby/pz-survivor-toolkit/commit/7b8b438399f578208144b11413a38b7eba229cd9)

- **Fixed:** Hid optional-mod settings and skipped their integrations when the corresponding mod was inactive.

### [0.1.4](https://github.com/AlexRedby/pz-survivor-toolkit/commit/c4f86df469bc8a9fb3083a632b4310dfafa81037)

- **Added:** Configurable TV/radio window persistence and native macOS video lookup in the active TV mod directory, without a Workshop-path symlink.

### [0.1.3](https://github.com/AlexRedby/pz-survivor-toolkit/commit/1cad3f4b24e3d8bbecb44f9f5b23d16b9c6749a8)

- **Fixed:** Aligned Container Capacity Indicator bars with CleanUI inventory rows, equipment headers and scaled icons.

### [0.1.2](https://github.com/AlexRedby/pz-survivor-toolkit/commit/e91b9225d7fbc3e2a12c952f268f74f819752377)

- **Fixed:** Used each multiplayer player's auto-drink preference instead of the host's saved global option, including option reloads.

### [0.1.1](https://github.com/AlexRedby/pz-survivor-toolkit/commit/6d23b177b9661102e02fdd2ca5c8c2dc5f562b2e)

- **Changed:** Displayed zero clothing-protection differences in neutral grey while retaining native improvement/degradation colours.

### [0.1.0](https://github.com/AlexRedby/pz-survivor-toolkit/commit/3926508d2d421ddc021aef1032f914e335eec95d)

- **Added:** Visible loose-item highlighting, native Mod Options for colour/radius/shortcut, an F8 shortcut and sidebar toggle.
- **Added:** Mod icon and localized selection metadata.

## Survivor Wishlist

### [0.1.0](https://github.com/AlexRedby/pz-survivor-toolkit/commit/668b867e30ca174e7144ab944938923ee4aaa99c)

- **Added:** Independent personal and shared wishlists, with a searchable item catalog, desired quantities, carried-item counts and manual completion.
- **Added:** Shared editing for named players or a faction, owner-controlled access, revision-conflict protection and persistent lists separated by world.
- **Added:** Inventory-menu and native/Neat Crafting/Neat Building/Project Cook integration for adding wanted items, recipe results and missing ingredient choices.
- **Added:** Highlight wanted inventory rows and visible loose ground items, with CleanUI and Better Containers support and independent highlight/crafting settings.
- **Added:** English and Russian UI, a configurable K shortcut and sidebar access.
- **Changed:** Replaced the standalone sidebar text button with a compact tools icon, integrated Wishlist access into Toolkit's sidebar menu and matched button styling.
- **Fixed:** Prevented the standalone Wishlist sidebar icon from blocking the native Cooking flyout's clicks, and kept the icon aligned with sidebar visibility and scaling.

## Toolkit Java Patches

### 0.2.70

- Reduce temporary memory use when checking whether a queued equip action can move ahead of reading.
- Keep native queue checks enabled for the book return safeguards in Toolkit 0.2.255.

### 0.2.69

- Keep food freshness up to date in collapsed stacks with CleanUI 2.11.2, including when switching between inventory layouts.
- Keep the native queue checks enabled for the updated equipment order in Toolkit 0.2.254.

### 0.2.68

- Distinguish an explicit single-player completion refusal from a callback error so the queue can recognize an already equipped tool. Multiplayer continues to use the server's outcome.
- Pass the original native action to the queue so that only its own callback can complete it.

### 0.2.67

- Check shared Lua storage for archery callbacks and cart transitions through the same binding check. Keep callbacks with separate storage protected.
- Update the WashFix source check and queue policy bindings for Toolkit 0.2.252.

### 0.2.66

- Fixed repeated redraws of neighboring chunks when the renderer remembered the north wall state for the south edge.
- Use direct comparisons for simple map tile rules and reuse the furniture names for children's room checks. Rule order, random draws and live object checks are unchanged.
- Skip repeated searches in missing mod folders within a single animal animation load. Each load checks the folders again.
- Use known wheel ranges on first draw for exact shopping cart meshes. Other models still get the full geometry check.
- Reduce client scans by Gas Pump Indicator, Better Generator Info and Plumbed Sink Mains Fix on squares with no matching objects. Unrecognized scripts and the Host server keep the original handlers.

### 0.2.65

- Updated the exact Toolkit 0.2.248 queue policy check so the existing compiled checks remain active.

### 0.2.64

- Updated the exact Toolkit 0.2.238 source check to keep compiled queue checks active after the equipment change.

### 0.2.63

- Updated the exact Toolkit 0.2.219 queue policy check for the shared completion rule.

### 0.2.62

- Report the remaining milk with the original feeding confirmation. Observe the client’s actual sips so Toolkit can apply the server result to the same animal and bottle without overwriting newer hunger or thirst.

### 0.2.61

- In Host games, use a detached copy of the selected food or grain for the original feeding message. Replaying only the remainder could leave the owner’s animal hungry after the server had fed it.
- Include the carried animal’s hunger and thirst in the owner’s existing feeding confirmation when the last feed or milk runs out.
- Prepare the Lua notification class during a cold Host start and update the exact Toolkit 0.2.215 queue policy check.

### 0.2.60

- WashFix now washes the item selected in a worn bag even if an identical item enters the main inventory first. This also applies to dirty bandages.
- Updated the exact Toolkit 0.2.214 source check for the WashFix menu refactor.

### 0.2.59

- Updated the exact Toolkit 0.2.211 source check to keep compiled queue checks active with the WashFix change.

### 0.2.58

- Fixed a Lua error when a cow flees before Milk All picks its first container. Milking ends with every container intact. A cow startled after selection can still spill the chosen container.

### 0.2.57

- Updated the exact queue binding for Toolkit 0.2.209 so the compiled checks remain active with the Neat Crafting memory fix.

### 0.2.56

- Restored automatic gear returns after burning a corpse in Host on Build 42.23. The server verifies a new fire at the selected body and the exact fuel and starter use. A spent match stays consumed.

### 0.2.55

- Restored alarms for clocks and wristwatches when accelerated time skips their scheduled minute on Build 42.23. Repeated settings packets no longer restart or silence a ringing alarm.

### 0.2.54

- Removed an unused Host packet listener for interrupted pickups. Stopping unfinished crafting still leaves collected tools where they are.

### 0.2.53

- Restored automatic returns of wet towels, wet dishcloths and empty farm supplies after the last use on Build 42.23. Toolkit follows the item created by the game and leaves unrelated items alone.

### 0.2.52

- Restored recipe-based item tags and automatic placement of food, opened cans and jar lids on Build 42.23.
- A lid must come from the original jar callback and still be the same item in the player's inventory. Other lids stay in place.

### 0.2.51

- Restored item tags that use script properties, stain detection for clothing and bags, and the lemongrass cooldown indicator on Build 42.23.
- Restored native visibility and highlight checks for items on the ground, including Survivor Wishlist highlights.

### 0.2.50

- Fixed tools dropping to floor level on Host when Neat Crafting returns them to their original position on Build 42.23.

### 0.2.49

- Updated native queue source checks for the clothing changes in Toolkit 0.2.206.

### 0.2.48

- Restored buffered reading of verified game files on Build 42.23 and updated native queue checks for Toolkit 0.2.205.

### 0.2.47

- Restored the separate makeup preview on the character model for Build 42.23.0. Use with Toolkit 0.2.194.

### 0.2.46

- Restored the link between a carried generator and the world object created when the game puts it down on Build 42.23.0. Toolkit 0.2.187 uses this link to pick up the same generator after grooming.

### 0.2.45

- Restore duplicate battery recipe filtering for the reviewed DAMN Library on Build 42.23.0. Reloading unrelated scripts leaves the active crafting recipes untouched.

### 0.2.44

- Restore recipe tag caching on Build 42.23.0. Repeated inventory reads can reuse the index until the game reloads recipes or resolves their ingredients.

### 0.2.43

- Send each existing player's initial injury and movement data on the same ordered channel as their registration when a guest joins or reconnects to a Host game. Later updates keep their usual channel.

### 0.2.42

- Restore vehicle inventory ordering in Host games on B42.23.0. Load the snapshot handlers before patch registration so clients receive the vehicle and its contents before later changes to items and fuel levels.

### 0.2.41

- Restore the B42.23 fuel pump correction. Completing a fill now deducts the last litres delivered to the can from the station.

### 0.2.40

- Re-enable the fast inventory transfer checks for verified containers and tiles on B42.23.0. The game still decides whether each transfer can proceed.

### 0.2.39

- Let Toolkit 0.2.143 register a carried animal under its current server ID on joining a Host game. Leave occupied IDs and replacements untouched.

### 0.2.38

- Restore the correct movement speed for remote zombies in B42.23.0.
- Restore quick media restarts and synchronize switching off a radio carried in the main inventory.
- Remove the separate player join snapshot. B42.23 sends roles and extra flags in the connection packet.
- Remove the window property and fence fixes. The game now recognizes `WindowShape`, supplies the missing wooden fence metadata and checks sounds after loading tile definitions.

### 0.2.37

- Restore driver control after a collision handoff and vehicle diagnostics on B42.23.0. Restore door and hood animations for remote players and keep removed panels hidden when vehicles return to view with Vanilla Vehicles Animated.
- Restore multiplayer cart movement and action synchronization, remote cart poses, wheel rendering, and animations when picking up or setting down carts.
- Reject grouped transfers that exceed container capacity on Host. Keep client transfer timeouts stable when the game synchronizes its clock.
- Route around barricaded doors again, including doors barricaded from the opposite side.

### 0.2.36

- Ignore late medical updates for a disconnected patient and reject treatment requests that can no longer reach that patient.
- Restore crafting at registered workstations after an object on the same tile disappears. Leave unrelated objects alone when their network IDs conflict.
- Restore checks for nearby objects, radio and TV controls, hand equipment and action ownership on B42.23. Ignore ambiguous hand state when another player object shares the same network ID.
- Preserve the remaining uses of batteries and other drainable items during multiplayer updates. Retire the food packet reset patch now that B42.23 clears omitted values itself.

### 0.2.35

- Restore freshness updates for items beyond the first 50 in large collapsed food stacks with CleanUI 2.10.10 on B42.23.

### 0.2.34

- Restore action result checks for shearing, lighting fires and putting them out on B42.23.0.
- Recognize the updated queue policy and validate equipment event callbacks with the current Lua runtime.

### 0.2.33

- Port Lua compilation to B42.23.0 and preserve the source mod and filename when rewriting scripts, including access to the new mod storage.
- Restore Host loading, action acknowledgements, equipment, animal trailer and stock basement patches for the reviewed game classes. Unverified patches stay disabled.
- Restore TV & Radio ReInvented video paths and handle the removed rendering flag in Peek a View 3.0.0 without modifying Workshop files.

### 0.2.32

- Keep wheelbarrow wheels rolling with the visible cart when movement and rendering fall out of step, including after cancelling a setdown while walking.

### 0.2.31

- Refresh the verified queue policy fingerprint for Toolkit 0.2.129 so the Java binding checks remain available.

### 0.2.30

- Buffer freshly opened game files during Toolkit source checks to reduce first-use queue delays. Custom readers and other mods keep their existing input handling.

### 0.2.29

- Reduce pauses on the first queue preview by calculating Adler checksums in Java. The verified Toolkit reader still uses Lua for custom byte functions and partial lines.

### 0.2.28

- Prevent a second cart model from staying attached to the player after cancelling a setdown and trying again.

### 0.2.27

- Restore native queue checks for the reviewed Toolkit sources. Other versions keep the Lua fallback.

- Separate cart pose and placement snapshots from action ownership and network timing during pickup, cancellation and recovery.

### 0.2.26

- Check cart movement, rendering, and multiplayer support independently so a render incompatibility can leave movement and networking active.

### 0.2.25

- Keep food ageing in large collapsed stacks working with CleanUI 2.10.9.

### 0.2.24

- Restore freshness updates for every item in large collapsed stacks with the current CleanUI release.

### 0.2.23

- Preserve the exact height of tools returned by Neat Crafting in multiplayer when objects on the same tile change.

### 0.2.22

- Debit gas pumps for the exact fuel added to the can when refueling completes.

### 0.2.21

- Qualify Host firefighting returns through confirmed server-side ground or zombie extinguishing. A player's separately replicated fire flag cannot authorize equipment return.

### 0.2.20

- Keep the roof in front of the driver on the first frame after entering a vehicle while the game updates the passenger position.

### 0.2.19

- Confirm a corpse-burning action in Host after the server observes new fire at the selected target and the exact fuel and starter debits.

### 0.2.18

- Sync the authoritative water remaining after extinguishing ground fires in Host. Confirm the exact empty sack when the native action uses the last portion.

### 0.2.17

- Confirm the stock extinguisher outcome in Host only after the selected fire goes out and the selected extinguisher spends its charge.

### 0.2.16

- Report completed petrol ignition in Host only after the native action lights its target and spends the expected fuel. Sync the can’s authoritative fluid amount through native item stats.

### 0.2.15

- Fix extra movement slowdown for controlled carts in multiplayer. Walk, run and sprint use the normal speed for the player's carried weight with wooden and metal wheelbarrows and shopping carts.

### 0.2.14

- Report the acting player’s completed bait payment to their Host client when an animal reaches the lure.

### 0.2.13

- Host reports whether the acting player paid for the final hutch cleaning stroke so Toolkit can distinguish a clean floor from a stop caused by running out of water.

### 0.2.12

- Toolkit can recognize the archery mod’s arrow-recovery callback and its original butchering action before restoring the knife.

### 0.2.11

- Host includes the result of the player's own shearing action in its existing completion message. This lets Toolkit distinguish a finished shearing from a sheep escaping partway through.

### 0.2.10

- Observe native compost and gardening spray replacements so Toolkit can restore the previous grip after the last charge.

### 0.2.9

- Expose the exact wet towel created by native depletion in single-player or delivered by the multiplayer inventory replacement packet.

### 0.2.8

- Report the exact sack created when the game fills an empty sack so Toolkit can return it after shovelling.

### 0.2.7

- Fixed removed doors and windows reappearing on a Vanilla Vehicles Animated pickup when it returns to view in single-player.

- Expose the item created by the native water, mystery and dented can callbacks to automatic recipe-output placement.

### 0.2.6

- In multiplayer, other players now see doors and hoods open and close on Vanilla Vehicles Animated models when the server confirms the change.

- Expose the exact lid added by the game's jar-opening recipe so Toolkit can return it with the contents.

### 0.2.5

- Toolkit can recognize a matching server confirmation that arrives after the player interrupts a crafting tool pickup.

### 0.2.4

- **Action queue:** Exposed the generator created by native placement to Toolkit during an observed equipment change. The observation lasts only for that drop and does not modify the generator or the save.

### 0.2.3

- **Internal:** Refreshed the managed queue source bindings for the shared cleanup-failure guards. Native target bytecode and unsupported-source refusal remain unchanged.

### 0.2.2

- **Compatibility:** Expose a read-only native hand/attachment ownership check for SP effect certificates. Reject ownership paths that can enter recursive inventory repair without invoking item or container getters.

### 0.2.1

- **Compatibility:** Refreshed queue ownership compiler source guards for the matching Toolkit cancellation and editor-transition contracts.

### 0.2.0

- **Changed:** Start the new minor-version series for the Project Zomboid 42.22.2 migration, with the new connection-bound player and workstation decoder APIs.
- **Removed:** Toolkit's transaction-cancellation ownership, missing-action completion, medical visual-removal synchronization and empty-hutch cleanup patches: the new game supplies those protections directly.
- **Changed:** Keep the remaining `WindowShape` startup-property correction; ladder properties now use the game's native types.

### 0.1.107

- **Changed:** Updated reviewed queue-policy bindings for the prepared wring contract and refreshed Queue wrapper provenance.

### 0.1.106

- **Changed:** Updated the reviewed queue-policy compiler input for typed item-location reads. Unsupported inputs retain their original Lua implementation.

### 0.1.105

- **Changed:** Updated the reviewed queue compiler inputs for shared transfer-observer ownership. Unknown inputs retain their original Lua implementation.

### 0.1.104

- **Changed:** Added a read-only native eligibility check for ordinary equipment still inside a carried container, without running gameplay callbacks or granting admission. Updated the reviewed queue compiler source bindings.

### 0.1.103

- **Changed:** Updated the reviewed queue-policy compiler input for shared native cohort validation. Unsupported inputs retain the original Lua implementation.

### 0.1.102

- **Changed:** Updated the reviewed queue-policy compiler input for the native-unsubmitted Host scheduling path. Unsupported inputs retain the original Lua implementation.

### 0.1.101

- **Added:** A read-only server hand-state diagnostic bound to an existing active native action token. It invokes no item getters and grants no equipment-edit permission or packet-order guarantee. An opt-in menu Host fixture correlates its result with the current client action and the raw server log.

### 0.1.100

- **Changed:** Added read-only SP Equip dispatch/quiet-item facts and source capture relationships, including shared live cells and nested closure bodies. Event observation preserves native callbacks and reuses warmed per-thread slots without retaining completed events.

### 0.1.99

- **Added:** A shared read-only capture-predicate interpreter for verified Lua function shapes, with current nested captures, opaque identity, empty/absent table predicates and own-field traversal. It validates complete recipes, preserves unknown-state precedence and exposes no captured tables. Capture-field and schema reads preserve access-ordered maps without invoking foreign key methods.

### 0.1.98

- **Fixed:** The reviewed Vehicle Salvage Overhaul B42 reader now honors its visible full-vehicle salvage toggle and part-salvage recipe times. Declared `VSO_*` settings take precedence, including explicit `false`; legacy `VRO_*` settings remain fallbacks when the declared values are absent. The correction applies to the owned Lua compiler input without changing Workshop files or saved settings. Unknown source versions retain upstream behavior.

### 0.1.97

- **Added:** Native current-registry observations for hand events without invoking handlers or exposing mutable Event/list storage. Missing, malformed and foreign-environment inputs remain unavailable.
- **Internal:** Share metadata-only native API, call-frame and environment verification between the hand-event registry and archery-state observers.

### 0.1.96

- **Added:** A native read-only bridge for the verified companion bow-tracking capture, with callback fingerprints, shared-capture identity, native API/thread/environment checks and no mutable-state exposure.
- **Internal:** Share pure Lua prototype fingerprinting without initializing native item-transaction or network subsystems. Transfer-request fingerprint semantics remain unchanged.

### 0.1.95

- **Fixed:** Preserve native ignition completion when server consumption or breakage has already removed the input's container on a Host client. Correct only reviewed campfire/BBQ literature and BBQ/fireplace Kindle compiler inputs; keep native consumption, completion, queue progression and unknown-source behavior.

### 0.1.94

- **Changed:** Updated the verified queue-policy source binding for the common device/item edit contracts; native action execution and wire protocol remain unchanged.

### 0.1.93

- **Internal:** Refresh the exact Policy compiler source binding after removing the rejected eager projection. Native transformations and transfer admission remain unchanged.

### 0.1.92

- **Internal:** Refresh the source-trust binding for the shared active-reading resource decision. Native compiler transformations and transfer admission rules remain unchanged.

### 0.1.91

- **Internal:** Refresh the exact queue Policy compiler source pin for the opt-in adjacent-device reading projection.

### 0.1.90

- **Internal:** Refresh the queue binding compiler's exact Policy source pin for the shared deferred-approach execution correction; retain original bytecode serialization and unknown-source fallback.

### 0.1.89

- **Internal:** Expose a callback-free, build-checked world-device identity observation for pending queue admission. An opaque snapshot binds the original TV/radio, native data and loaded square; unsupported worlds and invocations remain unknown. Refresh the reviewed Lua source pins without changing native device effects or packet authority.

### 0.1.87

- **Internal:** Refresh the queue Policy compiler source gate for explicit deferred native phases, retaining existing native ownership and fallback checks.

### 0.1.86

- **Internal:** Refresh the queue Policy compiler source gate for the retained-return observation and diagnostics, retaining the existing native ownership and fallback checks.

### 0.1.85

- **Internal:** Add a read-only native alias target witness for menu-Host outgoing leaf transfers. Verify the real native transaction API and pinned ID-resolution implementation, detached queued handle, unique canonical root item and unchanged endpoint/equipment constraints. The witness describes the prospective location-effect target; old-handle admission/weight reads and authoritative completion remain native and unproven by this witness.

### 0.1.84

- **Internal:** Extend the read-only queue leaf-transfer facts DTO with exact destination-owner and primary-hand container information and complete bounded parent-container type evidence. Empty parent sets use an explicit sentinel; unknown hand dispatch remains unknown. This lets reviewed Lua source owners exclude unrelated fridge/cart branches without callbacks, weight/capacity reads, item construction or native mutation. Add an exact native metatable-identity predicate so protected metatables and reload rewrites cannot pass Lua binding checks through a concealed lookup parent.

### 0.1.83

- **Internal:** Added a bounded read-only native leaf-transfer facts helper for queue edit observations. It checks exact supported item/actor/container classes, direct-root ownership, equipment, destination identity and adjacent anchored storage on the Lua owner thread, without Lua callbacks, item/action construction, weight/capacity queries or mutation. Unknown bytecode, nested destination bags, food and unsupported/custom state return no facts. This helper grants no execution or queue-edit rights.

### 0.1.82

- Keep client item-transfer timeout accounting stable when server time first synchronizes or changes. Transfers retain the native request lifetime and duration grace period, preventing premature local completion from advancing reading or other dependent work before inventory replication. Server validation, item effects and packet handling are unchanged; unsupported or previously unobserved requests retain the native path.

### 0.1.81

- Expose the native script-catalogue revision for item-tag indexes. Track loading, reload, deferred resolution and reset, including partial failures; ordinary catalogue reads preserve the revision.

### 0.1.80

- Refresh the exact queue Policy source fingerprint after its temporary-result allocation reduction, preserving the existing compiler eligibility checks and fallback behavior.

### 0.1.79

- Fix CleanUI food-age correction and action-queue compiler binding on Windows. Accept the native compiler label from the verified provider, including backslash and mixed-separator paths, without admitting foreign same-basename paths or changing reader ownership and source validation.
- Keep owned Lua sources at LF line endings on checkout so Windows Git settings cannot disable exact-source compiler bindings. Packaging rejects leftover CRLF sources in older checkouts without changing local files or the previous publication.

### 0.1.78

- Capture native item transaction objects at their original manager boundary. Track allocated wire IDs in bounded connection histories, invalidate intervening actor requests and preserve unknown results after ID reuse or late attachment.

### 0.1.77

- Reduce repeated food-age work in CleanUI's vanilla inventory mode. Collapsed stacks share the full-stack one-second updater while keeping ordinary row updates, offscreen ageing and freshness regrouping. The change applies only to reviewed source versions; unknown sources retain the original behavior.

### 0.1.76

- Observe the reviewed native item-transfer request boundaries, including continuations, with opaque per-call receipts. Preserve native arguments, results and throws, require the Lua VM owner thread, reject unknown dispatchers and mask nested calls; prepare receipt metadata during Lua-owner loading.
- Preserve native syntax-error and read-error ordering when queue or CleanUI compiler hooks inspect Lua input. Replay incomplete reads through the original lexer and keep stream closure with the native loader.
- Reduce repeated action-queue binding and constant-map comparisons for the reviewed Toolkit source and native VM. Preserve every ownership observation and original Lua fallback, keep input readers with their native owner, and serialize original bytecode without retaining old Lua environments.

### 0.1.75

- Correct freshness for every member of a visible collapsed food stack in the reviewed CleanUI version, including items beyond its former first-50 limit. Preserve native ageing, freshness events and the one-second update interval, and recover after a backward clock change. The correction runs in memory before Lua compilation; Workshop files stay unchanged and unreviewed source versions retain their original behavior.
- Exclude the reviewed DAMN Library duplicate Plastic Welding Gun battery recipes during native script registration. The standard insert/remove commands transfer the actual remaining charge. Workshop files and unrelated recipes stay unchanged; unreviewed sources retain their original behavior.

### 0.1.74

- Add aggregate ground-item eligibility and exact highlight-ownership checks for the shared Toolkit/Wishlist scanner, without adding another world scan or changing the game's highlighting setters.

### 0.1.73

- Preserve exact drainable charge during multiplayer item-stat synchronization, including native rounded-full values. Batteries and other drainable items no longer lose charge through the receiver's float conversion; invalid payloads and unsupported game versions retain native handling.

### 0.1.72

- Add a guarded makeup-avatar overlay that copies visual fields without changing inventory, clothing, gameplay visuals, random state or network packets. Unsupported native layouts keep the existing preview path protected.

### 0.1.71

- Expose current covered-part laundry stains without initializing item visuals, drawing random values or changing item state. Unsupported native metadata remains unknown.

### 0.1.70

- Expose read-only initial fluid amount bounds for category previews, including default-full, fixed, empty and ranged definitions. Unsupported native metadata remains unknown without creating items or drawing random values.

### 0.1.69

- Expose read-only native script bandage and alcohol power for medical tag previews. Missing or unsupported metadata remains unknown; the helpers do not create items or modify game state.

### 0.1.68

- Expose read-only recipe creation-handler metadata so cooking tags recognize native milk-powder recipes without executing them or accepting a replaced handler.

### 0.1.67

- Expose read-only native Eat-menu and recipe item-test metadata for accurate tag previews. Unsupported bytecode returns unknown; neither helper creates items or executes recipe callbacks.

### 0.1.66

- Expose native script wear slots and writing capability through read-only Lua helpers, so item-tag previews distinguish wearable bags and blank writing materials without creating inventory items or requiring debug mode.

### 0.1.65

- Provide a read-only, ordered action/token identity snapshot for the queue panel. Unchanged queues avoid repeated Lua traversal without relying on mutation hooks; snapshots belong to their panel and are released when it is hidden or removed.

### 0.1.64

- Ignore unnamed model scripts during cart transition and grounding rendering, preventing render-thread null-pointer exceptions while preserving processing of valid cart models later in the slot.

### 0.1.63

- Match steady forward cart walking, running and sprinting to native no-cart movement at the same effective carried weight and injury. Remove the extra held-cart container penalty while Toolkit controls the cart, preserve native gait eligibility, and retain cart acceleration, braking and cautious reverse behavior.

### 0.1.62

- Blend native injury clips into cart locomotion with matching movement budgets. Keep both wheelbarrow hands reachable through injured poses with bounded, model-specific upper-torso correction; preserve native hip/leg animation and outgoing gait fades.

### 0.1.61

- **Fixed:** Player pathfinding treats closed barricaded doors as obstacles and takes an available detour, preventing Distribute Loot from attempting the door and clearing its remaining queue. Ordinary doors, zombie destructive routes and reopening the route after barricade removal retain their native behavior.

### 0.1.60

- Fixed: A paid multiplayer action no longer resets the queue when its item change arrives before the native completion packet. An exact accepted transaction can wait for its confirmed result within the existing deadline; completion still requires native Done and the sealed server receipt. Local cancellation and stale/rejected transactions remain authoritative.

### 0.1.59

- Let enabled clocks and wristwatches catch a scheduled time crossed between updates, using their normal sound, wake-up and world-sound paths. Preserve daily repeats, explicit silencing, disabling and schedule edits; unchanged network setting packets no longer silence or restart a live ring. Initial load does not replay old alarms. Supports the B42.21 client and server; native sound-start events let Toolkit reset acceleration without adding UI.

### 0.1.58

- **Host startup:** Supply ZombieBuddy automatically to the native Host/soft-reset server process when the client is already patched. Normal Steam launches no longer require a separate Host launcher. Preserve saved approval policy, native server arguments and existing explicit/inherited loaders; diagnose duplicate loaders and unsupported native startup instead of changing system-wide JVM settings. Vehicle diagnostics remain controlled in-game.

### 0.1.57

- **Host vehicle inventory:** Include early item changes in each recipient's first native vehicle snapshot, then send later changes on the same ordered channel. Cover direct vehicle containers and bags directly inside them; preserve native transfers, recipient relevance and diagnostics, and reset synchronization across reconnects, world changes, vehicle deletion and ID reuse.

- **Compatibility:** Remove a proven orphan mesh-object animation channel from three DAMN Library clips before skeletal import. Preserve all skeletal frames and transforms; changed or unknown inputs keep native handling and diagnostics. No third-party assets are copied or rewritten.

### 0.1.56

- **Shopping carts:** Share a bounded walking phase across straight motion and turns, with smooth entry/release and a small planar stance correction that releases through the original swing. Preserve native foot roll and protect the knees without predicted landing targets, wide foot arcs or forced knee splay. Abrupt network yaw corrections retain native walking until root motion is stable; reverse and fast gaits retain their native clips.
- **Shopping carts:** Keep the handle stable through walking and turning, widen the supported grasp and relax the elbows without arching the back. Share the reachable held position with pickup/setdown and the physical rear-axle pivot.
- **Shopping carts:** Steer around the held model's fixed rear axle, including item scale, during forward/reverse travel and stationary turns. Keep the front casters free, match stationary steps to the handle arc and retain angular ramping across short movement budgets. Wheelbarrow handling and multiplayer packet fields/rate retain their existing behavior.

### 0.1.55

- **Vehicles:** Synchronize the rendered passenger position and both legs with Toolkit's entry/exit steps. Keep the support foot planted during weight transfer, lift the swinging foot and apply the same corrected pose to body and clothing. Normalize the chair animation's raised origin; logical seat ownership, collision, action completion and network messages stay native.

### 0.1.54

- **Fixed:** Hold an invalidated standard Host action whose exact native transaction is already Done while waiting, for up to 30 seconds, for its matching completion receipt. Suppress its stale update and let the original native callback finish once. Explicit stops, ownership changes, rejected/ambiguous transactions and expired waits cannot revive the action; successfully completed loop actions retain native behavior.

### 0.1.53

- Replace vehicle-trace time/record cutoffs with continuous UTF-8 file recording, rotating at 5 MiB with four backups per side. Preserve sampled cadence, reuse sampling slots over long sessions, and expose recoverable file errors without duplicating samples to console logs.

### 0.1.52

- Allow bounded vehicle-sync recording to be started and stopped at runtime. Keep the optional startup JVM flag, sampling limits and unchanged vehicle/network behavior; a completed recording can be explicitly restarted.

### 0.1.51

- **Action queue / Host completion:** Let the native engine finish an owned, server-completed action when its replicated target has already disappeared. Preserve its original completion cleanup and subsequent queued work without replaying server effects. Require the exact native transaction and sealed completion receipt; explicit stops, movement, combat, custom synchronization and disabled-queue behavior retain their existing paths.

### 0.1.50

- **Host radios:** Apply the native power-off update when a portable radio has returned from a hand to its owner's main inventory. Validate the connection, exact item and packet before using the native decoder and relay; held, world, vehicle and other state packets retain their existing paths.

### 0.1.47

- **Wooden cart clearance:** Adjusted the held wheelbarrow position to reduce contact with the player's legs and clothing while preserving the native gait and grip. Some clothing and character variants still need review.

### 0.1.46

- **Wooden cart equip:** Ground the held model and close its hand grip as soon as the native inventory action exposes the exact cart in both hands. Avoid the initial attachment jump while waiting for the next Lua motion refresh or remote motion pose; retain native action timing, locomotion, network steering gates and the existing outgoing-inventory clearance curve.

### 0.1.45

- **Wooden wheelbarrow:** Smoothed the transition into the held pose to reduce leg and clothing contact while preserving native leg motion, action timing and grip. Other character variants and Host still need review.

- **Changed:** Improved wheelbarrow clearance during fast movement and animation transitions while preserving the native cadence and grip.

### 0.1.44

- **Host transfers:** Include earlier items in an incoming ordinary container-transfer batch when native server validation accounts for reserved capacity. Reject the whole batch before any transfer when it cannot fit; keep fitting batches, native item rules and cancellation ownership. Floor and special transfer paths retain their native admission.

### 0.1.43

- **Fixed:** Preserve a closed fist and native thumb on metal wheelbarrows; correct the wrist angle and seating around the handle shafts instead of opening the fingers. Keep the accepted body/cart stance and the open-hand approach during pickup and setdown.

### 0.1.42

- **Changed:** Metal wheelbarrows sit closer to the body with lower handles, letting the arms hang nearly straight during idle and walking. Fast movement retains measured arm reach and leg clearance, with matching wheel steering and collision distances.

- **Fixed:** Cart pickup keeps the cart grounded and the hands on its handles while native equipment completion hands over to the ordinary held pose, including repeated native equipment snapshots received by the observer. The short visual handoff does not alter steering, inventory authority or network traffic.
- **Fixed:** Metal wheelbarrows retain both grips through native sprint-braking poses that previously exceeded the shoulder reach limit. A bounded model-specific clavicle adjustment preserves fixed arm lengths, the handle positions and native gait.

### 0.1.41

- Reset omitted numeric food-stat fields before decoding a reused native item-stat packet. Prevent one item's cooking time, nutrition and other food effects from leaking into the next item in multiplayer; preserve the native wire format, explicit values and poison-detection sentinel.

### 0.1.40

- **Changed:** Shopping carts animate four tires independently and smoothly turn their front caster supports from rendered travel, preserving wheel angles across pickup and setdown without additional network messages. Tire shapes are corrected for the imported nonuniform model scale; the established steering and grip remain unchanged.
- **Fixed:** Shopping-cart direct ground rendering compensates its native height offset and retains wheel orientation instead of using a cached atlas image.
- **Changed:** Shopping-cart ground transitions retain their imported nonuniform mesh basis and native world scale, with centered handle placement and a separate standing pose profile.
- **Fixed:** Shopping carts retain the same mesh size through ground/held transitions and rest on all four tires; the standing grip follows the native torso without scaling or tilting the body.
- **Changed:** During metal wheelbarrow pickup and setdown, the hands rotate smoothly around the shafts as the handles rise or fall, reducing the low wrist bend while preserving palm contact and the held grip.
- **Fixed:** Unheld metal wheelbarrows rest on the tire and both support feet. Pickup and put-down use the same corrected ground pose, and the character approaches farther between the handles. The held cart calibration is preserved. Small remaining facing turns finish before pickup; the metal clip acquires its grip once and keeps the cart within reach during immediate setdown retries.
- **Changed:** Metal wheelbarrow ground actions select their own authored body clip and use a matching grounded reach in the procedural path. Both clip variants retire their native tracks on cancellation and repeat without resetting outgoing fade clocks.
- **Fixed:** Metal wheelbarrow hands grip across the shafts and farther inside their ends, with model-specific palm depth and finger closure shared by pickup, held movement and setdown.
- **Changed:** Ported the wooden wheelbarrow gait, turning, braking, reverse and stationary pivot presentation to the metal model, with its measured handle positions, wheel size, axle and collision envelope. Both models share transition logic while retaining their own grip and elbow calibration.
- **Fixed:** Metal wheelbarrow grip remains reachable during braking by using bounded clavicle rotation without stretching the arms. Wheel rotation, floor contact and held/world handoffs use the matching model geometry.

### 0.1.39

- **Fixed:** Cancelling wooden-wheelbarrow setdown while running now returns the handles to the current movement pose, avoiding the jump from an idle endpoint. Moving pickup recovery preserves the knee's forward bend when a lifted toe changes direction.

### 0.1.38

- **Fixed:** The male character's right trouser leg no longer clips the wooden wheelbarrow handle during the checked single-player emergency wall-fall transition. A short, smoothly blended knee adjustment preserves the foot, pelvis, actor root, stationary cart and native backward recoil. Female poses and Host behavior are unchanged.

### 0.1.37

- **Fixed:** After a confirmed single-player wooden-cart emergency release, the character no longer steps forward through the stationary cart. The bounded impact episode preserves the stock backward recoil, lateral motion and obstacle collision, and clears on state or ownership changes.

### 0.1.36

- **Fixed:** Wooden-cart emergency release preserves the rendered axle position and eases the handles down over 240 ms. The exact-item transition survives the native floor-inventory projection, restores pooled renderer state and clears on pickup, expiry or world exit. This presentation fix applies to single-player; stock fall motion and its remaining body overlap are unchanged.

### 0.1.35

- **Fixed:** Remote wooden-wheelbarrow rendering validates a shared character/cart pose against nearby obstacles, with matching camera and model depth and a gradual correction release. Native movement, manual reverse and cart synchronization traffic are unchanged.

### 0.1.34

- **Fixed:** Tiny accepted coordinate changes no longer repeatedly release wooden-cart pushing effort at a blocked obstacle. Forward contact is checked independently from the exhausted root-motion budget; releasing input, reversing or clearing the obstacle releases the stance. Native movement/collision and manual reverse are preserved.
- **Changed:** Cart pose synchronization carries an effort flag in its existing packet fields and rate budget; remote catch-up retains its required locomotion before entering the planted pose.

### 0.1.33

- **Changed:** Calibrated cadence and outgoing-gait clearance for the wooden wheelbarrow's authored pivot clips. Exact cart-type selection is derived locally for owners and observers without adding network fields.

### 0.1.32

- **Fixed:** Wooden carts keep a consistent collision-constrained path while aligning with a wall. Established contact preserves tangential travel and accepts only the inward movement made safe by the planned turn, preventing alternating sidesteps without changing manual reverse or wall clearance. Contact steering follows the native animation movement budget, avoiding residual sidestep flicker when deferred motion and the current frame have different durations.

### 0.1.31

- **Fixed:** Wooden wheelbarrow steering no longer accumulates yaw from rounded world coordinates after releasing the keys. Manual wall exits keep the requested turn direction while collision checks limit travel and rotation. Forward wall sliding finishes aligning with the wall and releases guidance when steering away or releasing forward movement.

### 0.1.30

- Smooth the grip during wooden wheelbarrow pickup and setdown, preserving the thumb pose through the native transition into holding the handles.

### 0.1.29

- Center the wooden wheelbarrow pickup approach while preserving native collision and final handle alignment.

### 0.1.28

- Prevent the inventory-icon silhouette from flashing when highlighting a wooden wheelbarrow in 3D. Preserve the orange model highlight and native sprite outlines when 3D ground items are disabled.

### 0.1.27

- Keep the wooden wheelbarrow grip continuous during setdown when native multiplayer position lag requires a little more shoulder reach; preserve hand targets, bone lengths and world placement.

### 0.1.26

- Use heading-relative keyboard controls for shopping carts and both wheelbarrows: forward/reverse motion and continuous left/right steering, preserving native movement and collision handling.
- Reconstruct cart grounding, grip, banking, wheel rotation and wooden pickup/setdown presentation for remote players from small throttled state snapshots, with identity, native-action and lifecycle guards.

### 0.1.25

- **Changed:** Startup patches own their bytecode contracts and installation checks instead of keeping those details in the central dispatcher; patch guards and gameplay behavior are preserved. Refactored under this existing version label in `4fc28c8`.
- **Version:** The forge candidate was locally labeled 0.1.23 during live verification; 0.1.25 integrates it without replacing the concurrent medicine and TV releases below. The historical live run does not cover every subsequently merged upstream change.
- **Fixed:** Refresh a registered workstation's stale spatial entity ID before decoding its CraftBench reference on the server. Removing an earlier object from the same square could otherwise cause `loadComponent` to throw while accepting a crafting request, leaving the client at 100% progress. Recovery requires the exact already-resolved workstation and matching incoming ID; no recipe effects are forced or replayed.
- **Checks:** Reproduced the 100% Forge Simple Blade stall in a disposable Windows Host world with all 48 selected mods and Java Patches 0.1.22. The same fixture with 0.1.23 passed ordinary hand crafting, unchanged-forge crafting and crafting after a real earlier-object removal: one blade, one charcoal/iron debit, conserved tool IDs and idle native action/UI. Only the Java mod changed. Native decoder/medical regressions also passed. Both live runs retain seven client font-loading errors; the fixed run has no server action errors but remains runtime `needs-review`, not a clean whole-pack acceptance. No macOS, WAN or second-client coverage is claimed.

### 0.1.24

- **Fixed:** Resolve recognized TV & Radio ReInvented video paths from the active mod directory on macOS, preserving native cache keys, dimensions and synchronous/asynchronous loading.

### 0.1.23

- **Added:** A guarded, read-only Lua accessor for the native food-sickness treatment cooldown in single-player and on the multiplayer server.

### 0.1.22

- **Added:** Wooden-wheelbarrow footprints respect walls, doors and vehicle hulls while allowing wall sliding. Tight contact requires a manual reverse manoeuvre before turning out.
- **Fixed:** Preserved full native lateral strides and anchored grip during stationary turns, smoothed bank reversals and improved handle clearance during side steps.
- **Fixed:** Preserved wheel rotation and floor contact across pickup, setdown and cancellation; native wall-impact recovery releases the cart through SaucedCarts.
- **Note:** These cart changes are client-local; multiplayer visual reconstruction and the remaining body/clothing contacts are not declared complete.

### 0.1.19

- **Added:** Side input from rest turns the wooden wheelbarrow with native lateral steps around its front wheel, then resumes pushing. Run/Sprint wait until the pivot finishes; opposite input retains backward movement.
- **Changed:** Stationary turns use full native lateral strides; cargo changes their cadence, preserving turning speed without rapid idle-blended shuffling.
- **Fixed:** Releasing a stationary turn consumes no residual sideways movement as an unwanted forward step. Native collisions still determine accepted rotation.

Previously named **PZ Network Fix** through 0.1.1.

### 0.1.18

- **Added:** Guarded client cart movement, pose/grip, grounded wheel rendering and cargo-dependent pace for the selected carts and wheelbarrows.
- **Fixed:** Preserved native gait cadence during transitions, capped braking by release speed and retained cart contact while heavy-item stops settle.
- **Changed:** Consolidated the cart candidate with the existing animal, equipment and hutch fixes. Native collisions and server-authoritative item ownership remain unchanged.
### 0.1.15

- **Fixed:** Rejected a late server medical action whose BodyPart owner disconnected before argument decoding. Native Reject acknowledgement replaces the null-player exception; valid requests and existing queued actions remain native.
- **Fixed:** Ignored an in-flight body-damage UPDATE after its patient disappeared from the client, preventing the native null-player exception. Valid health updates and subscription control packets retain native behavior; exact B42.21 bytecode is required.

### 0.1.10

- **Fixed:** Reconciled occupied-vehicle physics authority with the validated server driver after the reproduced collision/entry/release race, preserving towing ownership and native packet authorization.
- **Added:** Bounded, opt-in vehicle diagnostics with `-Dpz.vehicle.trace=true`; the ownership repair itself needs no flag. Updated server/client setup and platform-specific collection instructions.
- **Changed:** Combined vehicle recovery with the native string-property, fluid-container, fence-validation and early font-page guards from main under a distinct version. The vehicle-recovery candidate in a controlled macOS Host with two connected clients passed post-repair travel, towing/detachment and driver/passenger handoffs; spontaneous user-save and real WAN-loss incidence remain unverified.

### 0.1.9

- **Fixed:** Deferred native fence validation until script loading completed and corrected early font-page resolution. The font guard uses a separate local bootstrap JAR with explicit early loader activation.

### 0.1.8

- **Fixed:** Normalized the two shipped fluid-container name tokens `Large Bucket` and `Fuel Pump` before native parsing, preserving validation for other names.

### 0.1.7

- **Fixed:** Preserved five shipped native string properties without startup enum lookup exceptions, keeping alias IDs, values and string storage.

### [0.1.6](https://github.com/AlexRedby/pz-survivor-toolkit/commit/761aea81f0c699c34b3a41709d49cecc662dda94)

- **Fixed:** Prevented the B42.21 hutch-unloading crash caused by empty animal slots, while preserving existing animals and the original hutch data in clients, single-player and servers.

### [0.1.5](https://github.com/AlexRedby/pz-survivor-toolkit/commit/c3ad1e0aabec486e34e41caa76449c8b125a48f6)

- **Fixed:** Prevented incomplete equipment acknowledgements from clearing a just-grabbed animal from the local player's hands when equipment packets arrive before the animal transfer.

### [0.1.4](https://github.com/AlexRedby/pz-survivor-toolkit/commit/bd6d1088d8fb9a81219b6e4c7b15cd1446757fae)

- **Fixed:** Removed stale or duplicate client trailer membership when an animal's server-reported location changes to the world, a hutch or an inventory, correcting ghost animals and occupied trailer capacity.

### [0.1.3](https://github.com/AlexRedby/pz-survivor-toolkit/commit/f7de4db558b526e0fe55e4e2457230016af33a2f)

- **Added:** Server build acknowledgements that let Toolkit safely interrupt and resume multiplayer construction after confirmed cancellation, without replaying completed builds.
- **Added:** Optional programmatic game-window recording through Lua or Java for isolated test profiles, producing silent H.264 MP4 through FFmpeg without automatic recording or a new game menu.

### [0.1.2](https://github.com/AlexRedby/pz-survivor-toolkit/commit/9edadea9de0f5464b36197bb207ca9827b15aec0)

- **Changed:** Renamed PZ Network Fix to Toolkit Java Patches, including the local Mod ID, JAR and Java package; existing installations must enable `PZToolkitJavaPatches` instead of `PZNetworkFix`.
- **Added:** A macOS Host launcher that loads ZombieBuddy in the client and separate Host server process, using the bundled Apple Silicon or Intel Java runtime and refusing duplicate loader arguments.

### [0.1.1](https://github.com/AlexRedby/pz-survivor-toolkit/commit/aa101d6090c6612e867775b001caca90e8577c9b) (PZ Network Fix)

- **Fixed:** Prevented server-authoritative cassette/VHS playback from stopping again after a quick Stop/Play sequence.
- **Changed:** Packaged the Java patch for both clients and servers instead of the client-only Java directory.
- **Added:** A Windows Host launcher that passes ZombieBuddy to the child server process and avoids adding a duplicate client loader.

### [0.1.0](https://github.com/AlexRedby/pz-survivor-toolkit/commit/b8423c527640019fd246e172e1a9914a003b8691) (PZ Network Fix)

- **Added:** Experimental B42.21 client patches for remote zombie speed decoding and vehicle interpolation recovery, with ZombieBuddy and per-class bytecode guards that disable unsupported patches.
- **Fixed:** Corrected standard Steam game-path defaults for Windows and Linux and added clear missing-JAR checks.
- **Fixed:** Required JDK 25 or newer to read B42.21 game dependencies while retaining Java 17 output compatibility.

## Development tools

- **macOS native tests:** Keep connected sleeping displays available through a sealed, fingerprint-checked private GLFW copy. Default automatic launch routes windows through AeroSpace or uses a transparent sleep-only fallback, then reveals them only after verified workspace recovery. Add explicit desktop-policy CLI flags, separate startup/discovery deadlines and a bounded wake-transition grace; diagnose sandbox GUI access without asking users to wake the display. Real GPU, SP and Host startup checks passed with the physical display asleep; vanilla runtime diagnostics remain visible in reports.

- **Cart action invalidation diagnostics:** Add a selected native world-identity loss/cancellation/retry bank with exact source and action binding, preserved cart/cargo, all-role endpoints and historical terminal replay refusal. Add a composed native signed-byte reuse regression through the production acknowledgement and Lua receiver; keep natural allocator wrap and production migration separate.

- **Initial inventory-entry diagnostics:** Add a separately selected real inventory Push Cart entry to the menu lifetime bank. Join sealed action receipts to canonical native completion, require all-role held endpoints before the first lifetime, and retain the later same-cart release/pickup fences. Repeated inventory return and production/visual qualification remain separate.

- **Cart public-input diagnostics:** Bind admission to the selected Drop/Setdown kind, keep completed Drop receipts separate from queue-reset revocation, regress delayed old receipts during a fresh Drop, and add an explicit owner world-menu release/pickup lifetime bank with all-role native absence and stale-message fences before and after rebinding. Keep native transport checks callback-scoped and use retained identities only to close old authority. Distinguish hard held/empty transitions from certified same-lease Equip resnapshots.

- **Cart capture sampling:** Preserve each real native motion tick instead of discarding observations under the 100ms state throttle. Keep slower post-motion state logging, independent action sampling and unchanged analyzer coverage limits.
