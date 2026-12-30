import com.sun.management.HotSpotDiagnosticMXBean;
import java.lang.management.ManagementFactory;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import jdk.jfr.Recording;
import jdk.jfr.consumer.RecordedEvent;
import jdk.jfr.consumer.RecordingFile;
import zombie.ZomboidFileSystem;

/**
 * Allocation witness for Build 42.23.0 on HotSpot 25. Run in a disposable directory with
 * an absolute path to this source file and the original game JAR. For example on macOS
 *
 * java -XX:-UseTLAB -XX:ActiveProcessorCount=2 -Xmx416m -Duser.home="$PWD" -cp "$PZ_GAME/projectzomboid.jar" "$SOURCE"
 *
 * Uses a private file-system instance and synthetic paths. No game launch or mod installation.
 * TLABs are disabled to identify transfer arrays by their allocation stacks. Do not time this run.
 */
public final class PathCapacityCheck {
    private static final int AT_LOAD = 21_795;  // Observed at GameLoadingState.enter in the Host pair.
    private static final int BEFORE_GROWTH = 24_575;

    private static void require(boolean valid, String detail) {
        if (!valid) throw new AssertionError(detail);
    }

    private static ConcurrentHashMap<?, ?> paths(ZomboidFileSystem fs) throws ReflectiveOperationException {
        var field = ZomboidFileSystem.class.getDeclaredField("relativeMap");
        field.setAccessible(true);
        var map = field.get(fs);
        require(map.getClass() == ConcurrentHashMap.class, "Unexpected relativeMap implementation");
        return (ConcurrentHashMap<?, ?>) map;
    }

    private static boolean contains(RecordedEvent event, Class<?> type, String method) {
        return event.getStackTrace().getFrames().stream().map(frame -> frame.getMethod()).anyMatch(
            m -> m.getType().getName().equals(type.getName()) && m.getName().equals(method));
    }

    private static List<Long> transfers(Path file, Class<?> caller, String method, Runnable operation)
            throws Exception {
        try (var recording = new Recording()) {
            recording.enable("jdk.DataLoss");
            recording.enable("jdk.ObjectAllocationOutsideTLAB").withStackTrace();
            recording.start();
            operation.run();
            recording.stop();
            recording.dump(file);
        }
        var arrays = new ArrayList<Long>();
        try (var events = new RecordingFile(file)) {
            while (events.hasMoreEvents()) {
                var event = events.readEvent();
                String name = event.getEventType().getName();
                require(!name.equals("jdk.DataLoss"), "Incomplete JFR recording");
                if (!name.equals("jdk.ObjectAllocationOutsideTLAB") || event.getStackTrace() == null
                        || event.getThread().getJavaThreadId() != Thread.currentThread().threadId()
                        || !event.getClass("objectClass").getName().equals("[Ljava.util.concurrent.ConcurrentHashMap$Node;"))
                    continue;
                if (contains(event, ConcurrentHashMap.class, "transfer") && contains(event, caller, method))
                    arrays.add(event.getLong("allocationSize"));
            }
        }
        return arrays;
    }

    private static void fill(ZomboidFileSystem fs, int first, int limit) {
        for (int i = first; i < limit; i++) {
            String key = "media/PathCheck/Missing-" + i + ".png";
            if (i % 2 == 0) require(!fs.isKnownFile(key), "Unexpected file");
            else require(fs.getString(key) == key, "Changed fallback");
        }
    }

    private static void reserve(ZomboidFileSystem fs, ConcurrentHashMap<?, ?> map) {
        synchronized (fs) {
            // OpenJDK 25 can pre-size for the current population even with no incoming entries.
            // Neither the resize nor its size is a guarantee of Map.putAll.
            map.putAll(Map.of());
        }
    }

    private static List<Long> run(Path file, int loadCount, boolean prepare) throws Exception {
        var constructor = ZomboidFileSystem.class.getDeclaredConstructor();
        constructor.setAccessible(true);
        var fs = constructor.newInstance();
        fs.base.set(Path.of(".").toRealPath().toFile());
        var map = paths(fs);
        fill(fs, 0, loadCount);
        require(map.size() == loadCount, "Unexpected initial occupancy");
        var before = new IdentityHashMap<Object, Object>(map);
        List<Long> load = prepare
            ? transfers(file, PathCapacityCheck.class, "reserve", () -> reserve(fs, map))
            : List.of();
        require(map == paths(fs) && map.size() == before.size(), "Changed path table");
        map.forEach((key, value) -> require(before.get(key) == value, "Replaced key or value"));

        fill(fs, loadCount, BEFORE_GROWTH);
        require(map.size() == BEFORE_GROWTH, "Incorrect insertion boundary");
        var insert = transfers(file, ZomboidFileSystem.class, "getString",
            () -> fill(fs, BEFORE_GROWTH, BEFORE_GROWTH + 1));
        require(map.size() == BEFORE_GROWTH + 1 && paths(fs) == map, "Failed insertion");
        System.out.printf("loadCount=%d prepare=%b loadArraysBytes=%s insertionArraysBytes=%s%n",
            loadCount, prepare, load, insert);
        require(prepare ? !load.isEmpty() && insert.isEmpty() : insert.size() == 1,
            "Expected transfer was not observed on this runtime");

        String key = "media/PathCheck/Missing-0.png";
        String lower = key.toLowerCase(Locale.ROOT);
        String override = "synthetic/replacement.png";
        fs.activeFileMap.put(lower, override);
        require(fs.getString(key) == override && fs.isKnownFile(lower), "Lost active file override");
        fs.activeFileMap.remove(lower);
        require(fs.getString(key) == key && !fs.isKnownFile(key), "Stale override");
        require(map.size() == BEFORE_GROWTH + 1, "Duplicate case-folded entry");
        return prepare ? load : insert;
    }

    public static void main(String[] args) throws Exception {
        var vm = ManagementFactory.getPlatformMXBean(HotSpotDiagnosticMXBean.class);
        require(!Boolean.parseBoolean(vm.getVMOption("UseTLAB").getValue()), "Run with -XX:-UseTLAB");
        System.out.println("Java " + Runtime.version());
        Path file = Files.createTempFile("path-capacity-", ".jfr");
        try {
            var control = run(file, AT_LOAD, false);
            var prepared = run(file, AT_LOAD, true);
            require(prepared.equals(control), "Preparation did not move the same array allocation");
            // Compare against the local VM's control instead of assuming a reference width.
            var larger = run(file, 21_846, true);
            require(larger.size() == 2 && larger.getFirst().equals(control.getFirst())
                    && larger.getLast() > larger.getFirst(), "Expected an extra, larger table at 21,846");
        } finally {
            Files.deleteIfExists(file);
        }
    }
}
