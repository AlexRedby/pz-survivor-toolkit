import java.lang.management.ManagementFactory;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.TreeMap;
import java.util.concurrent.FutureTask;
import jdk.jfr.Configuration;
import jdk.jfr.Recording;
import jdk.jfr.consumer.RecordedEvent;
import jdk.jfr.consumer.RecordingFile;
import me.zed_0xff.zombie_buddy.Patch;
import net.alexredby.optimizertrial.DriveEvents;
import net.alexredby.optimizertrial.Main;

/** Real JFR profile and game hooks, in the same throwaway JVM as GridReceiptChecks. */
final class DriveEventsChecks {
    private static void require(boolean ok, String message) {
        if (!ok) throw new AssertionError(message);
    }

    private static boolean inactive() {
        return DriveEvents.openFrame() == null && DriveEvents.openAsset("inactive") == null;
    }

    // A strict patch with missing native arguments can log "Applied" yet match no method.
    private static void checkSignatures() throws Exception {
        for (Class<?> site : DriveEvents.class.getDeclaredClasses()) {
            var patch = site.getAnnotation(Patch.class);
            if (patch == null) continue;
            var parameters = new TreeMap<Integer, Class<?>>();
            for (var method : site.getDeclaredMethods()) {
                for (var param : method.getParameters()) {
                    var arg = param.getAnnotation(Patch.Argument.class);
                    if (arg != null) parameters.put(arg.value(), param.getType());
                }
            }
            Class.forName(patch.className(), false, site.getClassLoader())
                    .getDeclaredMethod(patch.methodName(), parameters.values().toArray(Class<?>[]::new));
        }
    }

    static void run(boolean client) throws Exception {
        if (client) checkSignatures();
        Main.WorldEnter.exit();
        require(inactive(), "Events enabled without a recording");
        Path file = Path.of("drive.jfr");
        try (var recording = new Recording(Configuration.getConfiguration("profile"))) {
            recording.start();
            if (client) {
                exercise();
            } else {
                require(inactive(), "A server, unknown or unarmed client recorded events");
            }
            Main.WorldExit.enter();
            require(inactive(), "World exit did not disarm the session");
            recording.stop();
            recording.dump(file);
        }
        var frames = new ArrayList<RecordedEvent>();
        var assets = new ArrayList<RecordedEvent>();
        try (var reader = new RecordingFile(file)) {
            while (reader.hasMoreEvents()) {
                var e = reader.readEvent();
                switch (e.getEventType().getName()) {
                    case "pz.trial.Frame" -> frames.add(e);
                    case "pz.trial.Asset" -> assets.add(e);
                }
            }
        }
        if (!client) {
            require(frames.isEmpty() && assets.isEmpty(), "Unexpected events in an ineligible process");
            return;
        }
        require(frames.size() == 2 && assets.size() == 2, "Missing, partial or leaked observations");
        var first = frames.getFirst();
        require(first.getInt("chunkCalls") == 1 && first.getInt("fillCalls") == 2
                && first.getInt("levelVisits") == 3 && first.getInt("dirtyLevels") == 2
                && first.getInt("retainedLevels") == 1, "Nested calls or clean visits were counted");
        require(first.getLong("chunkNs") >= first.getLong("fillNs") && first.getLong("fillNs") > 0
                && first.getLong("dirtyBodyNs") > 0, "Inconsistent elapsed times");
        require(first.getStackTrace() == null && !first.hasField("chunkDepth"), "Heavy frame payload");
        var last = frames.getLast();
        require(last.getLong("sequence") == 1 && last.getInt("chunkCalls") == 0 && last.getLong("dirtyBodyNs") == 0
                && last.getLong("cpuNs") == -1, "Stale counts or unavailable CPU time reported as measured");
        var asset = assets.getFirst();
        require("AnimationSet.Load".equals(asset.getString("operation")) && "mouse".equals(asset.getString("key"))
                && asset.getBoolean("returned") && asset.getStackTrace() != null
                && !asset.getStackTrace().getFrames().isEmpty(), "Load or caller missing");
        require("-".equals(assets.getLast().getString("key")) && !assets.getLast().getBoolean("returned"),
                "Unsafe identifier or failed load reported as successful");
    }

    private static void exercise() throws Exception {
        var f = DriveEvents.openFrame();
        require(f != null, "Default profile did not enable the frame event");
        var worker = new FutureTask<>(DriveEventsChecks::inactive);
        new Thread(worker).start();
        require(worker.get(), "Worker attached to a client frame");
        Object key = new Object();
        DriveEvents.beginLevel(key, 0, false);
        DriveEvents.endLevel(key, 0, false);
        DriveEvents.beginLevel(key, 1, true);
        DriveEvents.endLevel(key, 1, true);
        DriveEvents.beginLevel(key, 1, true);
        DriveEvents.endLevel(key, 1, false);
        var chunk = DriveEvents.startSpan(false);
        var outer = DriveEvents.startSpan(true);
        var nested = DriveEvents.startSpan(true);
        DriveEvents.Animation.exit(DriveEvents.openAsset("AnimationSet.Load"), "mouse", true, null);
        DriveEvents.endSpan(nested, true, null);
        DriveEvents.endSpan(outer, true, null);
        var next = DriveEvents.startSpan(true);
        DriveEvents.Animation.exit(DriveEvents.openAsset("AnimationSet.Load"), "private/path", false, null);
        DriveEvents.endSpan(next, true, null);
        DriveEvents.endSpan(chunk, false, null);
        DriveEvents.closeFrame(f, null);

        f = DriveEvents.openFrame();
        DriveEvents.beginLevel(key, 1, true);
        DriveEvents.endLevel(key, 2, true);
        DriveEvents.closeFrame(f, null);
        f = DriveEvents.openFrame();
        DriveEvents.startSpan(true);
        DriveEvents.closeFrame(f, null);
        DriveEvents.closeFrame(DriveEvents.openFrame(), new IllegalStateException());

        f = DriveEvents.openFrame();
        var stale = DriveEvents.openAsset("stale");
        Main.Disconnect.enter();
        require(inactive(), "Disconnect did not disarm the session");
        Main.WorldEnter.exit();
        DriveEvents.closeAsset(stale, "stale", true);
        DriveEvents.closeFrame(f, null);

        var clock = ManagementFactory.getThreadMXBean();
        boolean enabled = clock.isCurrentThreadCpuTimeSupported() && clock.isThreadCpuTimeEnabled();
        try {
            if (enabled) clock.setThreadCpuTimeEnabled(false);
            DriveEvents.closeFrame(DriveEvents.openFrame(), null);
        } finally {
            if (enabled) clock.setThreadCpuTimeEnabled(true);
        }
    }
}
