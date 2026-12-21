package net.alexredby.pztoolkitjavapatches

import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.LuaManager
import zombie.characters.IsoGameCharacter
import zombie.entity.components.crafting.recipe.CraftRecipeData
import zombie.inventory.InventoryItem
import zombie.inventory.ItemContainer
import zombie.network.GameClient
import zombie.scripting.logic.RecipeCodeHelper
import zombie.scripting.logic.RecipeCodeOnCreate

/** Observe one native OnCreate addition outside the recipe's declared results. */
internal class RecipeOutputReceipt {
    companion object {
        val supported = RecipeItemProperties.SUPPORTED && BytecodeSupport.supports(
            "zombie/scripting/logic/RecipeCodeOnCreate.class",
            "d7f10827746b2c823b07e293e0e46a6aaddfe57e1c825c015d6074f8aa429c89",
        ) && BytecodeSupport.supports(
            "zombie/inventory/ItemContainer.class",
            "b96555d28d018fbe576e53fd3908f9ebaf674ad6534fb607980339840908d409",
        )
        private val walker = StackWalker.getInstance(StackWalker.Option.RETAIN_CLASS_REFERENCE)
    }

    private class Scope(
        val data: CraftRecipeData,
        val actor: IsoGameCharacter,
        val root: ItemContainer,
        val leaf: String,
        val handle: KahluaTable,
    ) {
        var entered = false
        var completed = false
        var invalid = false
        var output: InventoryItem? = null
    }

    // Cans and lids own separate watches. Never scan inventory for a plausible result.
    private val current = ThreadLocal<Scope>()

    fun begin(data: CraftRecipeData?, actor: IsoGameCharacter?, callback: String?, leaf: String?): KahluaTable? {
        if (GameClient.client || data == null || actor == null || callback == null) return null
        val active = current.get()
        if (active != null) {
            active.invalid = true
            return null
        }
        if (leaf == null || RecipeItemProperties.onCreate(data.recipe) != callback) return null
        val root = actor.inventory ?: return null
        val handle = LuaManager.platform.newTable()
        current.set(Scope(data, actor, root, leaf, handle))
        return handle
    }

    fun enter(leaf: String, data: CraftRecipeData?, actor: IsoGameCharacter?) {
        val scope = current.get() ?: return
        if (scope.entered || scope.leaf != leaf || scope.data !== data || scope.actor !== actor) scope.invalid = true
        scope.entered = true
    }

    fun added(container: ItemContainer?, item: InventoryItem?) {
        val scope = current.get() ?: return
        if (container !== scope.root || item == null) return
        record(scope, ItemContainer::class.java, "addItem", item, item)
    }

    fun added(actor: IsoGameCharacter?, item: InventoryItem?, result: InventoryItem?) {
        val scope = current.get() ?: return
        if (actor !== scope.actor) return
        record(scope, RecipeCodeHelper::class.java, "addItemToCharacterInventory", item, result)
    }

    private fun record(scope: Scope, owner: Class<*>, method: String, item: InventoryItem?, result: InventoryItem?) {
        if (!scope.entered || scope.completed || scope.invalid) return
        // Nested events can add an item of the same type to the very same root.
        val direct = walker.walk { frames ->
            frames.dropWhile { it.declaringClass !== owner || it.methodName != method }
                .skip(1).findFirst().map { it.declaringClass === RecipeCodeOnCreate::class.java && it.methodName == scope.leaf }
                .orElse(false)
        }
        if (!direct) return
        if (scope.output != null || item == null || item !== result || item.container !== scope.root) scope.invalid = true
        else scope.output = item
    }

    fun exit(failure: Throwable?) {
        val scope = current.get() ?: return
        if (failure != null || !scope.entered || scope.completed) scope.invalid = true
        scope.completed = true
    }

    fun finish(handle: KahluaTable?, accepts: (String, InventoryItem) -> Boolean): InventoryItem? {
        val scope = current.get() ?: return null
        current.remove()
        val item = scope.output ?: return null
        if (scope.handle !== handle || scope.invalid || !scope.completed || scope.actor.inventory !== scope.root ||
            item.container !== scope.root || scope.root.getItemWithID(item.id) !== item) return null
        return item.takeIf { accepts(scope.leaf, it) }
    }
}
