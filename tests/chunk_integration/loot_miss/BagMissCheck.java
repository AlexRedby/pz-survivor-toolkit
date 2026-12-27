package toolkit.lootmiss;

import java.lang.reflect.Field;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;
import org.uncommons.maths.random.CellularAutomatonRNG;
import zombie.GameTime;
import zombie.SandboxOptions;
import zombie.ZomboidFileSystem;
import zombie.characters.IsoGameCharacter;
import zombie.core.random.Rand;
import zombie.core.random.RandAbstract;
import zombie.core.random.RandStandard;
import zombie.entity.ComponentType;
import zombie.inventory.ItemContainer;
import zombie.inventory.ItemPickInfo;
import zombie.inventory.ItemPickerJava;
import zombie.inventory.ItemPickerJava.ItemPickerContainer;
import zombie.inventory.ItemPickerJava.ItemPickerItem;
import zombie.inventory.types.InventoryContainer;
import zombie.scripting.ScriptBucketCollection;
import zombie.scripting.ScriptManager;
import zombie.scripting.objects.Item;
import zombie.scripting.objects.ItemTag;
import zombie.scripting.objects.ScriptModule;

/** Isolated correctness probe. Real successful creation and Lua events require an in-game check. */
public final class BagMissCheck {
    private static Method roll;
    private static InventoryContainer bag;
    private static boolean shadow;
    private static int normalMisses, junkMisses, fallbacks, wins;
    private static final String KEY = "Base.BagMissFixture";

