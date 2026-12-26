package net.alexredby.pztoolkitjavapatches;

import java.io.File;
import java.nio.file.Files;
import java.nio.file.InvalidPathException;
import java.util.HashSet;
import java.util.Set;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.GameWindow;
import zombie.ZomboidFileSystem;
import zombie.network.GameServer;

/**
 * AnimationSet.Load enumerates state directories, then AnimState.Parse searches every
 * game and mod root again for each state. Remember only missing parents for this one
 * synchronous load. The native resolver still visits all roots in order and owns
 * file selection, recursion, deduplication and overrides.
 */
public final class AnimalAnimationRoots {
    // The file walker is also used during startup. Check the bytes only at first animal use.
    private static final class Support {
        private static final boolean SUPPORTED =
            BytecodeSupport.supports("zombie/core/skinnedmodel/advancedanimation/AnimationSet.class",
                "98212442e6bef4f11565ea2348ee28dcd851ef70cdebbf2779559e67075da464")
            && BytecodeSupport.supports("zombie/core/skinnedmodel/advancedanimation/AnimState.class",
                "24a10db6d34c457e56d8ebcf5ed1e42356d35400c3513422636e1672dfaa0fe0")
            && BytecodeSupport.supports("zombie/ZomboidFileSystem.class",
                "d0fd5f975bc3b94d1721bcd7f485c3e0068d1cdb66baf68d6dd2d18af37ee39d");
    }

    private static final Set<String> ANIMALS = Set.of(
        "buck", "chick", "cockerel", "cow", "cowcalf", "doe", "ewe", "fawn", "hen", "lamb",
        "mouse", "pig", "piglet", "rabbit", "rabkitten", "raccoon", "ram", "rat", "turkey", "turkeypoult");
    private static final ThreadLocal<AnimalAnimationRoots> ACTIVE = new ThreadLocal<>();
    private final String setPath;
    private final String prefix;
    private final HashSet<String> absent = new HashSet<>();
    private static boolean reported;

    private AnimalAnimationRoots(String key) {
        setPath = "media/AnimSets/" + key;
        prefix = setPath + "/";
    }

    public static AnimalAnimationRoots enter(String key) {
        AnimalAnimationRoots previous = ACTIVE.get();
        if (key != null && ANIMALS.contains(key) && Thread.currentThread() == GameWindow.gameThread
                && !GameServer.server && Support.SUPPORTED) {
            ACTIVE.set(new AnimalAnimationRoots(key));
        } else {
            // Even an unrecognized nested load must not use the outer observation.
            ACTIVE.remove();
        }
        return previous;
    }

    public static void leave(AnimalAnimationRoots previous) {
        if (previous == null) ACTIVE.remove();
        else ACTIVE.set(previous);
    }

    static boolean skip(File root, String path, boolean recursive) {
        if (root == null || path == null || !path.startsWith("media/AnimSets/")) return false;
        AnimalAnimationRoots scope = ACTIVE.get();
        if (scope == null) return false;
        if (recursive) {
            int start = scope.prefix.length();
            return path.startsWith(scope.prefix) && path.length() > start
                    && path.indexOf('/', start) < 0 && path.indexOf('\\', start) < 0
                    && !path.endsWith("/.") && !path.endsWith("/..")
                    && scope.absent.contains(root.getPath());
        }
        if (!path.equals(scope.setPath)) return false;
        try {
            // isDirectory() also returns false for I/O errors. Do not retain uncertain misses.
            if (Files.notExists(new File(root, path).toPath())) {
                scope.absent.add(root.getPath());
                return true;
            }
        } catch (InvalidPathException | SecurityException ignored) {
            // Let the original java.io.File walk decide.
        }
        scope.absent.remove(root.getPath());
        return false;
    }

    public static boolean walk(File root, String path, boolean recursive) {
        if (!skip(root, path, recursive)) return false;
        if (recursive && !reported) {
            reported = true;
            System.out.println("[PZToolkitJavaPatches] Animal animation root filter active");
        }
        return true;
    }

    // Resolve the class at patch installation. A first load inside another class
    // transformation can otherwise escape instrumentation in a full mod pack.
    @Patch(className="zombie.core.skinnedmodel.advancedanimation.AnimationSet", methodName="Load",
            warmUp=true, strictMatch=true)
    public static class Loading {
        @Patch.OnEnter public static void begin(@Patch.Argument(0) String key,
                @Patch.Local("animalAnimationParent") AnimalAnimationRoots previous) {
            previous = AnimalAnimationRoots.enter(key);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void end(
                @Patch.Local("animalAnimationParent") AnimalAnimationRoots previous) {
            AnimalAnimationRoots.leave(previous);
        }
    }

    @Patch(className="zombie.ZomboidFileSystem", methodName="walkGameAndModFilesInternal", strictMatch=true)
    public static class Walk {
        @Patch.OnEnter(skipOn=true)
        public static boolean enter(@Patch.Argument(0) File root, @Patch.Argument(1) String path,
                @Patch.Argument(2) boolean recursive, @Patch.Argument(3) ZomboidFileSystem.IWalkFilesVisitor visitor) {
            return AnimalAnimationRoots.walk(root, path, recursive);
        }
    }
}
