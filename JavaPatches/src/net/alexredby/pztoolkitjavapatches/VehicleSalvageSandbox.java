package net.alexredby.pztoolkitjavapatches;

import java.io.IOException;
import java.io.Reader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import zombie.gameStates.ChooseGameInfo;
import me.zed_0xff.zombie_buddy.Patch;
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Scope;
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Source;
import zombie.ZomboidFileSystem;

/** Correct the reviewed VSO sandbox helper only while its active mod source is compiled. */
public final class VehicleSalvageSandbox {
    public static final String MOD_ID = "VehicleSalvageOverhaulB42";
    public static final String TARGET = "media/lua/shared/VRO_SalvageSandbox.lua";
    public static final String INPUT_SHA256 = "60ee042c1fc032ac4274a5e4b0d62f171638a9fdfaf76a767ab25129f5b38426";
    public static final String OUTPUT_SHA256 = "8bb5fc315d5eda1aea224819d59a22614daf43431ed6a63a163f40467baea4f3";
    private static final int MAX_SOURCE_CHARS = 128 * 1024;
    public static final boolean SUPPORTED = CompilerLoadScope.SUPPORTED;
    static final CompilerLoadScope LOADING = new CompilerLoadScope(MAX_SOURCE_CHARS, VehicleSalvageSandbox::revalidate,
        (source, text) -> transformSource(text),
        "[PZToolkitJavaPatches] VRO salvage sandbox compiler input corrected");

    private VehicleSalvageSandbox() { }

    public static Scope begin(String file, boolean supported) {
        return LOADING.begin(candidateSource(file, supported));
    }

    public static void end(Scope previous) {
        LOADING.end(previous);
    }

    private static Source candidateSource(String file, boolean supported) {
        if (!supported || file == null) return null;
        String normalized = file.replace('\\', '/');
        if (!normalized.equals(TARGET) && !normalized.endsWith("/" + TARGET)) return null;
        try {
            ZomboidFileSystem files = ZomboidFileSystem.instance;
            if (Boolean.TRUE.equals(files.ignoreActiveFileMap.get()) || !files.getModIDs().contains(MOD_ID)) return null;
            ChooseGameInfo.Mod mod = ChooseGameInfo.getModDetails(MOD_ID);
            if (mod == null || mod.getVersionDir() == null) return null;
            Path provider = Path.of(mod.getVersionDir()).resolve(TARGET).toRealPath();
            String resolved = files.getString(normalized);
            if (Files.isRegularFile(provider)
                    && Files.isSameFile(provider, Path.of(files.getString(TARGET)))
                    && Files.isSameFile(provider, Path.of(resolved))) return new Source(TARGET, resolved, provider);
        } catch (IOException | RuntimeException ignored) {
            return null;
        }
        return null;
    }

    /** Both source digests are fixed; unknown upstream revisions retain their original behavior. */
    public static String transformSource(String source) {
        if (source == null || !INPUT_SHA256.equals(sha256(source))) return source;
        String result = replaceOnce(source,
            "    -- normal (top-level) sandbox var",
            "    if SandboxVars.VSO_EnableFullVehicleSalvaging ~= nil then\r\n"
            + "        return SandboxVars.VSO_EnableFullVehicleSalvaging == true\r\n"
            + "    end\r\n\r\n    -- normal (top-level) sandbox var");
        result = replaceOnce(result,
            "    local v = SandboxVars[varName]",
            "    if type(varName) == \"string\" and varName:match(\"^VSO_SalvageTime_\") then\r\n"
            + "        varName = varName:gsub(\"^VSO_\", \"VRO_\")\r\n"
            + "    end\r\n"
            + "    local v = SandboxVars[varName]");
        result = replaceOnce(result,
            "    local v = SandboxVars[varName]",
            "    local v\r\n"
            + "    if type(varName) == \"string\" and varName:match(\"^VRO_SalvageTime_\") then\r\n"
            + "        local canonicalKey = varName:gsub(\"^VRO_\", \"VSO_\")\r\n"
            + "        v = SandboxVars[canonicalKey]\r\n"
            + "    end\r\n"
            + "    if v == nil then v = SandboxVars[varName] end");
        return result != null && OUTPUT_SHA256.equals(sha256(result)) ? result : source;
    }

    private static String replaceOnce(String source, String before, String after) {
        if (source == null) return null;
        int at = source.indexOf(before);
        if (at < 0 || source.indexOf(before, at + before.length()) >= 0) return null;
        return source.substring(0, at) + after + source.substring(at + before.length());
    }

    private static String sha256(String source) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(source.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException error) { throw new AssertionError(error); }
    }

    private static boolean revalidate(Source source) {
        Source current = candidateSource(source.resolved(), true);
        if (current == null || !source.target().equals(current.target()) || !source.provider().equals(current.provider()))
            return false;
        try {
            return Files.isSameFile(source.provider(), Path.of(source.resolved()));
        } catch (IOException | RuntimeException ignored) { return false; }
    }

    /** The native loader retains ownership of closing its original Reader. */
    public static Reader compilerInput(Reader reader, String name, boolean supported) throws IOException {
        return LOADING.compilerInput(reader, name, supported);
    }

    @Patch(className="zombie.Lua.LuaManager", methodName="RunLua", warmUp=true, strictMatch=true)
    public static class LoadingSource {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                                 @Patch.Local("toolkitVehicleSalvageSandbox") Scope previous) {
            previous = begin(file, SUPPORTED);
        }
        @Patch.OnExit(onThrowable=Throwable.class)
        public static void exit(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                                @Patch.Local("toolkitVehicleSalvageSandbox") Scope previous) {
            end(previous);
        }
    }

    @Patch(className="se.krka.kahlua.luaj.compiler.LuaCompiler", methodName="loadis", warmUp=true, strictMatch=true)
    public static class CompilingSource {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(value=0, readOnly=false) Reader reader,
                                 @Patch.Argument(1) String name,
                                 @Patch.Argument(2) se.krka.kahlua.vm.KahluaTable environment,
                                 @Patch.Argument(3) se.krka.kahlua.vm.ChunkOrigin origin) throws IOException {
            reader = compilerInput(reader, name, SUPPORTED);
        }
    }
}
