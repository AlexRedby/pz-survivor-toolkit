package net.alexredby.pztoolkitjavapatches.performance

import java.io.File
import java.nio.file.Files
import java.nio.file.InvalidPathException
import net.alexredby.pztoolkitjavapatches.BytecodeSupport
import zombie.GameWindow
import zombie.network.GameServer

/**
 * AnimationSet.Load enumerates state directories, then AnimState.Parse searches every game and mod
 * root again for each state. Remember only missing parents for this one synchronous load. The
 * native resolver owns root order, file selection, recursion, deduplication and overrides.
 */
internal class AnimalAnimationRoots private constructor(key: String) {
    private val setPath = "media/AnimSets/$key"
    private val prefix = "$setPath/"
    private val absent = HashSet<String>()

    // The file walker also runs during startup. Check the bytes only at first eligible animal use.
    private object Support {
        val supported =
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/advancedanimation/AnimationSet.class",
                "98212442e6bef4f11565ea2348ee28dcd851ef70cdebbf2779559e67075da464",
            ) &&
                BytecodeSupport.supports(
                    "zombie/core/skinnedmodel/advancedanimation/AnimState.class",
                    "24a10db6d34c457e56d8ebcf5ed1e42356d35400c3513422636e1672dfaa0fe0",
                ) &&
                BytecodeSupport.supports(
                    "zombie/ZomboidFileSystem.class",
                    "d0fd5f975bc3b94d1721bcd7f485c3e0068d1cdb66baf68d6dd2d18af37ee39d",
                )
    }

    companion object {
        private val animals =
            setOf(
                "buck",
                "chick",
                "cockerel",
                "cow",
                "cowcalf",
                "doe",
                "ewe",
                "fawn",
                "hen",
                "lamb",
                "mouse",
                "pig",
                "piglet",
                "rabbit",
                "rabkitten",
                "raccoon",
                "ram",
                "rat",
                "turkey",
                "turkeypoult",
            )
        private val active = ThreadLocal<AnimalAnimationRoots>()
        private var reported = false

        @JvmStatic
        fun enter(key: String?): AnimalAnimationRoots? {
            val previous = active.get()
            if (
                key != null &&
                    key in animals &&
                    Thread.currentThread() === GameWindow.gameThread &&
                    !GameServer.server &&
                    Support.supported
            ) {
                active.set(AnimalAnimationRoots(key))
            } else {
                // Even an unrecognized nested load must use its own discovery.
                active.remove()
            }
            return previous
        }

        @JvmStatic
        fun leave(previous: AnimalAnimationRoots?) {
            if (previous == null) active.remove() else active.set(previous)
        }

        fun skip(root: File?, path: String?, recursive: Boolean): Boolean {
            if (root == null || path == null || !path.startsWith("media/AnimSets/")) return false
            val scope = active.get() ?: return false
            if (recursive) {
                val start = scope.prefix.length
                return path.startsWith(scope.prefix) &&
                    path.length > start &&
                    path.indexOf('/', start) < 0 &&
                    path.indexOf('\\', start) < 0 &&
                    !path.endsWith("/.") &&
                    !path.endsWith("/..") &&
                    root.path in scope.absent
            }
            if (path != scope.setPath) return false
            try {
                // isDirectory() also returns false for I/O errors. Keep only a definite absence.
                if (Files.notExists(File(root, path).toPath())) {
                    scope.absent.add(root.path)
                    return true
                }
            } catch (_: InvalidPathException) {
                // Let the original java.io.File walk decide.
            } catch (_: SecurityException) {
                // Let the original java.io.File walk decide.
            }
            scope.absent.remove(root.path)
            return false
        }

        @JvmStatic
        fun walk(root: File?, path: String?, recursive: Boolean): Boolean {
            if (!skip(root, path, recursive)) return false
            if (recursive && !reported) {
                reported = true
                System.out.println("[PZToolkitJavaPatches] Animal animation root filter active")
            }
            return true
        }
    }
}
