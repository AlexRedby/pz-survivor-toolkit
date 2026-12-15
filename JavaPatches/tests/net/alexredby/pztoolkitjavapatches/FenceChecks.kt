package net.alexredby.pztoolkitjavapatches

import java.io.ByteArrayOutputStream
import java.nio.file.Files
import java.nio.file.Path
import se.krka.kahlua.j2se.KahluaTableImpl
import zombie.ZomboidFileSystem
import zombie.debug.DebugLog
import zombie.debug.DebugType
import zombie.debug.LogSeverity
import zombie.iso.BrokenFences
import zombie.iso.IsoWorld
import zombie.iso.sprite.IsoSpriteManager
import zombie.network.GameServer
import zombie.scripting.ScriptManager

object FenceChecks {
    private fun table() = KahluaTableImpl(LinkedHashMap<Any, Any>())

    private fun stockFences(): KahluaTableImpl {
        // Sound validation iterates the registered names independently of the debris lists.
        val entries = table()
        val source = Files.readString(Path.of("media/lua/server/Items/BrokenFences.lua"))
        val row = Regex("""^tiles\["([^"]+)"\] = \{""", RegexOption.MULTILINE)
        for (match in row.findAll(source)) entries.rawset(match.groupValues[1], table())
        check(entries.size() == 42) { "Stock fence definitions changed" }
        return entries
    }

    private fun loadNativeTiles() {
        val files =
            linkedMapOf(
                "newtiledefinitions.tiles" to 1,
                "tiledefinitions_erosion.tiles" to 2,
                "tiledefinitions_overlays.tiles" to 4,
                "tiledefinitions_b42chunkcaching.tiles" to 5,
                "tiledefinitions_noiseworks.patch.tiles" to -1,
                "jumbo_trees_big.tiles" to 6,
                "jumbo_trees.tiles" to 8,
            )
        val world = IsoWorld.instance
        val manager = IsoSpriteManager.instance
        for ((file, id) in files) {
            world.LoadTileDefinitionsPropertyStrings(manager, "media/tile_definitions/$file", id)
        }
        for (name in listOf("SetCustomPropertyValues", "GenerateTilePropertyLookupTables")) {
            IsoWorld::class.java.getDeclaredMethod(name).apply { isAccessible = true }.invoke(world)
        }
        for ((file, id) in files) {
            world.LoadTileDefinitions(manager, "media/tile_definitions/$file", id)
        }
        ScriptManager.instance.PostTileDefinitions()
    }

    @JvmStatic
    fun main(args: Array<String>) {
        ZomboidFileSystem.instance.setCacheDir(System.getProperty("pz.test.cache"))
        GameServer.server = true
        val fences = BrokenFences.getInstance()
        val logger = DebugLog.getInstance()
        val log = ByteArrayOutputStream()
        val missing = "Missing ThumpSound for breakable object"
        DebugType.Sound.setLogSeverity(LogSeverity.Error)
        logger.setStdOut(log)
        logger.setStdErr(log)
        try {
            fences.addBrokenTiles(stockFences())
            check(missing !in log.toString()) { "Validation ran before tile loading: $log" }
            loadNativeTiles()
            fences.onTileDefinitionsLoaded()
            check(missing !in log.toString()) { "Stock fence sound missing: $log" }

            val sprites = IsoSpriteManager.instance.namedMap
            for (name in listOf("carpentry_02_48", "carpentry_02_49")) {
                val sprite = checkNotNull(sprites[name]) { "Missing stock sprite $name" }
                check(sprite.getProperty("FenceTypeLow") == "Wood") { "Wrong material on $name" }
                check(sprite.getProperty("ThumpSound") == "ZombieThumpWood") { "Wrong sound on $name" }
            }

            // A real omission must still be reported, even on a fence with FenceTypeLow.
            log.reset()
            sprites.getValue("carpentry_02_48").getProperties().unset("ThumpSound")
            fences.onTileDefinitionsLoaded()
            check("$missing carpentry_02_48" in log.toString()) { "Lost native sound diagnostic: $log" }
        } finally {
            logger.setStdOut(System.out)
            logger.setStdErr(System.err)
        }
        println("FENCE_CHECKS_PASS (native deferred validation, stock wood metadata, missing sound diagnostic)")
    }
}
