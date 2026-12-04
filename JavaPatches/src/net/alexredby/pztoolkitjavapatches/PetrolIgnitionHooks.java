package net.alexredby.pztoolkitjavapatches;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.core.NetTimedAction;

/** Observe the stock authority callback; native completion executes unchanged. */
public final class PetrolIgnitionHooks {
    @Patch(className="zombie.core.NetTimedAction", methodName="perform", warmUp=true, strictMatch=true)
    public static class Completed {
        @Patch.OnEnter
        public static void enter(@Patch.This NetTimedAction action,
                @Patch.Local("toolkitPetrolCompletion") PetrolIgnitionOutcomes.Completion completion,
                @Patch.Local("toolkitCorpseBurnCompletion") CorpseBurnOutcomes.Completion corpse) {
            if (CorpseBurnOutcomes.KIND.equals(action.type)) {
                try { corpse = CorpseBurnOutcomes.enter(action); } catch (Throwable ignored) { corpse = null; }
            } else {
                try { completion = PetrolIgnitionOutcomes.enter(action); } catch (Throwable ignored) { completion = null; }
            }
        }
        @Patch.OnExit(onThrowable=Throwable.class, suppress=Throwable.class)
        public static void exit(@Patch.Local("toolkitPetrolCompletion") PetrolIgnitionOutcomes.Completion completion,
                @Patch.Local("toolkitCorpseBurnCompletion") CorpseBurnOutcomes.Completion corpse,
                @Patch.Return boolean result, @Patch.Thrown Throwable failure) {
            if (corpse != null) CorpseBurnOutcomes.leave(corpse, result, failure);
            else PetrolIgnitionOutcomes.leave(completion, result, failure);
        }
    }
}
