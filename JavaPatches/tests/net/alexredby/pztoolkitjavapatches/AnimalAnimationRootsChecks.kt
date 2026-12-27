package net.alexredby.pztoolkitjavapatches

import java.io.File
import java.io.FileFilter
import java.lang.instrument.Instrumentation
import java.nio.file.Files
import java.nio.file.Path
import java.util.Locale
import java.util.concurrent.FutureTask
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import me.zed_0xff.zombie_buddy.Patch
import me.zed_0xff.zombie_buddy.PatchEngine
import net.alexredby.pztoolkitjavapatches.performance.AnimalAnimationRoots
import zombie.GameWindow
import zombie.ZomboidFileSystem
import zombie.asset.AssetManagers
import zombie.core.skinnedmodel.advancedanimation.AnimNodeAsset
import zombie.core.skinnedmodel.advancedanimation.AnimNodeAssetManager
import zombie.core.skinnedmodel.advancedanimation.AnimationSet
import zombie.network.GameClient
import zombie.network.GameServer

/** Probe the woven resolver on real game assets and isolated common/versioned mod roots. */
object AnimalAnimationRootsChecks {
    private const val PARENT = "media/AnimSets/cow"
    private const val STATE = "$PARENT/idle"
    private val interruption = RuntimeException("aborted parse")
    private var missing: File? = null
    private var hits = 0
    private var interrupt = false

    @Patch(
        className = "zombie.ZomboidFileSystem",
        methodName = "resolveAllFiles",
        strictMatch = true,
    )
    object Observe {
        @JvmStatic
        @Patch.OnEnter
        @Suppress("UNUSED_PARAMETER")
        fun begin(
            @Patch.Argument(0) path: String?,
            @Patch.Argument(1) filter: FileFilter?,
            @Patch.Argument(2) recursive: Boolean,
        ) {
            AnimalAnimationRootsChecks.observe(path)
        }
    }

    @JvmStatic
    fun observe(path: String?) {
        if (!AnimalAnimationRoots.skip(missing, path, true)) return
        hits++
        if (interrupt) throw interruption
    }

    private fun mod(cache: Path, id: String): Path {
        val root = cache.resolve("mods").resolve(id)
        for (layer in listOf("common", "42")) {
            val dir = Files.createDirectories(root.resolve(layer))
            Files.writeString(dir.resolve("mod.info"), "name=$id\nid=$id\nmodversion=test\n")
        }
        val files = ZomboidFileSystem.instance
        files.setModIdToDir(id, root.toString())
        files.modIDs.add(id)
        return root
    }

    private fun writeNode(root: Path, relative: String, name: String) {
        val key = "$PARENT/$relative.xml"
        val path = root.resolve(key)
        Files.createDirectories(path.parent)
        Files.writeString(
            path,
            "<animNode><m_Name>$name</m_Name><m_AnimName>Cow_Idle01</m_AnimName></animNode>",
        )
        ZomboidFileSystem.instance.activeFileMap[key.lowercase(Locale.ROOT)] = path.toString()
    }

    private fun load(eligible: Boolean): List<String> {
        hits = 0
        val set = AnimationSet.GetAnimationSet("cow", true)
        check((hits != 0) == eligible) { "wrong woven scope $hits" }
        check(!AnimalAnimationRoots.skip(missing, STATE, true)) { "leaked after load" }
        check(AnimationSet.GetAnimationSet("cow", false) === set) { "changed native set cache" }
        val result = ArrayList<String>()
        for ((key, state) in set.states) {
            check(state.set === set) { "state owner" }
            result.add(key)
            for (node in state.nodes) {
                check(node.parentState === state) { "node owner" }
                result.add("$key/" + node.name + "/" + node.animName)
            }
        }
        return result
    }

