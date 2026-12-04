package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.KahluaTable
import se.krka.kahlua.vm.JavaFunction
import sun.misc.Unsafe
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.characters.IsoZombie
import zombie.core.NetTimedAction
import zombie.core.Transaction.TransactionState
import zombie.core.properties.PropertyContainer
import zombie.inventory.InventoryItem
import zombie.entity.Component
import zombie.entity.ComponentContainer
import zombie.entity.ComponentType
import zombie.entity.components.fluids.Fluid
import zombie.entity.components.fluids.FluidContainer
import zombie.entity.util.Array as EntityArray
import zombie.inventory.ItemContainer
import zombie.inventory.types.DrainableComboItem
import zombie.inventory.types.InventoryContainer
import zombie.inventory.types.Clothing
import zombie.inventory.types.ComboItem
import zombie.iso.IsoGridSquare
import zombie.iso.IsoMovingObject
import zombie.iso.SpriteDetails.IsoFlagType
import zombie.network.PZNetKahluaTableImpl
import zombie.network.ServerMap
import zombie.network.fields.character.ConnectionPlayer
import zombie.scripting.objects.Item

/** Real authority receipts and stock Kahlua source; world mutation is an explicit test boundary. */
internal object ExtinguishFireOutcomeChecks {
    class Map : ServerMap() {
        lateinit var cells: List<IsoGridSquare>
        override fun getGridSquare(x: Int, y: Int, z: Int): IsoGridSquare? =
            cells.firstOrNull { it.x == x && it.y == y && it.z == z }
    }
    fun run(player: IsoPlayer, other: IsoPlayer, connection: ActionAcknowledgementChecks.Connection) {
        check(ExtinguishFireOutcomes.supported)
        val unsafe = Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null) as Unsafe
        fun <T> bare(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))
        val env = LuaManager.env
        fun lua(code: String): Any? = LuaManager.thread.call(LuaCompiler.loadstring(code, "extinguish-outcome-fixture", env), emptyArray<Any?>())
        lua("local require=function()end;local ISBaseTimedAction={derive=function(self,t)return {Type=t}end};" +
            Files.readString(Path.of("media/lua/shared/TimedActions/ISPutOutFire.lua")))
        lua(Files.readString(Path.of("media/lua/server/FireFighting/FireFighting.lua")))
        val cls = env.rawget("ISPutOutFire") as KahluaTable
        cls.rawset("__index", cls)
        val fighting = env.rawget("FireFighting") as KahluaTable
        val sourceComplete = cls.rawget("complete")
        val sourceUse = cls.rawget("useItem")
        val sourceWater = fighting.rawget("getWaterUsesInteger")
        val previousInventory = player.inventory
        val previousMap = ServerMap.instance
        val previousPrimary = player.primaryHandItem
        val previousSecondary = player.secondaryHandItem
        val previousOtherSquare = other.currentSquare
        val previousOtherFire = other.isOnFire
        val burningCharacter = bare(IsoZombie::class.java)
        val root = ItemContainer().apply { parent = player }
        NativeFixtureAccess.set(player, "inventory", root)
        fun square(x: Int, y: Int): IsoGridSquare = bare(IsoGridSquare::class.java).apply {
            this.x = x; this.y = y
            NativeFixtureAccess.set(this, "properties", PropertyContainer())
            NativeFixtureAccess.set(this, "movingObjects", ArrayList<IsoMovingObject>())
        }
        val cells = listOf(square(0, 0), square(1, 0), square(0, 1), square(1, 1))
        val first = cells[0]
        val second = cells[1]
        val map = bare(Map::class.java).apply { this.cells = cells }
        ServerMap.instance = map
        val script = bare(Item::class.java).apply { actualWeight = 2f; disappearOnUse = true }
        fun extinguisher(id: Int = 4821, uses: Int = 5): DrainableComboItem = bare(DrainableComboItem::class.java).apply {
            module = "Base"; type = "Extinguisher"; name = "Fire extinguisher"; this.id = id
            scriptItem = script; useDelta = .1f; currentUses = uses
            container = root; root.items.add(this)
        }
        var tool = extinguisher()
        fun fresh(uses: Int = 5, ground: Boolean = true, character: Boolean = false, keep: Boolean = false, transaction: Byte = 44): NetTimedAction {
            root.items.clear(); script.disappearOnUse = !keep
            tool = extinguisher(uses = uses)
            NativeFixtureAccess.set(player, "primaryHandItem", null); NativeFixtureAccess.set(player, "secondaryHandItem", null)
            for (square in cells) { square.properties.unset(IsoFlagType.burning); square.movingObjects.clear() }
            if (ground) first.properties.set(IsoFlagType.burning)
            burningCharacter.setOnFire(character); NativeFixtureAccess.set(burningCharacter, "current", first)
            if (character) first.movingObjects.add(burningCharacter)
            cls.rawset("complete", sourceComplete); cls.rawset("useItem", sourceUse)
            fighting.rawset("getWaterUsesInteger", sourceWater)
            return NetTimedAction().apply {
                type = "ISPutOutFire"
                NativeFixtureAccess.set(this, "id", transaction)
                NativeFixtureAccess.set(this, "state", TransactionState.Accept)
                NativeFixtureAccess.get<ConnectionPlayer>(this, "player").set(player)
                action = LuaManager.platform.newTable().also {
                    it.metatable = cls; it.rawset("character", player); it.rawset("item", tool)
                    it.rawset("usesPerSquare", 1.0); it.rawset("netAction", this)
                    it.rawset("squares", PZNetKahluaTableImpl(java.util.LinkedHashMap()).apply {
                        cells.forEachIndexed { index, square -> rawset((index + 1).toDouble(), square) }
                    })
                }
                ActionAcknowledgements.started(this)
            }
        }
        fun done(action: NetTimedAction, state: TransactionState = TransactionState.Done, stopped: Boolean = false): Any? {
            if (!stopped) NativeFixtureAccess.set(action, "state", state)
            ActionAcknowledgements.settled(java.util.ArrayList(listOf(action)), stopped)
            return connection.messages.last().rawget("extinguishOutcome")
        }
        fun enter(action: NetTimedAction) = checkNotNull(ExtinguishFireOutcomes.enter(action)) { "stock extinguish source/area rejected" }
        fun finish(action: NetTimedAction, debit: Int = 1, ground: Boolean = true, character: Boolean = true,
            result: Boolean = true, failure: Throwable? = null) {
            val completion = enter(action)
            tool.currentUses -= debit
            if (ground) first.properties.unset(IsoFlagType.burning)
            if (character) burningCharacter.setOnFire(false)
            ExtinguishFireOutcomes.leave(completion, result, failure)
        }
        fun consumed(stale: Boolean = false): NetTimedAction {
            val action = fresh(uses = 1)
            val completion = enter(action)
            // Exercise the real stock depletion branch without network transport.
            root.parent = null
            try { tool.Use(false, false, false) } finally { root.parent = player }
            check(tool.currentUses == 0 && root.getItemById(tool.id.toLong()) == null)
            if (stale) tool.container = root
            first.properties.unset(IsoFlagType.burning)
            ExtinguishFireOutcomes.leave(completion, true, null)
            return action
        }
        fun water(amount: Float, fluidType: Fluid = Fluid.Water,
            itemClass: Class<out InventoryItem> = ComboItem::class.java): Pair<NetTimedAction, FluidContainer> {
            val action = fresh()
            root.items.clear()
            val item = bare(itemClass).apply {
                module = "Base"; type = "WaterBottle"; name = "Water"; id = 5921; scriptItem = script; container = root
            }
            root.items.add(item)
            val fluid = FluidContainer.CreateContainer().apply { capacity = 20f; addFluid(fluidType, amount) }
            check(fluid.javaClass == FluidContainer::class.java) { "native component factory changed its fluid class" }
            val components = bare(ComponentContainer::class.java)
            val index = ComponentType.FluidContainer.GetID().toInt()
            NativeFixtureAccess.set(components, "componentList", EntityArray<Component>(false, 1).apply { add(fluid) })
            NativeFixtureAccess.set(components, "componentArray", arrayOfNulls<Component>(index + 1).also { it[index] = fluid })
            NativeFixtureAccess.set(item, "components", components)
            action.action.rawset("item", item); action.action.rawset("usesPerSquare", 10.0)
            env.rawset("ZomboidGlobals", LuaManager.platform.newTable().apply {
                rawset("fireFightingFluidContainerMillilitresPerUse", 100.0)
            })
            return action to fluid
        }
        fun pour(fluid: FluidContainer, uses: Int) {
            repeat(uses) { fluid.adjustAmount((fluid.amount.toDouble() - .1).coerceAtLeast(0.0).toFloat()) }
        }
        fun stockWaterUse(fluid: FluidContainer): Int {
            // Execute the reviewed game's actual useItem/helper closures. Only method exposure is
            // doubled; amount adjustment runs on the real native FluidContainer.
            val previousGlobals = listOf("instanceof", "ComponentType", "math").associateWith { env.rawget(it) }
            var adjustments = 0
            try {
                env.rawset("instanceof", JavaFunction { frame, _ -> frame.push(false); 1 })
                env.rawset("ComponentType", LuaManager.platform.newTable().apply { rawset("FluidContainer", "fluid") })
                env.rawset("math", LuaManager.platform.newTable().apply {
                    rawset("floor", JavaFunction { frame, _ -> frame.push(kotlin.math.floor(frame.get(0) as Double)); 1 })
                })
                val primary = LuaManager.platform.newTable().apply {
                    rawset("getFluidTypeString", JavaFunction { frame, _ -> frame.push(fluid.primaryFluid.fluidTypeString); 1 })
                }
                val component = LuaManager.platform.newTable().apply {
                    rawset("getAmount", JavaFunction { frame, _ -> frame.push(fluid.amount.toDouble()); 1 })
                    rawset("adjustAmount", JavaFunction { frame, _ ->
                        fluid.adjustAmount((frame.get(1) as Double).toFloat()); adjustments++; 0
                    })
                    rawset("getPrimaryFluid", JavaFunction { frame, _ -> frame.push(if (fluid.primaryFluid == null) null else primary); 1 })
                }
                val item = LuaManager.platform.newTable().apply {
                    rawset("getFluidContainer", JavaFunction { frame, _ -> frame.push(component); 1 })
                    rawset("hasComponent", JavaFunction { frame, _ -> frame.push(true); 1 })
                }
                val table = LuaManager.platform.newTable().apply { rawset("item", item); rawset("usesPerSquare", 10.0) }
                LuaManager.thread.call(sourceUse, arrayOf(table))
                return adjustments
            } finally { previousGlobals.forEach { (key, value) -> env.rawset(key, value) } }
        }
        try {
            val paid = fresh()
            val started = connection.messages.last()
            val stats = connection.stats
            finish(paid)
            check(done(paid) == "completed")
            check(connection.messages.last().rawget("token") == started.rawget("token"))
            check(connection.stats == stats) { "witness changed native item replication" }
            check(ExtinguishFireOutcomes.take(paid, "duplicate", "completed") == "unavailable")
            val character = fresh(ground = false, character = true)
            finish(character, ground = false); check(done(character) == "completed")
            val both = fresh(character = true)
            finish(both); check(done(both) == "completed" && tool.currentUses == 4)
            val laterSquare = fresh(ground = false)
            second.properties.set(IsoFlagType.burning)
            val later = enter(laterSquare); tool.currentUses--
            second.properties.unset(IsoFlagType.burning)
            ExtinguishFireOutcomes.leave(later, true, null)
            check(done(laterSquare) == "completed") { "first used square need not be the area's first square" }
            val empty = fresh(ground = false)
            finish(empty, debit = 0); check(done(empty) == "unfinished")
            val unpaid = fresh(); finish(unpaid, debit = 0); check(done(unpaid) == "unfinished")
            val wrongDebit = fresh(); finish(wrongDebit, debit = 2); check(done(wrongDebit) != "completed")
            val noEffect = fresh(); finish(noEffect, ground = false); check(done(noEffect) == "unfinished")
            fun burningVictim(square: IsoGridSquare = first) {
                other.setOnFire(true)
                NativeFixtureAccess.set(other, "current", square)
                square.movingObjects.add(other)
            }

            val playerOnly = fresh(ground = false)
            burningVictim()
            finish(playerOnly, ground = false)
            check(done(playerOnly) == "unfinished") { "native STOP_BURNING send alone was credited as a confirmed player effect" }
            check(connection.messages.last().rawget("extinguishPaid") == null)

            val earlier = fresh(ground = false)
            burningVictim()
            finish(earlier, ground = false)
            val laterAttempt = fresh(ground = false, transaction = 45)
            burningVictim()
            val laterScope = enter(laterAttempt)
            tool.currentUses--
            // The first stop and owner replication may straddle a second native
            // attempt. The false replica is not a receipt for either action.
            other.setOnFire(false)
            ExtinguishFireOutcomes.leave(laterScope, true, null)
            for (attempt in listOf(laterAttempt, earlier)) {
                check(done(attempt) == "unfinished") { "overlapping player stop was credited to an unconfirmed action" }
                check(connection.messages.last().rawget("extinguishPaid") == null)
            }

            val mixed = fresh()
            burningVictim()
            finish(mixed)
            check(done(mixed) == "completed" && other.isOnFire && tool.currentUses == 4) {
                "the player replica must not suppress a confirmed and paid ground effect on the same square"
            }
            other.setOnFire(previousOtherFire); NativeFixtureAccess.set(other, "current", previousOtherSquare)
            val unrelated = fresh(); second.properties.set(IsoFlagType.burning)
            val scope = enter(unrelated); tool.currentUses--; second.properties.unset(IsoFlagType.burning)
            ExtinguishFireOutcomes.leave(scope, true, null); check(done(unrelated) == "unfinished")
            check(done(consumed()) == "completed") { "stock last-charge removal was lost" }
            check(done(consumed(stale = true)) == "completed") { "stale native container pointer replaced canonical absence" }
            val retained = fresh(uses = 1, keep = true); finish(retained)
            check(done(retained) == "completed" && tool.currentUses == 0)
            val foreignGrip = fresh(uses = 1)
            val held = enter(foreignGrip); tool.currentUses = 0; root.items.remove(tool); tool.container = null
            NativeFixtureAccess.set(player, "primaryHandItem", tool); first.properties.unset(IsoFlagType.burning)
            ExtinguishFireOutcomes.leave(held, true, null); check(done(foreignGrip) != "completed")
            val replacement = fresh(uses = 1)
            val replaced = enter(replacement); tool.currentUses = 0; root.items.remove(tool); tool.container = null
            extinguisher(); first.properties.unset(IsoFlagType.burning)
            ExtinguishFireOutcomes.leave(replaced, true, null); check(done(replacement) != "completed")
            val missing = fresh(); root.items.remove(tool)
            check(ExtinguishFireOutcomes.enter(missing) == null && done(missing) == "unavailable")
            val zero = fresh(uses = 0)
            check(ExtinguishFireOutcomes.enter(zero) == null && done(zero) == "unavailable")
            val foreign = fresh(); foreign.action.rawset("character", other)
            check(ExtinguishFireOutcomes.enter(foreign) == null && done(foreign) == "unavailable")
            val rebound = fresh()
            val reboundScope = enter(rebound); tool.currentUses--; first.properties.unset(IsoFlagType.burning)
            rebound.action.rawset("item", extinguisher(id = 4822))
            ExtinguishFireOutcomes.leave(reboundScope, true, null); check(done(rebound) == "unavailable")
            val moved = fresh()
            val movedScope = enter(moved); tool.currentUses--; first.properties.unset(IsoFlagType.burning)
            (moved.action.rawget("squares") as KahluaTable).rawset(1.0, second)
            ExtinguishFireOutcomes.leave(movedScope, true, null); check(done(moved) == "unavailable")
            for (field in listOf("complete", "useItem")) {
                val changed = fresh(); cls.rawset(field, lua("return function(self)return true end"))
                check(ExtinguishFireOutcomes.enter(changed) == null && done(changed) == "unavailable")
            }
            val changedHelper = fresh(); fighting.rawset("getWaterUsesInteger", lua("return function(item)return 0 end"))
            check(ExtinguishFireOutcomes.enter(changedHelper) == null && done(changedHelper) == "unavailable")
            val changedLate = fresh(); val changedScope = enter(changedLate)
            cls.rawset("useItem", lua("return function(self)return true end"))
            tool.currentUses--; first.properties.unset(IsoFlagType.burning)
            ExtinguishFireOutcomes.leave(changedScope, true, null); check(done(changedLate) == "unavailable")
            val repeat = fresh(); val firstScope = enter(repeat)
            check(ExtinguishFireOutcomes.enter(repeat) == null)
            tool.currentUses--; first.properties.unset(IsoFlagType.burning)
            ExtinguishFireOutcomes.leave(firstScope, true, null); check(done(repeat) == "unavailable")
            val rejected = fresh(); finish(rejected); check(done(rejected, TransactionState.Reject) == null)
            val stopped = fresh(); finish(stopped); check(done(stopped, stopped = true) == null)
            val failed = fresh(); finish(failed, failure = IllegalStateException("native failure")); check(done(failed) == "unavailable")
            val falseResult = fresh(); finish(falseResult, result = false); check(done(falseResult) == "unavailable")
            val noCallback = fresh(); check(done(noCallback) == "unavailable")
            for (type in listOf("Sandbag", "Dirtbag", "Gravelbag")) {
                val sack = fresh()
                tool.type = type; tool.useDelta = .25f; tool.currentUses = 3; tool.replaceOnDeplete = "Base.EmptySandbag"
                finish(sack); check(done(sack) == "completed")
                val receipt = connection.messages.last().rawget("extinguishPaid") as KahluaTable
                check(receipt.rawget("remainingUses") == 2.0 && receipt.rawget("fullType") == "Base.$type")
                val lastSack = fresh(uses = 1)
                tool.type = type; tool.useDelta = .25f; tool.replaceOnDeplete = "Base.EmptySandbag"
                val snapshot = enter(lastSack)
                tool.currentUses = 0; root.items.remove(tool); tool.container = null
                val emptySack = bare(InventoryContainer::class.java).apply {
                    module = "Base"; this.type = "EmptySandbag"; id = 5922; container = root
                }
                root.items.add(emptySack); first.properties.unset(IsoFlagType.burning)
                ExtinguishFireOutcomes.leave(snapshot, true, null)
                check(done(lastSack) == "completed")
                val lastReceipt = connection.messages.last().rawget("extinguishPaid") as KahluaTable
                check(lastReceipt.rawget("remainingUses") == 0.0 && lastReceipt.rawget("replacementId") == 5922.0 &&
                    lastReceipt.rawget("replacementType") == "Base.EmptySandbag")
                val lost = fresh(uses = 1)
                tool.type = type; tool.useDelta = .25f; tool.replaceOnDeplete = "Base.EmptySandbag"
                val lostScope = enter(lost); tool.currentUses = 0; root.items.clear(); tool.container = null
                first.properties.unset(IsoFlagType.burning); ExtinguishFireOutcomes.leave(lostScope, true, null)
                check(done(lost) == "unfinished") { "missing empty sack was credited" }
            }
            for (waterType in listOf(Fluid.Water, Fluid.TaintedWater)) {
                val (action, fluid) = water(3f, waterType)
                second.properties.set(IsoFlagType.burning)
                val snapshot = enter(action); val statsBefore = connection.stats
                check(stockWaterUse(fluid) == 10 && stockWaterUse(fluid) == 10)
                first.properties.unset(IsoFlagType.burning); second.properties.unset(IsoFlagType.burning)
                ExtinguishFireOutcomes.leave(snapshot, true, null)
                ExtinguishFireOutcomes.leave(snapshot, true, null)
                check(done(action) == "completed" && connection.stats == statsBefore + 1)
                val receipt = connection.messages.last().rawget("extinguishPaid") as KahluaTable
                check(receipt.rawget("kind") == "fluid" && receipt.rawget("squares") == 2.0 &&
                    receipt.rawget("remainingAmount") == fluid.amount.toDouble())
                val (unpaidWater, unchanged) = water(2f, waterType)
                val unpaidScope = enter(unpaidWater); first.properties.unset(IsoFlagType.burning)
                ExtinguishFireOutcomes.leave(unpaidScope, true, null)
                check(done(unpaidWater) == "unfinished" && unchanged.amount == 2f)
                val (wrongWater, wrongFluid) = water(2f, waterType)
                val wrongScope = enter(wrongWater); pour(wrongFluid, 9); first.properties.unset(IsoFlagType.burning)
                ExtinguishFireOutcomes.leave(wrongScope, true, null); check(done(wrongWater) == "unfinished")
                val (playerWater, playerFluid) = water(2f, waterType)
                first.properties.unset(IsoFlagType.burning)
                other.setOnFire(true); NativeFixtureAccess.set(other, "current", first); first.movingObjects.add(other)
                val playerScope = enter(playerWater); pour(playerFluid, 10)
                ExtinguishFireOutcomes.leave(playerScope, true, null); check(done(playerWater) == "unfinished")
                other.setOnFire(previousOtherFire); NativeFixtureAccess.set(other, "current", previousOtherSquare)
            }
            for (itemClass in listOf(ComboItem::class.java, InventoryContainer::class.java, Clothing::class.java)) {
                // Stock integer water uses can reach zero with a fractional dose still present.
                val (boundaryWater, boundaryFluid) = water(1f, itemClass = itemClass)
                second.properties.set(IsoFlagType.burning)
                val boundaryScope = enter(boundaryWater)
                check(stockWaterUse(boundaryFluid) == 9) { "stock float cutoff no longer matches the authority model" }
                first.properties.unset(IsoFlagType.burning)
                ExtinguishFireOutcomes.leave(boundaryScope, true, null)
                check(done(boundaryWater) == "completed" && second.has(IsoFlagType.burning))
                val boundaryReceipt = connection.messages.last().rawget("extinguishPaid") as KahluaTable
                check(boundaryReceipt.rawget("squares") == 1.0 && boundaryFluid.amount > 0f)
            }
            for ((initial, expectedSquares) in listOf(1.5f to 1, 2f to 1, 2.5f to 2)) {
                val (operation, fluid) = water(initial)
                second.properties.set(IsoFlagType.burning)
                val snapshot = enter(operation)
                repeat(expectedSquares) { check(stockWaterUse(fluid) == 10) }
                first.properties.unset(IsoFlagType.burning)
                if (expectedSquares == 2) second.properties.unset(IsoFlagType.burning)
                ExtinguishFireOutcomes.leave(snapshot, true, null)
                check(done(operation) == "completed")
                val receipt = connection.messages.last().rawget("extinguishPaid") as KahluaTable
                check(receipt.rawget("squares") == expectedSquares.toDouble() &&
                    kotlin.math.abs(fluid.amount - (initial - expectedSquares)) < .00001f)
                println("EXTINGUISH_STOCK_WATER initial=$initial remaining=${fluid.amount} squares=$expectedSquares")
            }
            val (changedDose, changedDoseFluid) = water(2f)
            val changedDoseScope = enter(changedDose); pour(changedDoseFluid, 10); first.properties.unset(IsoFlagType.burning)
            (env.rawget("ZomboidGlobals") as KahluaTable).rawset("fireFightingFluidContainerMillilitresPerUse", 200.0)
            ExtinguishFireOutcomes.leave(changedDoseScope, true, null); check(done(changedDose) == "unavailable")
            val (baseItemWater, _) = water(2f, itemClass = InventoryItem::class.java)
            check(ExtinguishFireOutcomes.enter(baseItemWater) == null && done(baseItemWater) == "unavailable") {
                "bare base fixture class was accepted as an actual stock normal item"
            }
            val (smallWater, _) = water(.5f)
            check(ExtinguishFireOutcomes.enter(smallWater) == null && done(smallWater) == "unavailable")
            val (foreignFluid, _) = water(2f, Fluid.Petrol)
            check(ExtinguishFireOutcomes.enter(foreignFluid) == null && done(foreignFluid) == "unavailable")
            println("EXTINGUISH_FIRE_OUTCOME_CHECKS_PASS (stock source, exact authority receipt/debit/area, characters, no-effect and foreign work, last-charge removal/retention, water amount and float cutoff, sack replacement identity, failures and mutation guards)")
        } finally {
            NativeFixtureAccess.set(player, "inventory", previousInventory)
            NativeFixtureAccess.set(player, "primaryHandItem", previousPrimary); NativeFixtureAccess.set(player, "secondaryHandItem", previousSecondary)
            other.setOnFire(previousOtherFire); NativeFixtureAccess.set(other, "current", previousOtherSquare)
            ServerMap.instance = previousMap
        }
    }
}
