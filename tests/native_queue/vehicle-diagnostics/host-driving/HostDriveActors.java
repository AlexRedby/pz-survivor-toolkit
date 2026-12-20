package net.alexredby.hostdrivefixture;

import java.nio.file.Files;
import java.nio.file.Path;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.characters.IsoZombie;

/** Diagnostic on a disposable client. No calls that change animation or simulation state. */
public final class HostDriveActors {
    // Flags in actors.csv: envelope only (1), native update (2), remote (4),
    // on screen (8), alpha below .03 (16), OnZombieUpdate instead of animation (32).
    // Durations are elapsed ns. Bone work can be nested in model time.
    private static volatile Thread owner;
    private static Path file;
    private static final int CAP = 120000;
    private static long[] start, time, model, bones, action, callback;
    private static int[] flags, calls;
    private static String[] source;
    private static int next, anim, event, rng, seenPost, seenEvent, failed;
    private static boolean insideCallback;

    static void start(Path cache) {
        file = cache.resolve("actors.csv");
        start = new long[CAP]; time = new long[CAP]; model = new long[CAP];
        bones = new long[CAP]; action = new long[CAP]; callback = new long[CAP];
        flags = new int[CAP]; calls = new int[CAP]; source = new String[CAP];
        next = anim = event = seenPost = seenEvent = failed = 0;
        rng = 447277; insideCallback = false;
        owner = Thread.currentThread();
    }

    private static int take(int category) {
        rng = 1664525 * rng + 1013904223;
        if ((rng >>> 29) != 0) return 0;
        if (next >= CAP) { failed++; return 0; }
        // Sample 1/8, one quarter of those measure the envelope alone.
        flags[next] = category | (((rng >>> 27) & 3) == 0 ? 1 : 0);
        return ++next;
    }

    public static int beginAnim(Object actor) {
        if (Thread.currentThread() != owner || !(actor instanceof IsoZombie z)) return 0;
        seenPost++;
        if (anim != 0) { failed++; return 0; }
        int t = take(0);
        if (t == 0) return 0;
        flags[t - 1] |= (z.isAnimationUpdatingThisFrame() ? 2 : 0) | (z.isRemoteZombie() ? 4 : 0)
            | (z.isOnScreen() ? 8 : 0) | (z.getAlpha(0) < .03f ? 16 : 0);
        if ((flags[t - 1] & 1) == 0) anim = t;
        start[t - 1] = System.nanoTime();
        return t;
    }

    public static int beginEvent(zombie.Lua.Event e, Object[] args) {
        if (Thread.currentThread() == owner && "LoadGridsquare".equals(e.name))
            return -HostDriveGrid.square(args);
        if (Thread.currentThread() != owner || !"OnZombieUpdate".equals(e.name)) return 0;
        seenEvent++;
        if (event != 0) { failed++; return 0; }
        int t = take(32);
        if (t == 0) return 0;
        if ((flags[t - 1] & 1) == 0) event = t;
        start[t - 1] = System.nanoTime();
        return t;
    }

    public static void end(int t) {
        if (t < 0) { HostDriveGrid.closeSquare(-t); return; }
        if (t == 0) return;
        time[t - 1] = System.nanoTime() - start[t - 1];
        if (anim == t) anim = 0;
        if (event == t) {
            if (insideCallback) failed++;
            event = 0;
        }
    }

    public static long child() {
        return anim != 0 && Thread.currentThread() == owner ? System.nanoTime() : 0;
    }
    public static void finishChild(long began, int kind) {
        if (began == 0) return;
        long cost = System.nanoTime() - began;
        if (anim <= 0) { failed++; return; }
        if (kind == 0) model[anim - 1] += cost;
        if (kind == 1) action[anim - 1] += cost;
        if (kind == 2) bones[anim - 1] += cost;
    }

