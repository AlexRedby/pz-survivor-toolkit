package org.pzsurvivortoolkit.milkfixture;

import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.vm.KahluaTable;
import zombie.characters.IsoPlayer;
import zombie.characters.animals.IsoAnimal;
import zombie.characters.animals.behavior.BaseAnimalBehavior;
import zombie.core.NetTimedAction;
import zombie.entity.components.fluids.FluidContainer;
import zombie.inventory.InventoryItem;
import zombie.network.GameServer;

/** One server, one cow and one native action per participant in the disposable peer test. */
public final class MilkPeerActions {
    // ZombieBuddy constructs the Lua export class even for static methods.
    private MilkPeerActions() {}
    private static Trial trial;

    private record MilkUpdate(NetTimedAction action, Thread thread, float amount, float milk, boolean afterHost) {}

    private static final class Trial {
        private final IsoAnimal cow;
        private final BaseAnimalBehavior behavior;
        private final J2SEPlatform platform = new J2SEPlatform();
        private final KahluaTable evidence = platform.newTable();
        private final KahluaTable doses = platform.newTable();
        private Participant host, guest, ending;
        private Thread terminalThread;
        private FluidContainer guestFluid;
        private MilkUpdate guestUpdate;
        private int sequence, guestDoses, beforePeerReleases, bothActionsReleases, outsideReleases;
        private float guestAmount;
        private boolean beforePeerUnblocked, bothActionsUnblocked, afterHostUnblocked;
        private boolean failed;

        Trial(IsoAnimal cow) {
            this.cow = cow;
            behavior = cow.getBehavior();
            evidence.rawset("targetId", (double)cow.getAnimalID());
            evidence.rawset("doses", doses);
        }

        private final class Participant {
            final NetTimedAction action;
            final KahluaTable body, row;
            final IsoPlayer actor;
            final InventoryItem item;
            final String input;
            boolean ended, releaseWrite, cleared;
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

    @LuaMethod(name = "queueSampleMilkPeerHold", global = true)
    public static synchronized void sampleHold() {
        Trial t = trial;
        if (t == null || t.behavior.blockMovement || (t.host == null && t.guest == null)
                || (t.guest != null && t.guest.ended)) return;
        if (t.host == null || t.guest == null) t.beforePeerUnblocked = true;
        else if (!t.host.ended) t.bothActionsUnblocked = true;
        else t.afterHostUnblocked = true;
    }

    @LuaMethod(name = "queueMilkPeerEnded", global = true)
    public static synchronized boolean ended(String role) {
        Trial t = trial;
        if (t == null || t.failed) return false;
        Trial.Participant participant = "client1".equals(role) ? t.host : t.guest;
        return participant != null && participant.ended;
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
        else if ("client2".equals(actor.getUsername()) && t.guest == null && "bucket".equals(input)) {
            t.guestFluid = item.getFluidContainer();
            if (t.guestFluid == null || t.guestFluid.getAmount() != 0) t.reject("guest did not start with the empty vessel");
            else t.guest = p;
        } else t.reject("duplicate or foreign start");
    }

    private static boolean guestUpdate(Trial t, NetTimedAction action, String name) {
        return t != null && !t.failed && "ISMilkAnimal".equals(action.type) && "update".equals(name)
            && (t.host == null || !t.host.matches(action));
    }

    private static boolean matchesGuest(Trial t, NetTimedAction action) {
        return t.guest != null && t.guest.matches(action) && t.guest.item.getContainer() == t.guest.actor.getInventory()
            && t.guest.item.getFluidContainer() == t.guestFluid;
    }

    public static synchronized void beginUpdate(NetTimedAction action, String name) {
        Trial t = trial;
        if (!guestUpdate(t, action, name)) return;
        if (!matchesGuest(t, action) || t.ending != null || t.guestUpdate != null
                || t.guestFluid.getAmount() != t.guestAmount) {
            t.reject("update outside the original guest action or vessel changed between updates");
            return;
        }
        t.guestUpdate = new MilkUpdate(action, Thread.currentThread(), t.guestAmount,
            t.cow.getData().getMilkQuantity(), t.host != null && t.host.ended);
    }

    public static synchronized void finishUpdate(NetTimedAction action, String name) {
        Trial t = trial;
        if (!guestUpdate(t, action, name)) return;
        MilkUpdate update = t.guestUpdate;
        t.guestUpdate = null;
        if (update == null || update.action() != action || update.thread() != Thread.currentThread()
                || !matchesGuest(t, action) || t.ending != null
                || update.afterHost() != (t.host != null && t.host.ended)) {
            t.reject("unmatched guest update");
            return;
        }
        float amount = t.guestFluid.getAmount();
        float milk = t.cow.getData().getMilkQuantity();
        float gain = amount - update.amount();
        float debit = update.milk() - milk;
        if (gain == 0 && debit == 0) return;
        if (!(gain > 0 && debit > 0 && Math.abs(gain - debit) < .00003f)) {
            t.reject("guest update did not pay for its vessel gain from the original cow");
            return;
        }
        KahluaTable dose = t.platform.newTable();
        dose.rawset("amountBefore", (double)update.amount());
        dose.rawset("amountAfter", (double)amount);
        dose.rawset("milkBefore", (double)update.milk());
        dose.rawset("milkAfter", (double)milk);
        dose.rawset("afterHost", update.afterHost());
        t.doses.rawset((double)++t.guestDoses, dose);
        t.guestAmount = amount;
    }

