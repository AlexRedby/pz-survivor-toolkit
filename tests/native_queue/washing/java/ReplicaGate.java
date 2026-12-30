package org.pzsurvivortoolkit.washingfixture;

import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.characters.IsoPlayer;
import zombie.inventory.InventoryItem;
import zombie.inventory.ItemContainer;
import zombie.network.GameServer;
import zombie.network.IConnection;
import zombie.network.PacketTypes.PacketType;
import zombie.network.packets.INetworkPacket;

/** Delays just the destination replication of one real, fixture-owned pickup. */
public final class ReplicaGate {
    private record Selection(IsoPlayer actor, InventoryItem item, long id, ItemContainer source,
                             ItemContainer root, IConnection recipient) {
        boolean atDestination() {
            return actor.getInventory() == root && recipient == GameServer.getConnectionFromPlayer(actor)
                && item.getID() == id && item.getContainer() == root && root.getItemWithID(item.getID()) == item
                && source.getOutermostContainer() == root && source.getItemWithID(item.getID()) == null;
        }
    }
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
        var recipient = GameServer.getConnectionFromPlayer(actor);
        if (recipient == null) return false;
        selected = new Selection(actor, item, item.getID(), source, actor.getInventory(), recipient);
        held = false;
        return true;
    }

    @LuaMethod(name = "washingReplicaHeld", global = true)
    public static synchronized boolean isHeld(IsoPlayer actor, InventoryItem item) {
        return held && selected != null && selected.actor() == actor && selected.item() == item;
    }

    @LuaMethod(name = "washingReplicaRelease", global = true)
    public static synchronized boolean release(IsoPlayer actor, InventoryItem item) {
        if (!isHeld(actor, item) || !selected.atDestination()) return false;
        ItemContainer destination = selected.root();
        selected = null;
        held = false;
        INetworkPacket.send(actor, PacketType.AddInventoryItemToContainer, destination, item);
        return true;
    }

    public static synchronized boolean delay(IConnection recipient, Object[] values) {
        if (!GameServer.server || selected == null || selected.recipient() != recipient
                || values == null || values.length != 2 || values[0] != selected.root()
                || values[1] != selected.item() || !selected.atDestination()) return false;
        if (held) System.err.println("[QUEUE_TEST] FAIL washing duplicate selected replication while held");
        held = true;
        return true;
    }

    // B42.23 Transaction.updateItem sends the root add directly through
    // INetworkPacket. Allow removal, transaction completion and every other item through.
    @Patch(className = "zombie.network.packets.INetworkPacket", methodName = "send", strictMatch = true, warmUp = true)
    public static class NativeSend {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.Argument(0) IConnection recipient, @Patch.Argument(1) PacketType type,
                                    @Patch.Argument(2) Object[] values) {
            return type == PacketType.AddInventoryItemToContainer && ReplicaGate.delay(recipient, values);
        }
    }
}
