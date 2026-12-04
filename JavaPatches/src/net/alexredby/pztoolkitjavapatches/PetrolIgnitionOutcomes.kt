package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import kotlin.math.abs
import me.zed_0xff.zombie_buddy.Accessor
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.vm.LuaClosure
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.core.NetTimedAction
import zombie.entity.components.fluids.Fluid
import zombie.entity.components.fluids.FluidContainer
import zombie.globalObjects.SGlobalObjects
import zombie.inventory.InventoryItem
import zombie.iso.IsoGridSquare
import zombie.iso.IsoObject
import zombie.iso.IsoWorld
import zombie.iso.objects.IsoBarbecue
import zombie.iso.objects.IsoFireplace
import zombie.network.GameServer
import zombie.network.PZNetKahluaTableImpl
import zombie.network.fields.character.ConnectionPlayer

/** Attribute the stock debit and this target's ignition to one authority completion. */
internal object PetrolIgnitionOutcomes {
    private val callbacks = mapOf(
        "ISLightFromPetrol" to "6c984804f931923c5a38c0c64c9cb5ca28c94da5a071e544b86f402bcd7c15e2",
        "ISBBQLightFromPetrol" to "5a26cd19076b2658fbc04250e6d11f8415dca3c40469d86fda9c985803811b4c",
    )
    internal val supported = ActionAcknowledgements.SUPPORTED && arrayOf(
        "zombie/entity/components/fluids/FluidContainer.class" to "d974c19ef337dda0c5de0b26c0910247c6ee62619056b64254224940a4b0c871",
        "zombie/iso/objects/IsoBarbecue.class" to "1ea662f22635c0e58e5df4c4216dc57994b68d07fda8fcf3e2bad60d1f153442",
        "zombie/iso/objects/IsoFireplace.class" to "fc3a685528251689612c9f90aadeb68354ab42d99b5060cc18e7df447cbabe78",
        "zombie/globalObjects/SGlobalObjects.class" to "1c616c7fa4f5130af580486b549759b342b1bdb9e9933d44c63bbbd086d89715",
        "zombie/globalObjects/GlobalObjectSystem.class" to "9f0c61670899f3203d717b53b6018f2d28f2bada94307738483f4afa0014a024",
        "zombie/inventory/InventoryItem.class" to "b45d4438636509d992aaa7b7505ef8323cd898947efc27bf1f7e762951d6643d",
        "zombie/network/packets/ItemStatsPacket.class" to "a553efea09930272533fb4c8155ccc464069f7c6577996b1bbde35531925c3a7",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
    private val paid = WeakHashMap<NetTimedAction, String>()

    class Completion internal constructor(
        internal val action: NetTimedAction, internal val token: String, internal val table: KahluaTableImpl,
        internal val actor: IsoPlayer, internal val can: InventoryItem, internal val lighter: InventoryItem,
        internal val fluid: FluidContainer, internal val before: Float, internal val dose: Double,
        internal val targetField: Any, internal val target: IsoObject, internal val square: IsoGridSquare,
        internal val campfire: KahluaTableImpl?, internal val initiallyLit: Boolean,
    )

    internal fun direct(value: Any?) = (value as? KahluaTableImpl)?.takeIf {
        it.javaClass == KahluaTableImpl::class.java && it.rewriteTable == null &&
            it.delegate.javaClass == java.util.LinkedHashMap::class.java
    }
    private fun fields(value: Any?): Map<Any, Any>? = direct(value)?.delegate ?: (value as? PZNetKahluaTableImpl)?.takeIf {
        it.javaClass == PZNetKahluaTableImpl::class.java && it.rewriteTable == null && it.metatable == null &&
            it.delegate.javaClass == java.util.LinkedHashMap::class.java
    }?.delegate
    internal fun original(table: KahluaTableImpl, name: String, hash: String): Boolean {
        var current = table
        repeat(5) {
            val callback = current.delegate[name]
            if (callback != null) {
                val closure = callback as? LuaClosure ?: return false
                val p = closure.prototype
                return closure.env === LuaManager.env && closure.upvalues.isEmpty() && p.prototypes.isEmpty() &&
                    p.code.size <= 1024 && p.constants.size <= 128 && LuaPrototypeFingerprint.leaf(p) == hash
            }
            current = direct(current.metatable) ?: return false
            if (current.delegate["__index"] !== current) return false
        }
        return false
    }
    private fun coordinate(value: Any?): Int? = (value as? Double)?.takeIf {
        it.isFinite() && it == it.toInt().toDouble()
    }?.toInt()
    private fun lit(target: IsoObject): Boolean = when (target.javaClass) {
        IsoBarbecue::class.java -> (target as IsoBarbecue).isLit
        IsoFireplace::class.java -> (target as IsoFireplace).isLit
        else -> false
    }
    private fun fuel(target: IsoObject): Boolean = when (target.javaClass) {
        IsoBarbecue::class.java -> (target as IsoBarbecue).hasFuel()
        IsoFireplace::class.java -> (target as IsoFireplace).hasFuel()
        else -> false
    }

    private fun campfire(input: Any): Pair<KahluaTableImpl, IsoObject>? {
        val coords = fields(input) ?: return null
        val x = coordinate(coords["x"]) ?: return null
        val y = coordinate(coords["y"]) ?: return null
        val z = coordinate(coords["z"]) ?: return null
        val system = SGlobalObjects.getSystemByName("campfire") ?: return null
        val owner = direct(system.modData) ?: return null
        val cls = direct(LuaManager.env.rawget("SCampfireSystem")) ?: return null
        if (cls.delegate["instance"] !== owner || owner.delegate["system"] !== system ||
            !original(owner, "getLuaObjectAt", "c1f64a20e4cfacb0510da5224e1945d920d60ab9b71aa6863c00e714dff9fab3") ||
            !original(owner, "getIsoObjectAt", "f860cd741f95e519851def80929171f09aaaf55aa998f0423133415f2e8d9c6b") ||
            !original(owner, "getIsoObjectOnSquare", "77974867200f91e50385a1ece86158fdbbb3198be34776b60e7724e34a1d92f6") ||
            !original(owner, "isValidIsoObject", "e5cf450f89f03624641e7ebad51adf744a7ac588fb77eac9cb20fcace74d4907")) return null
        val global = system.getObjectAt(x, y, z) ?: return null
        val lua = direct(global.modData) ?: return null
        if (lua.delegate["globalObject"] !== global || lua.delegate["luaSystem"] !== owner ||
            coordinate(lua.delegate["x"]) != x || coordinate(lua.delegate["y"]) != y || coordinate(lua.delegate["z"]) != z ||
            !original(lua, "getIsoObject", "660bb0b5531fd77803d99555b8a09a38e8818525e4d0eb0b96d8abc1b0b33018") ||
            !original(lua, "lightFire", "697439a3628b079bf9e89fd475563daa1515ea1b8c6f98c6a9ba96607c4e1bd6") ||
            !original(lua, "changeFireLvl", "07fba4fb76fcdd0f4d2d43093fbc96ef59a38eb60cbcc62c468453a9f11f6e2f") ||
            !original(lua, "saveData", "d0f2f92de885615895c8bd885bcc06c02176714de7f40333889dbce54efe5dcd")) return null
        val square = IsoWorld.instance.currentCell?.getGridSquare(x, y, z) ?: return null
        if (square.objects.size > 512) return null
        val physical = square.objects.filter { it.name == "Campfire" }
        if (physical.size != 1) return null
        return lua to physical.single()
    }

    @JvmStatic fun enter(action: NetTimedAction): Completion? {
        if (!GameServer.server || !supported || action.javaClass != NetTimedAction::class.java ||
            LuaManager.thread?.debugOwnerThread !== Thread.currentThread()) return null
        val hash = callbacks[action.type] ?: return null
        val token = ActionAcknowledgements.token(action) ?: return null
        val table = direct(action.action) ?: return null
        if (table.delegate.containsKey("complete") || !original(table, "complete", hash)) return null
        val actor = table.delegate["character"] as? IsoPlayer ?: return null
        val can = table.delegate["petrol"] as? InventoryItem ?: return null
        val lighter = table.delegate["lighter"] as? InventoryItem ?: return null
        if (Accessor.tryGet<ConnectionPlayer>(action, "player", null)?.getPlayer() !== actor ||
            table.delegate["netAction"] !== action || can === lighter || can.container !== actor.inventory ||
            actor.inventory.getItemById(can.id.toLong()) !== can || lighter.container !== actor.inventory) return null
        val fluid = can.fluidContainer ?: return null
        val dose = direct(LuaManager.env.rawget("ZomboidGlobals"))?.delegate?.get("LightFromPetrolAmount") as? Double ?: return null
        val before = fluid.amount
        if (fluid.javaClass != FluidContainer::class.java || !before.isFinite() || !dose.isFinite() || dose <= 0.0 ||
            before.toDouble() < dose || !fluid.contains(Fluid.Petrol)) return null
        val input: Any
        val lua: KahluaTableImpl?
        val target: IsoObject
        val lit: Boolean
        if (action.type == "ISBBQLightFromPetrol") {
            val bbq = table.delegate["bbq"] as? IsoObject ?: return null
            if (!fuel(bbq)) return null
            input = bbq; target = bbq; lua = null; lit = lit(bbq)
        } else {
            input = table.delegate["campfire"] ?: return null
            val resolved = campfire(input) ?: return null
            lua = resolved.first; target = resolved.second
            if ((lua.delegate["fuelAmt"] as? Double)?.let { it.isFinite() && it > 0.0 } != true) return null
            lit = lua.delegate["isLit"] == true || target.modData.rawget("isLit") == true
        }
        val square = target.square ?: return null
        if (target.objectIndex < 0 || !square.objects.contains(target)) return null
        return Completion(action, token, table, actor, can, lighter, fluid, before, dose, input, target, square, lua, lit)
    }

    @JvmStatic fun leave(s: Completion?, result: Boolean, failure: Throwable?) {
        if (s == null || failure != null || !result || ActionAcknowledgements.token(s.action) != s.token ||
            s.action.action !== s.table || s.table.delegate["netAction"] !== s.action ||
            s.table.delegate["character"] !== s.actor || s.table.delegate["petrol"] !== s.can ||
            s.table.delegate["lighter"] !== s.lighter || s.can.container !== s.actor.inventory ||
            s.actor.inventory.getItemById(s.can.id.toLong()) !== s.can || s.can.fluidContainer !== s.fluid ||
            !original(s.table, "complete", callbacks[s.action.type] ?: return)) return
        val after = s.fluid.amount
        val expected = (s.before.toDouble() - s.dose).toFloat().coerceAtLeast(0f)
        val tolerance = maxOf(0.000001f, Math.ulp(expected) * 4f)
        if (!after.isFinite() || after < 0f || after >= s.before || tolerance >= s.dose / 16 ||
            abs(after - expected) > tolerance) return
        // Stock adjustAmount does not sync. Use the existing authoritative item
        // stats packet; the return transaction still resolves the server's item ID.
        GameServer.sendItemStats(s.can)
        if (s.initiallyLit || s.target.square !== s.square || s.target.objectIndex < 0 ||
            !s.square.objects.contains(s.target)) return
        val lit = if (s.campfire == null) {
            s.table.delegate["bbq"] === s.targetField && lit(s.target)
        } else {
            val resolved = campfire(s.targetField)
            s.table.delegate["campfire"] === s.targetField && resolved?.first === s.campfire &&
                resolved.second === s.target && s.campfire.delegate["isLit"] == true && s.target.modData.rawget("isLit") == true
        }
        if (lit) synchronized(paid) { paid[s.action] = s.token }
    }

    @JvmStatic fun take(action: NetTimedAction, token: String, state: String): String? {
        val own = synchronized(paid) { paid.remove(action) }
        return if (state == "completed" && own == token) "completed" else null
    }
}
