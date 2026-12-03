package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.JavaFunction
import se.krka.kahlua.vm.KahluaTable
import se.krka.kahlua.vm.KahluaUtil
import sun.misc.Unsafe
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.characters.animals.IsoAnimal
import zombie.core.NetTimedAction
import zombie.core.Transaction.TransactionState
import zombie.inventory.InventoryItem
import zombie.inventory.ItemContainer
import zombie.inventory.types.Food
import zombie.iso.IsoCell
import zombie.network.fields.character.ConnectionPlayer

/** Execute the installed arrival callback through the woven stopLuringAnimals / forceComplete methods. */
internal object LureOutcomeChecks {
    class Cow : IsoAnimal(null as IsoCell?) {
        var consume = false
        override fun eatFromLured(actor: IsoPlayer, bait: InventoryItem) {
            if (consume) NativeFixtureAccess.set(bait, "container", null)
        }
        override fun cancelLuring() {}
    }

    fun run(player: IsoPlayer, connection: ActionAcknowledgementChecks.Connection) {
        val unsafe = Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null) as Unsafe
        fun <T> bare(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))
        val cow = bare(Cow::class.java)
        val bait = bare(Food::class.java)
        val inventory = bare(ItemContainer::class.java)
        val fields = listOf("primaryHandItem", "inventory", "luredAnimals")
        val previous = fields.map { NativeFixtureAccess.get<Any?>(player, it) }
        NativeFixtureAccess.set(player, "primaryHandItem", bait)
        NativeFixtureAccess.set(player, "inventory", inventory)
        NativeFixtureAccess.set(player, "luredAnimals", arrayListOf(cow))
        val env = LuaManager.env
        val platform = LuaManager.platform
        val classes = KahluaUtil.getClassMetatables(platform, env)
        val source = Files.readString(Path.of("media/lua/shared/TimedActions/Animals/ISLureAnimal.lua"))
        val prefix = "local function require() end; local ISBaseTimedAction = {derive=function() return {} end};\n"
        LuaManager.thread.call(LuaCompiler.loadstring(prefix + source, "ISLureAnimal.lua", env), emptyArray<Any?>())
        val cls = env.rawget("ISLureAnimal") as KahluaTable
        cls.rawset("__index", cls)
        val seen = platform.newTable()
        val nearby = platform.newTable()
        seen.rawset("size", JavaFunction { f, _ -> f.push(1.0) })
        seen.rawset("get", JavaFunction { f, _ -> f.push(nearby) })
        nearby.rawset("DistTo", JavaFunction { f, _ -> f.push(1.0) })
        val previousServer = env.rawget("isServer")
        env.rawset("isServer", JavaFunction { f, _ -> f.push(true) })
        val restored = mutableMapOf<Class<*>, Any?>()
        fun expose(type: Class<*>, vararg functions: Pair<String, JavaFunction>) {
            restored[type] = classes.rawget(type)
            val index = platform.newTable()
            for ((key, fn) in functions) index.rawset(key, fn)
            classes.rawset(type, platform.newTable().also { it.rawset("__index", index) })
        }
        expose(player.javaClass, "getLuredAnimals" to JavaFunction { f, _ -> f.push(seen) },
            "stopLuringAnimals" to JavaFunction { f, _ -> player.stopLuringAnimals(f.get(1) == true); 0 })
        expose(NetTimedAction::class.java, "forceComplete" to JavaFunction { f, _ -> (f.get(0) as NetTimedAction).forceComplete(); 0 })
        fun nativeAction(): NetTimedAction = NetTimedAction().apply {
            type = "ISLureAnimal"
            NativeFixtureAccess.set(this, "id", 42.toByte())
            NativeFixtureAccess.set(this, "state", TransactionState.Accept)
            NativeFixtureAccess.get<ConnectionPlayer>(this, "player").set(player)
            NativeFixtureAccess.set(bait, "container", inventory)
            action = platform.newTable().also {
                it.metatable = cls
                it.rawset("netAction", this)
                it.rawset("character", player)
                it.rawset("item", bait)
            }
            ActionAcknowledgements.started(this)
        }
        fun done(a: NetTimedAction, state: TransactionState = TransactionState.Done): Any? {
            NativeFixtureAccess.set(a, "state", state)
            ActionAcknowledgements.settled(java.util.ArrayList(listOf(a)), false)
            return connection.messages.last().rawget("lureOutcome")
        }
        try {
            val natural = nativeAction()
            cow.consume = true
            natural.animEvent("update", "")
            check(bait.container == null && done(natural) == "completed") { "paid stock arrival lost its receipt" }
            val unpaid = nativeAction()
            cow.consume = false
            unpaid.animEvent("update", "")
            check(done(unpaid) == "unfinished")
            val external = nativeAction()
            external.forceComplete()
            cow.consume = true
            external.animEvent("update", "")
            check(done(external) == "unfinished") { "later feeding earned a return for an earlier force" }
            val foreign = nativeAction()
            player.stopLuringAnimals(true)
            foreign.forceComplete()
            check(done(foreign) == "unfinished")
            val canceled = nativeAction()
            canceled.animEvent("update", "")
            check(done(canceled, TransactionState.Reject) == null)
        } finally {
            env.rawset("isServer", previousServer)
            for ((type, old) in restored) classes.rawset(type, old)
            for ((index, field) in fields.withIndex()) NativeFixtureAccess.set(player, field, previous[index])
        }
        println("LURE_OUTCOME_CHECKS_PASS")
    }
}
