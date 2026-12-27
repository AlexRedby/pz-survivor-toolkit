package net.alexredby.pztoolkitjavapatches

import java.io.StringReader
import java.nio.file.Files
import java.nio.file.Path
import java.util.Locale
import me.zed_0xff.zombie_buddy.Exposer
import me.zed_0xff.zombie_buddy.PatchEngine
import net.alexredby.pztoolkitjavapatches.GridScanSource.Target
import net.alexredby.pztoolkitjavapatches.performance.GridScan
import se.krka.kahlua.converter.KahluaConverterManager
import se.krka.kahlua.j2se.J2SEPlatform
import se.krka.kahlua.vm.KahluaThread
import sun.misc.Unsafe
import zombie.Lua.KahluaNumberConverter
import zombie.Lua.LuaManager
import zombie.ZomboidFileSystem
import zombie.characters.IsoPlayer
import zombie.iso.IsoCell
import zombie.iso.IsoChunk
import zombie.iso.IsoChunkMap
import zombie.iso.IsoGridSquare
import zombie.iso.IsoObject
import zombie.iso.objects.IsoGenerator
import zombie.iso.sprite.IsoSprite
import zombie.network.GameServer

/** Explicit check against the selected, unmodified Workshop inputs. */
object GridScanChecks {
    private fun provider(workshop: Path, target: Target, relative: String) {
        val original = Files.readString(workshop.resolve(relative).resolve(target.path))
        val reviewed = checkNotNull(target.transform(original))
        check(
            reviewed != original &&
                reviewed.lineSequence().count() == original.lineSequence().count(),
        ) {
            "source drift $target"
        }
        val other = original + "\n"
        check(target.transform(other) === other && target.transform(reviewed) === reviewed) {
            "unexpected rewrite"
        }

        val files = ZomboidFileSystem.instance
        val mod = Path.of(System.getProperty("pz.test.cache"), "mods", target.mod)
        val version = mod.resolve("42")
        val selected = version.resolve(target.path)
        Files.createDirectories(selected.parent)
        Files.createDirectories(mod.resolve("common"))
        Files.writeString(mod.resolve("common/mod.info"), "id=" + target.mod + "\n")
        Files.writeString(version.resolve("mod.info"), "id=" + target.mod + "\nmodversion=test\n")
        Files.writeString(selected, original)
        files.setModIdToDir(target.mod, mod.toString())
        val key = target.path.lowercase(Locale.ROOT)
        files.activeFileMap[key] = selected.toString()
        check(!GridScanSource.ownsSource(target.path)) { "inactive owner" }
        files.getModIDs().add(target.mod)
        val name = selected.fileName.toString()
        check(target.ready() && GridScanSource.ownsSource(target.path)) {
            "missing provider or bridge $target"
        }

        val expected = LuaCompilerProbe.dump(reviewed, name)
        val vanilla = LuaCompilerProbe.dump(original, name)
        check(!expected.contentEquals(vanilla)) { "no change $target" }
        val scope = GridScanSource.begin(target.path)
        try {
            val nested = GridScanSource.begin("other.lua")
            try {
                val untouched = StringReader(original)
                check(GridScanSource.input(untouched, name) === untouched) {
                    "nested reader stolen"
                }
            } finally {
                GridScanSource.end(nested)
            }
            check(LuaCompilerProbe.dump(original, name).contentEquals(expected)) {
                "woven input $target"
            }
            check(LuaCompilerProbe.dump(original, name).contentEquals(vanilla)) {
                "reader scope reused"
            }
        } finally {
            GridScanSource.end(scope)
        }
        check(LuaCompilerProbe.dump(original, name).contentEquals(vanilla)) { "scope leaked" }

        val physicalScope = GridScanSource.begin(selected.toString())
        try {
            files.activeFileMap[key] = version.resolve("mod.info").toString()
            val untouched = StringReader(original)
            check(GridScanSource.input(untouched, name) === untouched) { "changed provider" }
        } finally {
            files.activeFileMap[key] = selected.toString()
            GridScanSource.end(physicalScope)
        }
        GameServer.server = true
        try {
            check(!GridScanSource.ownsSource(target.path)) { "server accepted $target" }
        } finally {
            GameServer.server = false
        }
    }

    private fun squares() {
        val square = IsoGridSquare(null, null, 0, 0, 0)
        val obj = IsoObject()
        square.getObjects().add(obj)
        obj.sprite = IsoSprite()
        obj.sprite.setName("floors_interior_tilesandwood_01_40")
        val instanceOf = LuaManager.env.rawget("instanceof")
        check(
            GridScan.emptyPump(square) &&
                GridScan.emptyModData(square) &&
                GridScan.emptyGenerators(square, instanceOf),
        ) {
            "ordinary floor"
        }
        for (family in listOf("fossoil", "gas2go")) {
            for (index in 12..15) {
                obj.sprite.setName("location_shop_" + family + "_01_" + index)
                check(!GridScan.emptyPump(square)) { "late pump $family$index" }
            }
        }
        obj.table = LuaManager.platform.newTable()
        obj.table.rawset("canBeWaterPiped", false)
        check(!GridScan.emptyModData(square)) { "plumbed object" }
        check(!GridScan.emptyGenerators(square, null)) { "changed instanceof" }
        square.getObjects().add(IsoGenerator(null))
        check(!GridScan.emptyGenerators(square, instanceOf)) { "late generator" }
        check(GridScan.pumpSquares(null, 24.0, 24.0, 0.0) == null) { "unknown cell" }
    }

