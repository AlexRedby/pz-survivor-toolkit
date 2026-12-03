package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.KahluaTable
import sun.misc.Unsafe
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.core.NetTimedAction
import zombie.core.Transaction.TransactionState
import zombie.entity.Component
import zombie.entity.ComponentContainer
import zombie.entity.ComponentType
import zombie.entity.components.fluids.FluidContainer
import zombie.entity.util.Array as EntityArray
import zombie.inventory.InventoryItem
import zombie.iso.objects.IsoHutch
import zombie.network.fields.character.ConnectionPlayer

internal object HutchCleaningOutcomeChecks {
    fun run(player: IsoPlayer, connection: ActionAcknowledgementChecks.Connection) {
        val unsafe = Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null) as Unsafe
        fun <T> bare(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))
        val hutch = bare(IsoHutch::class.java)
        val water = bare(InventoryItem::class.java)
        val mop = bare(InventoryItem::class.java)
        val fluid = bare(FluidContainer::class.java)
        val components = bare(ComponentContainer::class.java)
        val index = ComponentType.FluidContainer.GetID().toInt()
        NativeFixtureAccess.set(components, "componentList", EntityArray<Component>(false, 1).apply { add(fluid) })
        NativeFixtureAccess.set(components, "componentArray", arrayOfNulls<Component>(index + 1).also { it[index] = fluid })
        NativeFixtureAccess.set(water, "components", components)
        val env = LuaManager.env
        val source = Files.readString(Path.of("media/lua/shared/TimedActions/Animals/ISHutchCleanFloor.lua"))
        val base = "local function require() end; local ISBaseTimedAction = {derive = function() return {} end}\n"
        LuaManager.thread.call(LuaCompiler.loadstring(base + source, "ISHutchCleanFloor.lua", env), emptyArray<Any?>())
        val cls = env.rawget("ISHutchCleanFloor") as KahluaTable
        cls.rawset("__index", cls)
        fun nativeAction(): NetTimedAction = NetTimedAction().apply {
            type = "ISHutchCleanFloor"
            NativeFixtureAccess.set(this, "id", 42.toByte())
            NativeFixtureAccess.set(this, "state", TransactionState.Accept)
            NativeFixtureAccess.get<ConnectionPlayer>(this, "player").set(player)
            action = LuaManager.platform.newTable().also {
                it.metatable = cls
                it.rawset("character", player)
                it.rawset("hutch", hutch)
                it.rawset("mop", mop)
                it.rawset("water", water)
                it.rawset("netAction", this)
            }
            ActionAcknowledgements.started(this)
        }
        fun done(a: NetTimedAction, state: TransactionState = TransactionState.Done): Any? {
            NativeFixtureAccess.set(a, "state", state)
            ActionAcknowledgements.settled(java.util.ArrayList(listOf(a)), false)
            return connection.messages.last().rawget("hutchOutcome")
        }
        fun stroke(a: NetTimedAction, dirt: Float, block: () -> Unit) {
            hutch.hutchDirt = dirt
            val s = checkNotNull(HutchCleaningOutcomes.enter(a, "update"))
            val previous = HutchCleaningOutcomes.swap(s)
            try { block(); HutchCleaningOutcomes.leave(s, null) } finally { HutchCleaningOutcomes.swap(previous) }
        }
        fun finalStroke(a: NetTimedAction, hasDebit: Boolean = true) {
            NativeFixtureAccess.set(fluid, "amountCache", 0.1f)
            stroke(a, 2f) {
                hutch.hutchDirt = 0f
                if (hasDebit) NativeFixtureAccess.set(fluid, "amountCache", 0.09f)
            }
        }
        val timer = nativeAction()
        finalStroke(timer)
        check(done(timer) == "completed")
        val clean = nativeAction()
        finalStroke(clean)
        stroke(clean, 0f) { clean.forceComplete() }
        check(done(clean) == "completed")
        val dry = nativeAction()
        finalStroke(dry)
        stroke(dry, 0f) { dry.action.rawset("water", null); dry.forceComplete() }
        check(done(dry) == "unfinished") { "water shortage at zero dirt earned a return" }
        val interrupted = nativeAction()
        finalStroke(interrupted)
        interrupted.forceComplete()
        check(done(interrupted) == "unfinished")
        val observer = nativeAction()
        val worker = nativeAction()
        finalStroke(worker)
        stroke(observer, 0f) { observer.forceComplete() }
        check(done(observer) == "unfinished" && done(worker) == "completed")
        val unpaid = nativeAction()
        finalStroke(unpaid, false)
        check(done(unpaid) != "completed")
        val rejected = nativeAction()
        finalStroke(rejected)
        check(done(rejected, TransactionState.Reject) == null)
        println("HUTCH_CLEANING_OUTCOME_CHECKS_PASS")
    }
}
