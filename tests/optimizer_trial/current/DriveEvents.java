package net.alexredby.optimizertrial;

import java.lang.management.ManagementFactory;
import java.lang.management.ThreadMXBean;
import java.util.regex.Pattern;
import jdk.jfr.Category;
import jdk.jfr.Event;
import jdk.jfr.EventType;
import jdk.jfr.Label;
import jdk.jfr.Name;
import jdk.jfr.StackTrace;
import jdk.jfr.Timespan;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.characters.IsoPlayer;
import zombie.characters.action.ActionGroup;
import zombie.characters.animals.IsoAnimal;
import zombie.characters.animals.datas.AnimalBreed;
import zombie.inventory.ItemContainer;
import zombie.iso.IsoChunk;

/** In-game client observations on the recording's own clock. Never sample world state from another thread. */
public final class DriveEvents {
    private static final Pattern IDENTIFIER = Pattern.compile("[A-Za-z0-9_-]{1,72}");
    private static volatile DriveEvents live;
    private final Thread owner = Thread.currentThread();
    private final EventType frames = EventType.getEventType(Frame.class);
    private final EventType assets = EventType.getEventType(Asset.class);
    private final ThreadMXBean clock = ManagementFactory.getThreadMXBean();
    private Frame current;
    private long sequence;

    static void enterWorld() {
        live = null;
        try {
            live = new DriveEvents();
        } catch (RuntimeException | LinkageError unavailable) {
            System.err.println("[OptimizerTrial] drive events unavailable: " + unavailable.getClass().getName());
        }
    }

    static void leaveWorld() { live = null; }

    private static DriveEvents session() {
        DriveEvents s = live;
        return s != null && Thread.currentThread() == s.owner ? s : null;
    }

    private long cpu() {
        return clock.isCurrentThreadCpuTimeSupported() ? clock.getCurrentThreadCpuTime() : -1;
    }

    private long elapsedCpu(long start) {
        long end = cpu();
        return start < 0 || end < start ? -1 : end - start;
    }

    // One game step, not a Present. Durations are inclusive and can overlap, e.g. fill inside chunk.
    @Name("pz.trial.Frame") @Category("PZ Trial") @StackTrace(false)
    public static final class Frame extends Event {
        // A gap can also mean an interrupted or unbalanced step was discarded.
        public long sequence;
        @Timespan public long cpuNs;
        public int chunkCalls;
        @Timespan public long chunkNs;
        public int fillCalls;
        @Timespan public long fillNs;
        public int levelVisits, dirtyLevels;
        @Label("Dirty levels ending without a clear request") public int retainedLevels;
        @Label("Dirty level bodies between FBO hooks") @Timespan public long dirtyBodyNs;

        private transient int chunkDepth, fillDepth, z;
        private transient long chunkStart, fillStart, levelStart;
        private transient Object levelChunk;
        private transient boolean invalid;
    }

    public static Frame openFrame() {
        DriveEvents s = session();
        if (s == null || !s.frames.isEnabled()) return null;
        if (s.current != null) {
            s.current.invalid = true;
            return null;
        }
        Frame f = new Frame();
        f.sequence = ++s.sequence;
        f.begin();
        f.cpuNs = s.cpu();
        s.current = f;
        return f;
    }

    public static void closeFrame(Frame f, Throwable failure) {
        if (f == null) return;
        DriveEvents s = session();
        if (s == null || s.current != f) return;
        s.current = null;
        if (failure != null || f.invalid || f.levelChunk != null || f.chunkDepth != 0 || f.fillDepth != 0) return;
        f.cpuNs = s.elapsedCpu(f.cpuNs);
        f.end();
        f.commit();
    }

    private static Frame current() {
        DriveEvents s = session();
        return s == null ? null : s.current;
    }

    // Count outer calls only. Recursive fills must not add the same elapsed time twice.
    public static Frame startSpan(boolean fill) {
        Frame f = current();
        if (f != null) {
            if (fill) {
                if (f.fillDepth++ == 0) f.fillStart = System.nanoTime();
            } else if (f.chunkDepth++ == 0) f.chunkStart = System.nanoTime();
        }
        return f;
    }

    public static void endSpan(Frame f, boolean fill, Throwable failure) {
        if (f == null) return;
        if (failure != null) f.invalid = true;
        if (fill) {
            if (--f.fillDepth == 0) {
                f.fillNs += System.nanoTime() - f.fillStart;
                f.fillCalls++;
            }
        } else if (--f.chunkDepth == 0) {
            f.chunkNs += System.nanoTime() - f.chunkStart;
            f.chunkCalls++;
        }
    }

    public static void beginLevel(Object chunk, int z, boolean dirty) {
        Frame f = current();
        if (f == null) return;
        if (f.levelChunk != null) f.invalid = true;
        f.levelVisits++;
        if (!dirty) return;
        if (chunk == null) f.invalid = true;
        f.levelChunk = chunk;
        f.z = z;
        f.levelStart = System.nanoTime();
    }

    public static void endLevel(Object chunk, int z, boolean clearDirty) {
        Frame f = current();
        // renderOneLevel calls endRenderChunkLevel even on a clean cache hit.
        if (f == null || f.levelChunk == null) return;
        if (f.levelChunk != chunk || f.z != z) f.invalid = true;
        f.dirtyBodyNs += System.nanoTime() - f.levelStart;
        f.dirtyLevels++;
        if (!clearDirty) f.retainedLevels++;
        f.levelChunk = null;
    }