    private fun scope() {
        val outer = AnimalAnimationRoots.enter("cow")
        try {
            check(AnimalAnimationRoots.skip(missing, PARENT, false)) { "no negative parent" }
            check(!AnimalAnimationRoots.skip(missing, STATE, false)) { "wrong walk kind" }
            for (path in
                listOf(
                    PARENT,
                    "$PARENT" + "calf/idle",
                    "$STATE/nested",
                    "$PARENT/../other",
                    "$PARENT/..",
                    "$PARENT/idle\\nested",
                    "media/AnimSets/Cow/idle",
                )) {
                check(!AnimalAnimationRoots.skip(missing, path, true)) { "foreign path $path" }
            }
            check(!AnimalAnimationRoots.skip(File("bad\u0000root"), PARENT, false)) {
                "invalid path"
            }
            for (key in listOf("zombie", "cow", "cowcalf", "Cow", "custom")) {
                val nested = AnimalAnimationRoots.enter(key)
                try {
                    check(!AnimalAnimationRoots.skip(missing, STATE, true)) {
                        "inherited scope $key"
                    }
                } finally {
                    AnimalAnimationRoots.leave(nested)
                }
            }
            val worker =
                FutureTask<Boolean> {
                    if (AnimalAnimationRoots.skip(missing, STATE, true)) return@FutureTask true
                    val before = AnimalAnimationRoots.enter("cow")
                    try {
                        AnimalAnimationRoots.skip(missing, PARENT, false)
                    } finally {
                        AnimalAnimationRoots.leave(before)
                    }
                }
            Thread(worker).start()
            check(!worker.get()) { "worker inherited or opened scope" }
            check(AnimalAnimationRoots.skip(missing, STATE, true)) { "lost outer scope" }
        } finally {
            AnimalAnimationRoots.leave(outer)
        }
    }

    @JvmStatic
    fun main(args: Array<String>) {
        val cache = Path.of(System.getProperty("pz.test.cache"))
        val files = ZomboidFileSystem.instance
        files.setCacheDir(cache.toString())
        files.init()
        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches", javaClass.classLoader)
        // Direct first use here can pass even if the game first loads the class during another
        // class transformation. Check the actual warm-up before the fixture first uses the class.
        val agent =
            checkNotNull(
                Accessor.tryGet<Instrumentation>(Loader::class.java, "g_instrumentation", null),
            )
        check(
            agent.allLoadedClasses.any {
                it.name == "zombie.core.skinnedmodel.advancedanimation.AnimationSet"
            },
        ) {
            "AnimationSet was not loaded during patch installation"
        }

        GameWindow.gameThread = Thread.currentThread()
        AnimNodeAssetManager.instance.create(AnimNodeAsset.ASSET_TYPE, AssetManagers(null))
        val active = mod(cache, "AnimalProvider")
        val late = mod(cache, "AnimalInitiallyEmpty").resolve("42")
        missing = late.toFile()
        writeNode(active.resolve("common"), "idle/more", "shadowed")
        writeNode(active.resolve("common"), "extra/nested/test", "nested")
        writeNode(active.resolve("42"), "idle/more", "winning")
        writeNode(active.resolve("42"), "versioned/test", "versioned")
        scope()

        GameServer.server = true
        val original = load(false)
        check(
            "idle/winning/Cow_Idle01" in original &&
                "idle/shadowed/Cow_Idle01" !in original &&
                "extra/nested/Cow_Idle01" in original &&
                "versioned/versioned/Cow_Idle01" in original,
        ) {
            "native fixture did not resolve overrides $original"
        }

        GameServer.server = false
        AnimationSet.Reset()
        check(original == load(true)) { "changed SP output or node order" }
        GameClient.client = true
        check(original == load(true)) { "changed client output or node order" }

        interrupt = true
        try {
            AnimationSet().Load("cow")
            throw AssertionError("parse interruption missed")
        } catch (error: RuntimeException) {
            if (error !== interruption) throw error
        } finally {
            interrupt = false
        }
        check(!AnimalAnimationRoots.skip(missing, STATE, true)) { "leaked on exception" }

        writeNode(late, "idle/more", "replacement")
        writeNode(late, "late/test", "newState")
        missing = late.parent.resolve("common").toFile()
        val refreshed = load(true)
        check(
            "idle/replacement/Cow_Idle01" in refreshed && "late/newState/Cow_Idle01" in refreshed,
        ) {
            "stale after forced load"
        }
        AnimationSet.Reset()
        check(refreshed == load(true)) { "stale after reset" }
        println("ANIMAL_ANIMATION_ROOTS_PASS")
    }
}
