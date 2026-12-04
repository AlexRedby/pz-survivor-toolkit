package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import me.zed_0xff.zombie_buddy.Accessor
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.vm.LuaClosure
import zombie.Lua.LuaManager
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.core.NetTimedAction
import zombie.inventory.ItemContainer
import zombie.inventory.types.DrainableComboItem
import zombie.iso.IsoGridSquare
import zombie.iso.IsoWorld
import zombie.iso.SpriteDetails.IsoFlagType
import zombie.network.GameServer
import zombie.network.PZNetKahluaTableImpl
import zombie.network.fields.character.ConnectionPlayer
import zombie.scripting.objects.Item

/** Observe one stock authority completion, never extinguish, consume or replicate anything here. */
internal object ExtinguishFireOutcomes {
    private const val KIND = "ISPutOutFire"
    private const val COMPLETE = "26c93bbea2f1b710f434f349ed461c5948988a8576689c7a162ae6a08188b5c1"
    private const val USE = "9f68db2769be757ae11aa46948177d70be2728354112e8fb6fa2523c8a1cbdb2"
    private const val WATER = "6e01ca4c8430135f1cbbe52a52de3d01e91b729ca3afe86d796a7583b560c5d1"
    internal val supported = ActionAcknowledgements.SUPPORTED && arrayOf(
        "zombie/iso/IsoGridSquare.class" to "b8cef32a10bb76433bad174397b51f1a046be1eef47997dc1e79dd8547d726c5",
        "zombie/characters/IsoGameCharacter.class" to "1ccabc492ba130f51486bf38a8400334545852253bbac9c46fff71242ab672f6",
        "zombie/iso/IsoMovingObject.class" to "70c0249c3bdb7b4c4fc335e644c74bc98c37aa0e4bfdc0665a75521460ea0900",
        "zombie/inventory/ItemContainer.class" to "19ffefbabfc16ce3b40feb557189c4fbecdb752aa2c96e3daa8b8ec0542185d3",
        "zombie/iso/IsoCell.class" to "6c261778f1fac0c660ba8b6167b9bf5d318e8bd126378e3c1b3667c9469910ab",
        "zombie/inventory/InventoryItem.class" to "b45d4438636509d992aaa7b7505ef8323cd898947efc27bf1f7e762951d6643d",
        "zombie/inventory/types/DrainableComboItem.class" to "d5b4926058d77e6f889339ccffb4c8996fd1a93cdd49aec3786fd631b8ba51ea",
        "zombie/scripting/objects/Item.class" to "92f0b1dc3c96c97e6ce709542edbd9f5969b663934fb0c124014de53c37c3ab5",
        "zombie/network/PZNetKahluaTableImpl.class" to "d57f0a86e74b58afca38a594950010d3f1209cddfca8664683c6f404c72ade6e",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
    private data class Outcome(val token: String, var state: String = "unavailable", var repeated: Boolean = false)
    private val outcomes = WeakHashMap<NetTimedAction, Outcome>()

    class Completion internal constructor(
        internal val action: NetTimedAction, internal val token: String,
        internal val table: KahluaTableImpl, internal val cls: KahluaTableImpl,
        internal val actor: IsoPlayer, internal val root: ItemContainer,
        internal val item: DrainableComboItem, internal val id: Int, internal val script: Item,
        internal val before: Int, internal val delta: Float, internal val keep: Boolean,
        internal val areaField: Any, internal val area: List<IsoGridSquare>,
        internal val coordinates: List<Triple<Int, Int, Int>>,
        internal val target: IsoGridSquare?, internal val burning: Boolean,
        internal val characters: List<IsoGameCharacter>,
    )

    private fun direct(value: Any?) = (value as? KahluaTableImpl)?.takeIf {
        it.javaClass == KahluaTableImpl::class.java && it.rewriteTable == null &&
            it.delegate.javaClass == java.util.LinkedHashMap::class.java
    }
    private fun fields(value: Any?): Map<Any, Any>? = direct(value)?.takeIf { it.metatable == null }?.delegate
        ?: (value as? PZNetKahluaTableImpl)?.takeIf {
            it.javaClass == PZNetKahluaTableImpl::class.java && it.rewriteTable == null && it.metatable == null &&
                it.delegate.javaClass == java.util.LinkedHashMap::class.java
        }?.delegate
    private fun leaf(owner: KahluaTableImpl, name: String, hash: String): Boolean {
        val closure = owner.delegate[name] as? LuaClosure ?: return false
        val p = closure.prototype
        return closure.env === LuaManager.env && closure.upvalues.isEmpty() && p.prototypes.isEmpty() &&
            p.code.size <= 1024 && p.constants.size <= 128 && LuaPrototypeFingerprint.leaf(p) == hash
    }
    private fun original(table: KahluaTableImpl, cls: KahluaTableImpl): Boolean {
        val fighting = direct(LuaManager.env.rawget("FireFighting")) ?: return false
        return LuaManager.env.rawget(KIND) === cls && table.metatable === cls && cls.delegate["__index"] === cls &&
            cls.delegate["Type"] == KIND && !table.delegate.containsKey("Type") &&
            !table.delegate.containsKey("complete") && !table.delegate.containsKey("useItem") &&
            leaf(cls, "complete", COMPLETE) && leaf(cls, "useItem", USE) && leaf(fighting, "getWaterUsesInteger", WATER)
    }
    private fun loaded(square: IsoGridSquare): Boolean = square.javaClass == IsoGridSquare::class.java &&
        IsoWorld.instance.currentCell?.getGridSquare(square.x, square.y, square.z) === square

    /** Stock pairs() visits this insertion-ordered network array, including its first used square. */
    private fun area(value: Any): List<IsoGridSquare>? {
        val fields = fields(value) ?: return null
        if (fields.size !in 1..4) return null
        val result = ArrayList<IsoGridSquare>(fields.size)
        for ((key, input) in fields) {
            if (key != (result.size + 1).toDouble()) return null
            val square = input as? IsoGridSquare ?: return null
            if (!loaded(square) || result.any { it === square }) return null
            result.add(square)
        }
        val first = result.first()
        if (result.any { it.z != first.z } || result.maxOf { it.x } - result.minOf { it.x } > 1 ||
            result.maxOf { it.y } - result.minOf { it.y } > 1) return null
        return result
    }
    private fun sameArea(s: Completion): Boolean {
        if (s.table.delegate["squares"] !== s.areaField) return false
        val current = area(s.areaField) ?: return false
        return current.size == s.area.size && current.indices.all {
            val square = current[it]; val position = s.coordinates[it]
            square === s.area[it] && square.x == position.first && square.y == position.second && square.z == position.third
        }
    }
    private fun same(s: Completion): Boolean = s.action.type == KIND && s.action.action === s.table &&
        s.table.delegate["netAction"] === s.action && s.table.delegate["character"] === s.actor &&
        Accessor.tryGet<ConnectionPlayer>(s.action, "player", null)?.getPlayer() === s.actor &&
        s.table.delegate["item"] === s.item && s.table.delegate["usesPerSquare"] == 1.0 &&
        s.actor.inventory === s.root && s.item.id == s.id && s.item.fullType == "Base.Extinguisher" &&
        s.item.scriptItem === s.script && s.item.useDelta == s.delta && s.item.isKeepOnDeplete == s.keep &&
        s.item.replaceOnDeplete == null && !s.item.isWaterSource && s.item.fluidContainer == null &&
        original(s.table, s.cls) && sameArea(s)

    @JvmStatic fun enter(action: NetTimedAction): Completion? {
        if (action.type != KIND || !GameServer.server || !supported || action.javaClass != NetTimedAction::class.java ||
            LuaManager.thread?.debugOwnerThread !== Thread.currentThread()) return null
        val token = ActionAcknowledgements.token(action) ?: return null
        // A second callback in the same transaction cannot reuse an earlier paid witness.
        val repeated = synchronized(outcomes) {
            val previous = outcomes[action]
            if (previous != null) {
                previous.state = "unavailable"; previous.repeated = true; true
            } else { outcomes[action] = Outcome(token); false }
        }
        if (repeated) return null
        val table = direct(action.action) ?: return null
        val cls = direct(table.metatable) ?: return null
        if (!original(table, cls) || table.delegate["netAction"] !== action || table.delegate["usesPerSquare"] != 1.0) return null
        val actor = table.delegate["character"] as? IsoPlayer ?: return null
        val root = actor.inventory ?: return null
        val item = table.delegate["item"] as? DrainableComboItem ?: return null
        if (Accessor.tryGet<ConnectionPlayer>(action, "player", null)?.getPlayer() !== actor ||
            item.javaClass != DrainableComboItem::class.java || item.fullType != "Base.Extinguisher" ||
            item.container !== root || root.getItemById(item.id.toLong()) !== item || item.worldItem != null ||
            item.isWaterSource || item.fluidContainer != null || item.replaceOnDeplete != null) return null
        val before = item.currentUses
        val script = item.scriptItem ?: return null
        if (before < 1 || before > item.maxUses || !item.useDelta.isFinite() || item.useDelta <= 0f) return null
        val input = table.delegate["squares"] ?: return null
        val area = area(input) ?: return null
        var target: IsoGridSquare? = null
        var burning = false
        val characters = ArrayList<IsoGameCharacter>()
        for (square in area) {
            for (moving in square.movingObjects) {
                if (moving is IsoGameCharacter && moving.isOnFire) {
                    if (moving.currentSquare !== square) return null
                    characters.add(moving)
                }
            }
            val ground = square.has(IsoFlagType.burning)
            if (ground || characters.isNotEmpty()) {
                target = square; burning = ground; break
            }
        }
        return Completion(action, token, table, cls, actor, root, item, item.id, script, before,
            item.useDelta, item.isKeepOnDeplete, input, area, area.map { Triple(it.x, it.y, it.z) }, target, burning, characters)
    }

    private fun debited(s: Completion): Boolean {
        if (s.item.currentUses != s.before - 1 || s.item.worldItem != null) return false
        if (s.item.container === s.root && s.root.getItemById(s.id.toLong()) === s.item) {
            return s.before > 1 || s.keep
        }
        // Stock last-charge removal can leave a stale container pointer. Canonical
        // identity absence, native no-replacement policy and cleared grips decide it.
        return s.before == 1 && !s.keep && s.item.isDisappearOnUse &&
            (s.item.container == null || s.item.container === s.root) &&
            s.root.getItemWithIDRecursiv(s.id) == null &&
            s.actor.primaryHandItem?.id != s.id && s.actor.secondaryHandItem?.id != s.id
    }
    @JvmStatic fun leave(s: Completion?, result: Boolean, failure: Throwable?) {
        if (s == null || failure != null || !result || ActionAcknowledgements.token(s.action) != s.token || !same(s)) return
        val target = s.target
        val effect = target != null && loaded(target) &&
            (s.burning && !target.has(IsoFlagType.burning) || s.characters.any {
                it.currentSquare === target && target.movingObjects.contains(it) && !it.isOnFire
            })
        val status = if (effect && debited(s)) "completed" else "unfinished"
        synchronized(outcomes) {
            val outcome = outcomes[s.action]
            if (outcome?.token == s.token && !outcome.repeated) outcome.state = status
        }
    }
    @JvmStatic fun take(action: NetTimedAction, token: String, state: String): String? {
        if (action.type != KIND) return null
        val result = synchronized(outcomes) { outcomes.remove(action) }
        if (state != "completed") return null
        return if (result?.token == token) result.state else "unavailable"
    }
}
