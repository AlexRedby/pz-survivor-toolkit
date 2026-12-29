package org.pzsurvivortoolkit.worlddevicefixture;

import java.util.ArrayList;
import java.util.List;
import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.vm.KahluaTable;
import zombie.characters.IsoPlayer;
import zombie.core.network.ByteBufferReader;
import zombie.core.raknet.UdpConnection;
import zombie.iso.IsoGridSquare;
import zombie.iso.IsoObject;
import zombie.iso.objects.IsoTelevision;
import zombie.network.GameServer;
import zombie.radio.devices.DeviceData;

/** Replaces one owned test object immediately before stock authority resolution. */
public final class WorldDeviceSlot {
    private static Trial trial;

    private static final class Trial {
        final IsoPlayer actor;
        final IsoTelevision old, replacement, control;
        final DeviceData oldData, replacementData, controlData;
        final IsoGridSquare square, controlSquare;
        final List<IsoObject> expectedObjects, controlObjects;
        final int index;
        final boolean swap;
        Thread receiver;
        KahluaTable receipt;
        boolean failed;

        Trial(IsoPlayer actor, IsoTelevision old, IsoTelevision replacement, IsoTelevision control, boolean swap) {
            this.actor = actor;
            this.old = old;
            this.replacement = replacement;
            this.control = control;
            oldData = old.getDeviceData();
            replacementData = replacement.getDeviceData();
            controlData = control.getDeviceData();
            square = old.getSquare();
            controlSquare = control.getSquare();
            index = old.getObjectIndex();
            this.swap = swap;
            expectedObjects = new ArrayList<>(square.getObjects());
            controlObjects = new ArrayList<>(controlSquare.getObjects());
        }

        boolean intact() {
            return old.getDeviceData() == oldData && oldData.getParent() == old
                && replacement.getDeviceData() == replacementData && replacementData.getParent() == replacement
                && control.getDeviceData() == controlData && controlData.getParent() == control
                && control.getSquare() == controlSquare && controlSquare.getObjects().contains(control)
                && controlSquare.getObjects().equals(controlObjects)
                && controlData.getDeviceVolume() == .5f
                && oldData.getIsTurnedOn() && !replacementData.getIsTurnedOn() && !controlData.getIsTurnedOn();
        }
    }

    private WorldDeviceSlot() {}

    @LuaMethod(name = "worldDeviceSlotArm", global = true)
    public static synchronized boolean arm(IsoPlayer actor, IsoTelevision old, IsoTelevision replacement,
            IsoTelevision control, String key, boolean swap) {
        if (!GameServer.server || trial != null || actor == null || !"client1".equals(actor.getUsername())
                || key == null || !key.startsWith("encoded-world-device:")
                || !marked(old, key + ":old") || !marked(replacement, key + ":replacement")
                || !marked(control, key + ":control") || old.getSquare() == null || control.getSquare() == null
                || old.getSquare() != replacement.getSquare() || old.getSquare() == control.getSquare()
                || old.getObjectIndex() < 0 || control.getObjectIndex() < 0 || replacement.getObjectIndex() >= 0
                || actor.getSquare() == null || actor.getSquare().getZ() != old.getSquare().getZ()
                || Math.abs(actor.getSquare().getX() - old.getSquare().getX())
                 + Math.abs(actor.getSquare().getY() - old.getSquare().getY()) != 1) return false;
        Trial armed = new Trial(actor, old, replacement, control, swap);
        if (!armed.intact() || armed.oldData.getDeviceVolume() != (swap ? .25f : .5f)
                || armed.replacementData.getDeviceVolume() != .125f) return false;
        trial = armed;
        return true;
    }

    private static boolean marked(IsoTelevision object, String key) {
        return object != null && key.equals(object.getModData().rawget("encodedWorldDevice"));
    }

    @LuaMethod(name = "worldDeviceSlotReceipt", global = true)
    public static synchronized KahluaTable receipt() {
        if (trial == null || trial.receipt == null) return null;
        KahluaTable result = trial.receipt;
        trial = null;
        return result;
    }

    public static synchronized Object enter(UdpConnection connection) {
        Trial current = trial;
        if (current == null || current.receiver != null || current.receipt != null || connection == null
                || GameServer.getConnectionFromPlayer(current.actor) != connection) return null;
        current.receiver = Thread.currentThread();
        try {
            if (!current.intact() || !current.square.getObjects().equals(current.expectedObjects)
                    || current.old.getObjectIndex() != current.index || current.replacement.getObjectIndex() >= 0)
                throw new IllegalStateException("before-resolution object topology drifted");
            if (current.swap) {
                if (current.square.transmitRemoveItemFromSquare(current.old) != current.index
                        || current.square.getObjects().contains(current.old))
                    throw new IllegalStateException("stock removal retained original TV");
                current.square.AddSpecialObject(current.replacement, current.index);
                current.expectedObjects.set(current.index, current.replacement);
                if (current.replacement.getObjectIndex() != current.index
                        || !current.square.getObjects().equals(current.expectedObjects)
                        || current.replacementData.getDeviceVolume() != .125f)
                    throw new IllegalStateException("stock placement did not reuse the selected object slot");
                current.replacement.transmitCompleteItemToClients();
            }
        } catch (RuntimeException error) {
            current.failed = true;
            System.err.println("[QUEUE_TEST] FAIL device-target-loss observer: " + error.getMessage());
        }
        return current;
    }

    public static synchronized void exit(Object invocation) {
        Trial current = trial;
        if (current == null || current != invocation || current.receiver != Thread.currentThread()
                || current.receipt != null) return;
        var result = new J2SEPlatform().newTable();
        result.rawset("sameReceiver", true);
        result.rawset("swapped", current.swap);
        result.rawset("index", (double) current.index);
        result.rawset("originalIndex", (double) current.old.getObjectIndex());
        result.rawset("replacementIndex", (double) current.replacement.getObjectIndex());
        result.rawset("originalVolume", (double) current.oldData.getDeviceVolume());
        result.rawset("replacementVolume", (double) current.replacementData.getDeviceVolume());
        result.rawset("controlVolume", (double) current.controlData.getDeviceVolume());
        result.rawset("intact", !current.failed && current.intact()
            && current.square.getObjects().equals(current.expectedObjects));
        current.receipt = result;
    }

    // Strict matching needs an argument signature. Bind without reading the payload.
    // A nested receiver on the same thread cannot finish the outer observation.
    @Patch(className = "zombie.network.GameServer", methodName = "receiveRadioDeviceDataState", strictMatch = true, warmUp = true)
    public static class Receiver {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) ByteBufferReader reader,
                @Patch.Argument(1) UdpConnection connection, @Patch.Argument(2) short type,
                @Patch.Local("slotInvocation") Object invocation) {
            invocation = WorldDeviceSlot.enter(connection);
        }
        @Patch.OnExit public static void exit(@Patch.Argument(0) ByteBufferReader reader,
                @Patch.Argument(1) UdpConnection connection, @Patch.Argument(2) short type,
                @Patch.Local("slotInvocation") Object invocation) {
            WorldDeviceSlot.exit(invocation);
        }
    }
}
