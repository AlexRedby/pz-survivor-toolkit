package net.alexredby.pztoolkitjavapatches;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.characters.IsoGameCharacter;
import zombie.characters.animals.IsoAnimal;
import zombie.core.NetTimedAction;
import zombie.inventory.InventoryItem;

/** Read-only observers. Native action, output, durability and random choices execute unchanged. */
public final class ShearActionOutcomeHooks {
    @Patch(className="zombie.core.NetTimedAction", methodName="forceComplete", warmUp=true, strictMatch=true)
    public static class Forced {
        @Patch.OnEnter
        public static void enter(@Patch.This NetTimedAction action) {
            try { ShearActionOutcomes.forced(action); } catch (Throwable ignored) { }
        }
    }
    @Patch(className="zombie.core.NetTimedAction", methodName="animEvent", warmUp=true, strictMatch=true)
    public static class Event {
        @Patch.OnEnter
        public static void enter(@Patch.This NetTimedAction action, @Patch.Argument(0) String event,
                @Patch.Local("toolkitShearEvent") ShearActionOutcomes.Scope scope) {
            try { scope = ShearActionOutcomes.enter(action, event); } catch (Throwable ignored) { ShearActionOutcomes.abort(); scope = null; }
        }
        @Patch.OnExit(onThrowable=Throwable.class, suppress=Throwable.class)
        public static void exit(@Patch.Local("toolkitShearEvent") ShearActionOutcomes.Scope scope) {
            ShearActionOutcomes.leave(scope);
        }
    }
    @Patch(className="zombie.characters.animals.IsoAnimal", methodName="shearAnimal", warmUp=true, strictMatch=true)
    public static class Payment {
        @Patch.OnEnter
        public static void enter(@Patch.This IsoAnimal animal, @Patch.Argument(0) IsoGameCharacter actor,
                @Patch.Argument(1) InventoryItem tool,
                @Patch.Local("toolkitShearPayment") ShearActionOutcomes.Payment payment) {
            try { payment = ShearActionOutcomes.paying(animal, actor, tool); } catch (Throwable ignored) { payment = null; }
        }
        @Patch.OnExit(onThrowable=Throwable.class, suppress=Throwable.class)
        public static void exit(@Patch.Local("toolkitShearPayment") ShearActionOutcomes.Payment payment,
                @Patch.Return boolean result, @Patch.Thrown Throwable failure) {
            ShearActionOutcomes.paid(payment, result, failure);
        }
    }
}