    // Keep stacks only on sparse load boundaries. CreateShader includes any render-queue wait.
    @Name("pz.trial.Asset") @Category("PZ Trial") @StackTrace(true)
    public static final class Asset extends Event {
        public String operation, key;
        @Label("Call returned without throwing or reporting failure") public boolean returned;
        @Timespan public long cpuNs;
        private transient DriveEvents session;
    }

    public static Asset openAsset(String operation) {
        DriveEvents s = session();
        if (s == null || !s.assets.isEnabled()) return null;
        Asset a = new Asset();
        a.session = s;
        a.operation = operation;
        a.begin();
        a.cpuNs = s.cpu();
        return a;
    }

    public static void closeAsset(Asset a, String key, boolean returned) {
        if (a == null || session() != a.session) return;
        a.cpuNs = a.session.elapsedCpu(a.cpuNs);
        a.end();
        a.returned = returned;
        a.key = key != null && key.length() <= 72 && IDENTIFIER.matcher(key).matches() ? key : "-";
        a.commit();
    }

    @Patch(className="zombie.GameWindow", methodName="frameStep", strictMatch=true)
    public static class Step {
        @Patch.OnEnter public static void enter(@Patch.Local("driveFrame") Frame f) {
            f = openFrame();
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(
                @Patch.Local("driveFrame") Frame f, @Patch.Thrown Throwable failure) {
            closeFrame(f, failure);
        }
    }

    @Patch(className="zombie.iso.IsoChunk", methodName="doLoadGridsquare", strictMatch=true)
    public static class Chunk {
        @Patch.OnEnter public static void enter(@Patch.Local("driveChunk") Frame f) {
            f = startSpan(false);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(
                @Patch.Local("driveChunk") Frame f, @Patch.Thrown Throwable failure) {
            endSpan(f, false, failure);
        }
    }

    @Patch(className="zombie.inventory.ItemPickerJava", methodName="fillContainer", strictMatch=true)
    public static class Fill {
        // Without the native arguments strict matching can silently skip this hook.
        @Patch.OnEnter public static void enter(@Patch.Argument(0) ItemContainer container,
                @Patch.Argument(1) IsoPlayer player, @Patch.Local("driveFill") Frame f) {
            f = startSpan(true);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(
                @Patch.Local("driveFill") Frame f, @Patch.Thrown Throwable failure) {
            endSpan(f, true, failure);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderChunkManager", methodName="beginRenderChunkLevel", strictMatch=true)
    public static class BeginLevel {
        @Patch.OnExit public static void exit(@Patch.Argument(0) IsoChunk chunk, @Patch.Argument(1) int z,
                @Patch.Argument(2) float zoom, @Patch.Argument(3) boolean draw, @Patch.Argument(4) boolean update,
                @Patch.Return boolean dirty) {
            beginLevel(chunk, z, dirty);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderChunkManager", methodName="endRenderChunkLevel", strictMatch=true)
    public static class EndLevel {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) IsoChunk chunk, @Patch.Argument(1) int z,
                @Patch.Argument(2) float zoom, @Patch.Argument(3) boolean clearDirty) {
            endLevel(chunk, z, clearDirty);
        }
    }

    @Patch(className="zombie.core.skinnedmodel.advancedanimation.AnimationSet", methodName="Load",
            warmUp=true, strictMatch=true)
    public static class Animation {
        @Patch.OnEnter public static void enter(@Patch.Local("driveAsset") Asset a) {
            a = openAsset("AnimationSet.Load");
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(
                @Patch.Local("driveAsset") Asset a, @Patch.Argument(0) String key,
                @Patch.Return boolean result, @Patch.Thrown Throwable failure) {
            closeAsset(a, key, failure == null && result);
        }
    }

    @Patch(className="zombie.characters.action.ActionGroup", methodName="load", strictMatch=true)
    public static class Action {
        @Patch.OnEnter public static void enter(@Patch.Local("driveAsset") Asset a) {
            a = openAsset("ActionGroup.load");
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(
                @Patch.Local("driveAsset") Asset a, @Patch.This ActionGroup group, @Patch.Thrown Throwable failure) {
            if (a == null) return;
            String key = failure == null && group.getClass() == ActionGroup.class ? group.getName() : null;
            closeAsset(a, key, failure == null);
        }
    }

    @Patch(className="zombie.characters.animals.IsoAnimal", methodName="init", strictMatch=true)
    public static class Animal {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) AnimalBreed breed, @Patch.Local("driveAsset") Asset a) {
            a = openAsset("IsoAnimal.init");
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(
                @Patch.Local("driveAsset") Asset a, @Patch.This IsoAnimal animal, @Patch.Thrown Throwable failure) {
            if (a == null) return;
            String key = failure == null && animal.getClass() == IsoAnimal.class ? animal.getAnimalType() : null;
            closeAsset(a, key, failure == null);
        }
    }

    @Patch(className="zombie.core.skinnedmodel.model.Model", methodName="CreateShader", strictMatch=true)
    public static class ModelShader {
        @Patch.OnEnter public static void enter(@Patch.Local("driveAsset") Asset a) {
            a = openAsset("Model.CreateShader");
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(
                @Patch.Local("driveAsset") Asset a, @Patch.Argument(0) String key, @Patch.Thrown Throwable failure) {
            closeAsset(a, key, failure == null);
        }
    }
}
