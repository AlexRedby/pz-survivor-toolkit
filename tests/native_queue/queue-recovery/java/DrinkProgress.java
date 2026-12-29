package org.pzsurvivortoolkit.recoveryfixture;

import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.vm.KahluaTable;
import zombie.characters.IsoPlayer;
import zombie.core.NetTimedAction;
import zombie.inventory.InventoryItem;
import zombie.network.GameServer;

/** Observe the actual progress read inside each server drink event without sampling the clock again. */
public final class DrinkProgress {
    // ZombieBuddy constructs the Lua export class even for static methods.
    private DrinkProgress() {}
    private static Trial trial;

    private static final class Trial {
        private final IsoPlayer actor;
        private final InventoryItem bottle;
        private final int id;
        private final float initial;
        private NetTimedAction target;
        private KahluaTable body;
        private Thread event;
        private boolean read, failed;
        private int events;
        private float peak, after;

        Trial(IsoPlayer actor, InventoryItem bottle) {
            this.actor = actor;
            this.bottle = bottle;
            id = bottle.getID();
            initial = after = bottle.getFluidContainer().getAmount();
        }

        private boolean intact() {
            return actor.getInventory().getItemWithID(id) == bottle && bottle.getContainer() == actor.getInventory()
                && bottle.getID() == id && bottle.getFluidContainer() != null
                && bottle.getFluidContainer().getCapacity() == 1f && initial == .5f;
        }

        private boolean matches(NetTimedAction action) {
            return intact() && target == action && body != null && body == action.action
                && "ISDrinkFluidAction".equals(action.type) && body.rawget("netAction") == action
                && body.rawget("character") == actor && body.rawget("item") == bottle
                && body.rawget("fluidContainer") == bottle.getFluidContainer()
                && Double.valueOf(.25).equals(body.rawget("percentage"));
        }

        private void reject(String reason) {
            if (!failed) System.out.println("[QUEUE_TEST] FAIL queue-recovery drink " + reason
                + " at event " + (events + 1) + ", progress " + peak + ", volume " + after);
            failed = true;
        }
    }

    @LuaMethod(name = "queueRecoveryWatchDrink", global = true)
    public static synchronized boolean arm(IsoPlayer actor, InventoryItem bottle) {
        if (!GameServer.server || trial != null || actor == null || !"client1".equals(actor.getUsername())
                || bottle == null || !"Base.WaterBottle".equals(bottle.getFullType())
                || bottle.getFluidContainer() == null) return false;
        trial = new Trial(actor, bottle);
        return trial.intact();
    }

    public static synchronized boolean begin(NetTimedAction action, String name) {
        Trial t = trial;
        if (t == null || !"drinkFluid".equals(name)) return false;
        if (t.target == null) {
            t.target = action;
            t.body = action.action;
        }
        if (t.event != null || !t.matches(action) || t.bottle.getFluidContainer().getAmount() != t.after) {
            t.reject("unexpected action, bottle or prior debit");
            return false;
        }
        t.event = Thread.currentThread();
        t.read = false;
        return true;
    }

    public static synchronized void observe(NetTimedAction action, float value) {
        Trial t = trial;
        if (t == null || t.event == null) return;
        if (t.event != Thread.currentThread() || t.read || action != t.target || !Float.isFinite(value)
                || value < t.peak) t.reject("unexpected progress read");
        t.read = true;
        t.peak = value;
    }

    public static synchronized void finish(NetTimedAction action) {
        Trial t = trial;
        if (t.event != Thread.currentThread() || !t.read || !t.matches(action)) {
            t.reject("unmatched event exit");
            return;
        }
        t.event = null;
        t.after = t.bottle.getFluidContainer().getAmount();
        if (!(Math.abs(t.after - t.initial * (1 - .25 * t.peak)) < .00001)) t.reject("unexpected debit");
        t.events++;
    }

    @LuaMethod(name = "queueRecoveryDrinkReceipt", global = true)
    public static synchronized KahluaTable receipt(IsoPlayer actor, InventoryItem bottle) {
        Trial t = trial;
        if (t == null || t.failed || t.event != null || t.actor != actor || t.bottle != bottle || !t.intact()) return null;
        KahluaTable result = new J2SEPlatform().newTable();
        result.rawset("actor", actor.getUsername());
        result.rawset("id", (double)t.id);
        result.rawset("initial", (double)t.initial);
        result.rawset("actions", t.target == null ? 0d : 1d);
        result.rawset("portion", t.target == null ? 0d : .25d);
        result.rawset("events", (double)t.events);
        result.rawset("peak", (double)t.peak);
        result.rawset("after", (double)t.after);
        return result;
    }

    @Patch(className = "zombie.core.NetTimedAction", methodName = "animEvent", strictMatch = true, warmUp = true)
    public static class Event {
        @Patch.OnEnter public static void enter(@Patch.This NetTimedAction action, @Patch.Argument(0) String name,
                @Patch.Argument(1) String parameter, @Patch.Local("drinkEvent") boolean watching) {
            watching = DrinkProgress.begin(action, name);
        }
        @Patch.OnExit public static void exit(@Patch.This NetTimedAction action, @Patch.Argument(0) String name,
                @Patch.Argument(1) String parameter, @Patch.Local("drinkEvent") boolean watching) {
            if (watching) DrinkProgress.finish(action);
        }
    }

    @Patch(className = "zombie.core.NetTimedAction", methodName = "getProgress", strictMatch = true, warmUp = true)
    public static class Progress {
        @Patch.OnExit public static void exit(@Patch.This NetTimedAction action, @Patch.Return float progress) {
            DrinkProgress.observe(action, progress);
        }
    }
}
