package net.alexredby.pztoolkitjavapatches;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.core.NetTimedAction;

/** Surround the stock Lua complete call without changing its writes or result. */
public final class ExtinguishFireHooks {
    @Patch(className="zombie.core.NetTimedAction", methodName="perform", warmUp=true, strictMatch=true)
    public static class Completed {
        @Patch.OnEnter
        public static void enter(@Patch.This NetTimedAction action,
                @Patch.Local("toolkitExtinguishCompletion") ExtinguishFireOutcomes.Completion completion) {
            try { completion = ExtinguishFireOutcomes.enter(action); } catch (Throwable ignored) { completion = null; }
        }
        @Patch.OnExit(onThrowable=Throwable.class, suppress=Throwable.class)
        public static void exit(@Patch.Local("toolkitExtinguishCompletion") ExtinguishFireOutcomes.Completion completion,
                @Patch.Return boolean result, @Patch.Thrown Throwable failure) {
            ExtinguishFireOutcomes.leave(completion, result, failure);
        }
    }
}
