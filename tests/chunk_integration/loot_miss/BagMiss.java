package toolkit.lootmiss;

import java.util.HashSet;
import zombie.GameTime;
import zombie.SandboxOptions;
import zombie.inventory.ItemContainer;
import zombie.inventory.ItemPickerJava;
import zombie.inventory.ItemPickerJava.ItemPickerItem;
import zombie.inventory.types.InventoryContainer;
import zombie.scripting.ScriptManager;
import zombie.scripting.objects.Item;

/**
 * Test-only bound for the B42.23 nested bag comparison. Call only at the
 * reviewed roll site, after the native lookup and draw, in a verified bin or
 * dumpster fill. Never substitute this for the public chance function.
 */
final class BagMiss {
    private BagMiss() {}

    static boolean certain(float draw, ItemPickerItem pick, ItemContainer into, float density,
                           boolean junk, String key, Item item, InventoryContainer bag, float ceiling) {
        if (key == null || item == null || item.getClass() != Item.class
                || key != pick.itemName || key.endsWith("Empty")
                || into == null || into.getClass() != ItemContainer.class || into.getSourceGrid() != null
                || density != 0f || bag == null || bag.getClass() != InventoryContainer.class
                || !"Base.Bag_TrashBag".equals(bag.getFullType())
                || ScriptManager.instance.getClass() != ScriptManager.class
                || GameTime.instance == null || GameTime.instance.getClass() != GameTime.class
                || !(pick.chance >= 0f) || !(draw >= 0f && draw < 10000f)
                || !(ceiling >= 0f && ceiling <= 4f)) {
            return false;
        }

        // No zombies can double the base chance. Junk gets another 1.4x,
        // but a positive category multiplier becomes 1 for junk. Keep the
        // float operations separate. 0x3d5b6db7 * 2.8f * 100f rounds ABOVE 15.
        float upper = (pick.chance * (junk ? 2.8f : 2f)) * 100f;
        if (!junk) upper *= 4f;
        if (!Float.isFinite(upper) || !(draw >= upper)) return false;

        SandboxOptions options = SandboxOptions.instance;
        if (options == null || options.getClass() != SandboxOptions.class
                || item.getTags() == null || item.getTags().getClass() != HashSet.class) {
            return false;
        }
        // With no square, diminishing can only reduce the chance. At zero
        // days the game returns this value before clamping it.
        int maximum = options.maximumDiminishedLoot.getValue();
        if (maximum < 0 || maximum > 100) return false;
        if (!junk) {
            // Generator is a live sandbox option, separate from the static fields.
            float generator = ItemPickerJava.getLootModifierFromType("Generator");
            if (!(generator >= 0f && generator <= 4f)) return false;
        }
        return true;
    }

    static void refreshRemovalList(String key) {
        // A losing draw can still rebuild this set. Preserve the short circuit.
        SandboxOptions options = SandboxOptions.instance;
        if (!options.lootItemRemovalListContains(key)) {
            options.lootItemRemovalListContains(ScriptManager.getItemName(key));
        }
    }
}
