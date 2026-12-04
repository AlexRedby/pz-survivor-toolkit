package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.KahluaTable
import sun.misc.Unsafe
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.characters.IsoZombie
import zombie.core.NetTimedAction
import zombie.core.Transaction.TransactionState
import zombie.core.properties.PropertyContainer
import zombie.inventory.ItemContainer
import zombie.inventory.types.DrainableComboItem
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
        fun fresh(uses: Int = 5, ground: Boolean = true, character: Boolean = false, keep: Boolean = false): NetTimedAction {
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
                NativeFixtureAccess.set(this, "id", 44.toByte())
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
            val playerOnly = fresh(ground = false)
            other.setOnFire(true); NativeFixtureAccess.set(other, "current", first); first.movingObjects.add(other)
            finish(playerOnly, ground = false)
            check(done(playerOnly) == "unfinished") { "native STOP_BURNING send alone was credited as a confirmed player effect" }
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
            println("EXTINGUISH_FIRE_OUTCOME_CHECKS_PASS (stock source, exact authority receipt/debit/area, characters, no-effect and foreign work, last-charge removal/retention, failures and mutation guards)")
        } finally {
            NativeFixtureAccess.set(player, "inventory", previousInventory)
            NativeFixtureAccess.set(player, "primaryHandItem", previousPrimary); NativeFixtureAccess.set(player, "secondaryHandItem", previousSecondary)
            other.setOnFire(previousOtherFire); NativeFixtureAccess.set(other, "current", previousOtherSquare)
            ServerMap.instance = previousMap
        }
    }
}