    private static void require(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    private static Field field(Class<?> owner, String name) throws ReflectiveOperationException {
        Field result = owner.getDeclaredField(name);
        result.setAccessible(true);
        return result;
    }

    // Only the pinned test hook calls this method. The native function is
    // called once on every shadow draw and once on each candidate fallback.
    public static float compare(float draw, ItemPickerItem pick, IsoGameCharacter actor, ItemContainer into,
                                float density, boolean junk, String key, Item item, InventoryContainer target,
                                float ceiling) {
        if (bag == null || target != bag) {
            return ItemPickerJava.getActualSpawnChance(pick, actor, into, density, junk);
        }
        boolean skip = BagMiss.certain(draw, pick, into, density, junk, key, item, target, ceiling);
        if (skip) {
            if (junk) junkMisses++;
            else normalMisses++;
            if (!shadow) {
                BagMiss.refreshRemovalList(key);
                return 0f;
            }
        } else {
            fallbacks++;
        }
        float nativeChance = ItemPickerJava.getActualSpawnChance(pick, actor, into, density, junk);
        if (draw < nativeChance) {
            require(!skip, "False miss for " + key + " at " + draw + " < " + nativeChance);
            wins++;
        }
        return nativeChance;
    }

    private static Item register(ScriptModule base, ScriptBucketCollection<Item> items, String name) {
        Item item = new Item();
        item.setModule(base);
        item.setName(name);
        item.obsolete = true; // Stop at the actual factory boundary. No loaded world is needed.
        base.items.getScriptMap().put(name, item);
        items.getFullTypeToScriptMap().put(item.getFullName(), item);
        require(ScriptManager.instance.FindItem(item.getFullName()) == item, "Script not registered");
        return item;
    }

    @SuppressWarnings("unchecked")
    private static Item setup() throws Exception {
        Path cache = Path.of(System.getProperty("pz.test.cache"));
        require(cache.isAbsolute() && !Files.exists(Path.of("media")), "Run in an empty scratch directory");
        Files.createDirectory(cache);
        ZomboidFileSystem.instance.setCacheDir(cache.toString());
        ZomboidFileSystem.instance.init();
        GameTime.instance = new GameTime();
        SandboxOptions options = SandboxOptions.instance;
        options.maximumDiminishedLoot.setValue(20);
        options.daysUntilMaximumDiminishedLoot.setValue(3650);
        options.generatorSpawning.setValue(4);
        options.rollsMultiplier.setValue(1.0);
        options.zombiePopLootEffect.setValue(0);
        options.zombies.setValue(6);
        ScriptManager manager = ScriptManager.instance;
        ScriptModule base = new ScriptModule();
        base.name = "Base";
        manager.moduleMap.put(base.name, base);
        manager.moduleList.add(base);
        var items = (ScriptBucketCollection<Item>) field(ScriptManager.class, "items").get(manager);
        items.registerModule(base);
        Item item = register(base, items, "BagMissFixture");
        Item fluid = register(base, items, "FluidFixture");
        fluid.getComponentScripts().add(ComponentType.FluidContainer.CreateComponentScript());
        require(fluid.containsComponent(ComponentType.FluidContainer), "Missing fluid component");
        bag = new InventoryContainer("Base", "Fixture", "Bag_TrashBag", "Item_None");
        roll = ItemPickerJava.class.getDeclaredMethod("rollContainerItemInternal", ItemPickInfo.class,
                InventoryContainer.class, IsoGameCharacter.class, ItemPickerContainer.class, boolean.class);
        roll.setAccessible(true);
        return item;
    }

    private static ItemPickerItem pick(String key, float weight) {
        ItemPickerItem pick = new ItemPickerItem();
        pick.itemName = key;
        pick.chance = weight;
        return pick;
    }

    private static void checkBound(Item item) throws Exception {
        ItemContainer inner = bag.getInventory();
        var pick = pick(KEY, Float.intBitsToFloat(0x3d5b6db7));
        item.getTags().add(ItemTag.MORE_WHEN_NO_ZOMBIES);
        float actual = ItemPickerJava.getActualSpawnChance(pick, null, inner, 0f, true);
        require(actual > 15f && pick.chance * 280f == 15f, "Native float boundary changed");
        require(!BagMiss.certain(15, pick, inner, 0f, true, KEY, item, bag, 4), "Rounded a hit to a miss");
        require(BagMiss.certain(16, pick, inner, 0f, true, KEY, item, bag, 4), "Lost the next miss");
        ItemPickerItem normal = pick(KEY, 0.125f);
        require(ItemPickerJava.getActualSpawnChance(normal, null, inner, 0f, false) == 100f,
                "Unexpected normal modifier at the cap");
        require(!BagMiss.certain(99, normal, inner, 0f, false, KEY, item, bag, 4), "Lost normal hit");
        require(BagMiss.certain(100, normal, inner, 0f, false, KEY, item, bag, 4), "Equality is a native miss");
        item.getTags().clear();
        require(ItemPickerJava.getActualSpawnChance(pick, null, inner, 0f, true) < 15f, "Stale tag");
        require(!BagMiss.certain(16, pick, inner, 1f, true, KEY, item, bag, 4), "Density");
        require(!BagMiss.certain(9999, pick, inner, 0f, false, KEY, item, bag, Math.nextUp(4f)), "Cap");
        require(!BagMiss.certain(9999, pick, inner, 0f, false, KEY, item, bag, Float.NaN), "NaN");
        var other = new InventoryContainer("Base", "Fixture", "Other", "Item_None");
        require(!BagMiss.certain(9999, pick, inner, 0f, false, KEY, item, other, 4), "Wrong bag");
        SandboxOptions options = SandboxOptions.instance;
        options.daysUntilMaximumDiminishedLoot.setValue(0);
        field(zombie.config.IntegerConfigOption.class, "value").setInt(options.maximumDiminishedLoot, 200);
        require(options.getCurrentLootMultiplier() < 0f
                && !BagMiss.certain(9999, pick, inner, 0f, false, KEY, item, bag, 4), "Invalid world multiplier");
        options.maximumDiminishedLoot.setValue(20);
        options.daysUntilMaximumDiminishedLoot.setValue(3650);
    }

    private static void exercise(ItemPickerItem[] picks, boolean junk) throws Exception {
        int normal = normalMisses, extra = junkMisses, nativeCalls = fallbacks, hits = wins;
        var list = new ItemPickerContainer();
        list.ignoreZombieDensity = true;
        list.rolls = 2f;
        list.items = picks;
        String result = "ok";
        try {
            roll.invoke(null, null, bag, null, list, junk);
            require(picks[0].itemName != null, "Missing null-key error");
        } catch (InvocationTargetException e) {
            if (picks[0].itemName != null || !(e.getCause() instanceof NullPointerException)) throw e;
            result = "null-key";
        }
        require(bag.getInventory().getItems().isEmpty(), "Unexpected contents");
        System.out.println("VECTOR " + picks[0].itemName + " " + junk + " " + result + " "
                + Rand.Next(1_000_000) + " " + Rand.Next(1_000_000) + " " + Rand.Next(1_000_000));
        System.out.println("COVERAGE " + (normalMisses - normal) + " " + (junkMisses - extra)
                + " " + (fallbacks - nativeCalls) + " " + (wins - hits));
    }

    public static void main(String[] args) throws Exception {
        String mode = args[0];
        shadow = mode.equals("shadow");
        Item item = setup();
        Field modifier = field(ItemPickerJava.class, "otherLootModifier");
        modifier.setFloat(null, 4f);
        checkBound(item);
        // This is a private, disposable JVM. Never reset a running game's singleton.
        field(RandAbstract.class, "rand").set(RandStandard.INSTANCE, new CellularAutomatonRNG(new byte[]{7, 19, 31, 43}));
        field(RandAbstract.class, "id").setInt(RandStandard.INSTANCE, 0);
        SandboxOptions options = SandboxOptions.instance;
        Field removal = field(SandboxOptions.class, "lootItemRemovalSet");
        for (String value : new String[]{KEY, "BagMissFixture", "Unrelated", ""}) {
            options.lootItemRemovalList.setValue(value);
            exercise(new ItemPickerItem[]{pick(KEY, 0f)}, false);
            require(removal.get(options).equals(options.lootItemRemovalList.getSplitCSVList()), "Lost lazy refresh");
        }
        for (boolean junk : new boolean[]{false, true}) {
            for (float cap : new float[]{0f, 0.6f, 4f, 5f, Float.NaN}) {
                modifier.setFloat(null, cap);
                int before = normalMisses + junkMisses;
                ItemPickerItem[] many = new ItemPickerItem[1124];
                for (int i = 0; i < many.length; i++) many[i] = pick(KEY, i % 2 == 0 ? 0.005f : 0.05f);
                exercise(many, junk);
                if (!(cap <= 4f)) require(before == normalMisses + junkMisses, "Changed modifier accepted");
            }
            modifier.setFloat(null, 1f);
            // Empty on a non-fluid script skips the draw. A valid Empty alias
            // reaches both native comparisons with a different resolved key.
            int misses = normalMisses + junkMisses, before = fallbacks;
            exercise(new ItemPickerItem[]{pick(KEY + "Empty", 0f)}, junk);
            require(fallbacks == before && normalMisses + junkMisses == misses, "Non-fluid Empty rolled");
            exercise(new ItemPickerItem[]{pick("Base.FluidFixtureEmpty", 0f)}, junk);
            require(fallbacks == before + (mode.equals("stock") ? 0 : 2)
                    && normalMisses + junkMisses == misses, "Lost native Empty fallback");
            for (String key : new String[]{KEY, "Base.Absent", null}) {
                for (float w : new float[]{0f, -1f, Float.NaN, Float.POSITIVE_INFINITY}) {
                    exercise(new ItemPickerItem[]{pick(key, w), pick(KEY, w)}, junk);
                }
            }
        }
        boolean used = normalMisses > 0 && junkMisses > 0 && fallbacks > 0 && wins > 0;
        require(mode.equals("stock") ? normalMisses + junkMisses + fallbacks == 0 : used, "Wrong hook coverage");
        System.out.println("BAG_CHECK " + mode + " " + normalMisses + " " + junkMisses + " " + fallbacks + " " + wins);
    }
}
