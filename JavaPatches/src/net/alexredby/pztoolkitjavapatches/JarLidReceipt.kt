package net.alexredby.pztoolkitjavapatches

import me.zed_0xff.zombie_buddy.Patch
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.vm.KahluaTable
import zombie.characters.IsoGameCharacter
import zombie.entity.components.crafting.recipe.CraftRecipeData
import zombie.inventory.InventoryItem

/** OpenJarOfFood creates its lid in Java, outside CraftRecipeData's declared outputs. */
object JarLidReceipt {
    private val supported = RecipeOutputReceipt.supported && BytecodeSupport.supports(
        "zombie/scripting/logic/RecipeCodeHelper.class",
        "8deadd703923d1975fc338fa5c80c8fab4753a49901cddc6f030b18f373eb5c5",
    )

    private const val LEAF = "applyLidCondition"
    private val receipt = RecipeOutputReceipt()

    @JvmStatic
    @LuaMethod(name = "toolkitBeginJarLidReceipt", global = true)
    fun begin(data: CraftRecipeData?, actor: IsoGameCharacter?): KahluaTable? =
        if (supported) receipt.begin(data, actor, "RecipeCodeOnCreate.$LEAF", LEAF) else null

    @JvmStatic
    fun enter(data: CraftRecipeData?, actor: IsoGameCharacter?) = receipt.enter(LEAF, data, actor)

    @JvmStatic
    fun added(actor: IsoGameCharacter?, item: InventoryItem?, result: InventoryItem?) = receipt.added(actor, item, result)

    @JvmStatic
    fun exit(failure: Throwable?) = receipt.exit(failure)

    @JvmStatic
    @LuaMethod(name = "toolkitFinishJarLidReceipt", global = true)
    fun finish(handle: KahluaTable?): InventoryItem? = receipt.finish(handle) { _, item ->
        item.fullType == "Base.JarLid"
    }

    @Patch(className = "zombie.scripting.logic.RecipeCodeOnCreate", methodName = "applyLidCondition", warmUp = true, strictMatch = true)
    object NativeCallback {
        @JvmStatic @Patch.OnEnter
        fun start(@Patch.Argument(0) data: CraftRecipeData?, @Patch.Argument(1) actor: IsoGameCharacter?) {
            enter(data, actor)
        }
        @JvmStatic @Patch.OnExit(onThrowable = Throwable::class, suppress = Throwable::class)
        fun end(@Patch.Thrown failure: Throwable?) {
            exit(failure)
        }
    }

    @Patch(className = "zombie.scripting.logic.RecipeCodeHelper", methodName = "addItemToCharacterInventory", warmUp = true, strictMatch = true)
    object InventoryAddition {
        @JvmStatic @Patch.OnExit(suppress = Throwable::class)
        fun end(@Patch.Argument(0) actor: IsoGameCharacter?, @Patch.Argument(1) item: InventoryItem?,
                @Patch.Return result: InventoryItem?) {
            added(actor, item, result)
        }
    }
}
