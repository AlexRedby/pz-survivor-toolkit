package net.alexredby.pztoolkitjavapatches

import me.zed_0xff.zombie_buddy.Patch
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.vm.KahluaTable
import zombie.characters.IsoGameCharacter
import zombie.entity.components.crafting.recipe.CraftRecipeData
import zombie.inventory.InventoryItem
import zombie.inventory.ItemContainer
import zombie.inventory.types.Food
import zombie.scripting.objects.ItemKey

/** These recipes add their only result inside OnCreate, outside CraftRecipeData.created. */
object CanOpeningReceipt {
    private val supported = RecipeOutputReceipt.supported
    private val receipt = RecipeOutputReceipt()
    private val callbackLeaf = mapOf(
        "RecipeCodeOnCreate.openWaterCan" to "openWaterCan",
        "RecipeCodeOnCreate.openWaterCanKnife" to "openWaterCan",
        "RecipeCodeOnCreate.openMysteryCan" to "openMysteryCan",
        "RecipeCodeOnCreate.openDentedCan" to "openDentedCan",
        "RecipeCodeOnCreate.openDentedCanKnife" to "openDentedCan",
    )

    @JvmStatic
    @LuaMethod(name = "toolkitBeginCanOpeningReceipt", global = true)
    fun begin(data: CraftRecipeData?, actor: IsoGameCharacter?, callback: String?): KahluaTable? =
        if (supported) receipt.begin(data, actor, callback, callbackLeaf[callback]) else null

    @JvmStatic
    fun enter(leaf: String, data: CraftRecipeData?, actor: IsoGameCharacter?) = receipt.enter(leaf, data, actor)

    @JvmStatic
    fun added(container: ItemContainer?, item: InventoryItem?) = receipt.added(container, item)

    @JvmStatic
    fun exit(failure: Throwable?) = receipt.exit(failure)

    @JvmStatic
    @LuaMethod(name = "toolkitFinishCanOpeningReceipt", global = true)
    fun finish(handle: KahluaTable?): InventoryItem? = receipt.finish(handle) { leaf, item ->
        if (leaf == "openWaterCan") item.fullType == "Base.WaterRationCanEmpty" else item is Food
    }

    @Patch(className = "zombie.inventory.ItemContainer", methodName = "addItem", warmUp = true, strictMatch = true)
    object InventoryAddition {
        @JvmStatic @Patch.OnExit(suppress = Throwable::class)
        fun end(@Patch.This root: ItemContainer?, @Patch.Argument(0) key: ItemKey?, @Patch.Return item: InventoryItem?) {
            if (key != null) added(root, item)
        }
    }

    @Patch(className = "zombie.scripting.logic.RecipeCodeOnCreate", methodName = "openWaterCan", warmUp = true, strictMatch = true)
    object WaterCan {
        @JvmStatic @Patch.OnEnter
        fun start(@Patch.Argument(0) data: CraftRecipeData?, @Patch.Argument(1) actor: IsoGameCharacter?) {
            enter("openWaterCan", data, actor)
        }
        @JvmStatic @Patch.OnExit(onThrowable = Throwable::class, suppress = Throwable::class)
        fun end(@Patch.Thrown failure: Throwable?) { exit(failure) }
    }

    @Patch(className = "zombie.scripting.logic.RecipeCodeOnCreate", methodName = "openMysteryCan", warmUp = true, strictMatch = true)
    object MysteryCan {
        @JvmStatic @Patch.OnEnter
        fun start(@Patch.Argument(0) data: CraftRecipeData?, @Patch.Argument(1) actor: IsoGameCharacter?) {
            enter("openMysteryCan", data, actor)
        }
        @JvmStatic @Patch.OnExit(onThrowable = Throwable::class, suppress = Throwable::class)
        fun end(@Patch.Thrown failure: Throwable?) { exit(failure) }
    }

    @Patch(className = "zombie.scripting.logic.RecipeCodeOnCreate", methodName = "openDentedCan", warmUp = true, strictMatch = true)
    object DentedCan {
        @JvmStatic @Patch.OnEnter
        fun start(@Patch.Argument(0) data: CraftRecipeData?, @Patch.Argument(1) actor: IsoGameCharacter?) {
            enter("openDentedCan", data, actor)
        }
        @JvmStatic @Patch.OnExit(onThrowable = Throwable::class, suppress = Throwable::class)
        fun end(@Patch.Thrown failure: Throwable?) { exit(failure) }
    }
}
