package net.alexredby.pztoolkitjavapatches;

import java.io.IOException;
import java.io.Reader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Locale;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.ZomboidFileSystem;
import zombie.gameStates.ChooseGameInfo;
import zombie.network.GameServer;

/** Private driving trial only. The client and menu Host keep the same unmodified mod tree. */
public final class FridgeSweepTrial {
    static final String STOCK = "25c9d181b0fa17196aba08bd34c7bcd424630adaa60029d910359e636900cc21";
    static final String SKIP = "53b7080fc172be37a6320d588c21a6561d453613a30224e31bc01f7f223809c7";
    private static final String MOD = "NicksTurnOffFridges";
    private static final String TARGET = "media/lua/client/TurnOffFridges/TOF_Light.lua";
    private static final String CORE = "media/lua/shared/TurnOffFridges/TOF_Core.lua";
    private static final String CLIENT = "media/lua/client/TurnOffFridges/TOF_Client.lua";
    private static final String TRIAL = System.getProperty("pz.optimizerTrial.fridge");
    private static final String ARM = TRIAL == null ? System.getenv("PZ_DRIVE_FRIDGE_ARM") : TRIAL;
    private static final boolean ENABLED = ("Optimized".equals(ARM) || "Control".equals(ARM))
        && (TRIAL == null || ARM.equals(System.getProperty("pz.optimizerTrial.arm")));
    private static final String MARKER = "[FridgeTrial] verified arm=";
    private static final CompilerLoadScope LOAD = new CompilerLoadScope(128 * 1024, null,
        (source, text) -> transform(text, ARM),
        source -> MARKER + "Optimized sha256=" + SKIP);

    private FridgeSweepTrial() {}

    private static String hash(byte[] bytes) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes));
        } catch (NoSuchAlgorithmException impossible) {
            throw new AssertionError(impossible);
        }
    }

    private static boolean matches(Path common, String path, String digest) throws IOException {
        Path expected = common.resolve(path);
        String active = ZomboidFileSystem.instance.activeFileMap.get(path.toLowerCase(Locale.ROOT));
        return active != null && Files.isRegularFile(expected) && Files.isSameFile(expected, Path.of(active))
            && Files.size(expected) <= 128 * 1024 && digest.equals(hash(Files.readAllBytes(expected)));
    }

    private static CompilerLoadScope.Source source(String file) {
        if (file == null || !file.endsWith("TOF_Light.lua") || GameServer.server) return null;
        String normalized = file.replace('\\', '/');
        if (!normalized.equals(TARGET) && !normalized.endsWith("/" + TARGET)) return null;
        try {
            var files = ZomboidFileSystem.instance;
            var ids = files.getModIDs();
            String owner = TRIAL == null ? "ActionQueueTest" : "PZDrivingOptimizerBridge";
            if (!CompilerLoadScope.SUPPORTED || !ids.contains(owner) || !ids.contains(MOD)) return null;
            var mod = ChooseGameInfo.getModDetails(MOD);
            if (mod == null || mod.getCommonDir() == null) return null;
            Path common = Path.of(mod.getCommonDir());
            String resolved = files.getString(file);
            if (matches(common, TARGET, STOCK)
                    && Files.isSameFile(common.resolve(TARGET), Path.of(resolved))
                    && matches(common, CORE, "0a41de0450ab0fcd2450ce04d275db53dc535bdbaee0df17e46109cf592dde16")
                    && matches(common, CLIENT, "2ef79f63c18cff29c7df27401d2dc27f54895866a11decb2baf53d8feacfa9a5"))
                return new CompilerLoadScope.Source(TARGET, resolved, common.resolve(TARGET));
        } catch (IOException | RuntimeException ignored) {
            // An unverified provider always keeps its original reader.
        }
        System.out.println("[FridgeTrial] rejected source provider");
        return null;
    }

    // This is the exact Kahlua-tested source edit in tests/chunk_integration/fridge_cache.
    // Hash both sides, including whitespace. A changed input is never patched heuristically.
    static String transform(String text, String arm) {
        if (!STOCK.equals(hash(text.getBytes(StandardCharsets.UTF_8)))) {
            System.out.println("[FridgeTrial] rejected compiler input");
            return text;
        }
        if ("Control".equals(arm)) {
            System.out.println(MARKER + "Control sha256=" + STOCK);
            return text;
        }
        if (!"Optimized".equals(arm)) return text;
        String result = text.replace(LOOKUP, "").replace(INSERT, "    return not found").replace(SWEEP, SKIP_EMPTY);
        if (SKIP.equals(hash(result.getBytes(StandardCharsets.UTF_8)))) return result;
        System.out.println("[FridgeTrial] rejected output");
        return text;
    }

    public static CompilerLoadScope.Scope begin(String file) {
        return ENABLED ? LOAD.begin(source(file)) : null;
    }

    public static void end(CompilerLoadScope.Scope previous) {
        if (ENABLED) LOAD.end(previous);
    }

    public static Reader input(Reader reader, String name) {
        return ENABLED ? LOAD.compilerInput(reader, name, true) : reader;
    }

    @Patch(className="zombie.Lua.LuaManager", methodName="RunLua", warmUp=true, strictMatch=true)
    public static class Loading {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                @Patch.Local("fridgeTrialSource") CompilerLoadScope.Scope previous) {
            previous = begin(file);
        }
        @Patch.OnExit(onThrowable=Throwable.class)
        public static void exit(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                @Patch.Local("fridgeTrialSource") CompilerLoadScope.Scope previous) {
            end(previous);
        }
    }

    @Patch(className="se.krka.kahlua.luaj.compiler.LuaCompiler", methodName="loadis", warmUp=true, strictMatch=true)
    public static class Compiling {
        @Patch.OnEnter public static void enter(@Patch.Argument(value=0, readOnly=false) Reader reader,
                @Patch.Argument(1) String name, @Patch.Argument(2) se.krka.kahlua.vm.KahluaTable environment,
                @Patch.Argument(3) se.krka.kahlua.vm.ChunkOrigin origin) {
            reader = input(reader, name);
        }
    }

    private static final String LOOKUP = """
            local key = x .. "," .. y .. "," .. z
            if noFridge[key] then return end\
        """;
    private static final String INSERT = "    if not found then noFridge[key] = true end";
    private static final String SWEEP = """
                    for x = px - RADIUS, px + RADIUS do
                        for y = py - RADIUS, py + RADIUS do
                            sweepSquare(x, y, pz)
                        end
                    end\
        """;
    private static final String SKIP_EMPTY = """
                    local plane = noFridge[pz]
                    for x = px - RADIUS, px + RADIUS do
                        local column = plane and plane[x]
                        local y, first = py - RADIUS, nil
                        while y <= py + RADIUS do
                            -- column[y] = n only if every cell in [y,n) was already
                            -- classified empty. Missing squares and fridges break a run.
                            local nextY = column and column[y]
                            if not nextY and sweepSquare(x, y, pz) then
                                if not plane then
                                    plane = noFridge[pz] or {}
                                    noFridge[pz] = plane
                                end
                                if not column then
                                    column = plane[x] or {}
                                    plane[x] = column
                                end
                                nextY = column[y + 1] or y + 1
                                column[y] = nextY
                            end
                            if nextY then
                                -- Compress only a traversed contiguous prefix.
                                if not first then first = y else column[first] = nextY end
                                y = nextY
                            else
                                first = nil
                                y = y + 1
                            end
                        end
                    end\
        """;
}
