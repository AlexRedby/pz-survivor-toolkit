package net.alexredby.pztoolkitjavapatches;

import java.io.IOException;
import java.io.Reader;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.List;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.ZomboidFileSystem;

/** Compile reviewed native action corrections against their installed game providers. */
public final class NativeIgnitionSource {
    public static final String CAMPFIRE_LITERATURE = "media/lua/shared/Camping/TimedActions/ISLightFromLiterature.lua";
    public static final String BBQ_LITERATURE = "media/lua/shared/TimedActions/ISBBQLightFromLiterature.lua";
    public static final String BBQ_KINDLE = "media/lua/shared/TimedActions/ISBBQLightFromKindle.lua";
    public static final List<String> TARGETS = List.of(CAMPFIRE_LITERATURE, BBQ_LITERATURE, BBQ_KINDLE);
    static final String MILK_ANIMAL = "media/lua/shared/TimedActions/Animals/ISMilkAnimal.lua";
    private static final String MILK_BUCKET_EFFECTS = """
        \t\t\t-- if the bucket has milk, spill it!
        \t\t\tself.bucket:getFluidContainer():removeFluid();

        \t\t\t-- put the bucket on the ground
        \t\t\tself.character:getInventory():Remove(self.bucket);
        \t\t\tsendRemoveItemFromContainer(self.character:getInventory(), self.bucket);
        \t\t\tself.animal:getSquare():AddWorldInventoryItem(self.bucket, 0,0,0);
        \t\t\tself.character:getInventory():setDrawDirty(true);
        """;

    private record Source(String target, String input, String output, String statement, String replacement) { }
    private static final List<Source> SOURCES = List.of(
        ignitionSource(CAMPFIRE_LITERATURE,
            "6a7c32dbe71434a2809ce91d45a3d0967cc95a652436b907f6c6b1c59d052ad0",
            "7c52dfebee12e7a6badf744f7d75f7520875000bd5385e5883e3b5b9ef02107d",
            "\tself.item:getContainer():setDrawDirty(true);"),
        ignitionSource(BBQ_LITERATURE,
            "3728a9716d6db59e25825c8679ac734a01800e5d10fc812c17f7b7ac9fdf9fdc",
            "8892605eabfac8a1bb04ef4ce6972be79748856dae51bdbec1ec2b6bbf7c4648",
            "\tself.item:getContainer():setDrawDirty(true)"),
        ignitionSource(BBQ_KINDLE,
            "877d91a27f0afe74aeb29f5957b0aaaccc905956cf3344fb0b67fa4e8ecc0a1d",
            "930c5b2ce588ffeed31cebd10de3850046058d9b7cfbcce2cd068f96cc277693",
            "\t\tself.item:getContainer():setDrawDirty(true);"),
        new Source(MILK_ANIMAL,
            "ffafa34e76fd2ed00aa5149b8c91a85a0361d7123c235fe8061aa2e1b03a19a3",
            "32ee0e73b6e830653f79be8ee00170aefc352040315e3aadb9548cb70fd00016",
            MILK_BUCKET_EFFECTS,
            "\t\t\tif not (self.all == true and self.bucket == nil) then\n"
                + MILK_BUCKET_EFFECTS.replace("\t\t\t", "\t\t\t\t")
                + "\t\t\tend\n")
    );
    private static final List<String> LOAD_TARGETS = List.of(CAMPFIRE_LITERATURE, BBQ_LITERATURE, BBQ_KINDLE, GroundSackSource.TARGET,
        PumpFuelSource.TARGET, NeatPlacementSource.TARGET, MILK_ANIMAL);
    private static final int MAX_SOURCE_CHARS = 128 * 1024;
    public static final boolean SUPPORTED =
        BytecodeSupport.supports("zombie/Lua/LuaManager.class", "4c4bbedbee887fc6a0d9d53e99f9933cc4a3eed26f2200f91c0ff2d48b3196d8")
        && BytecodeSupport.supports("se/krka/kahlua/luaj/compiler/LuaCompiler.class", "3d8c10992d9a7c68ae8fa2fc1b5558e4cabb7e065053eaab706f37335325bf19")
        && BytecodeSupport.supports("zombie/ZomboidFileSystem.class", "d0fd5f975bc3b94d1721bcd7f485c3e0068d1cdb66baf68d6dd2d18af37ee39d");
    private static final ThreadLocal<Scope> LOADING = new ThreadLocal<>();

    private NativeIgnitionSource() { }

    public static final class Scope {
        private final String target;
        private final String resolved;
        private final Path provider;
        private boolean claimed;
        private Scope(String target, String resolved, Path provider) {
            this.target = target; this.resolved = resolved; this.provider = provider;
        }
    }

