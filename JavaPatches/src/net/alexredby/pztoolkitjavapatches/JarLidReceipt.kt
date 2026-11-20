package net.alexredby.pztoolkitjavapatches

import me.zed_0xff.zombie_buddy.Patch
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.LuaManager
import zombie.characters.IsoGameCharacter
import zombie.entity.components.crafting.recipe.CraftRecipeData
import zombie.inventory.InventoryItem
import zombie.network.GameClient

/** OpenJarOfFood creates its lid in Java, outside CraftRecipeData's declared outputs. */
object JarLidReceipt {
    private val supported = BytecodeSupport.supports(
        "zombie/scripting/logic/RecipeCodeOnCreate.class",
        "8efac1c71cd7a83a8a7e6fecc6a9c4d681c3df146612be6d6c68119a0f8bda2a",
    ) && BytecodeSupport.supports(
        "zombie/scripting/logic/RecipeCodeHelper.class",
        "10fab2c7ccec326bb86f3ec38b1d5d881e7be3c29cd2717d178b6d990e37d8f7",
    )

    private class Scope(val data: CraftRecipeData, val actor: IsoGameCharacter, val handle: KahluaTable) {
        var entered = false
        var completed = false
        var invalid = false
        var lid: InventoryItem? = null
    }

    private val current = ThreadLocal<Scope>()

    @JvmStatic
    @LuaMethod(name = "toolkitBeginJarLidReceipt", global = true)
    fun begin(data: CraftRecipeData?, actor: IsoGameCharacter?): KahluaTable? {
        if (!supported || GameClient.client || data == null || actor == null) return null
        val active = current.get()
        if (active != null) {
            active.invalid = true
            return null
        }
        val handle = LuaManager.platform.newTable()
        current.set(Scope(data, actor, handle))
        return handle
    }

    @JvmStatic
    fun enter(data: CraftRecipeData?, actor: IsoGameCharacter?) {
        val scope = current.get() ?: return
        if (scope.entered || scope.data !== data || scope.actor !== actor) scope.invalid = true
        scope.entered = true
    }

    @JvmStatic
    fun added(actor: IsoGameCharacter?, item: InventoryItem?, result: InventoryItem?) {
        val scope = current.get() ?: return
        if (!scope.entered || scope.completed || scope.invalid) return
        if (scope.actor !== actor || scope.lid != null || item == null || item !== result ||
            item.fullType != "Base.JarLid" || item.container !== actor.inventory) {
            scope.invalid = true
            return
        }
        scope.lid = item
    }

    @JvmStatic
    fun exit(failure: Throwable?) {
        val scope = current.get() ?: return
        if (failure != null || !scope.entered || scope.completed) scope.invalid = true
        scope.completed = true
    }

    @JvmStatic
    @LuaMethod(name = "toolkitFinishJarLidReceipt", global = true)
    fun finish(handle: KahluaTable?): InventoryItem? {
        val scope = current.get() ?: return null
        current.remove()
        val lid = scope.lid ?: return null
        if (handle !== scope.handle || !scope.completed || scope.invalid || lid.container !== scope.actor.inventory) return null
        return lid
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
