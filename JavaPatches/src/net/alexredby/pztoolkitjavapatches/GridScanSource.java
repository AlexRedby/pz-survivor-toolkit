package net.alexredby.pztoolkitjavapatches;

import java.io.IOException;
import java.io.Reader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import me.zed_0xff.zombie_buddy.Patch;
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Scope;
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Source;
import zombie.Lua.LuaManager;
import zombie.ZomboidFileSystem;
import zombie.gameStates.ChooseGameInfo;
import zombie.network.GameServer;

/** Preserve each private closure, event position and source line. Never edit Workshop files. */
public final class GridScanSource {
    private static final boolean SUPPORTED = CompilerLoadScope.SUPPORTED && GridScan.SUPPORTED;
    private static final Target[] TARGETS = Target.values();
    private static final CompilerLoadScope LOAD = new CompilerLoadScope(128 * 1024, GridScanSource::revalidate,
        (source, text) -> Target.match(source.target()).transform(text),
        source -> "[PZToolkitJavaPatches] Grid scan filter active");

    private GridScanSource() {}

    enum Target {
        PUMP("GasPumpIndicator", "media/lua/client/GasPumpIndicator.lua",
            "d1479adf644b288f08bc4c372b37c97521fda560cd958bee92415773a77f7bf4",
            "23c2e84721b83c60ed7ff403d82ac2126388c0fc4fed4f031a65155db142e870"),
        GENERATOR("BetterGeneratorInfo", "media/lua/client/BGI/BGI_PowerRange.lua",
            "60cfdb75637e079d6aa1790396fa0c31ea2a7a8069d34860a40995f6f0a5329c",
            "5ae336b44a0a28d9cb51dbddd79c88a55c7318d1d38474bc769fd4b133e4e68a"),
        WATER("PlumbedSinkMainsFix", "media/lua/shared/PlumbedSinkMainsFix.lua",
            "a8069d81487a1cae942a420362cd427edae08ed0d6c446d82650464fc62e0f56",
            "6f4daecc3369aec38f00d249a449f04f09619f6815135ba0035bd273a9db24ed");

        final String mod, path, suffix, input, output;
        Target(String mod, String path, String input, String output) {
            this.mod = mod;
            this.path = path;
            this.suffix = "/" + path;
            this.input = input;
            this.output = output;
        }

        static Target match(String path) {
            for (Target target : TARGETS) {
                if (path.equals(target.path) || path.endsWith(target.suffix)) return target;
            }
            return null;
        }

        String transform(String text) {
            if (text == null || !input.equals(sha256(text))) return text;
            String result = switch (this) {
                case PUMP -> text.replace("local function onLoadGridsquare(square)",
                        "local emptyPump, pumpSquares = toolkitEmptyPumpSquare, toolkitPumpSquares; "
                            + "local function onLoadGridsquare(square)")
                    .replace("    registerSquare(square)\nend",
                        "    if not (emptyPump and emptyPump(square)) then registerSquare(square) end\nend")
                    .replace("    for dx = -SCAN_RADIUS, SCAN_RADIUS do",
                        "    local hits = pumpSquares and pumpSquares(cell, px, py, pz); "
                            + "if hits then for i = 0, hits:size() - 1 do registerSquare(hits:get(i)) end; return end; "
                            + "for dx = -SCAN_RADIUS, SCAN_RADIUS do");
                case GENERATOR -> text.replace("Events.LoadGridsquare.Add(function(sq)",
                        "local emptyGen = toolkitEmptyGeneratorSquare; Events.LoadGridsquare.Add(function(sq)")
                    .replace("    local objs = sq:getObjects(); if not objs then return end\r\n    local any = false",
                        "    if emptyGen and emptyGen(sq, instanceof) then return end; "
                            + "local objs = sq:getObjects(); if not objs then return end\r\n    local any = false");
                case WATER -> text.replace("end\n\n-- Diagnostics, off by default.",
                        "end; local stockPlumbed, emptyData = M.isPlumbed, toolkitEmptyModDataSquare\n\n-- Diagnostics, off by default.")
                    .replace("\tlocal objects = square:getObjects()\n\tfor i = 0, objects:size() - 1 do",
                        "\tif emptyData and not M.debug and M.isPlumbed == stockPlumbed and emptyData(square) then return end; "
                            + "local objects = square:getObjects()\n\tfor i = 0, objects:size() - 1 do");
            };
            return output.equals(sha256(result)) ? result : text;
        }

