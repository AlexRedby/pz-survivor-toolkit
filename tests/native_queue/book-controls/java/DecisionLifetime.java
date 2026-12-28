package net.alexredby.bookcontrolsprobe;

import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.List;
import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.LuaCallFrame;
import zombie.Lua.LuaManager;

/** No GC requests, strong references, timers or additional event listeners. */
public final class DecisionLifetime implements JavaFunction {
    private final List<WeakReference<KahluaTable>> actions = new ArrayList<>();
    private final List<WeakReference<KahluaTable>> groups = new ArrayList<>();
    private final List<WeakReference<KahluaTable>> panels = new ArrayList<>();

    private static double live(List<WeakReference<KahluaTable>> watches) {
        return watches.stream().filter(watch -> !watch.refersTo(null)).count();
    }

    private static void watch(List<WeakReference<KahluaTable>> watches, Object value) {
        if (!(value instanceof KahluaTable table) || watches.size() >= 32
                || watches.stream().anyMatch(watch -> watch.refersTo(table))) {
            throw new IllegalStateException("Expected a distinct temporary book fixture table");
        }
        watches.add(new WeakReference<>(table));
    }

    @Override public int call(LuaCallFrame frame, int arguments) {
        if (arguments == 2) {
            watch(actions, frame.get(0));
            watch(groups, frame.get(1));
        } else if (arguments == 1) {
            watch(panels, frame.get(0));
        } else if (arguments == 0) {
            frame.push(live(actions), live(groups));
            frame.push(live(panels));
            return 3;
        } else throw new IllegalArgumentException("Unexpected lifetime probe arguments");
        return 0;
    }

    @Patch(className="zombie.gameStates.GameLoadingState", methodName="exit", warmUp=true, strictMatch=true)
    public static final class Bind {
        @Patch.OnExit public static void exit() {
            if (LuaManager.env != null) {
                LuaManager.env.rawset("bookControlsWatch", new DecisionLifetime());
                LuaManager.env.rawset("bookControlsDecisionCosts", new ThreadCosts());
            }
        }
    }
}
