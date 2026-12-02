package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import kotlin.math.abs
import me.zed_0xff.zombie_buddy.Accessor
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.vm.LuaClosure
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.core.NetTimedAction
import zombie.inventory.InventoryItem
import zombie.iso.objects.IsoHutch
import zombie.network.GameServer
import zombie.network.fields.character.ConnectionPlayer

/** A clean hutch is shared world state. Attribute the last paid stroke to its server transaction. */
internal object HutchCleaningOutcomes {
    private const val KIND = "ISHutchCleanFloor"
    private const val EVENT = "1112d63896210cf2c3a2fff25736bb1f026683ce089b66b88727d7921433f827"
    private const val CLEAN = "a9e2e53af19729917a3d4d474c44c99b379651b89f753269d1ad085a1a9a6378"
    private data class Outcome(val token: String, var paid: Boolean = false, var forced: Boolean? = null)
    private val outcomes = WeakHashMap<NetTimedAction, Outcome>()

    class Stroke internal constructor(
        internal val action: NetTimedAction, internal val token: String, internal val table: KahluaTableImpl,
        internal val actor: IsoPlayer, internal val hutch: IsoHutch, internal val mop: InventoryItem,
        internal val water: InventoryItem?, internal val before: Float, internal val dirt: Float,
    )
    private val active = ThreadLocal<Stroke?>()

    private fun direct(value: Any?) = (value as? KahluaTableImpl)?.takeIf {
        it.javaClass == KahluaTableImpl::class.java && it.rewriteTable == null &&
            it.delegate.javaClass == java.util.LinkedHashMap::class.java
    }
    private fun original(table: KahluaTableImpl, name: String, hash: String): Boolean {
        if (table.delegate.containsKey(name)) return false
        val cls = direct(table.metatable) ?: return false
        if (cls.delegate["__index"] !== cls) return false
        val callback = cls.delegate[name] as? LuaClosure ?: return false
        val p = callback.prototype
        return callback.env === LuaManager.env && callback.upvalues.isEmpty() && p.prototypes.isEmpty() &&
            p.code.size <= 256 && p.constants.size <= 32 && LuaPrototypeFingerprint.leaf(p) == hash
    }
    @JvmStatic fun enter(action: NetTimedAction, event: String?): Stroke? {
        if (action.type != KIND || !GameServer.server || event != "update" ||
            action.javaClass != NetTimedAction::class.java || LuaManager.thread?.debugOwnerThread !== Thread.currentThread()) return null
        val token = ActionAcknowledgements.token(action) ?: return null
        val table = direct(action.action) ?: return null
        val hutch = table.delegate["hutch"] as? IsoHutch ?: return null
        val dirt = hutch.hutchDirt
        // At most two dirt units can be paid by one native stroke.
        if (hutch.javaClass != IsoHutch::class.java || dirt !in 0f..2f) return null
        val actor = table.delegate["character"] as? IsoPlayer ?: return null
        val mop = table.delegate["mop"] as? InventoryItem ?: return null
        if (Accessor.tryGet<ConnectionPlayer>(action, "player", null)?.getPlayer() !== actor ||
            table.delegate["netAction"] !== action || !original(table, "animEvent", EVENT) || !original(table, "clean", CLEAN)) return null
        val supplied = table.delegate["water"] as? InventoryItem
        // Only a possible final debit needs its starting volume. In the zero-dirt
        // branch stock clean resolves its own fallback before calling forceComplete.
        val water = if (dirt == 0f || supplied?.fluidContainer?.isEmpty == false) supplied
            else actor.inventory.getFirstWaterFluidSources(true, true)
        return Stroke(action, token, table, actor, hutch, mop, water, water?.fluidContainer?.amount ?: 0f, dirt)
    }

    private fun same(s: Stroke) = s.action.action === s.table && s.table.delegate["netAction"] === s.action &&
        s.table.delegate["character"] === s.actor && s.table.delegate["hutch"] === s.hutch && s.table.delegate["mop"] === s.mop

    // Mask an outer cleaning event while the engine dispatches a nested event.
    @JvmStatic fun swap(stroke: Stroke?): Stroke? {
        val previous = active.get()
        if (previous !== stroke) active.set(stroke)
        return previous
    }
    @JvmStatic fun leave(s: Stroke?, failure: Throwable?) {
        if (s == null || active.get() !== s || failure != null || s.dirt <= 0f || s.hutch.hutchDirt != 0f ||
            !same(s) || s.water == null || s.table.delegate["water"] !== s.water ||
            s.before <= 0f || ActionAcknowledgements.token(s.action) != s.token) return
        val after = s.water.fluidContainer?.amount ?: return
        if (!after.isFinite() || after >= s.before || abs(after - (s.before - 0.01f).coerceAtLeast(0f)) > 0.00001f) return
        synchronized(outcomes) {
            val result = outcomes.getOrPut(s.action) { Outcome(s.token) }
            if (result.token == s.token && result.forced == null) result.paid = true
        }
    }
    @JvmStatic fun forced(action: NetTimedAction) {
        if (action.type != KIND || !GameServer.server) return
        val token = ActionAcknowledgements.token(action) ?: return
        val s = active.get()
        val normal = s != null && s.action === action && s.token == token && s.dirt == 0f &&
            same(s) && s.hutch.hutchDirt == 0f && (s.table.delegate["water"] as? InventoryItem)?.fluidContainer?.isEmpty == false
        synchronized(outcomes) {
            val result = outcomes.getOrPut(action) { Outcome(token) }
            if (result.token == token && result.forced == null) result.forced = result.paid && normal
        }
    }
    @JvmStatic fun take(action: Any, token: String, state: String): String? {
        if (action !is NetTimedAction || action.type != KIND) return null
        val result = synchronized(outcomes) { outcomes.remove(action) }
        if (state != "completed") return null
        if (result?.token != token) return "unavailable"
        return if (result.forced ?: result.paid) "completed" else "unfinished"
    }
}
