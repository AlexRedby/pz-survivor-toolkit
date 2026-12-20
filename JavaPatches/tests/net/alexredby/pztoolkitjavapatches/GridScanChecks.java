package net.alexredby.pztoolkitjavapatches;

import java.io.ByteArrayOutputStream;
import java.io.StringReader;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import me.zed_0xff.zombie_buddy.Exposer;
import me.zed_0xff.zombie_buddy.PatchEngine;
import net.alexredby.pztoolkitjavapatches.GridScanSource.Target;
import se.krka.kahlua.converter.KahluaConverterManager;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.KahluaThread;
import sun.misc.Unsafe;
import zombie.Lua.KahluaNumberConverter;
import zombie.Lua.LuaManager;
import zombie.ZomboidFileSystem;
import zombie.characters.IsoPlayer;
import zombie.iso.IsoCell;
import zombie.iso.IsoChunk;
import zombie.iso.IsoChunkMap;
import zombie.iso.IsoGridSquare;
import zombie.iso.IsoObject;
import zombie.iso.objects.IsoGenerator;
import zombie.iso.sprite.IsoSprite;
import zombie.network.GameServer;

/** Explicit check against the selected, unmodified Workshop inputs. */
public final class GridScanChecks {
    private static void check(boolean pass, String message) {
        if (!pass) throw new AssertionError(message);
    }

    private static byte[] compiled(String source, String name) throws Exception {
        var bytes = new ByteArrayOutputStream();
        LuaCompiler.loadis(new StringReader(source), name, LuaManager.env, ChunkOrigin.NONE).prototype.dump(bytes);
        return bytes.toByteArray();
    }

    private static void provider(Path workshop, Target target, String relative) throws Exception {
        String original = Files.readString(workshop.resolve(relative).resolve(target.path));
        String reviewed = target.transform(original);
        check(reviewed != original && reviewed.lines().count() == original.lines().count(), "source drift " + target);
        String other = original + "\n";
        check(target.transform(other) == other && target.transform(reviewed) == reviewed, "unexpected rewrite");
        var files = ZomboidFileSystem.instance;
        var mod = Path.of(System.getProperty("pz.test.cache"), "mods", target.mod);
        var version = mod.resolve("42");
        var selected = version.resolve(target.path);
        Files.createDirectories(selected.getParent());
        Files.createDirectories(mod.resolve("common"));
        Files.writeString(mod.resolve("common/mod.info"), "id=" + target.mod + "\n");
        Files.writeString(version.resolve("mod.info"), "id=" + target.mod + "\nmodversion=test\n");
        Files.writeString(selected, original);
        files.setModIdToDir(target.mod, mod.toString());
        String key = target.path.toLowerCase(Locale.ROOT);
        files.activeFileMap.put(key, selected.toString());
        check(GridScanSource.candidate(target.path) == null, "inactive owner");
        files.getModIDs().add(target.mod);
        String name = selected.getFileName().toString();
        check(target.ready() && GridScanSource.candidate(target.path) != null, "missing provider or bridge " + target);
        var expected = compiled(reviewed, name);
        var vanilla = compiled(original, name);
        check(!Arrays.equals(expected, vanilla), "no change " + target);
        var scope = GridScanSource.begin(target.path);
        try {
            var nested = GridScanSource.begin("other.lua");
            try {
                var untouched = new StringReader(original);
                check(GridScanSource.input(untouched, name) == untouched, "nested reader stolen");
            } finally {
                GridScanSource.end(nested);
            }
            check(Arrays.equals(compiled(original, name), expected), "woven input " + target);
            check(Arrays.equals(compiled(original, name), vanilla), "reader scope reused");
        } finally {
            GridScanSource.end(scope);
        }
        check(Arrays.equals(compiled(original, name), vanilla), "scope leaked");
        scope = GridScanSource.begin(selected.toString());
        try {
            files.activeFileMap.put(key, version.resolve("mod.info").toString());
            var untouched = new StringReader(original);
            check(GridScanSource.input(untouched, name) == untouched, "changed provider");
        } finally {
            files.activeFileMap.put(key, selected.toString());
            GridScanSource.end(scope);
        }
        GameServer.server = true;
        try {
            check(GridScanSource.candidate(target.path) == null, "server accepted " + target);
        } finally {
            GameServer.server = false;
        }
    }

    private static void squares() {
        var square = new IsoGridSquare(null, null, 0, 0, 0);
        var object = new IsoObject();
        square.getObjects().add(object);
        object.sprite = new IsoSprite();
        object.sprite.setName("floors_interior_tilesandwood_01_40");
        Object instanceOf = LuaManager.env.rawget("instanceof");
        check(GridScan.emptyPump(square) && GridScan.emptyModData(square)
            && GridScan.emptyGenerators(square, instanceOf), "ordinary floor");
        for (String family : new String[]{"fossoil", "gas2go"}) {
            for (int i = 12; i <= 15; i++) {
                object.sprite.setName("location_shop_" + family + "_01_" + i);
                check(!GridScan.emptyPump(square), "late pump " + family + i);
            }
        }
        object.table = LuaManager.platform.newTable();
        object.table.rawset("canBeWaterPiped", false);
        check(!GridScan.emptyModData(square), "plumbed object");
        check(!GridScan.emptyGenerators(square, null), "changed instanceof");
        square.getObjects().add(new IsoGenerator(null));
        check(!GridScan.emptyGenerators(square, instanceOf), "late generator");
        check(GridScan.pumpSquares(null, 24., 24., 0.) == null, "unknown cell");
    }