    public static synchronized void begin(NetTimedAction action) {
        Trial t = trial;
        if (t == null || !care(action)) return;
        if (t.host == null || t.guest == null || t.ending != null || t.guestUpdate != null
                || !matchesGuest(t, t.guest.action)
                || !(t.host.ended ? t.guest : t.host).matches(action)
                || t.guestFluid.getAmount() != t.guestAmount) {
            t.reject("terminal without matching live peer or observed dose");
            return;
        }
        t.ending = t.host.ended ? t.guest : t.host;
        t.terminalThread = Thread.currentThread();
        t.ending.row.rawset("before", t.behavior.blockMovement);
        t.ending.row.rawset("guestAmount", (double)t.guestAmount);
    }

    public static synchronized void unblocked(BaseAnimalBehavior behavior, boolean wasBlocked, boolean setter) {
        Trial t = trial;
        if (t == null || behavior != t.behavior || (t.host == null && t.guest == null)
                || (t.guest != null && t.guest.ended)) return;
        if (t.ending != null && Thread.currentThread() == t.terminalThread) {
            t.ending.releases++;
            t.ending.releaseWrite |= setter;
            t.ending.cleared |= wasBlocked;
        } else if (t.host == null || t.guest == null) t.beforePeerReleases++;
        else if (!t.host.ended) t.bothActionsReleases++;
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
        p.row.rawset("releaseWrite", p.releaseWrite);
        p.row.rawset("cleared", p.cleared);
        t.ending = null;
        t.terminalThread = null;
    }

    @LuaMethod(name = "queueMilkPeerReceipt", global = true)
    public static synchronized KahluaTable receipt() {
        Trial t = trial;
        if (t == null || t.failed || t.ending != null || t.guest == null || !t.guest.ended) return null;
        t.evidence.rawset("beforePeerReleases", (double)t.beforePeerReleases);
        t.evidence.rawset("bothActionsReleases", (double)t.bothActionsReleases);
        t.evidence.rawset("outsideReleases", (double)t.outsideReleases);
        t.evidence.rawset("beforePeerUnblocked", t.beforePeerUnblocked);
        t.evidence.rawset("bothActionsUnblocked", t.bothActionsUnblocked);
        t.evidence.rawset("afterHostUnblocked", t.afterHostUnblocked);
        return t.evidence;
    }

    @Patch(className="zombie.core.NetTimedAction", methodName="start", strictMatch=true, warmUp=true)
    public static class Start {
        @Patch.OnExit public static void exit(@Patch.This NetTimedAction action) { MilkPeerActions.started(action); }
    }
    @Patch(className="zombie.core.NetTimedAction", methodName="animEvent", strictMatch=true, warmUp=true)
    public static class Update {
        @Patch.OnEnter public static void enter(@Patch.This NetTimedAction action, @Patch.Argument(0) String name,
                @Patch.Argument(1) String parameter) { MilkPeerActions.beginUpdate(action, name); }
        @Patch.OnExit public static void exit(@Patch.This NetTimedAction action, @Patch.Argument(0) String name,
                @Patch.Argument(1) String parameter) { MilkPeerActions.finishUpdate(action, name); }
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
        @Patch.OnEnter public static void enter(@Patch.This BaseAnimalBehavior behavior, @Patch.Argument(0) boolean blocked,
                @Patch.Local("milkPeerMovementBlocked") boolean before) { before = behavior.blockMovement; }
        @Patch.OnExit public static void exit(@Patch.This BaseAnimalBehavior behavior, @Patch.Argument(0) boolean blocked,
                @Patch.Local("milkPeerMovementBlocked") boolean before) {
            if (!blocked && !behavior.blockMovement) MilkPeerActions.unblocked(behavior, before, true);
        }
    }

    // The native idle timeout writes blockMovement directly.
    @Patch(className="zombie.characters.animals.behavior.BaseAnimalBehavior", methodName="wanderIdle",
           strictMatch=true, warmUp=true)
    public static class IdleTimeout {
        @Patch.OnEnter public static void enter(@Patch.This BaseAnimalBehavior behavior,
                @Patch.Local("milkPeerIdleBlocked") boolean before) { before = behavior.blockMovement; }
        @Patch.OnExit public static void exit(@Patch.This BaseAnimalBehavior behavior,
                @Patch.Local("milkPeerIdleBlocked") boolean before) {
            if (before && !behavior.blockMovement) MilkPeerActions.unblocked(behavior, true, false);
        }
    }
}
