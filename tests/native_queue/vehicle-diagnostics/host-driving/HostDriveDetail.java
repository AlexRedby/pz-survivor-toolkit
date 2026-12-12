package net.alexredby.hostdrivefixture;

import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.vm.Coroutine;
import se.krka.kahlua.vm.LuaCallFrame;
import se.krka.kahlua.vm.LuaClosure;

/** Installed only in a detail capture. No Lua overrides or gameplay changes. */
public final class HostDriveDetail {
    private static final LuaCallFrame[] frames = new LuaCallFrame[256];
    private static final int[] levels = new int[frames.length], tokens = new int[frames.length];
    private static int depth;
    private static Thread active;
    private static LuaClosure expected;

    static void begin(LuaClosure root) {
        expected = root;
        active = Thread.currentThread();
    }

    static void end() {
        if (active == null) return;
        active = null;
        if (depth != 0 || expected != null) HostDriveStages.incomplete();
        while (depth > 0) close();
        expected = null;
    }

    // Same VM lifecycle as the warehouse-walking profiler. Each closure
    // gets its own span, even when a tail call reuses the same frame.
    public static void initialized(LuaCallFrame frame) {
        if (active != Thread.currentThread()) return;
        if (depth > 0 && frames[depth - 1] == frame) close();
        if (frame.closure == null) return;
        if (depth == frames.length || (depth > 0 && frames[depth - 1].coroutine != frame.coroutine) ||
                (expected != null && expected != frame.closure)) {
            HostDriveStages.incomplete();
            end();
            return;
        }
        expected = null;
        frames[depth] = frame;
        levels[depth] = frame.coroutine.getCallframeTop();
        tokens[depth] = HostDriveStages.nested(frame.closure);
        depth++;
    }

    public static void shrinking(Coroutine coroutine, int target) {
        if (active != Thread.currentThread()) return;
        while (depth > 0 && frames[depth - 1].coroutine == coroutine && levels[depth - 1] > target) close();
    }

    private static void close() {
        frames[--depth] = null;
        HostDriveStages.finishLua(tokens[depth]);
    }

    @Patch(className="se.krka.kahlua.vm.LuaCallFrame", methodName="init", strictMatch=true)
    public static class Init {
        @Patch.OnEnter public static void before(@Patch.This LuaCallFrame frame) {
            HostDriveDetail.initialized(frame);
        }
    }

    @Patch(className="se.krka.kahlua.vm.Coroutine", methodName="setCallFrameStackTop", strictMatch=true)
    public static class Shrink {
        @Patch.OnEnter public static void before(@Patch.This Coroutine coroutine, @Patch.Argument(0) int top) {
            HostDriveDetail.shrinking(coroutine, top);
        }
    }

    public static int lookup(String module) { return HostDriveStages.optionsLookup(module); }

    @Patch(className="zombie.Lua.LuaManager$GlobalObject", methodName="require", strictMatch=true)
    public static class Require {
        @Patch.OnEnter public static void before(@Patch.Argument(0) String module, @Patch.Local("token") int token) {
            token = HostDriveDetail.lookup(module);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.leave(token);
        }
    }

    // Strict advice must declare every parameter, including unused ones.
    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="recalculateGridStacks", strictMatch=true)
    public static class GridStacks {
        @Patch.OnEnter public static void before(@Patch.Argument(0) zombie.characters.IsoPlayer player,
                @Patch.Argument(1) int view,
                @Patch.Local("token") int token) {
            token = HostDriveStages.enter(17, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="runChecks", strictMatch=true)
    public static class Visibility {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int view,
                @Patch.Local("token") int token) {
            token = HostDriveStages.enter(18, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="prepareChunksForUpdating", strictMatch=true)
    public static class Prepare {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int view,
                @Patch.Local("token") int token) {
            token = HostDriveStages.enter(19, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="calculateOccludingSquares", strictMatch=true)
    public static class Occlusion {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int view,
                @Patch.Local("token") int token) {
            token = HostDriveStages.enter(20, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="updateChunkLighting", strictMatch=true)
    public static class Lighting {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int view,
                @Patch.Local("token") int token) {
            token = HostDriveStages.enter(21, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="performRenderTiles", strictMatch=true)
    public static class DrawTiles {
        @Patch.OnEnter public static void before(@Patch.Argument(0) zombie.iso.IsoCell.PerPlayerRender data,
                @Patch.Argument(1) int view,
                @Patch.Argument(2) long flags,
                @Patch.Local("token") int token) {
            token = HostDriveStages.enter(22, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCutaways", methodName="checkExteriorWalls", strictMatch=true)
    public static class Walls {
        @Patch.OnEnter public static void before(@Patch.Argument(0) java.util.ArrayList<?> chunks,
                @Patch.Local("token") int token) {
            token = HostDriveStages.enter(23, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCutaways", methodName="doCutawayVisitSquares", strictMatch=true)
    public static class Cutaways {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int view,
                @Patch.Argument(1) java.util.ArrayList<?> chunks,
                @Patch.Local("token") int token) {
            token = HostDriveStages.enter(24, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.leave(token);
        }
    }
}