    // Do not run the cell constructor here. It starts the world's background recycler.
    private static void box() throws Exception {
        var access = Unsafe.class.getDeclaredField("theUnsafe");
        access.setAccessible(true);
        var unsafe = (Unsafe) access.get(null);
        var cell = (IsoCell) unsafe.allocateInstance(IsoCell.class);
        var map = (IsoChunkMap) unsafe.allocateInstance(IsoChunkMap.class);
        var maps = IsoCell.class.getDeclaredField("chunkMap");
        maps.setAccessible(true);
        maps.set(cell, new IsoChunkMap[]{map});
        var chunks = new IsoChunk[8 * 8];
        var active = IsoChunkMap.class.getDeclaredField("chunksSwapB");
        active.setAccessible(true);
        active.set(map, chunks);
        int width = IsoChunkMap.chunkGridWidth, tiles = IsoChunkMap.chunkWidthInTiles, players = IsoPlayer.numPlayers;
        try {
            IsoChunkMap.chunkGridWidth = 8;
            IsoChunkMap.chunkWidthInTiles = 64;
            IsoPlayer.numPlayers = 1;
            for (int i = 0; i < chunks.length; i++) {
                var chunk = chunks[i] = (IsoChunk) unsafe.allocateInstance(IsoChunk.class);
                chunk.loaded = true;
                chunk.squares = new IsoGridSquare[1][64];
            }
            var first = pump(chunks, 8, 39);
            var second = pump(chunks, 9, 8);
            var edge = pump(chunks, 40, 40);
            var beyond = pump(chunks, 41, 40);
            check(List.of(first, second, edge).equals(GridScan.pumpSquares(cell, 24.625, 24.25, 0.)),
                "fractional center, x-major order and closed radius");
            edge.getObjects().clear();
            check(List.of(second, beyond).equals(GridScan.pumpSquares(cell, 25., 24.25, 0.)),
                "moving center and removed objects");
            var late = pump(chunks, 40, 40);
            check(List.of(second, late, beyond).equals(GridScan.pumpSquares(cell, 25., 24.25, 0.)),
                "reloaded square");
            check(GridScan.pumpSquares(cell, Double.NaN, 24., 0.) == null
                && GridScan.pumpSquares(cell, 24., 24., -1.) == null, "uncertain center");
        } finally {
            IsoChunkMap.chunkGridWidth = width;
            IsoChunkMap.chunkWidthInTiles = tiles;
            IsoPlayer.numPlayers = players;
        }
    }

    private static IsoGridSquare pump(IsoChunk[] chunks, int x, int y) {
        var square = new IsoGridSquare(null, null, x, y, 0);
        chunks[(y / 8) * 8 + x / 8].squares[0][(y % 8) * 8 + x % 8] = square;
        var pump = new IsoObject();
        pump.sprite = new IsoSprite();
        pump.sprite.setName("location_shop_fossoil_01_12");
        square.getObjects().add(pump);
        return square;
    }

    public static void main(String[] args) throws Exception {
        String root = System.getenv("PZ_TEST_WORKSHOP");
        check(root != null && !root.isBlank(), "Set PZ_TEST_WORKSHOP to the Workshop content root");
        var files = ZomboidFileSystem.instance;
        files.setCacheDir(System.getProperty("pz.test.cache"));
        files.init();
        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches", GridScanChecks.class.getClassLoader());
        LuaManager.platform = new J2SEPlatform();
        LuaManager.env = LuaManager.platform.newEnvironment();
        var converters = new KahluaConverterManager();
        KahluaNumberConverter.install(converters);
        var exposer = LuaManager.exposer = new LuaManager.Exposer(converters, LuaManager.platform, LuaManager.env);
        exposer.exposeGlobalClassFunction(LuaManager.env, LuaManager.GlobalObject.class,
            LuaManager.GlobalObject.class.getMethod("instof", Object.class, String.class), "instanceof");
        exposer.typeMap.put("IsoGenerator", IsoGenerator.class);
        Exposer.afterExposeAll();
        LuaManager.thread = new KahluaThread(LuaManager.platform, LuaManager.env);
        LuaManager.thread.debugOwnerThread = Thread.currentThread();
        files.getModIDs().add("PZToolkitJavaPatches");
        var workshop = Path.of(root);
        provider(workshop, Target.PUMP, "3755993986/mods/GasPumpIndicator/42");
        provider(workshop, Target.GENERATOR, "3576056135/mods/Better Generator Info/42.23");
        provider(workshop, Target.WATER, "3764655475/mods/PlumbedSinkMainsFix/42");
        squares();
        box();
        System.out.println("GRID_SCAN_CHECKS_PASS");
    }
}
