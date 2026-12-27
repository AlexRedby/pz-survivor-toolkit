package net.alexredby.optimizertrial;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.regex.Pattern;
import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.LuaClosure;
import se.krka.kahlua.vm.Prototype;
import zombie.Lua.Event;
import zombie.Lua.LuaEventManager;
import zombie.Lua.LuaManager;
import zombie.network.GameServer;

/** Client-only diagnostics at world entry and before game state teardown. */
public final class Main {
    private static final String ARM = System.getProperty("pz.optimizerTrial.arm");
    private static final boolean SUPPORTED_ARM = "Control".equals(ARM) || "Optimized".equals(ARM);
    private static final Pattern FILE = Pattern.compile("[A-Za-z0-9_][A-Za-z0-9_.-]{0,75}\\.[Ll][Uu][Aa]");
    private static final Pattern MOD_ID = Pattern.compile("[A-Za-z0-9_][A-Za-z0-9_.-]{0,79}");
    private static final String GRID_HANDLERS = "[OptimizerTrial] LoadGridsquare handlers";
    // These world-state hooks run on the game thread. Disconnect and WorldExit can both flush one world.
    private static boolean gridHandlersFlushed;

    public static void main(String[] args) {
        if (ARM == null || GameServer.server) return; // The menu Host child has no client trial arm.
        if (SUPPORTED_ARM) {
            System.out.println("[OptimizerTrial] current bridge ready mode=" + ARM);
        } else {
            System.err.println("[OptimizerTrial] current bridge failed: unsupported arm");
        }
    }

    public static void worldEntered() {
        if (!SUPPORTED_ARM || GameServer.server) return;
        DriveEvents.enterWorld();
        gridHandlersFlushed = false;
        snapshotGridHandlers("enter");
    }

    public static void flush(String reason) {
        if (!SUPPORTED_ARM) return;
        try {
            if (GameServer.server) return;
            DriveEvents.leaveWorld();
            if (!gridHandlersFlushed) {
                gridHandlersFlushed = true;
                snapshotGridHandlers("flush");
            }
            if (LuaManager.env != null && LuaManager.caller != null && LuaManager.thread != null
                    && LuaManager.env.rawget("PZOptimizerTrialTelemetryFlush") != null) {
                LuaManager.call("PZOptimizerTrialTelemetryFlush", reason);
            }
        } catch (RuntimeException | LinkageError error) {
            System.err.println("[OptimizerTrial] current bridge failed flushing " + reason + ": " + error);
        }
    }

    private static void snapshotGridHandlers(String phase) {
        try {
            if (GameServer.server) return;
            var events = new HashMap<String, Event>();
            // getEvents clears and refills its arguments. The returned Event still belongs to the game.
            LuaEventManager.getEvents(new ArrayList<>(), events);
            Event event = events.get("LoadGridsquare");
            String heading = GRID_HANDLERS + " phase=" + phase;
            if (event == null) {
                System.out.println(heading + " status=event-missing");
                return;
            }
            var callbacks = new ArrayList<>(event.callbacks);
            var receipt = new StringBuilder(heading).append(" count=").append(callbacks.size()).append('\n');
            int index = 0;
            for (LuaClosure callback : callbacks) {
                Prototype prototype = callback == null ? null : callback.prototype;
                ChunkOrigin origin = prototype == null ? null : prototype.origin;
                // RunLua stores the basename in file() and the full source path in filename().
                String file = origin == null ? null : origin.file();
                String modId = origin == null ? null : origin.modId();
                int[] lines = prototype == null ? null : prototype.lines;
                // Kahlua identifies a closure by its first instruction's line.
                int firstLine = lines == null || lines.length == 0 ? 0 : Math.max(0, lines[0]);
                receipt.append(heading).append(" index=").append(++index)
                        .append(" file=").append(safeToken(FILE, file))
                        .append(" modId=").append(safeToken(MOD_ID, modId))
                        .append(" firstLine=").append(firstLine).append('\n');
            }
            System.out.print(receipt.toString());
        } catch (RuntimeException | LinkageError ignored) {
            System.err.println(GRID_HANDLERS + " phase=" + phase + " status=unavailable");
        }
    }

    private static String safeToken(Pattern pattern, String value) {
        return value != null && value.length() <= 80 && pattern.matcher(value).matches() ? value : "-";
    }

    @Patch(className="zombie.gameStates.IngameState", methodName="enter", strictMatch=true)
    public static class WorldEnter {
        @Patch.OnExit public static void exit() { worldEntered(); }
    }

    @Patch(className="zombie.gameStates.IngameState", methodName="exit", strictMatch=true)
    public static class WorldExit {
        @Patch.OnEnter public static void enter() { flush("WorldExit"); }
    }

    @Patch(className="zombie.gameStates.ServerDisconnectState", methodName="enter", strictMatch=true)
    public static class Disconnect {
        @Patch.OnEnter public static void enter() { flush("Disconnect"); }
    }
}
