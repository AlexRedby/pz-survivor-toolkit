package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import me.zed_0xff.zombie_buddy.Accessor
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.vm.LuaClosure
import zombie.Lua.LuaManager
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.characters.animals.IsoAnimal
import zombie.characters.animals.datas.AnimalData
import zombie.core.NetTimedAction
import zombie.inventory.InventoryItem
import zombie.network.GameServer
import zombie.network.fields.character.ConnectionPlayer

/** Evidence from one native server payment, never a later observation of a shared ewe. */
internal object ShearActionOutcomes {
    private const val ANIM_EVENT = "2af489def7353e60e0b31b9133409ae218a10b0ed14ed466fe0ccfe66684c619"
    private val traceEnabled = System.getenv("PZ_QUEUE_TRACE_SHEAR") == "1" || java.lang.Boolean.getBoolean("pz.toolkit.shear.trace")
    internal val supported = LuaFactApi.SUPPORTED && ActionAcknowledgements.SUPPORTED && arrayOf(
        "zombie/characters/animals/IsoAnimal.class" to "f2715e5d4c87718295906234cd32ef1e6cd76b3a0cbc4e40f4ebd12444a05ade",
        "zombie/characters/animals/datas/AnimalData.class" to "3bc2d5aee7880532a32567d0cd37f770b23136e2488e371ef48b33e8fa8d078b",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
    private data class Outcome(val token: String, var ownDebits: Int = 0, var finalDebit: Boolean = false,
        var forced: Boolean = false, var forceExhausted: Boolean = false, var forceReason: String = "none")
    private data class Trace(var events: Int = 0, var admitted: Int = 0, var refused: String = "none",
        var before: Float? = null, var after: Float? = null, var result: String = "none")
    private val outcomes = WeakHashMap<NetTimedAction, Outcome>()
    private val traces = WeakHashMap<NetTimedAction, Trace>()
    private val active = ThreadLocal<Scope?>()
    class Scope internal constructor(
        internal val previous: Scope?, internal val native: NetTimedAction?, internal val token: String?,
        internal val actor: IsoPlayer?, internal val animal: IsoAnimal?, internal val tool: InventoryItem?,
    ) {
        internal var lastResult: Boolean? = null
        internal var foundEmpty = false
    }
    class Payment internal constructor(internal val scope: Scope, internal val data: AnimalData, internal val before: Float) {
        internal var observed = false
    }

    private fun refused(action: NetTimedAction, reason: String) {
        if (traceEnabled) synchronized(traces) { traces.getOrPut(action) { Trace() }.refused = reason }
    }

    private fun direct(value: Any?): KahluaTableImpl? = (value as? KahluaTableImpl)?.takeIf {
        it.javaClass == KahluaTableImpl::class.java && it.rewriteTable == null &&
            it.delegate.javaClass == java.util.LinkedHashMap::class.java
    }
    private fun stock(action: NetTimedAction): KahluaTableImpl? {
        fun deny(reason: String): KahluaTableImpl? { refused(action, reason); return null }
        val table = direct(action.action) ?: return deny("instance-shape")
        // The stock constructor stores actor/animal/tool in the instance and
        // inherits callbacks from its class. Read only the bounded concrete
        // metadata, never rawget through a foreign table or reload replacement.
        if (table.delegate.containsKey("animEvent")) return deny("instance-callback")
        val parent = direct(table.metatable) ?: return deny("class-shape")
        if (parent.delegate["__index"] !== parent) return deny("class-index")
        val closure = parent.delegate["animEvent"] as? LuaClosure ?: return deny("callback-class")
        val p = closure.prototype
        if (closure.env !== LuaManager.env || closure.upvalues.isNotEmpty() || p.numParams != 3 ||
            p.numUpvalues != 0 || p.isVararg || p.code.size != 20 || p.constants.size != 9 ||
            p.prototypes.isNotEmpty() || LuaPrototypeFingerprint.leaf(p) != ANIM_EVENT) return deny("callback-source")
        return table
    }
    /** Unrelated events have no allocation; a nested event masks the outer observation scope. */
    @JvmStatic fun enter(action: NetTimedAction, event: String?): Scope? {
        val previous = active.get()
        fun mask(): Scope? = if (previous == null) null else Scope(previous, null, null, null, null, null).also(active::set)
        if (!GameServer.server || action.type != "ISShearAnimal") return mask()
        if (traceEnabled) synchronized(traces) { traces.getOrPut(action) { Trace() }.events++ }
        fun deny(reason: String): Scope? { refused(action, reason); return mask() }
        if (event != "update") return deny("event-name")
        if (!supported) return deny("unsupported")
        if (action.javaClass != NetTimedAction::class.java) return deny("action-class")
        val thread = LuaManager.thread ?: return deny("thread-absent")
        if (thread.debugOwnerThread !== Thread.currentThread()) return deny("thread-owner")
        val token = ActionAcknowledgements.token(action) ?: return deny("no-token")
        val table = stock(action) ?: return mask()
        val actor = table.delegate["character"] as? IsoPlayer ?: return deny("actor-class")
        val animal = table.delegate["animal"] as? IsoAnimal ?: return deny("animal-class")
        val tool = table.delegate["shear"] as? InventoryItem ?: return deny("tool-class")
        val owner = Accessor.tryGet<ConnectionPlayer>(action, "player", null)?.getPlayer()
        if (owner !== actor) return deny("actor-owner")
        if (table.delegate["netAction"] !== action) return deny("native-binding")
        if (animal.javaClass != IsoAnimal::class.java) return deny("animal-subclass")
        val sameEpisode = synchronized(outcomes) {
            val existing = outcomes[action]
            if (existing == null) { outcomes[action] = Outcome(token); true } else existing.token == token
        }
        if (!sameEpisode) return deny("episode-token")
        if (traceEnabled) synchronized(traces) { traces.getOrPut(action) { Trace() }.admitted++ }
        return Scope(previous, action, token, actor, animal, tool).also(active::set)
    }
    @JvmStatic fun abort() { active.remove() }
    @JvmStatic fun leave(scope: Scope?) {
        if (scope != null) {
            if (active.get() === scope) active.set(scope.previous)
            else active.remove()
        }
    }
    @JvmStatic fun paying(animal: IsoAnimal, actor: IsoGameCharacter?, tool: InventoryItem?): Payment? {
        val scope = active.get() ?: return null
        if (scope.native == null || scope.animal !== animal || scope.actor !== actor || scope.tool !== tool) return null
        val data = animal.data ?: return null
        if (data.javaClass != AnimalData::class.java || !data.woolQty.isFinite() || data.woolQty < 0f) {
            refused(scope.native, "payment-data"); return null
        }
        return Payment(scope, data, data.woolQty)
    }
    @JvmStatic fun paid(payment: Payment?, result: Boolean, failure: Throwable?) {
        if (payment == null || payment.observed || active.get() !== payment.scope) return
        payment.observed = true
        val scope = payment.scope
        val native = scope.native ?: return
        scope.lastResult = if (failure == null) result else null
        val after = payment.data.woolQty
        if (traceEnabled) synchronized(traces) {
            val trace = traces.getOrPut(native) { Trace() }
            trace.before = payment.before; trace.after = after
            trace.result = failure?.javaClass?.simpleName ?: result.toString()
        }
        if (failure != null) return
        if (scope.animal?.data !== payment.data || ActionAcknowledgements.token(native) != scope.token) return
        val table = stock(native) ?: return
        if (table.delegate["character"] !== scope.actor || table.delegate["animal"] !== scope.animal ||
            table.delegate["shear"] !== scope.tool || table.delegate["netAction"] !== native) return
        if (!result) {
            scope.foundEmpty = payment.before < 1f && after == payment.before
            return
        }
        // The native setter can decline juvenile wool updates while still producing floor wool.
        if (payment.before >= 1f && after.isFinite() && after >= 0f && after == payment.before - 1f) {
            synchronized(outcomes) {
                outcomes[native]?.takeIf { it.token == scope.token }?.let {
                    it.ownDebits++
                    if (after < 1f) it.finalDebit = true
                }
            }
        }
    }
    /** Freeze the first forced endpoint. Later payments cannot complete interrupted work retroactively. */
    @JvmStatic fun forced(action: NetTimedAction) {
        if (!GameServer.server || action.type != "ISShearAnimal" || !supported || action.javaClass != NetTimedAction::class.java) return
        val token = ActionAcknowledgements.token(action) ?: return
        val scope = active.get()?.takeIf { it.native === action && it.token == token }
        val reason = when (scope?.lastResult) {
            true -> "after-paid-shear"
            false -> "after-no-yield"
            null -> "outside-paid-shear"
        }
        synchronized(outcomes) {
            val outcome = outcomes.getOrPut(action) { Outcome(token) }
            if (outcome.token == token && !outcome.forced) {
                outcome.forced = true
                // Stock forceComplete after a successful cut is the stress branch,
                // even if the ewe fled immediately after losing its last wool.
                outcome.forceExhausted = outcome.finalDebit && scope?.foundEmpty == true
                outcome.forceReason = reason
            }
        }
    }
    private fun trace(action: NetTimedAction, token: String, state: String, outcome: Outcome?, classified: String?) {
        if (!traceEnabled) return
        val trace = synchronized(traces) { traces.remove(action) }
        val table = direct(action.action)
        val parent = direct(table?.metatable)
        val closure = parent?.delegate?.get("animEvent") as? LuaClosure
        val p = closure?.prototype
        val hash = if (p != null && p.code.size <= 512 && p.constants.size <= 128 && p.prototypes.isEmpty())
            LuaPrototypeFingerprint.leaf(p) else "unsupported"
        val owner = Accessor.tryGet<ConnectionPlayer>(action, "player", null)?.getPlayer()?.onlineId
        val id = Accessor.tryGet<Byte>(action, "id", null)
        println("[PZToolkitJavaPatches] SHEAR_OUTCOME token=$token player=$owner transaction=$id state=$state classified=$classified" +
            " ownDebits=${outcome?.ownDebits ?: 0} finalDebit=${outcome?.finalDebit ?: false}" +
            " forced=${outcome?.forced ?: false} forceExhausted=${outcome?.forceExhausted ?: false} forceReason=${outcome?.forceReason ?: "none"}" +
            " events=${trace?.events ?: 0} admitted=${trace?.admitted ?: 0} refused=${trace?.refused ?: "none"}" +
            " before=${trace?.before} after=${trace?.after} result=${trace?.result ?: "none"}" +
            " actionClass=${action.javaClass.name} tableClass=${action.action?.javaClass?.name} parentClass=${table?.metatable?.javaClass?.name}" +
            " instanceCallback=${table?.delegate?.containsKey("animEvent")} classIndex=${parent?.delegate?.get("__index") === parent}" +
            " sameEnv=${closure?.env === LuaManager.env} params=${p?.numParams} words=${p?.code?.size} constants=${p?.constants?.size} hash=$hash")
    }
    /** Retire at the existing terminal receipt; no animal/tool references escape an event scope. */
    @JvmStatic fun take(action: Any, token: String, state: String): String? {
        if (action !is NetTimedAction || action.type != "ISShearAnimal") return null
        val outcome = synchronized(outcomes) { outcomes.remove(action) }
        val classified = if (state != "completed") null else if (outcome?.token == token) {
            if (if (outcome.forced) outcome.forceExhausted else outcome.ownDebits > 0) "completed" else "unfinished"
        } else "unavailable"
        try { trace(action, token, state, outcome, classified) } catch (_: Throwable) { /* Test tracing cannot block a receipt. */ }
        return classified
    }
}
