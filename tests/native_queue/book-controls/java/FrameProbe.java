package net.alexredby.bookcontrolsprobe;

import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.LuaCallFrame;
import zombie.Lua.LuaManager;

/** Only compiled into the opt-in panel fixture. UI draws may skip game frames. */
public final class FrameProbe implements JavaFunction {
    private static Thread owner;
    private static long id, start, marked, duration, interval;

    public static void begin() {
        long now = System.nanoTime();
        if (marked != 0 && marked == id) interval = now - start;
        owner = Thread.currentThread();
        start = now;
        id++;
    }

    public static void end() {
        if (marked == id) duration = System.nanoTime() - start;
        owner = null;
    }

    /** Return the previous marked frame only after its exit and next entry. */
    @Override public int call(LuaCallFrame frame, int arguments) {
        if (Thread.currentThread() != owner || marked == id) return 0;
        frame.push((double) id, (double) marked);
        frame.push(duration / 1e6, interval / 1e6);
        marked = id;
        duration = interval = 0;
        return 4;
    }

    @Patch(className="zombie.GameWindow", methodName="frameStep", strictMatch=true)
    public static class Frame {
        @Patch.OnEnter public static void enter() { FrameProbe.begin(); }
        @Patch.OnExit public static void exit() { FrameProbe.end(); }
    }

    @Patch(className="zombie.gameStates.GameLoadingState", methodName="exit", warmUp=true, strictMatch=true)
    public static class Bind {
        @Patch.OnExit public static void exit() {
            LuaManager.env.rawset("bookControlsMarkFrame", new FrameProbe());
            LuaManager.env.rawset("bookControlsPanelCost", new ThreadCosts());
        }
    }
}