    /** Even an unrelated nested RunLua must temporarily mask its parent's ownership. */
    public static Scope begin(String file, boolean supported) {
        Scope previous = LOADING.get();
        Scope candidate = candidateScope(file, supported);
        LOADING.set(candidate != null ? candidate : new Scope(null, null, null));
        return previous;
    }

    public static void end(Scope previous) {
        if (previous == null) LOADING.remove();
        else LOADING.set(previous);
    }

    private static Scope candidateScope(String file, boolean supported) {
        if (!supported || file == null) return null;
        String normalized = file.replace('\\', '/');
        for (String target : LOAD_TARGETS) {
            if (!normalized.equals(target) && !normalized.endsWith("/" + target)) continue;
            try {
                ZomboidFileSystem files = ZomboidFileSystem.instance;
                if (Boolean.TRUE.equals(files.ignoreActiveFileMap.get())) return null;
                Path nativeFile = files.getMediaRootFile().toPath().resolve(target.substring("media/".length())).toRealPath();
                String resolved = files.getString(normalized);
                // The active provider and the actual load must both be the physical
                // game source. Identical text from a mod override is not native ownership.
                if (Files.isRegularFile(nativeFile)
                        && Files.isSameFile(nativeFile, Path.of(files.getString(target)))
                        && Files.isSameFile(nativeFile, Path.of(resolved))) return new Scope(target, resolved, nativeFile);
            } catch (IOException | RuntimeException ignored) {
                return null;
            }
        }
        return null;
    }

    /** Source-only gate for differential checks; runtime also requires the native provider scope. */
    public static String transformSource(String target, String source) {
        if (source == null) return null;
        if (NeatPlacementSource.TARGET.equals(target)) return NeatPlacementSource.transformSource(source);
        if (PumpFuelSource.TARGET.equals(target)) return PumpFuelSource.transformSource(source);
        if (GroundSackSource.TARGET.equals(target)) return GroundSackSource.transformSource(target, source);
        for (Source known : SOURCES) {
            if (!known.target.equals(target) || !known.input.equals(sha256(source))) continue;
            String newline = source.contains("\r\n") ? "\r\n" : "\n";
            String before = known.statement.replace("\n", newline);
            int at = source.indexOf(before);
            if (at < 0 || source.indexOf(before, at + before.length()) >= 0) return source;
            String after = known.replacement.replace("\n", newline);
            String result = source.substring(0, at) + after + source.substring(at + before.length());
            return known.output.equals(sha256(result)) ? result : source;
        }
        return source;
    }

    private static Source ignitionSource(String target, String input, String output, String statement) {
        String indent = statement.substring(0, statement.indexOf("self"));
        return new Source(target, input, output, statement,
            indent + "local container = self.item:getContainer()\n"
                + indent + "if container then container:setDrawDirty(true) end");
    }

    private static String sha256(String source) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(source.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException error) { throw new AssertionError(error); }
    }

    /** The native loader retains ownership of closing its original Reader. */
    public static Reader compilerInput(Reader reader, String name, boolean supported) throws IOException {
        Scope scope = LOADING.get();
        if (!supported || scope == null || scope.target == null || scope.claimed
                || !CompilerInputName.matches(name, scope.target.substring(scope.target.lastIndexOf('/') + 1), scope.resolved)) return reader;
        scope.claimed = true;
        Scope current = candidateScope(scope.resolved, supported);
        if (current == null || !scope.target.equals(current.target) || !scope.provider.equals(current.provider)) return reader;
        try {
            if (!Files.isSameFile(scope.provider, Path.of(scope.resolved))) return reader;
        } catch (IOException | RuntimeException ignored) { return reader; }
        CompilerReaderInput.Captured captured = CompilerReaderInput.capture(reader, MAX_SOURCE_CHARS);
        String original = captured.getText();
        if (original == null) return captured.getReader();
        String transformed = transformSource(scope.target, original);
        if (transformed != original) System.out.println("[PZToolkitJavaPatches] Native action compiler input instrumented: " + scope.target);
        return transformed == original ? captured.getReader() : new StringReader(transformed);
    }

    @Patch(className="zombie.Lua.LuaManager", methodName="RunLua", warmUp=true, strictMatch=true)
    public static class LoadingSource {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                                 @Patch.Local("toolkitNativeIgnitionSource") Scope previous) {
            previous = begin(file, SUPPORTED);
        }
        @Patch.OnExit(onThrowable=Throwable.class)
        public static void exit(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                                @Patch.Local("toolkitNativeIgnitionSource") Scope previous) {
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
