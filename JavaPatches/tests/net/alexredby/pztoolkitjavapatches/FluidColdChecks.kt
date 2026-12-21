package net.alexredby.pztoolkitjavapatches

import java.io.ByteArrayOutputStream
import java.lang.instrument.Instrumentation
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import me.zed_0xff.zombie_buddy.PatchEngine
import zombie.debug.DebugLog
import zombie.debug.DebugType
import zombie.debug.LogSeverity

object FluidColdChecks {
    private fun loaded(className: String): Boolean {
        val instrumentation =
            Accessor.tryGet<Instrumentation>(Loader::class.java, "g_instrumentation", null)
                ?: throw AssertionError("native agent instrumentation unavailable")
        return instrumentation.allLoadedClasses.any { it.name == className }
    }

    @JvmStatic
    fun main(args: Array<String>) {
        zombie.ZomboidFileSystem.instance.setCacheDir(System.getProperty("pz.test.cache"))
        val fluidParser = "zombie.scripting.entity.components.fluids.FluidContainerScript"
        val animalCommand = "zombie.network.packets.character.AnimalCommandPacket"
        val luaGlobals = "zombie.Lua.LuaManager\$GlobalObject"
        FluidChecks.require(!loaded(fluidParser), "cold check started with fluid parser loaded")
        FluidChecks.require(!loaded(luaGlobals), "cold check started with Lua globals loaded")
        FluidChecks.require(!loaded(animalCommand), "cold check started with animal command loaded")
        Main.main(emptyArray())
        FluidChecks.require(loaded(fluidParser), "mod entry point did not preload fluid parser")
        // A recursive load while ZombieBuddy transforms other targets can leave the hand-feed
        // notification without advice, even when ZombieBuddy later reports warming this class.
        FluidChecks.require(
            loaded(luaGlobals),
            "mod entry point did not preload hand-feed notification target",
        )
        FluidChecks.require(
            loaded(animalCommand),
            "mod entry point did not preload hand-feed replay target",
        )
        PatchEngine.applyPatches(
            "net.alexredby.pztoolkitjavapatches",
            FluidColdChecks::class.java.classLoader,
        )
        val logger = DebugLog.getInstance()
        val log = ByteArrayOutputStream()
        DebugType.General.setLogSeverity(LogSeverity.Error)
        logger.setStdOut(log)
        logger.setStdErr(log)
        try {
            FluidChecks.require(
                FluidChecks.load(FluidChecks.nativeBlock("Large Bucket"))[0] == "LargeBucket",
                "cold bucket name changed",
            )
            FluidChecks.require(
                FluidChecks.load(FluidChecks.nativeBlock("Fuel Pump"))[0] == "FuelPump",
                "cold pump name changed",
            )
            FluidChecks.require(
                "Sanitizing container name" !in log.toString(),
                "cold loader missed fluid advice: $log",
            )
        } finally {
            logger.setStdOut(System.out)
            logger.setStdErr(System.err)
        }
        println(
            "FLUID_COLD_CHECKS_PASS (unloaded parser, mod entry point, hand-feed notification and replay ready before patch registration, actual loader advice, native asset blocks, zero fluid validation errors)",
        )
    }
}
