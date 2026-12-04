package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import me.zed_0xff.zombie_buddy.Accessor
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.vm.LuaClosure
import zombie.Lua.LuaManager
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.characters.IsoZombie
import zombie.core.NetTimedAction
import zombie.inventory.InventoryItem
import zombie.entity.components.fluids.FluidContainer
import zombie.inventory.ItemContainer
import zombie.inventory.types.DrainableComboItem
import zombie.inventory.types.InventoryContainer
import zombie.inventory.types.Clothing
import zombie.inventory.types.ComboItem
import zombie.iso.IsoGridSquare
import zombie.iso.IsoWorld
import zombie.iso.SpriteDetails.IsoFlagType
import zombie.network.GameServer
import zombie.network.PZNetKahluaTableImpl
import zombie.network.fields.character.ConnectionPlayer
import zombie.scripting.objects.Item

/** Observe stock authority completion; only missing fluid replication is sent after a paid effect. */
internal object ExtinguishFireOutcomes {
    private const val KIND = "ISPutOutFire"
    private const val COMPLETE = "26c93bbea2f1b710f434f349ed461c5948988a8576689c7a162ae6a08188b5c1"
    private const val USE = "9f68db2769be757ae11aa46948177d70be2728354112e8fb6fa2523c8a1cbdb2"
    private const val WATER = "6e01ca4c8430135f1cbbe52a52de3d01e91b729ca3afe86d796a7583b560c5d1"
    internal val supported = ActionAcknowledgements.SUPPORTED && arrayOf(
        "zombie/inventory/types/ComboItem.class" to "161277cc8fab2aa4c4bbf634a237f28cdb5a583565df36612159ef3bd4e129d1",
        "zombie/inventory/types/InventoryContainer.class" to "891cb2f37a7d13de869edf05909de493a55ef90aa8665368b36bff7fa6b2555e",
        "zombie/inventory/types/Clothing.class" to "a32e0ffb3f15b2dca12b17556ca5dbc9d515bd02efdc83ac24ba6e31dd598f1d",
        "zombie/util/StringUtils.class" to "b9f60d3a315acc967b831c392f8ee75ae47cb53d9cdc58022a1dbc5642b749b4",
        "zombie/entity/components/fluids/FluidContainer.class" to "d974c19ef337dda0c5de0b26c0910247c6ee62619056b64254224940a4b0c871",
        "zombie/entity/components/fluids/Fluid.class" to "41c8e965e7c638d08f012ff2153c4b0c37edcf75195dbef72efab2ac2253faef",
        "zombie/entity/ComponentContainer.class" to "c97a0dbb9b90afccb9705d353e412bdeac45e0ed2ff595d6fd901f53f920164b",
        "zombie/inventory/InventoryItemFactory.class" to "c01e3b21b9c764d426c1522307f3174363195d5a5a2980b349d70e9e080608f4",
        "zombie/network/packets/ItemStatsPacket.class" to "a553efea09930272533fb4c8155ccc464069f7c6577996b1bbde35531925c3a7",
        "zombie/network/GameServer.class" to "efc98251a41d4d56a1d5ebd944e0c8a2bfa15270dabfd307107e59191f2ededf",
        "zombie/iso/IsoGridSquare.class" to "b8cef32a10bb76433bad174397b51f1a046be1eef47997dc1e79dd8547d726c5",
        "zombie/Lua/LuaManager\$GlobalObject.class" to "675c3dad3479ec4e6bf8d0f6aa41aeb2ffcf5570df17d3ac07eab99508221059",
        "zombie/characters/IsoGameCharacter.class" to "1ccabc492ba130f51486bf38a8400334545852253bbac9c46fff71242ab672f6",
        "zombie/iso/IsoMovingObject.class" to "70c0249c3bdb7b4c4fc335e644c74bc98c37aa0e4bfdc0665a75521460ea0900",
        "zombie/inventory/ItemContainer.class" to "19ffefbabfc16ce3b40feb557189c4fbecdb752aa2c96e3daa8b8ec0542185d3",
        "zombie/iso/IsoCell.class" to "6c261778f1fac0c660ba8b6167b9bf5d318e8bd126378e3c1b3667c9469910ab",
        "zombie/inventory/InventoryItem.class" to "b45d4438636509d992aaa7b7505ef8323cd898947efc27bf1f7e762951d6643d",
        "zombie/inventory/types/DrainableComboItem.class" to "d5b4926058d77e6f889339ccffb4c8996fd1a93cdd49aec3786fd631b8ba51ea",
        "zombie/scripting/objects/Item.class" to "92f0b1dc3c96c97e6ce709542edbd9f5969b663934fb0c124014de53c37c3ab5",
        "zombie/network/PZNetKahluaTableImpl.class" to "d57f0a86e74b58afca38a594950010d3f1209cddfca8664683c6f404c72ade6e",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
    private data class Outcome(val token: String, var state: String = "unavailable", var repeated: Boolean = false,
        var paid: KahluaTableImpl? = null, var finished: Boolean = false)
    internal data class Resource(val fullType: String, val before: Int, val delta: Float, val keep: Boolean,
        val replacement: String?, val fluid: FluidContainer?, val amount: Float, val dose: Double,
        val usesPerSquare: Int, val inventory: List<InventoryItem>, val primary: InventoryItem?, val secondary: InventoryItem?)
    internal data class Target(val square: IsoGridSquare, val ground: Boolean, val characters: List<IsoGameCharacter>)
    private val outcomes = WeakHashMap<NetTimedAction, Outcome>()

    class Completion internal constructor(
        internal val action: NetTimedAction, internal val token: String,
        internal val table: KahluaTableImpl, internal val cls: KahluaTableImpl,
        internal val actor: IsoPlayer, internal val root: ItemContainer,
        internal val item: InventoryItem, internal val id: Int, internal val script: Item,
        internal val resource: Resource,
        internal val areaField: Any, internal val area: List<IsoGridSquare>,
        internal val coordinates: List<Triple<Int, Int, Int>>,
        internal val targets: List<Target>, internal val expectedUses: Int, internal val expectedAmount: Float,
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
        s.table.delegate["item"] === s.item && s.table.delegate["usesPerSquare"] == s.resource.usesPerSquare.toDouble() &&
        s.actor.inventory === s.root && s.item.id == s.id && s.item.fullType == s.resource.fullType &&
        s.item.scriptItem === s.script && s.item.fluidContainer === s.resource.fluid &&
        (if (s.item is DrainableComboItem) s.item.useDelta == s.resource.delta &&
            s.item.isKeepOnDeplete == s.resource.keep && s.item.replaceOnDepleteFullType == s.resource.replacement else true) &&
        (s.resource.usesPerSquare == 1 || dose() == s.resource.dose) && original(s.table, s.cls) && sameArea(s)

    private fun dose(): Double? = (direct(LuaManager.env.rawget("ZomboidGlobals"))?.delegate
        ?.get("fireFightingFluidContainerMillilitresPerUse") as? Double)?.takeIf { it == 100.0 }
    private fun waterUses(amount: Float, dose: Double): Int = kotlin.math.floor(amount.toDouble() * 1000 / dose).toInt()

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
        if (!original(table, cls) || table.delegate["netAction"] !== action) return null
        val actor = table.delegate["character"] as? IsoPlayer ?: return null
        val root = actor.inventory ?: return null
        val item = table.delegate["item"] as? InventoryItem ?: return null
        if (Accessor.tryGet<ConnectionPlayer>(action, "player", null)?.getPlayer() !== actor ||
            item.container !== root || root.getItemById(item.id.toLong()) !== item || item.worldItem != null) return null
        val script = item.scriptItem ?: return null
        val fluid = item.fluidContainer
        val drainable = item as? DrainableComboItem
        val dry = item.fullType in setOf("Base.Extinguisher", "Base.Sandbag", "Base.Dirtbag", "Base.Gravelbag")
        val uses = if (dry) 1 else 10
        val amount = fluid?.amount ?: 0f
        val dose = if (fluid != null) dose() ?: return null else 0.0
        val before = drainable?.currentUses ?: 0
        if (table.delegate["usesPerSquare"] != uses.toDouble()) return null
        if (dry) {
            if (item.javaClass != DrainableComboItem::class.java || fluid != null || item.isWaterSource ||
                before !in 1..drainable!!.maxUses || !drainable.useDelta.isFinite() || drainable.useDelta <= 0f ||
                (if (item.fullType == "Base.Extinguisher") drainable.replaceOnDeplete != null
                 else drainable.replaceOnDepleteFullType != "Base.EmptySandbag")) return null
        } else if (fluid != null) {
            if (item.javaClass !in setOf(ComboItem::class.java, InventoryContainer::class.java, Clothing::class.java) || fluid.javaClass != FluidContainer::class.java ||
                !item.isWaterSource || !amount.isFinite() || waterUses(amount, dose) < uses ||
                fluid.primaryFluid?.fluidTypeString !in setOf("Water", "TaintedWater")) return null
        } else return null
        val resource = Resource(item.fullType, before, drainable?.useDelta ?: 0f, drainable?.isKeepOnDeplete ?: false,
            drainable?.replaceOnDepleteFullType, fluid, amount, dose, uses, if (dry && before == 1 && drainable?.replaceOnDeplete != null) root.items.toList() else emptyList(),
            actor.primaryHandItem, actor.secondaryHandItem)
        val input = table.delegate["squares"] ?: return null
        val area = area(input) ?: return null
        val targets = ArrayList<Target>()
        var remaining = before
        var remainingAmount = amount
        for (square in area) {
            val characters = ArrayList<IsoGameCharacter>()
            for (moving in square.movingObjects) {
                if (moving is IsoGameCharacter && moving.isOnFire) {
                    if (moving.currentSquare !== square) return null
                    characters.add(moving)
                }
            }
            val ground = square.has(IsoFlagType.burning)
            if (!ground && characters.isEmpty()) continue
            targets.add(Target(square, ground, characters))
            for (use in 1..uses) {
                if (fluid != null) remainingAmount = (remainingAmount.toDouble() - dose / 1000).coerceAtLeast(0.0).toFloat()
                else remaining--
                // Dry tools always stop after their first native Use. Water can run out mid-square.
                if (dry || (if (fluid != null) waterUses(remainingAmount, dose) else remaining) < 1) break
            }
            if (dry || (if (fluid != null) waterUses(remainingAmount, dose) else remaining) < uses) break
        }
        return Completion(action, token, table, cls, actor, root, item, item.id, script, resource,
            input, area, area.map { Triple(it.x, it.y, it.z) }, targets, remaining, remainingAmount)
    }

    private fun debited(s: Completion): KahluaTableImpl? {
        val r = s.resource
        val receipt = KahluaTableImpl(java.util.LinkedHashMap()).apply {
            rawset("itemId", s.id.toDouble()); rawset("fullType", r.fullType)
            rawset("usesPerSquare", r.usesPerSquare.toDouble()); rawset("squares", s.targets.size.toDouble())
        }
        if (s.item.worldItem != null) return null
        if (r.fluid != null) {
            val after = r.fluid.amount
            val tolerance = maxOf(0.000001f, Math.ulp(s.expectedAmount) * 64f)
            if (s.item.container !== s.root || s.root.getItemById(s.id.toLong()) !== s.item ||
                !after.isFinite() || after < 0f || after >= r.amount ||
                (after > 0f && r.fluid.primaryFluid?.fluidTypeString !in setOf("Water", "TaintedWater")) || tolerance >= r.dose / 16000 ||
                kotlin.math.abs(after - s.expectedAmount) > tolerance) return null
            receipt.rawset("kind", "fluid"); receipt.rawset("remainingAmount", after.toDouble())
            return receipt
        }
        val item = s.item as DrainableComboItem
        if (item.currentUses != s.expectedUses || s.expectedUses < 0) return null
        receipt.rawset("kind", "uses"); receipt.rawset("remainingUses", item.currentUses.toDouble())
        if (item.container === s.root && s.root.getItemById(s.id.toLong()) === item) {
            return receipt.takeIf { s.expectedUses > 0 || r.keep && r.replacement == null }
        }
        // Stock removal may retain a stale container pointer. Canonical absence and grips decide it.
        if (s.expectedUses != 0 || item.container != null && item.container !== s.root ||
            s.root.getItemWithIDRecursiv(s.id) != null ||
            s.actor.primaryHandItem?.id == s.id || s.actor.secondaryHandItem?.id == s.id) return null
        if (r.replacement == null) return receipt.takeIf { !r.keep && item.isDisappearOnUse }
        val previous = java.util.IdentityHashMap<InventoryItem, Boolean>().apply { r.inventory.forEach { put(it, true) } }
        val current = HashMap<Int, InventoryItem>()
        val created = ArrayList<InventoryItem>()
        for (candidate in s.root.items) {
            if (current.put(candidate.id, candidate) != null) return null
            if (!previous.containsKey(candidate)) created.add(candidate)
        }
        val replacement = created.singleOrNull() ?: return null
        if (replacement.javaClass != InventoryContainer::class.java || replacement.fullType != r.replacement ||
            replacement.id == s.id || r.inventory.any { it.id == replacement.id } || replacement.container !== s.root ||
            replacement.worldItem != null || current[replacement.id] !== replacement ||
            r.inventory.any { it !== item && current[it.id] !== it } ||
            (r.primary === item && s.actor.primaryHandItem !== replacement) ||
            (r.secondary === item && s.actor.secondaryHandItem !== replacement)) return null
        receipt.rawset("replacementId", replacement.id.toDouble()); receipt.rawset("replacementType", replacement.fullType)
        return receipt
    }
    @JvmStatic fun leave(s: Completion?, result: Boolean, failure: Throwable?) {
        if (s == null) return
        synchronized(outcomes) {
            val outcome = outcomes[s.action] ?: return
            if (outcome.finished || outcome.repeated || outcome.token != s.token) return
            outcome.finished = true
        }
        if (failure != null || !result || ActionAcknowledgements.token(s.action) != s.token || !same(s)) return
        val effect = s.targets.isNotEmpty() && s.targets.all { target -> loaded(target.square) &&
            (target.ground && !target.square.has(IsoFlagType.burning) || target.characters.any {
                // Native stopFire stops zombies on the authority. For a player it
                // only sends STOP_BURNING. Their replicated flag is not an action receipt.
                it is IsoZombie && it.currentSquare === target.square &&
                    target.square.movingObjects.contains(it) && !it.isOnFire
            }) }
        val receipt = if (effect) debited(s) else null
        val status = if (receipt != null) "completed" else "unfinished"
        // Stock fluid adjustAmount does not send its authoritative post-use state.
        if (receipt != null && s.resource.fluid != null) GameServer.sendItemStats(s.item)
        synchronized(outcomes) {
            val outcome = outcomes[s.action]
            if (outcome?.token == s.token && !outcome.repeated) { outcome.state = status; outcome.paid = receipt }
        }
    }
    @JvmStatic fun paid(action: NetTimedAction, token: String, state: String): KahluaTableImpl? = synchronized(outcomes) {
        outcomes[action]?.takeIf { state == "completed" && it.token == token && it.state == "completed" && !it.repeated }?.paid
    }
    @JvmStatic fun take(action: NetTimedAction, token: String, state: String): String? {
        if (action.type != KIND) return null
        val result = synchronized(outcomes) { outcomes.remove(action) }
        if (state != "completed") return null
        return if (result?.token == token) result.state else "unavailable"
    }
}
