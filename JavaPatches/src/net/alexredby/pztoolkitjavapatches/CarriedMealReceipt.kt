package net.alexredby.pztoolkitjavapatches

import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.LuaManager
import zombie.characters.CharacterStat
import zombie.characters.IsoPlayer
import zombie.characters.animals.IsoAnimal
import zombie.core.NetTimedAction
import zombie.entity.components.fluids.Fluid
import zombie.entity.components.fluids.FluidContainer
import zombie.inventory.InventoryItem
import zombie.inventory.types.AnimalInventoryItem
import zombie.inventory.types.DrainableComboItem
import zombie.network.GameServer
import zombie.popman.animal.AnimalInstanceManager

/**
 * AnimalCommand serializes the food after consumption. An empty supply or a short remainder cannot
 * reliably reproduce the server's result on the carried animal. Include its actual stats with the
 * owner's existing ordered receipts.
 */
internal object CarriedMealReceipt {
    const val KIND = "ISFeedAnimalFromHand"
    internal val supported =
        arrayOf(
                "characters/Stats" to
                    "54c4a8272b481c08fcc482f773a5c33cdaf0fba107753e6db9786c0aabc5761f",
                "characters/CharacterStat" to
                    "ea336254ccc3688132a59d69592cc336663b1726a4f21fe47ba57affd50ee84b",
                "inventory/InventoryItem" to
                    "c587bc6692e34bbdcd41fdd7b08fa392da84b685e66557602b007f0e41397de5",
                "inventory/types/DrainableComboItem" to
                    "7d4826b6f7c1a5c797ad5e45db7d3cc52a860ab52b58f37e0fce146c0755155d",
                "entity/components/fluids/FluidContainer" to
                    "8d733cd3646556fdaf7e01615498bc50882578cb75996d2afbc9667fa26c9280",
                "entity/components/fluids/Fluid" to
                    "41c8e965e7c638d08f012ff2153c4b0c37edcf75195dbef72efab2ac2253faef",
                "network/packets/character/AnimalCommandPacket" to
                    "7e31a4eb403ef59831d27af0a20469d0fea16e0a4551588bf948eb1dc85b39e0",
                "characters/animals/datas/AnimalBreed" to
                    "4ad326b7cccbcea214f4b9964739538e1fa55717c139219777db387dc14edf1f",
                "characters/animals/datas/AnimalData" to
                    "49d7593f0d44873ff5395d2f1305b0205db232877809eb7d3154e77a6672c10d",
            )
            .all { (name, hash) -> BytecodeSupport.supports("zombie/$name.class", hash) }

    internal class Meal(
        val holder: AnimalInventoryItem,
        val animal: IsoAnimal,
        val food: InventoryItem,
    )

    internal fun current(action: NetTimedAction, owner: IsoPlayer): Meal? {
        val table = action.action as? KahluaTableImpl ?: return null
        if (
            table.javaClass != KahluaTableImpl::class.java ||
                table.rewriteTable != null ||
                table.delegate.javaClass != LinkedHashMap::class.java
        )
            return null
        val fields = table.delegate
        if (fields["character"] !== owner || fields["netAction"] !== action) return null
        val animal = fields["animal"] as? IsoAnimal ?: return null
        val holder = owner.primaryHandItem as? AnimalInventoryItem ?: return null
        if (!CarriedAnimals.matches(owner, holder, animal)) return null
        val online = animal.getOnlineID()
        if (online.toInt() == -1 || AnimalInstanceManager.getInstance().get(online) !== animal)
            return null
        val food = fields["food"] as? InventoryItem ?: return null
        return Meal(holder, animal, food)
    }

    internal fun pureMilk(animal: IsoAnimal, fluid: FluidContainer): Boolean {
        if (fluid.isPureFluid(Fluid.AnimalMilk)) return true
        val milk = animal.breed?.milkType
        return !milk.isNullOrEmpty() && fluid.isPureFluid(Fluid.Get(milk) ?: return false)
    }

    fun snapshot(action: NetTimedAction, owner: IsoPlayer, state: String): KahluaTable? {
        if (!supported || !GameServer.server || action.type != KIND) return null
        val initial =
            when (state) {
                "started" -> true
                "completed" -> false
                else -> return null
            }
        val meal = current(action, owner) ?: return null
        val holder = meal.holder
        val animal = meal.animal
        val food = meal.food
        val online = animal.getOnlineID()
        val root = owner.inventory
        val present = root.getItemWithID(food.getID())
        val kind = food.fullType
        var milk: Double? = null
        when (kind) {
            "Base.AnimalFeedBag" -> {
                if (food !is DrainableComboItem || !food.isAnimalFeed) return null
                if (initial) {
                    if (food.currentUses <= 0 || present !== food || food.container !== root)
                        return null
                } else if (food.currentUses != 0 || present != null) return null
            }
            "Base.FeedingBottle" -> {
                val fluid = food.fluidContainer ?: return null
                if (present !== food || food.container !== root) return null
                if (fluid.isEmpty) {
                    if (initial) return null
                } else {
                    if (!pureMilk(animal, fluid)) return null
                    milk = fluid.amount.toDouble()
                }
            }
            else -> return null
        }
        val stats = animal.stats ?: return null
        return LuaManager.platform.newTable().apply {
            rawset("carrier", holder.getID().toDouble())
            rawset("animal", animal.getAnimalID().toDouble())
            rawset("online", online.toDouble())
            rawset("tool", food.getID().toDouble())
            rawset("kind", kind)
            if (milk != null) rawset("milk", milk)
            rawset("hunger", stats.get(CharacterStat.HUNGER).toDouble())
            rawset("thirst", stats.get(CharacterStat.THIRST).toDouble())
        }
    }
}