        private boolean trusted(String name, String method, Class<?>... args) throws ReflectiveOperationException {
            return LuaFactApi.INSTANCE.canonical(LuaManager.env.rawget(name), GridScan.class.getMethod(method, args));
        }

        boolean ready() throws ReflectiveOperationException {
            return switch (this) {
                case PUMP -> trusted("toolkitEmptyPumpSquare", "emptyPump", Object.class)
                    && trusted("toolkitPumpSquares", "pumpSquares", Object.class, Object.class, Object.class, Object.class);
                case GENERATOR -> trusted("toolkitEmptyGeneratorSquare", "emptyGenerators", Object.class, Object.class);
                case WATER -> trusted("toolkitEmptyModDataSquare", "emptyModData", Object.class);
            };
        }
    }

    private static String sha256(String text) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(text.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException impossible) {
            throw new AssertionError(impossible);
        }
    }

    static Source candidate(String file) {
        if (!SUPPORTED || file == null || !file.endsWith(".lua") || GameServer.server) return null;
        String normalized = file.replace('\\', '/');
        Target target = Target.match(normalized);
        if (target == null) return null;
        try {
            var files = ZomboidFileSystem.instance;
            if (Boolean.TRUE.equals(files.ignoreActiveFileMap.get()) || !files.getModIDs().contains(target.mod)
                    || !files.getModIDs().contains("PZToolkitJavaPatches")) return null;
            var mod = ChooseGameInfo.getModDetails(target.mod);
            if (mod == null || mod.getVersionDir() == null) return null;
            var provider = Path.of(mod.getVersionDir()).resolve(target.path).toRealPath();
            var resolved = files.getString(normalized);
            if (Files.isRegularFile(provider) && Files.isSameFile(provider, Path.of(files.getString(target.path)))
                    && Files.isSameFile(provider, Path.of(resolved)) && target.ready())
                return new Source(target.path, resolved, provider);
        } catch (ReflectiveOperationException | IOException | RuntimeException ignored) {
            // Missing, shadowed or unverified inputs keep their original compiler reader.
        }
        return null;
    }

    private static boolean revalidate(Source source) {
        Source current = candidate(source.resolved());
        return current != null && current.target().equals(source.target()) && current.provider().equals(source.provider());
    }

    public static Scope begin(String file) { return LOAD.begin(candidate(file)); }
    public static void end(Scope previous) { LOAD.end(previous); }
    public static Reader input(Reader reader, String name) { return LOAD.compilerInput(reader, name, SUPPORTED); }

    @Patch(className="zombie.Lua.LuaManager", methodName="RunLua", warmUp=true, strictMatch=true)
    public static class Loading {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                @Patch.Local("gridScanSource") Scope previous) {
            previous = begin(file);
        }
        @Patch.OnExit(onThrowable=Throwable.class)
        public static void exit(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                @Patch.Local("gridScanSource") Scope previous) {
            end(previous);
        }
    }

    @Patch(className="se.krka.kahlua.luaj.compiler.LuaCompiler", methodName="loadis", warmUp=true, strictMatch=true)
    public static class Compiling {
        @Patch.OnEnter public static void enter(@Patch.Argument(value=0, readOnly=false) Reader reader,
                @Patch.Argument(1) String name, @Patch.Argument(2) se.krka.kahlua.vm.KahluaTable environment,
                @Patch.Argument(3) se.krka.kahlua.vm.ChunkOrigin origin) {
            if (environment == LuaManager.env) reader = input(reader, name);
        }
    }
}
