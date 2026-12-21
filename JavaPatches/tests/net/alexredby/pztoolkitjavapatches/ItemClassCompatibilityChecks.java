package net.alexredby.pztoolkitjavapatches;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Game class guards only. Workshop source checks and woven behavior have separate tests. */
public final class ItemClassCompatibilityChecks {
    private record Guard(Class<?> owner, String field) {
        Guard(Class<?> owner) {
            this(owner, "SUPPORTED");
        }
    }

    private static final List<Guard> GUARDS = List.of(
            new Guard(RecipeCatalogRevision.class),
            new Guard(DamnLibraryBatteryRecipes.class),
            new Guard(CompilerLoadScope.class),
            new Guard(NativeIgnitionSource.class),
            new Guard(QueueBindingHooks.class),
            new Guard(NativeTransferRequestsLogic.class),
            new Guard(RecipeItemProperties.class),
            new Guard(ScriptItemProperties.class),
            new Guard(ItemLaundryProperties.class),
            new Guard(CanOpeningReceipt.class, "supported"),
            new Guard(JarLidReceipt.class, "supported"),
            new Guard(DryTowelReceipt.class, "supported"),
            new Guard(AlarmClockReliability.class),
            new Guard(GroundHighlight.class),
            new Guard(MedicineCooldown.class));

    private static Map<String, String> disabled(String resource, boolean missing) throws Exception {
        var result = new LinkedHashMap<String, String>();
        for (Guard guard : GUARDS) {
            // Each owner must evaluate its own prerequisites, including shared and alternative hashes.
            var loader = new IsolatedPatchLoader(resource, missing);
            String owner = guard.owner().getSimpleName();
            var flag = loader.patch(owner).getDeclaredField(guard.field());
            flag.setAccessible(true);
            if (!flag.getBoolean(null)) result.put(owner, loader.lastResource());
        }
        return result;
    }

    private static void expectDisabled(String resource, Set<String> expected) throws Exception {
        for (boolean missing : new boolean[]{true, false}) {
            var actual = disabled(resource, missing);
            if (!actual.keySet().equals(expected) || !actual.values().stream().allMatch(resource::equals)) {
                throw new AssertionError("Unexpected guards for " + resource + " missing=" + missing
                        + ", expected " + expected + ", got " + actual);
            }
        }
    }

    public static void main(String[] args) throws Exception {
        var actual = disabled(null, false);
        if (!actual.isEmpty()) {
            throw new AssertionError("Disabled item integrations (guard and last class checked): " + actual);
        }
        expectDisabled("zombie/scripting/ScriptManager.class",
                Set.of("RecipeCatalogRevision", "DamnLibraryBatteryRecipes"));
        expectDisabled("zombie/scripting/entity/components/crafting/CraftRecipe.class",
                Set.of("DamnLibraryBatteryRecipes", "RecipeItemProperties", "CanOpeningReceipt", "JarLidReceipt"));
        System.out.println("ITEM_CLASS_COMPATIBILITY_CHECKS_PASS (game classes only)");
    }
}
