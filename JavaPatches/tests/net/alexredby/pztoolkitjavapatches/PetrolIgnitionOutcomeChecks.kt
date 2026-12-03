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
import zombie.entity.components.fluids.Fluid
import zombie.entity.components.fluids.FluidContainer
import zombie.entity.util.Array as EntityArray
import zombie.inventory.InventoryItem
import zombie.inventory.ItemContainer
import zombie.globalObjects.GlobalObjectLookup
import zombie.globalObjects.SGlobalObjects
import zombie.iso.IsoGridSquare
import zombie.iso.IsoMetaGrid
import zombie.iso.IsoObject
import zombie.iso.IsoWorld
import zombie.iso.objects.IsoBarbecue
import zombie.iso.objects.IsoFireplace
import zombie.network.fields.character.ConnectionPlayer
import zombie.network.ServerMap

internal object PetrolIgnitionOutcomeChecks {
    class Map : ServerMap() {
        lateinit var supplied: IsoGridSquare
        override fun getGridSquare(x: Int, y: Int, z: Int): IsoGridSquare? =
            if (x == 0 && y == 0 && z == 0) supplied else null
    }
    fun run(player: IsoPlayer, other: IsoPlayer, connection: ActionAcknowledgementChecks.Connection) {
        check(PetrolIgnitionOutcomes.supported)
        val unsafe = Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null) as Unsafe
        fun <T> bare(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))
        val env = LuaManager.env
        fun lua(code: String): Any? = LuaManager.thread.call(LuaCompiler.loadstring(code, "petrol-outcome-fixture", env), emptyArray<Any?>())
        val base = "local require=function()end;local ISBaseTimedAction={derive=function()return {}end};"
        for ((path, kind) in listOf("Camping/TimedActions/ISLightFromPetrol.lua" to "ISLightFromPetrol",
            "TimedActions/ISBBQLightFromPetrol.lua" to "ISBBQLightFromPetrol")) {
            lua(base + Files.readString(Path.of("media/lua/shared/$path")))
            val cls = env.rawget(kind) as KahluaTable
            cls.rawset("__index", cls)
        }
        env.rawset("ZomboidGlobals", LuaManager.platform.newTable().apply { rawset("LightFromPetrolAmount", 0.1) })
        val previousInventory = player.inventory
        val inventory = ItemContainer().apply { parent = player }
        NativeFixtureAccess.set(player, "inventory", inventory)
        val can = bare(InventoryItem::class.java)
        val lighter = bare(InventoryItem::class.java)
        NativeFixtureAccess.set(can, "id", 3412)
        NativeFixtureAccess.set(lighter, "id", 3413)
        val fluid = FluidContainer.CreateContainer().apply { capacity = 2f }
        fluid.addFluid(Fluid.Petrol, 1f)
        val components = bare(ComponentContainer::class.java)
        val index = ComponentType.FluidContainer.GetID().toInt()
        NativeFixtureAccess.set(components, "componentList", EntityArray<Component>(false, 1).apply { add(fluid) })
        NativeFixtureAccess.set(components, "componentArray", arrayOfNulls<Component>(index + 1).also { it[index] = fluid })
        NativeFixtureAccess.set(can, "components", components)
        for (item in listOf(can, lighter)) { inventory.items.add(item); item.container = inventory }
        val square = bare(IsoGridSquare::class.java)
        NativeFixtureAccess.set(square, "objects", ArrayList<IsoObject>())
        val bbq = bare(IsoBarbecue::class.java)
        val fireplace = bare(IsoFireplace::class.java)
        for (target in listOf(bbq, fireplace)) {
            target.square = square
            square.objects.add(target)
            NativeFixtureAccess.set(target, "fuelAmountMinutes", 20)
        }
        fun setLit(target: IsoObject, value: Boolean) {
            if (target is IsoBarbecue) target.setLit(value) else (target as IsoFireplace).setLit(value)
        }
        fun fresh(target: IsoObject = bbq, kind: String = "ISBBQLightFromPetrol"): NetTimedAction {
            fluid.adjustAmount(1f)
            setLit(bbq, false); setLit(fireplace, false)
            return NetTimedAction().apply {
                type = kind
                NativeFixtureAccess.set(this, "id", 43.toByte())
                NativeFixtureAccess.set(this, "state", TransactionState.Accept)
                NativeFixtureAccess.get<ConnectionPlayer>(this, "player").set(player)
                action = LuaManager.platform.newTable().also {
                    it.metatable = env.rawget(type) as KahluaTable
                    it.rawset("character", player); it.rawset("petrol", can); it.rawset("lighter", lighter)
                    it.rawset("bbq", target); it.rawset("netAction", this)
                }
                ActionAcknowledgements.started(this)
            }
        }
        fun done(action: NetTimedAction, state: TransactionState = TransactionState.Done): Any? {
            NativeFixtureAccess.set(action, "state", state)
            ActionAcknowledgements.settled(java.util.ArrayList(listOf(action)), false)
            return connection.messages.last().rawget("petrolOutcome")
        }
        fun finish(action: NetTimedAction, target: IsoObject = bbq, debit: Float = 0.1f,
            light: Boolean = true, success: Boolean = true, failure: Throwable? = null) {
            val scope = checkNotNull(PetrolIgnitionOutcomes.enter(action))
            fluid.adjustAmount(fluid.amount - debit)
            if (light) setLit(target, true)
            PetrolIgnitionOutcomes.leave(scope, success, failure)
        }
        try {
            for (target in listOf(bbq, fireplace)) {
                val paid = fresh(target)
                val stats = connection.stats
                finish(paid, target)
                check(done(paid) == "completed") { "native ${target.javaClass.simpleName} paid transition lost" }
                check(connection.stats == stats + 1) { "authoritative fluid stats were not sent" }
                check(PetrolIgnitionOutcomes.take(paid, "duplicate", "completed") == null)
            }
            val unpaid = fresh(); finish(unpaid, debit = 0f); check(done(unpaid) == null)
            val wrongDebit = fresh(); finish(wrongDebit, debit = 0.2f); check(done(wrongDebit) == null)
            val wrongTarget = fresh(); finish(wrongTarget, target = fireplace); check(done(wrongTarget) == null)
            val alreadyLit = fresh(); bbq.setLit(true); finish(alreadyLit); check(done(alreadyLit) == null)
            val rejected = fresh(); finish(rejected); check(done(rejected, TransactionState.Reject) == null)
            val failed = fresh(); finish(failed, failure = IllegalStateException("native failure")); check(done(failed) == null)
            val falseResult = fresh(); finish(falseResult, success = false); check(done(falseResult) == null)
            val stopped = fresh(); finish(stopped)
            ActionAcknowledgements.settled(java.util.ArrayList(listOf(stopped)), true)
            check(connection.messages.last().rawget("petrolOutcome") == null)
            val foreignOwner = fresh(); foreignOwner.action.rawset("character", other)
            check(PetrolIgnitionOutcomes.enter(foreignOwner) == null); done(foreignOwner)
            val replacement = fresh()
            val scope = checkNotNull(PetrolIgnitionOutcomes.enter(replacement))
            fluid.adjustAmount(0.9f); bbq.setLit(true); replacement.action.rawset("petrol", lighter)
            PetrolIgnitionOutcomes.leave(scope, true, null); check(done(replacement) == null)
            val changedSource = fresh()
            changedSource.action.rawset("complete", lua("return function(self)return true end"))
            check(PetrolIgnitionOutcomes.enter(changedSource) == null); done(changedSource)
            val detached = fresh(); square.objects.remove(bbq)
            check(PetrolIgnitionOutcomes.enter(detached) == null); done(detached); square.objects.add(bbq)
            val originalMap = ServerMap.instance
            try {
                ServerMap.instance = bare(Map::class.java).apply { supplied = square }
                val meta = bare(IsoMetaGrid::class.java)
                NativeFixtureAccess.set(meta, "width", 1); NativeFixtureAccess.set(meta, "height", 1)
                GlobalObjectLookup.init(meta)
                val system = SGlobalObjects.newSystem("campfire")
                val global = system.newObject(0, 0, 0)
                val camp = global.modData
                val target = bare(IsoObject::class.java).apply { name = "Campfire"; this.square = square }
                square.objects.add(target)
                val bootstrap = "local require=function()end;local isClient=function()return false end;" +
                    "local Events=setmetatable({},{__index=function()return {Add=function()end}end});" +
                    "local SGlobalObjects={getSystemCount=function()return 0 end};"
                for (path in listOf("shared/ISBaseObject.lua", "server/Map/SGlobalObjectSystem.lua",
                    "server/Map/SGlobalObject.lua", "server/Camping/SCampfireGlobalObject.lua", "server/Camping/SCampfireSystem.lua")) {
                    lua(bootstrap + Files.readString(Path.of("media/lua/$path")))
                }
                val ownerClass = env.rawget("SCampfireSystem") as KahluaTable
                val campClass = env.rawget("SCampfireGlobalObject") as KahluaTable
                ownerClass.rawset("__index", ownerClass); campClass.rawset("__index", campClass)
                val owner = system.modData.apply { metatable = ownerClass; rawset("system", system) }
                ownerClass.rawset("instance", owner)
                camp.metatable = campClass
                camp.rawset("globalObject", global); camp.rawset("luaSystem", owner)
                camp.rawset("x", 0.0); camp.rawset("y", 0.0); camp.rawset("z", 0.0); camp.rawset("fuelAmt", 20.0)
                fun campAction(): NetTimedAction = fresh(kind = "ISLightFromPetrol").apply {
                    action.rawset("bbq", null)
                    action.rawset("campfire", LuaManager.platform.newTable().apply {
                        rawset("x", 0.0); rawset("y", 0.0); rawset("z", 0.0)
                    })
                    camp.rawset("isLit", false); target.modData.rawset("isLit", false)
                }
                fun paidCamp(action: NetTimedAction, physical: IsoObject = target) {
                    val s = checkNotNull(PetrolIgnitionOutcomes.enter(action)) { "stock campfire resolver/source fixture rejected" }
                    fluid.adjustAmount(0.9f); camp.rawset("isLit", true); physical.modData.rawset("isLit", true)
                    PetrolIgnitionOutcomes.leave(s, true, null)
                }
                val campPaid = campAction(); paidCamp(campPaid); check(done(campPaid) == "completed")
                val staleClient = campAction()
                (staleClient.action.rawget("campfire") as KahluaTable).rawset("isLit", true)
                paidCamp(staleClient); check(done(staleClient) == "completed") { "untrusted serialized lit cache replaced physical flag" }
                val campWrong = campAction(); paidCamp(campWrong, bbq); check(done(campWrong) == null)
                val campLit = campAction(); target.modData.rawset("isLit", true)
                paidCamp(campLit); check(done(campLit) == null)
                val campSource = campAction()
                camp.rawset("lightFire", lua("return function(self)self.isLit=true end"))
                check(PetrolIgnitionOutcomes.enter(campSource) == null); done(campSource)
                camp.rawset("lightFire", null)
            } finally { ServerMap.instance = originalMap }
            println("PETROL_IGNITION_OUTCOME_CHECKS_PASS (stock fingerprints, exact debit/target/owner, campfire/BBQ/fireplace, stale cache, no-effect/failure/stop/reject, native stats)")
        } finally { NativeFixtureAccess.set(player, "inventory", previousInventory) }
    }
}
