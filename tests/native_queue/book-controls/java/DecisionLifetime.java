package net.alexredby.bookcontrolsprobe;

import java.lang.management.GarbageCollectorMXBean;
import java.lang.management.ManagementFactory;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.vm.Coroutine;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.LuaCallFrame;
import zombie.Lua.LuaManager;
import zombie.ui.UIElement;
import zombie.ui.UIManager;

/** Watches are weak. The isolated fixture may request one collection after its final timing interval. */
public final class DecisionLifetime implements JavaFunction {
    private final List<WeakReference<KahluaTable>> actions = new ArrayList<>();
    private final List<WeakReference<KahluaTable>> groups = new ArrayList<>();
    private final List<WeakReference<KahluaTable>> panels = new ArrayList<>();
    private final List<WeakReference<KahluaTable>> controls = new ArrayList<>();
    private final Map<String, List<WeakReference<KahluaTable>>> cohorts = new LinkedHashMap<>(Map.of(
            "actions", actions, "groups", groups, "panels", panels, "controls", controls));
    private final GarbageCollectorMXBean major = ManagementFactory.getGarbageCollectorMXBeans().stream()
            .filter(collector -> "ZGC Major Cycles".equals(collector.getName())).findFirst().orElse(null);
    private boolean drained;
    private boolean collectionRequested;

    private static double live(List<WeakReference<KahluaTable>> watches) {
        return watches.stream().filter(watch -> !watch.refersTo(null)).count();
    }

    private void watch(List<WeakReference<KahluaTable>> watches, Object value) {
        if (!(value instanceof KahluaTable table) || watches.size() >= 32
                || drained || cohorts.values().stream().flatMap(List::stream).anyMatch(watch -> watch.refersTo(table))) {
            throw new IllegalStateException("Expected a distinct temporary book fixture table");
        }
        watches.add(new WeakReference<>(table));
    }

    private static boolean onStack(WeakReference<KahluaTable> watch, Coroutine start, boolean active) {
        for (Coroutine coroutine = start; coroutine != null; coroutine = coroutine.getParent()) {
            Object[] stack = coroutine.objectStack;
            int first = active ? 0 : coroutine.getTop();
            int end = active ? coroutine.getTop() : stack.length;
            for (int slot = first; slot < end; slot++) {
                if (stack[slot] instanceof KahluaTable table && watch.refersTo(table)) return true;
            }
        }
        return false;
    }

    private Object majorCount() {
        long majorCount = major == null ? -1 : major.getCollectionCount();
        return majorCount >= 0 ? (Object) (double) majorCount : false;
    }

    private KahluaTable snapshot(LuaCallFrame frame, boolean paths) {
        var result = frame.getPlatform().newTable();
        result.rawset("majorCollections", majorCount());
        if (paths) {
            var active = frame.getPlatform().newTable();
            var inactive = frame.getPlatform().newTable();
            for (var entry : cohorts.entrySet()) {
                active.rawset(entry.getKey(), (double) entry.getValue().stream()
                        .filter(watch -> onStack(watch, frame.coroutine, true)).count());
                inactive.rawset(entry.getKey(), (double) entry.getValue().stream()
                        .filter(watch -> onStack(watch, frame.coroutine, false)).count());
            }
            result.rawset("activeStack", active);
            result.rawset("inactiveStack", inactive);
            result.rawset("uiPanels", (double) panels.stream().filter(watch -> UIManager.getUI().stream()
                    .anyMatch(element -> element instanceof UIElement ui && ui.getTable() != null
                            && watch.refersTo(ui.getTable()))).count());
        }
        cohorts.forEach((name, watches) -> result.rawset(name, live(watches)));
        return result;
    }

    private static WeakReference<KahluaTable> detachedControl(LuaCallFrame frame) {
        return new WeakReference<>(frame.getPlatform().newTable());
    }

    private int collect(LuaCallFrame frame) {
        if (!drained || collectionRequested) {
            throw new IllegalStateException("Lifetime collection is only available once after drain");
        }
        collectionRequested = true;
        var control = detachedControl(frame);
        Object majorBefore = majorCount();
        System.gc();
        var result = snapshot(frame, true);
        result.rawset("majorBeforeRequest", majorBefore);
        result.rawset("freshControlCleared", control.refersTo(null));
        return frame.push(result);
    }

    @Override public int call(LuaCallFrame frame, int arguments) {
        if (arguments == 2 && "control".equals(frame.get(0))) {
            watch(controls, frame.get(1));
        } else if (arguments == 2 && frame.get(0) instanceof String name) {
            if (!List.of("returned", "equip", "press", "resumed").contains(name) || cohorts.containsKey(name))
                throw new IllegalStateException("Unknown or duplicate gesture role: " + name);
            var subject = new ArrayList<WeakReference<KahluaTable>>(1);
            watch(subject, frame.get(1));
            cohorts.put(name, subject);
        } else if (arguments == 2) {
            watch(actions, frame.get(0));
            watch(groups, frame.get(1));
        } else if (arguments == 0) {
            return frame.push(snapshot(frame, false));
        } else if (arguments == 1) {
            Object argument = frame.get(0);
            if ("afterDrain".equals(argument)) {
                if (drained) throw new IllegalStateException("Lifetime drain already sampled");
                drained = true;
                return frame.push(snapshot(frame, true));
            }
            if ("collect".equals(argument)) return collect(frame);
            watch(panels, argument);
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
