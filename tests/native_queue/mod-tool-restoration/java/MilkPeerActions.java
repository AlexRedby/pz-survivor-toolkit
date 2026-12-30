package org.pzsurvivortoolkit.milkfixture;

import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.vm.KahluaTable;
import zombie.characters.IsoPlayer;
import zombie.characters.animals.IsoAnimal;
import zombie.characters.animals.behavior.BaseAnimalBehavior;
import zombie.core.NetTimedAction;
import zombie.inventory.InventoryItem;
import zombie.network.GameServer;

/** One server, one cow and one native action per participant in the disposable peer test. */
public final class MilkPeerActions {
    // ZombieBuddy constructs the Lua export class even for static methods.
    private MilkPeerActions() {}
    private static Trial trial;

    private static final class Trial {
        private final IsoAnimal cow;
        private final BaseAnimalBehavior behavior;
        private final J2SEPlatform platform = new J2SEPlatform();
        private final KahluaTable evidence = platform.newTable();
        private Participant host, guest, ending;
        private Thread terminalThread;
        private int sequence, guestDoses, laterDoses, outsideReleases;
        private float guestAmount;
        private boolean failed;

        Trial(IsoAnimal cow) {
            this.cow = cow;
            behavior = cow.getBehavior();
            evidence.rawset("targetId", (double)cow.getAnimalID());
        }

        private final class Participant {
            final NetTimedAction action;
            final KahluaTable body, row;
            final IsoPlayer actor;
            final InventoryItem item;
            final String input;
            boolean ended;
            int releases;

            Participant(NetTimedAction action, IsoPlayer actor, InventoryItem item, String input) {
                this.action = action;
                this.actor = actor;
                this.item = item;
                this.input = input;
                body = action.action;
                row = platform.newTable();
                row.rawset("actor", (double)actor.getOnlineID());
                row.rawset("item", (double)item.getID());
                row.rawset("body", action.type);
                row.rawset("start", (double)++sequence);
                row.rawset("startedBlocked", behavior.blockMovement);
                evidence.rawset(actor.getUsername(), row);
            }

            boolean matches(NetTimedAction current) {
                return !ended && action == current && body == current.action && body.rawget("netAction") == action
                    && body.rawget("character") == actor && body.rawget(input) == item
                    && body.rawget("animal") == cow && cow.getBehavior() == behavior;
            }
        }

        private void reject(String reason) {
            if (!failed) System.out.println("[QUEUE_TEST] FAIL mod-tool-restoration milk server " + reason);
            failed = true;
        }
    }

    @LuaMethod(name = "queueWatchMilkPeers", global = true)
    public static synchronized boolean arm(IsoAnimal cow) {
        if (!GameServer.server || trial != null || cow == null || cow.getBehavior().blockMovement) return false;
        trial = new Trial(cow);
        return true;
    }

    private static boolean care(NetTimedAction action) {
        return "ISMilkAnimal".equals(action.type) || "ISFeedAnimalFromHand".equals(action.type);
    }

    public static synchronized void started(NetTimedAction action) {
        Trial t = trial;
        if (t == null || !care(action)) return;
        String input = "ISMilkAnimal".equals(action.type) ? "bucket" : "food";
        if (!(action.action.rawget("character") instanceof IsoPlayer actor)
                || !(action.action.rawget(input) instanceof InventoryItem item)
                || item.getContainer() != actor.getInventory()) {
            t.reject("unexpected actor or input");
            return;
        }
        Trial.Participant p = t.new Participant(action, actor, item, input);
        if (!p.matches(action) || t.ending != null) t.reject("unbound start");
        else if ("client1".equals(actor.getUsername()) && t.host == null) t.host = p;
        else if ("client2".equals(actor.getUsername()) && t.guest == null && "bucket".equals(input)) t.guest = p;
        else t.reject("duplicate or foreign start");
    }

    public static synchronized void updated(NetTimedAction action, String name) {
        Trial t = trial;
        if (t == null || !"ISMilkAnimal".equals(action.type) || !"update".equals(name)) return;
        if (t.host != null && t.host.matches(action)) return;
        if (t.guest == null || !t.guest.matches(action) || t.ending != null) {
            t.reject("update outside native milking action");
            return;
        }
        float amount = t.guest.item.getFluidContainer().getAmount();
        if (amount > t.guestAmount) {
            t.guestDoses++;
            if (t.host != null && t.host.ended) t.laterDoses++;
        }
        t.guestAmount = amount;
    }

