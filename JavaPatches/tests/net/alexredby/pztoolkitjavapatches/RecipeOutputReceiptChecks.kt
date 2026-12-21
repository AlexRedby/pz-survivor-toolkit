package net.alexredby.pztoolkitjavapatches

import java.lang.instrument.Instrumentation
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import net.bytebuddy.ByteBuddy
import net.bytebuddy.description.method.MethodDescription
import net.bytebuddy.dynamic.loading.ClassReloadingStrategy
import net.bytebuddy.implementation.MethodCall
import net.bytebuddy.matcher.ElementMatchers
import sun.misc.Unsafe
import zombie.characters.IsoPlayer
import zombie.entity.components.crafting.recipe.CraftRecipeData
import zombie.inventory.InventoryItem
import zombie.inventory.InventoryItemFactory
import zombie.inventory.ItemContainer
import zombie.inventory.types.Food
import zombie.scripting.entity.components.crafting.CraftRecipe
import zombie.scripting.logic.RecipeCodeOnCreate
import zombie.scripting.objects.Item
import zombie.scripting.objects.ItemKey

/** Exercise the real jar callback, inventory helper, and woven advice without loading a world. */
internal object RecipeOutputReceiptChecks {
    private val unsafe = Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null) as Unsafe
    private fun <T> allocate(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))

    class JarData : CraftRecipeData(null, false, false, false, false) {
        lateinit var jar: InventoryItem
        override fun getAllConsumedItems() = arrayListOf(jar)
    }

    private fun item(name: String, id: Int): InventoryItem =
        allocate(InventoryItem::class.java).apply {
            NativeFixtureAccess.set(this, "fullType", "Base.$name")
            NativeFixtureAccess.set(this, "type", name)
            setScriptItem(Item())
            module = "Base"
            setConditionMax(10)
            setID(id)
        }

    private lateinit var produced: InventoryItem

    @JvmStatic
    fun create(key: ItemKey): InventoryItem {
        check(key === ItemKey.Normal.JAR_LID)
        return produced
    }

    // Only the script-backed factory needs a substitute. Keep the native insertion.
    private fun supplyLids() {
        val instrumentation = checkNotNull(Accessor.tryGet<Instrumentation>(Loader::class.java, "g_instrumentation", null))
        ByteBuddy().redefine(InventoryItemFactory::class.java)
            .method(ElementMatchers.named<MethodDescription>("CreateItem").and(ElementMatchers.takesArguments(ItemKey::class.java)))
            .intercept(MethodCall.invoke(javaClass.getMethod("create", ItemKey::class.java)).withArgument(0))
            .make().load(javaClass.classLoader, ClassReloadingStrategy.of(instrumentation))
    }

    @JvmStatic
    fun checkReceipts() {
        val actor = allocate(IsoPlayer::class.java)
        val root = ItemContainer()
        actor.inventory = root
        val data = allocate(JarData::class.java)
        val callback = "RecipeCodeOnCreate.openMysteryCan"
        val mystery = CraftRecipe().apply { Load("PZTestMystery", "craftRecipe PZTestMystery { OnCreate=$callback, }") }
        NativeFixtureAccess.set(data, "recipe", mystery)
        check(CanOpeningReceipt.begin(data, actor, "RecipeCodeOnCreate.openWaterCan") == null)
        check(JarLidReceipt.begin(data, actor) == null)
        val canWatch = checkNotNull(CanOpeningReceipt.begin(data, actor, callback))
        val decoy = allocate(Food::class.java).apply { container = root }
        root.items.add(decoy)
        check(root.getItemWithID(decoy.id) === decoy)
        CanOpeningReceipt.enter("openMysteryCan", data, actor)
        CanOpeningReceipt.added(root, decoy)
        CanOpeningReceipt.exit(null)
        check(CanOpeningReceipt.finish(canWatch) == null) { "Unrelated food acquired a recipe receipt" }
        val nested = checkNotNull(CanOpeningReceipt.begin(data, actor, callback))
        check(CanOpeningReceipt.begin(data, actor, callback) == null)
        check(CanOpeningReceipt.finish(nested) == null && CanOpeningReceipt.finish(nested) == null)

        val recipe = CraftRecipe().apply {
            Load("OpenJarOfFood", "craftRecipe OpenJarOfFood { OnCreate=RecipeCodeOnCreate.applyLidCondition, }")
        }
        NativeFixtureAccess.set(data, "recipe", recipe)
        data.jar = item("CannedCarrots", 90)
        data.jar.modData.rawset("LidCondition", 4.0)
        val unrelated = item("JarLid", 91)
        check(root.addItem(unrelated) === unrelated && root.getItemWithID(unrelated.id) === unrelated)
        val fake = checkNotNull(JarLidReceipt.begin(data, actor))
        JarLidReceipt.enter(data, actor)
        JarLidReceipt.added(actor, unrelated, unrelated)
        JarLidReceipt.exit(null)
        check(JarLidReceipt.finish(fake) == null) { "A lid added outside applyLidCondition was accepted" }

        supplyLids()
        fun open(id: Int) = checkNotNull(JarLidReceipt.begin(data, actor)).also {
            produced = item("JarLid", id)
            RecipeCodeOnCreate.applyLidCondition(data, actor)
            check(produced.condition == 4) { "Native lid condition was ${produced.condition}" }
            check(root.getItemWithID(id) === produced) { "Lid was not inserted" }
        }
        val handle = open(92)
        check(JarLidReceipt.finish(handle) === produced && JarLidReceipt.finish(handle) == null)
        val stale = open(93)
        root.items.remove(produced)
        val replacement = item("JarLid", 93)
        root.addItem(replacement)
        check(produced.container === root && root.getItemWithID(93) === replacement)
        check(JarLidReceipt.finish(stale) == null) { "A stale lid survived same-ID replacement" }
    }
}
