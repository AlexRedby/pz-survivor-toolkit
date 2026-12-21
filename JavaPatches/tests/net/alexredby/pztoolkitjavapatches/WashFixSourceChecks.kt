package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import java.util.Locale
import me.zed_0xff.zombie_buddy.PatchEngine
import se.krka.kahlua.j2se.J2SEPlatform
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.KahluaThread
import zombie.Lua.LuaManager
import zombie.ZomboidFileSystem

/** Compiles the reviewed Workshop files with the game's woven Reader entry point. */
object WashFixSourceChecks {
    @JvmStatic
    fun main(args: Array<String>) {
        val workshopVersion = workshopVersion()
        val cache = Path.of(System.getProperty("pz.test.cache"))
        val root = cache.resolve("mods/WashingMenusImproved")
        val version = root.resolve("42.15")
        Files.createDirectories(version)
        Files.createDirectories(root.resolve("common"))
        Files.writeString(root.resolve("common/mod.info"), "id=" + WashFixSource.MOD_ID + "\n")
        Files.copy(workshopVersion.resolve("mod.info"), version.resolve("mod.info"))

        val files = ZomboidFileSystem.instance
        files.setCacheDir(cache.toString())
        files.init()
        files.setModIdToDir(WashFixSource.MOD_ID, root.toString())
        files.getModIDs().add(WashFixSource.MOD_ID)
        check(WorkshopLuaSources.SUPPORTED) { "unsupported installed engine bytes" }
        LuaManager.platform = J2SEPlatform()
        LuaManager.env = LuaManager.platform.newEnvironment()
        LuaManager.thread = KahluaThread(LuaManager.platform, LuaManager.env)
        LuaManager.thread.debugOwnerThread = Thread.currentThread()
        PatchEngine.applyPatches(
            "net.alexredby.pztoolkitjavapatches",
            WashFixSourceChecks::class.java.classLoader,
        )

        for (target in listOf(WashFixSource.WASHING, WashFixSource.BANDAGES)) {
            val source = Files.readString(workshopVersion.resolve(target))
            val provider = version.resolve(target)
            Files.createDirectories(provider.parent)
            Files.writeString(provider, source)
            val foreign = cache.resolve("foreign").resolve(target)
            Files.createDirectories(foreign.parent)
            Files.writeString(foreign, source)
            checkSource(target, source, provider, foreign, files)
        }
        println("WASHFIX_SOURCE_CHECKS_PASS (reviewed Workshop files and woven compiler)")
    }

    private fun workshopVersion(): Path {
        val source = System.getenv("PZ_WASHFIX_SOURCE")
        if (!source.isNullOrBlank()) return Path.of(source)
        val workshop =
            System.getProperty("pz.test.workshop")
                ?: System.getenv("PZ_TEST_WORKSHOP")
                ?: error(
                    "Set PZ_WASHFIX_SOURCE to the 42.15 directory or PZ_TEST_WORKSHOP to the Workshop content root",
                )
        return Path.of(workshop).resolve("3460812542/mods/WashingMenusImproved/42.15")
    }

    // Expose just the local producer after digest verification. Both cases execute the
    // Workshop code that creates a transfer and handles its completion.
    private fun exercisePickup(target: String, original: String, corrected: String) {
        val thread = LuaManager.thread
        fun run(source: String): Any =
            thread.call(
                LuaCompiler.loadstring(source, "washfix-pickup-check", LuaManager.env),
                emptyArray<Any>(),
            ) ?: error("No fixture for $target")
        val fixture =
            Path.of(System.getProperty("pz.test.project"))
                .resolve(
                    "JavaPatches/tests/net/alexredby/pztoolkitjavapatches/WashFixSourceChecks.lua",
                )
        val checkPickup = run(Files.readString(fixture))
        val bandage = target == WashFixSource.BANDAGES
        fun producer(source: String): Any =
            run(
                if (bandage)
                    source.substringBeforeLast("return WMI_Clean") +
                        "return _queueWashItemsSequential"
                else source + "\nreturn onWashClothing3",
            )
        thread.call(checkPickup, arrayOf(producer(original), producer(corrected), bandage))
    }

    private fun checkSource(
        target: String,
        source: String,
        provider: Path,
        foreign: Path,
        files: ZomboidFileSystem,
    ) {
        val fixed = WashFixSource.transformSource(target, source)
        exercisePickup(target, source, fixed)
        check(fixed !== source && "wmiSelectedId" in fixed) { "$target was not corrected" }
        check("wmiBeforeInvIds" !in fixed && "wmiBeforeIds" !in fixed) {
            "$target retained an inventory snapshot"
        }
        val unknown = "$source\n-- different Workshop revision\n"
        check(WashFixSource.transformSource(target, unknown) === unknown) {
            "$target unknown revision changed"
        }

        val name = target.substringAfterLast('/')
        val key = target.lowercase(Locale.ROOT)
        files.activeFileMap[key] = provider.toString()
        val ordinary = LuaCompilerProbe.dump(source, name)
        val expected = LuaCompilerProbe.dump(fixed, name)
        val unknownPrototype = LuaCompilerProbe.dump(unknown, name)
        check(!ordinary.contentEquals(expected)) {
            "$target unscoped compile was already corrected"
        }

        fun scopedDump(text: String = source, afterBegin: () -> Unit = {}): ByteArray {
            val previous = WorkshopLuaSources.begin(target, true)
            try {
                afterBegin()
                return LuaCompilerProbe.dump(text, name)
            } finally {
                WorkshopLuaSources.end(previous)
            }
        }

        check(scopedDump().contentEquals(expected)) {
            "$target woven compiler did not correct the source"
        }
        check(scopedDump(unknown).contentEquals(unknownPrototype)) {
            "$target woven compiler changed an unknown revision"
        }

        try {
            val replaced = scopedDump { files.activeFileMap[key] = foreign.toString() }
            check(replaced.contentEquals(ordinary)) { "$target accepted a stale provider" }
            check(scopedDump().contentEquals(ordinary)) { "$target accepted a foreign provider" }
        } finally {
            files.activeFileMap[key] = provider.toString()
        }

        try {
            val disabled = scopedDump { files.getModIDs().remove(WashFixSource.MOD_ID) }
            check(disabled.contentEquals(ordinary)) { "$target accepted an inactive mod" }
            check(scopedDump().contentEquals(ordinary)) {
                "$target accepted a disabled mod at entry"
            }
        } finally {
            files.getModIDs().add(WashFixSource.MOD_ID)
        }
        check(scopedDump().contentEquals(expected)) {
            "$target replacement failed after restoring the mod"
        }
    }
}