    public static synchronized void begin(NetTimedAction action) {
        Trial t = trial;
        if (t == null || !care(action)) return;
        if (t.host == null || t.guest == null || t.ending != null || !t.guest.matches(t.guest.action)
                || !(t.host.ended ? t.guest : t.host).matches(action)
                || t.guest.item.getFluidContainer().getAmount() != t.guestAmount) {
            t.reject("terminal without matching live peer or observed dose");
            return;
        }
        t.ending = t.host.ended ? t.guest : t.host;
        t.terminalThread = Thread.currentThread();
        t.ending.row.rawset("before", t.behavior.blockMovement);
        t.ending.row.rawset("guestAmount", (double)t.guestAmount);
    }

    public static synchronized void movement(BaseAnimalBehavior behavior, boolean blocked) {
        Trial t = trial;
        if (t == null || behavior != t.behavior || blocked || t.guest == null || t.guest.ended) return;
        if (t.ending != null && Thread.currentThread() == t.terminalThread) t.ending.releases++;
        else t.outsideReleases++;
    }

    public static synchronized void finish(NetTimedAction action, String terminal, boolean ok) {
        Trial t = trial;
        if (t == null || !care(action)) return;
        Trial.Participant p = t.ending;
        if (!ok || p == null || t.terminalThread != Thread.currentThread() || p.action != action || p.body != action.action) {
            t.reject("failed or unmatched terminal");
            return;
        }
        p.ended = true;
        p.row.rawset("terminal", terminal);
        p.row.rawset("finish", (double)++t.sequence);
        p.row.rawset("after", t.behavior.blockMovement);
        p.row.rawset("releases", (double)p.releases);
        t.ending = null;
        t.terminalThread = null;
    }

    @LuaMethod(name = "queueMilkPeerReceipt", global = true)
    public static synchronized KahluaTable receipt() {
        Trial t = trial;
        if (t == null || t.failed || t.ending != null || t.guest == null || !t.guest.ended) return null;
        t.evidence.rawset("guestDoses", (double)t.guestDoses);
        t.evidence.rawset("laterDoses", (double)t.laterDoses);
        t.evidence.rawset("outsideReleases", (double)t.outsideReleases);
        return t.evidence;
    }

    @Patch(className="zombie.core.NetTimedAction", methodName="start", strictMatch=true, warmUp=true)
    public static class Start {
        @Patch.OnExit public static void exit(@Patch.This NetTimedAction action) { MilkPeerActions.started(action); }
    }
    @Patch(className="zombie.core.NetTimedAction", methodName="animEvent", strictMatch=true, warmUp=true)
    public static class Update {
        @Patch.OnExit public static void exit(@Patch.This NetTimedAction action, @Patch.Argument(0) String name,
                @Patch.Argument(1) String parameter) { MilkPeerActions.updated(action, name); }
    }
    @Patch(className="zombie.core.NetTimedAction", methodName="stop", strictMatch=true, warmUp=true)
    public static class Stop {
        @Patch.OnEnter public static void enter(@Patch.This NetTimedAction action) { MilkPeerActions.begin(action); }
        @Patch.OnExit public static void exit(@Patch.This NetTimedAction action) { MilkPeerActions.finish(action, "stop", true); }
    }
    @Patch(className="zombie.core.NetTimedAction", methodName="perform", strictMatch=true, warmUp=true)
    public static class Perform {
        @Patch.OnEnter public static void enter(@Patch.This NetTimedAction action) { MilkPeerActions.begin(action); }
        @Patch.OnExit public static void exit(@Patch.This NetTimedAction action, @Patch.Return boolean ok) {
            MilkPeerActions.finish(action, "perform", ok);
        }
    }
    @Patch(className="zombie.characters.animals.behavior.BaseAnimalBehavior", methodName="setBlockMovement",
           strictMatch=true, warmUp=true)
    public static class Movement {
        @Patch.OnExit public static void exit(@Patch.This BaseAnimalBehavior behavior, @Patch.Argument(0) boolean blocked) {
            MilkPeerActions.movement(behavior, blocked);
        }
    }
}