    public static long beginCallback(Object fn) {
        if (event <= 0 || Thread.currentThread() != owner || insideCallback) return 0;
        insideCallback = true;
        int i = event - 1;
        String s = "?";
        if (fn instanceof se.krka.kahlua.vm.LuaClosure c && c.prototype != null && c.prototype.origin != null) {
            var p = c.prototype.origin;
            s = p.filename() == null ? p.file() : p.filename();
            if (s == null) s = "?";
        }
        if (++calls[i] == 1) source[i] = s;
        else if (!s.equals(source[i])) source[i] = "multiple";
        return System.nanoTime();
    }
    public static void endCallback(long a) {
        if (a == 0) return;
        callback[event - 1] += System.nanoTime() - a;
        insideCallback = false;
    }

    static void finish() throws java.io.IOException {
        if (owner == null) return;
        if (Thread.currentThread() != owner || failed != 0 || anim != 0 || event != 0 || insideCallback)
            throw new IllegalStateException("Incomplete actor observer " + failed);
        owner = null;
        try (var w = Files.newBufferedWriter(file)) {
            w.write("start,wall,flags,model,bones,action,callback,calls,source\n");
            for (int i = 0; i < next; ++i) {
                String s = source[i] == null ? "" : source[i].replace('\\','/');
                s = s.substring(s.lastIndexOf('/') + 1).replaceAll("[^A-Za-z0-9._-]", "_");
                w.write(start[i]+","+time[i]+","+flags[i]+","+model[i]+","+bones[i]+","+action[i]+","+callback[i]+","+calls[i]+","+s+"\n");
            }
        }
        System.out.println("[HOST_DRIVE] ACTORS seenPost="+seenPost+" seenEvent="+seenEvent+" samples="+next);
    }

    @Patch(className="zombie.characters.IsoGameCharacter", methodName="postUpdateAnimating", strictMatch=true)
    public static class Anim {
        @Patch.OnEnter public static void enter(@Patch.This zombie.characters.IsoGameCharacter z,
                @Patch.Local("tok") int tok) { tok = HostDriveActors.beginAnim(z); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("tok") int tok) { HostDriveActors.end(tok); }
    }

    @Patch(className="zombie.Lua.Event", methodName="trigger", strictMatch=true)
    public static class Dispatch {
        @Patch.OnEnter public static void enter(@Patch.This zombie.Lua.Event e, @Patch.Argument(0) se.krka.kahlua.vm.KahluaTable env,
                @Patch.Argument(1) se.krka.kahlua.integration.LuaCaller caller, @Patch.Argument(2) Object[] args,
                @Patch.Local("tok") int tok) { tok = HostDriveActors.beginEvent(e, args); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("tok") int tok) { HostDriveActors.end(tok); }
    }

    @Patch(className="zombie.characters.IsoGameCharacter", methodName="updateModelSlot", strictMatch=true)
    public static class ModelSlot {
        @Patch.OnEnter public static void enter(@Patch.Local("began") long began) { began = HostDriveActors.child(); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("began") long began) { HostDriveActors.finishChild(began,0); }
    }

    @Patch(className="zombie.characters.IsoGameCharacter", methodName="updateAnimPlayer", strictMatch=true)
    public static class AnimPlayer {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) zombie.core.skinnedmodel.animation.AnimationPlayer player, @Patch.Local("began") long began) { began = HostDriveActors.child(); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("began") long began) { HostDriveActors.finishChild(began,0); }
    }

    @Patch(className="zombie.characters.action.ActionContext", methodName="update", strictMatch=true)
    public static class Action {
        @Patch.OnEnter public static void enter(@Patch.Local("began") long began) { began = HostDriveActors.child(); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("began") long began) { HostDriveActors.finishChild(began,1); }
    }

    @Patch(className="zombie.core.skinnedmodel.animation.AnimationPlayer", methodName="updateMultiTrackBoneTransformsInternal", strictMatch=true)
    public static class BoneTransforms {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) float delta, @Patch.Local("began") long began) { began = HostDriveActors.child(); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("began") long began) { HostDriveActors.finishChild(began,2); }
    }
}
