package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import me.zed_0xff.zombie_buddy.Accessor
import se.krka.kahlua.j2se.KahluaTableImpl
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.core.NetTimedAction
import zombie.inventory.InventoryItem
import zombie.inventory.types.DrainableComboItem
import zombie.inventory.types.Food
import zombie.network.GameServer
import zombie.network.fields.character.ConnectionPlayer

/** Observe the stock arrival branch at its two native calls, without searching for nearby animals. */
internal object LureActionOutcomes {
    private const val KIND = "ISLureAnimal"
    private const val EVENT = "fdc92c6851051616e73e238115175a23381e8da4bac31786816688f02bfb2396"
    private data class Outcome(val token: String, var paid: Boolean = false, var arrived: Boolean? = null)
    private val outcomes = WeakHashMap<NetTimedAction, Outcome>()

    class Payment internal constructor(internal val action: NetTimedAction, internal val token: String,
        internal val actor: IsoPlayer, internal val bait: InventoryItem, internal val before: Float)

    private fun direct(value: Any?) = (value as? KahluaTableImpl)?.takeIf {
        it.javaClass == KahluaTableImpl::class.java && it.rewriteTable == null &&
            it.delegate.javaClass == java.util.LinkedHashMap::class.java
    }

    private fun arrival(): NetTimedAction? {
        val thread = LuaManager.thread ?: return null
        if (thread.debugOwnerThread !== Thread.currentThread()) return null
        val frame = thread.currentCoroutine?.getParentNoAssert(1) ?: return null
        val closure = frame.closure ?: return null
        val p = closure.prototype
        if (p.numParams != 3 || p.constants.size != 16 || p.code.size > 160 || p.prototypes.isNotEmpty() ||
            closure.env !== LuaManager.env || closure.upvalues.isNotEmpty()) return null
        val table = direct(frame.get(0)) ?: return null
        val native = table.delegate["netAction"] as? NetTimedAction ?: return null
        if (native.javaClass != NetTimedAction::class.java || native.type != KIND || native.action !== table ||
            table.delegate.containsKey("animEvent")) return null
        val cls = direct(table.metatable) ?: return null
        return native.takeIf { cls.delegate["__index"] === cls && cls.delegate["animEvent"] === closure &&
            LuaPrototypeFingerprint.leaf(p) == EVENT }
    }

    private fun amount(item: InventoryItem): Float = item.fluidContainer?.amount ?: when (item) {
        is Food -> -item.hungerChange
        is DrainableComboItem -> item.currentUsesFloat
        else -> Float.NaN
    }

    @JvmStatic fun feeding(actor: IsoPlayer, success: Boolean): Payment? {
        if (!success || !GameServer.server) return null
        val action = arrival() ?: return null
        val token = ActionAcknowledgements.token(action) ?: return null
        val table = (action.action as KahluaTableImpl).delegate
        val bait = table["item"] as? InventoryItem ?: return null
        if (table["character"] !== actor || Accessor.tryGet<ConnectionPlayer>(action, "player", null)?.getPlayer() !== actor ||
            actor.primaryHandItem !== bait || bait.container == null || bait.container !== actor.inventory) return null
        return Payment(action, token, actor, bait, amount(bait))
    }

    @JvmStatic fun fed(payment: Payment?, failure: Throwable?) {
        if (payment == null || failure != null || ActionAcknowledgements.token(payment.action) != payment.token) return
        val bait = payment.bait
        val spent = bait.container == null && bait.worldItem == null
        if (!spent && !(bait.container === payment.actor.inventory && amount(bait) < payment.before)) return
        synchronized(outcomes) {
            val result = outcomes.getOrPut(payment.action) { Outcome(payment.token) }
            if (result.token == payment.token && result.arrived == null) result.paid = true
        }
    }

    @JvmStatic fun forced(action: NetTimedAction) {
        if (action.type != KIND || !GameServer.server) return
        val token = ActionAcknowledgements.token(action) ?: return
        synchronized(outcomes) {
            val result = outcomes.getOrPut(action) { Outcome(token) }
            if (result.token == token && result.arrived == null) result.arrived = result.paid && arrival() === action
        }
    }

    fun take(action: NetTimedAction, token: String, state: String): String? {
        val result = synchronized(outcomes) { outcomes.remove(action) }
        if (state != "completed") return null
        return if (result?.token != token) "unavailable" else if (result.arrived == true) "completed" else "unfinished"
    }
}
