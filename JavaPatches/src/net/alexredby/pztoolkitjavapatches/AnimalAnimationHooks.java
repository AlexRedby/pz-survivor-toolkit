package net.alexredby.pztoolkitjavapatches;

import java.io.File;
import me.zed_0xff.zombie_buddy.Patch;
import net.alexredby.pztoolkitjavapatches.performance.AnimalAnimationRoots;
import zombie.ZomboidFileSystem;

public final class AnimalAnimationHooks {
    private AnimalAnimationHooks() {}

    // Resolve the class at registration. A recursive first load during another class
    // transformation can otherwise escape instrumentation in a full mod pack.
    @Patch(className="zombie.core.skinnedmodel.advancedanimation.AnimationSet", methodName="Load",
            warmUp=true, strictMatch=true)
    public static class Loading {
        @Patch.OnEnter
        public static void begin(@Patch.Argument(0) String key,
                @Patch.Local("animalAnimationParent") AnimalAnimationRoots previous) {
            previous = AnimalAnimationRoots.enter(key);
        }

        @Patch.OnExit(onThrowable=Throwable.class)
        public static void end(@Patch.Local("animalAnimationParent") AnimalAnimationRoots previous) {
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