    // Do not run the cell constructor here. It starts the world's background recycler.
    private fun box() {
        val access = Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible = true }
        val unsafe = access.get(null) as Unsafe
        val cell = unsafe.allocateInstance(IsoCell::class.java) as IsoCell
        val map = unsafe.allocateInstance(IsoChunkMap::class.java) as IsoChunkMap
        val maps = IsoCell::class.java.getDeclaredField("chunkMap").apply { isAccessible = true }
        maps.set(cell, arrayOf(map))
        val chunks = arrayOfNulls<IsoChunk>(8 * 8)
        val active =
            IsoChunkMap::class.java.getDeclaredField("chunksSwapB").apply { isAccessible = true }
        active.set(map, chunks)
        val width = IsoChunkMap.chunkGridWidth
        val tiles = IsoChunkMap.chunkWidthInTiles
        val players = IsoPlayer.numPlayers
        try {
            IsoChunkMap.chunkGridWidth = 8
            IsoChunkMap.chunkWidthInTiles = 64
            IsoPlayer.numPlayers = 1
            for (index in chunks.indices) {
                val chunk = unsafe.allocateInstance(IsoChunk::class.java) as IsoChunk
                chunks[index] = chunk
                chunk.loaded = true
                chunk.squares = Array(1) { arrayOfNulls<IsoGridSquare>(64) }
            }
            val first = pump(chunks, 8, 39)
            val second = pump(chunks, 9, 8)
            val edge = pump(chunks, 40, 40)
            val beyond = pump(chunks, 41, 40)
            check(listOf(first, second, edge) == GridScan.pumpSquares(cell, 24.625, 24.25, 0.0)) {
                "fractional center, x-major order and closed radius"
            }
            edge.getObjects().clear()
            check(listOf(second, beyond) == GridScan.pumpSquares(cell, 25.0, 24.25, 0.0)) {
                "moving center and removed objects"
            }
            val late = pump(chunks, 40, 40)
            check(listOf(second, late, beyond) == GridScan.pumpSquares(cell, 25.0, 24.25, 0.0)) {
                "reloaded square"
            }
            check(
                GridScan.pumpSquares(cell, Double.NaN, 24.0, 0.0) == null &&
                    GridScan.pumpSquares(cell, 24.0, 24.0, -1.0) == null,
            ) {
                "uncertain center"
            }
        } finally {
            IsoChunkMap.chunkGridWidth = width
            IsoChunkMap.chunkWidthInTiles = tiles
            IsoPlayer.numPlayers = players
        }
    }

    private fun pump(chunks: Array<IsoChunk?>, x: Int, y: Int): IsoGridSquare {
        val square = IsoGridSquare(null, null, x, y, 0)
        checkNotNull(chunks[(y / 8) * 8 + x / 8]).squares[0][(y % 8) * 8 + x % 8] = square
        val pump = IsoObject()
        pump.sprite = IsoSprite()
        pump.sprite.setName("location_shop_fossoil_01_12")
        square.getObjects().add(pump)
        return square
    }

    @JvmStatic
    fun main(args: Array<String>) {
        val root = System.getenv("PZ_TEST_WORKSHOP")
        check(!root.isNullOrBlank()) { "Set PZ_TEST_WORKSHOP to the Workshop content root" }
        val files = ZomboidFileSystem.instance
        files.setCacheDir(System.getProperty("pz.test.cache"))
        files.init()
        PatchEngine.applyPatches(
            "net.alexredby.pztoolkitjavapatches",
            GridScanChecks::class.java.classLoader,
        )
        LuaManager.platform = J2SEPlatform()
        LuaManager.env = LuaManager.platform.newEnvironment()
        val converters = KahluaConverterManager()
        KahluaNumberConverter.install(converters)
        val exposer = LuaManager.Exposer(converters, LuaManager.platform, LuaManager.env)
        LuaManager.exposer = exposer
        exposer.exposeGlobalClassFunction(
            LuaManager.env,
            LuaManager.GlobalObject::class.java,
            LuaManager.GlobalObject::class
                .java
                .getMethod("instof", Any::class.java, String::class.java),
            "instanceof",
        )
        exposer.typeMap["IsoGenerator"] = IsoGenerator::class.java
        Exposer.afterExposeAll()
        LuaManager.thread = KahluaThread(LuaManager.platform, LuaManager.env)
        LuaManager.thread.debugOwnerThread = Thread.currentThread()
        files.getModIDs().add("PZToolkitJavaPatches")
        val workshop = Path.of(root)
        provider(workshop, Target.PUMP, "3755993986/mods/GasPumpIndicator/42")
        provider(workshop, Target.GENERATOR, "3576056135/mods/Better Generator Info/42.23")
        provider(workshop, Target.WATER, "3764655475/mods/PlumbedSinkMainsFix/42")
        squares()
        box()
        println("GRID_SCAN_CHECKS_PASS")
    }
}
