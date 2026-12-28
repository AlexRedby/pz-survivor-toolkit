package org.pzsurvivortoolkit.washingfixture;

import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.characters.IsoPlayer;
import zombie.inventory.InventoryItem;
import zombie.inventory.ItemContainer;
import zombie.network.GameServer;

/** Delays just the destination replication of one real, fixture-owned pickup. */
public final class ReplicaGate {
    private record Selection(IsoPlayer actor, InventoryItem item, ItemContainer root) {}
    private static Selection selected;
    private static boolean held;

    private ReplicaGate() {}

    @LuaMethod(name = "washingReplicaArm", global = true)
    public static synchronized boolean arm(IsoPlayer actor, ItemContainer source, InventoryItem item) {
        if (!GameServer.server || selected != null || actor == null || !"client1".equals(actor.getUsername())
                || source == null || source == actor.getInventory() || item == null
                || !"Base.Shirt_FormalWhite".equals(item.getFullType()) || item.getContainer() != source
                || source.getItemWithID(item.getID()) != item || source.getOutermostContainer() != actor.getInventory()) {
            return false;
        }
        selected = new Selection(actor, item, actor.getInventory());
        held = false;
        return true;
    }

    @LuaMethod(name = "washingReplicaHeld", global = true)
    public static synchronized boolean isHeld(IsoPlayer actor, InventoryItem item) {
        return held && selected != null && selected.actor() == actor && selected.item() == item;
    }

    @LuaMethod(name = "washingReplicaRelease", global = true)
    public static synchronized boolean release(IsoPlayer actor, InventoryItem item) {
        if (!isHeld(actor, item) || item.getContainer() != selected.root()
                || selected.root().getItemWithID(item.getID()) != item) return false;
        ItemContainer destination = selected.root();
        selected = null;
        held = false;
        GameServer.sendAddItemToContainer(destination, item);
        return true;
    }

    // Called from the woven GameServer method.
    public static synchronized boolean delay(ItemContainer destination, InventoryItem item) {
        if (!GameServer.server || selected == null || selected.root() != destination || selected.item() != item
                || item.getContainer() != destination || destination.getItemWithID(item.getID()) != item) return false;
        if (held) System.err.println("[QUEUE_TEST] FAIL washing duplicate selected replication while held");
        held = true;
        return true;
    }

    @Patch(className = "zombie.network.GameServer", methodName = "sendAddItemToContainer", strictMatch = true, warmUp = true)
    public static class NativeSend {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.Argument(0) ItemContainer destination, @Patch.Argument(1) InventoryItem item) {
            return ReplicaGate.delay(destination, item);
        }
    }
}
