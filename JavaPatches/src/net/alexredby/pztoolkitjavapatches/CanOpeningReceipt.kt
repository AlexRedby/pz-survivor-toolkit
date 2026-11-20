package net.alexredby.pztoolkitjavapatches

import me.zed_0xff.zombie_buddy.Patch
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.LuaManager
import zombie.characters.IsoGameCharacter
import zombie.entity.components.crafting.recipe.CraftRecipeData
import zombie.inventory.InventoryItem
import zombie.inventory.ItemContainer
import zombie.inventory.types.Food
import zombie.network.GameClient
import zombie.scripting.logic.RecipeCodeOnCreate
import zombie.scripting.objects.ItemKey

/** These recipes add their only result inside OnCreate, outside CraftRecipeData.created. */
object CanOpeningReceipt {
    private val supported = BytecodeSupport.supports(
        "zombie/scripting/logic/RecipeCodeOnCreate.class",
        "8efac1c71cd7a83a8a7e6fecc6a9c4d681c3df146612be6d6c68119a0f8bda2a",
    ) && BytecodeSupport.supports(
        "zombie/inventory/ItemContainer.class",
        "19ffefbabfc16ce3b40feb557189c4fbecdb752aa2c96e3daa8b8ec0542185d3",
    )
    private val callbackLeaf = mapOf(
        "RecipeCodeOnCreate.openWaterCan" to "openWaterCan",
        "RecipeCodeOnCreate.openWaterCanKnife" to "openWaterCan",
        "RecipeCodeOnCreate.openMysteryCan" to "openMysteryCan",
        "RecipeCodeOnCreate.openDentedCan" to "openDentedCan",
        "RecipeCodeOnCreate.openDentedCanKnife" to "openDentedCan",
    )
    private class Scope(val data: CraftRecipeData, val actor: IsoGameCharacter, val leaf: String, val handle: KahluaTable) {
        var entered = false
        var completed = false
        var invalid = false
        var output: InventoryItem? = null
    }

    private val current = ThreadLocal<Scope>()
    private val walker = StackWalker.getInstance(StackWalker.Option.RETAIN_CLASS_REFERENCE)

    @JvmStatic
    @LuaMethod(name = "toolkitBeginCanOpeningReceipt", global = true)
    fun begin(data: CraftRecipeData?, actor: IsoGameCharacter?, callback: String?): KahluaTable? {
        if (!supported || GameClient.client || data == null || actor == null || callback == null) return null
        val active = current.get()
        if (active != null) {
            active.invalid = true
            return null
        }
        val leaf = callbackLeaf[callback] ?: return null
        if (RecipeItemProperties.onCreate(data.recipe) != callback) return null
        val handle = LuaManager.platform.newTable()
        current.set(Scope(data, actor, leaf, handle))
        return handle
    }

    @JvmStatic
    fun enter(leaf: String, data: CraftRecipeData?, actor: IsoGameCharacter?) {
        val scope = current.get() ?: return
        if (scope.entered || scope.leaf != leaf || scope.data !== data || scope.actor !== actor) scope.invalid = true
        scope.entered = true
    }

    @JvmStatic
    fun added(container: ItemContainer?, item: InventoryItem?) {
        val scope = current.get() ?: return
        if (!scope.entered || scope.completed || scope.invalid || scope.actor.inventory !== container || item == null) return
        // An unrelated add from a nested event can use the very same container.
        // Only inspect the stack inside the watched native callback.
        val direct = walker.walk { frames ->
            frames.dropWhile { it.declaringClass !== ItemContainer::class.java || it.methodName != "addItem" }
                .skip(1).findFirst().map { it.declaringClass === RecipeCodeOnCreate::class.java && it.methodName == scope.leaf }
                .orElse(false)
        }
        if (!direct) return
        if (scope.output != null || item.container !== container) scope.invalid = true
        else scope.output = item
    }

    @JvmStatic
    fun exit(failure: Throwable?) {
        val scope = current.get() ?: return
        if (failure != null || !scope.entered || scope.completed) scope.invalid = true
        scope.completed = true
    }

    @JvmStatic
    @LuaMethod(name = "toolkitFinishCanOpeningReceipt", global = true)
    fun finish(handle: KahluaTable?): InventoryItem? {
        val scope = current.get() ?: return null
        current.remove()
        val item = scope.output ?: return null
        if (scope.handle !== handle || scope.invalid || !scope.completed || item.container !== scope.actor.inventory ||
            scope.actor.inventory.getItemWithID(item.id) !== item) return null
        return if (scope.leaf == "openWaterCan") item.takeIf { it.fullType == "Base.WaterRationCanEmpty" }
            else item as? Food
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
