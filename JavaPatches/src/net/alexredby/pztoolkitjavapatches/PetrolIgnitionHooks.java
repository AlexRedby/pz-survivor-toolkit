package net.alexredby.pztoolkitjavapatches;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.core.NetTimedAction;

/** Observe the stock authority callback; native completion executes unchanged. */
public final class PetrolIgnitionHooks {
    @Patch(className="zombie.core.NetTimedAction", methodName="perform", warmUp=true, strictMatch=true)
    public static class Completed {
        @Patch.OnEnter
        public static void enter(@Patch.This NetTimedAction action,
                @Patch.Local("toolkitPetrolCompletion") PetrolIgnitionOutcomes.Completion completion) {
            try { completion = PetrolIgnitionOutcomes.enter(action); } catch (Throwable ignored) { completion = null; }
        }
        @Patch.OnExit(onThrowable=Throwable.class, suppress=Throwable.class)
        public static void exit(@Patch.Local("toolkitPetrolCompletion") PetrolIgnitionOutcomes.Completion completion,
                @Patch.Return boolean result, @Patch.Thrown Throwable failure) {
            PetrolIgnitionOutcomes.leave(completion, result, failure);
        }
    }
}
