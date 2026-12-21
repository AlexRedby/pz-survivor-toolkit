package net.alexredby.pztoolkitjavapatches

import java.nio.ByteBuffer
import me.zed_0xff.zombie_buddy.Accessor
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.characters.animals.IsoAnimal
import zombie.core.NetTimedAction
import zombie.inventory.InventoryItem
import zombie.inventory.ItemContainer
import zombie.inventory.types.DrainableComboItem
import zombie.inventory.types.Food
import zombie.inventory.types.InventoryContainer
import zombie.iso.IsoWorld
import zombie.network.GameServer
import zombie.network.fields.character.ConnectionPlayer

/**
 * AnimalCommand replays feedFromHand on a detached item. The live remainder can be smaller than the
 * portion just eaten. Keep the original wire image for this call only. The game still owns the live
 * item and the single debit. Empty supplies use the server receipt instead.
 */
object CarriedFoodPayload {
    private const val BAG = "PZSurvivorToolkitFeedFromBag"
    private const val MAX_BYTES = 64 * 1024
    private val current = ThreadLocal<Scope>()
    private val supported by lazy {
        ActionAcknowledgements.SUPPORTED &&
            CarriedMealReceipt.supported &&
            arrayOf(
                    "zombie/Lua/LuaManager\$GlobalObject.class" to
                        "64c1d8d00c8bd20a1f282d053ef95c5ce2befb2a5984f0aab0948f6282a556f4",
                    "zombie/inventory/InventoryItemFactory.class" to
                        "c01e3b21b9c764d426c1522307f3174363195d5a5a2980b349d70e9e080608f4",
                    "zombie/inventory/types/Food.class" to
                        "2259af5c2a7b56862bc92f43691f5186a19d70a9bb77c7d65dafc6db155bacf6",
                    "zombie/iso/IsoWorld.class" to
                        "48ae74ecc050a8013937fb467a2a5ba9681de2b652823c0c029cab7529fa02a5",
                    "zombie/network/fields/character/ConnectionPlayer.class" to
                        "bf819e9648481bbf87ed9b13cf4de7e335f0fe45119550582364eda02da55765",
                    "zombie/inventory/types/InventoryContainer.class" to
                        "6f3bf14033569202506c7707ccdbe24bf6010136b75d28ae36381e79b9922555",
                )
                .all { (name, hash) -> BytecodeSupport.supports(name, hash) }
    }

    // A recursive load during another transform bypasses ZombieBuddy. Define
    // both ends of the notification before registering the packet hooks.
    fun prepare() {
        if (!supported) return
        val loader = CarriedFoodPayload::class.java.classLoader
        Class.forName("zombie.Lua.LuaManager\$GlobalObject", false, loader)
        Class.forName("zombie.network.packets.character.AnimalCommandPacket", false, loader)
    }

    class Scope internal constructor(internal val previous: Scope?, internal var meal: Pending?)

    internal class Pending(
        val action: NetTimedAction,
        val token: String,
        val owner: IsoPlayer,
        val target: CarriedMealReceipt.Meal,
        val source: ItemContainer,
        val bytes: ByteBuffer,
        val portion: Portion,
    )

    internal sealed interface Portion {
        fun paid(item: InventoryItem): Boolean

        fun matches(item: InventoryItem): Boolean
    }

    private class Bite(food: Food) : Portion {
        private val raw = food.hungChange
        private val hunger = food.hungerChange
        private val thirst = food.thirstChange

        override fun paid(item: InventoryItem) = item is Food && item.hungChange > raw

        override fun matches(item: InventoryItem) =
            item is Food &&
                item.hungChange == raw &&
                item.hungerChange == hunger &&
                item.thirstChange == thirst
    }

    private class Grain(private val uses: Int) : Portion {
        override fun paid(item: InventoryItem) =
            item is DrainableComboItem && item.currentUses in 1 until uses

        override fun matches(item: InventoryItem) =
            item is DrainableComboItem && item.isAnimalFeed && item.currentUses == uses
    }

    @JvmStatic
    fun enter(action: NetTimedAction): Scope? {
        val previous = current.get()
        val feed = action.type == BAG || action.type == CarriedMealReceipt.KIND
        if (!feed && previous == null) return null
        // Even a nested, unrelated action must hide an outer meal.
        val pending = if (feed) runCatching { capture(action) }.getOrNull() else null
        if (previous == null && pending == null) return null
        return Scope(previous, pending).also(current::set)
    }

    @JvmStatic
    fun leave(scope: Scope) {
        if (scope.previous == null) current.remove() else current.set(scope.previous)
    }

    private fun capture(action: NetTimedAction): Pending? {
        if (!GameServer.server || !supported || action.javaClass != NetTimedAction::class.java)
            return null
        val token = ActionAcknowledgements.token(action) ?: return null
        val owner =
            Accessor.tryGet<ConnectionPlayer>(action, "player", null)?.getPlayer() ?: return null
        val target = CarriedMealReceipt.current(action, owner) ?: return null
        if (action.action.metatable !== LuaManager.env.rawget(action.type)) return null
        val food = target.food
        if (food.fluidContainer != null || food.worldItem != null) return null
        val portion =
            when {
                food is Food &&
                    food.javaClass == Food::class.java &&
                    food.hungerChange < 0f &&
                    !food.isAnimalFeed -> Bite(food)
                food is DrainableComboItem &&
                    food.javaClass == DrainableComboItem::class.java &&
                    action.type == CarriedMealReceipt.KIND &&
                    food.fullType == "Base.AnimalFeedBag" &&
                    food.isAnimalFeed &&
                    food.currentUses > 1 -> Grain(food.currentUses)
                else -> return null
            }
        val source = food.container ?: return null
        val root = owner.inventory
        if (source !== root) {
            if (action.type != BAG) return null
            val bag = source.containingItem as? InventoryContainer ?: return null
            if (
                root.getItemWithID(bag.id) !== bag ||
                    !owner.isEquippedClothing(bag) ||
                    bag.inventory !== source
            )
                return null
        }
        if (source.getItemWithID(food.id) !== food) return null
        val buffer = ByteBuffer.allocate(MAX_BYTES)
        food.saveWithSize(buffer, false)
        buffer.flip()
        return Pending(action, token, owner, target, source, buffer, portion)
    }

    @JvmStatic
    fun forPacket(animal: IsoAnimal, owner: IsoPlayer, item: InventoryItem): InventoryItem {
        val scope = current.get() ?: return item
        val pending = scope.meal ?: return item
        // The XP callback can send a different meal before the stock notification.
        // An unrelated packet must not consume this one-use snapshot.
        val food = pending.target.food
        if (owner !== pending.owner || pending.target.animal !== animal || item !== food)
            return item
        if (!pending.portion.paid(food)) return item
        scope.meal = null
        if (ActionAcknowledgements.token(pending.action) != pending.token) return item
        val currentMeal = CarriedMealReceipt.current(pending.action, owner) ?: return item
        if (
            currentMeal.holder !== pending.target.holder ||
                currentMeal.animal !== animal ||
                currentMeal.food !== food
        )
            return item
        val present = pending.source.getItemWithID(food.id)
        if (
            pending.portion is Grain && (present !== food || food.container !== pending.source) ||
                present != null && present !== food ||
                food.container != null && food.container !== pending.source
        )
            return item
        val original =
            InventoryItem.loadItem(pending.bytes, IsoWorld.getWorldVersion()) ?: return item
        if (
            original === food ||
                original.id != food.id ||
                original.fullType != food.fullType ||
                original.container != null ||
                original.worldItem != null ||
                !pending.portion.matches(original)
        )
            return item
        return original
    }
}
