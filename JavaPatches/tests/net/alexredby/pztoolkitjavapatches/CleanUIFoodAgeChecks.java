package net.alexredby.pztoolkitjavapatches;

import java.io.ByteArrayOutputStream;
import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.PrintStream;
import java.io.IOException;
import java.io.Reader;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.atomic.AtomicReference;
import me.zed_0xff.zombie_buddy.PatchEngine;
import se.krka.kahlua.converter.KahluaConverterManager;
import se.krka.kahlua.integration.LuaCaller;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.LuaClosure;
import se.krka.kahlua.vm.KahluaThread;
import zombie.Lua.LuaManager;
import zombie.ZomboidFileSystem;
import zombie.gameStates.ChooseGameInfo;

public final class CleanUIFoodAgeChecks {
    private static void require(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    private static String json(String value) {
        StringBuilder result = new StringBuilder("\"");
        for (char character : value.toCharArray()) {
            if (character == '\\' || character == '"') result.append('\\').append(character);
            else if (character < 32) result.append(String.format("\\u%04x", (int) character));
            else result.append(character);
        }
        return result.append('"').toString();
    }

    private static void coverage(String id, String outcome, String input, String reason) {
        System.out.println("JVM_COVERAGE\t{\"id\":" + json(id) + ",\"outcome\":" + json(outcome)
            + ",\"input\":" + json(input) + ",\"reason\":" + json(reason) + "}");
    }

    private static void passed(String id, String input) { coverage(id, "passed", input, ""); }

    private static CompilerLoadScope.Scope scope() {
        return CleanUIFoodAge.LOADING.current();
    }

    private static String text(Reader reader) throws IOException {
        StringBuilder result = new StringBuilder();
        char[] buffer = new char[8192];
        for (int count; (count = reader.read(buffer)) >= 0;) result.append(buffer, 0, count);
        return result.toString();
    }

    private static String basename(String target) { return target.substring(target.lastIndexOf('/') + 1); }

    private static List<String> providerPaths(Path path) {
        String forward = path.toString().replace('\\', '/');
        var paths = new LinkedHashSet<String>();
        paths.add(path.toString());
        paths.add(forward);
        if (java.io.File.separatorChar == '\\') {
            paths.add(forward.replace('/', '\\'));
            paths.add(forward.substring(0, 3) + forward.substring(3).replace('/', '\\'));
        }
        return List.copyOf(paths);
    }

    private static String collapsedBlock(String source) {
        int start = source.indexOf("            if count == 1 and self.collapsed ~= nil and v.name ~= nil and self.collapsed[v.name] then\n");
        int end = source.indexOf("            if count == CleanUI_Vanilla_ISInventoryPane.MAX_ITEMS_IN_STACK_TO_RENDER + 1 then\n", start);
        require(start >= 0 && end > start, "reviewed vanilla collapsed block boundary changed");
        return source.substring(start, end);
    }

    private static Object lua(String source) throws IOException {
        return LuaManager.thread.call(LuaCompiler.loadstring(source, "food-age-dispatch-check", LuaManager.env), new Object[0]);
    }

    private static void dispatchChecks(String original, String fixed, String enhancedDigest) throws IOException {
        String before = collapsedBlock(original), after = collapsedBlock(fixed);
        require(original.replace(before, after).equals(fixed), "vanilla transform changed unrelated renderer side effects");
        String setup = "local Calls=0; local item={updateAge=function() Calls=Calls+1 end}; "
            + "local v={name='food',items={item,item,item}}; local self={collapsed={food=true}}; "
            + "local count=1; local function instanceof() return true end; ";
        String dispatch = " for pass=1,1 do " + after + " end; return Calls";
        for (String namespace : new String[] {"nil", "function() error('foreign global') end", "{}",
                "{protocol=2,enhancedSourceSha256='" + enhancedDigest + "',updateCollapsedStack=function() error('protocol') end}",
                "{protocol=1,enhancedSourceSha256='unknown',updateCollapsedStack=function() error('source') end}",
                "{protocol=1,enhancedSourceSha256='" + enhancedDigest + "',updateCollapsedStack=false}"}) {
            require(Double.valueOf(3).equals(lua(setup + "CleanUI_ToolkitFoodAge=" + namespace + ";" + dispatch)),
                "unknown/absent updater did not retain original vanilla duplicate-header loop: " + namespace);
        }
        String render = "local function render() Calls=0; for pass=1,1 do " + after + " end; return Calls end; ";
        String publish = "CleanUI_ToolkitFoodAge={protocol=1,enhancedSourceSha256='"
            + enhancedDigest + "',updateCollapsedStack=function(group,admitted) "
            + "if group~=v or admitted~=true then error('vanilla admission changed') end; Calls=Calls+10 end};";
        require(Double.valueOf(10).equals(lua(setup + "CleanUI_ToolkitFoodAge=nil; " + render
            + "if render()~=3 then error('missing updater lost vanilla fallback') end; "
            + publish + "local corrected=render(); "
            + "CleanUI_ToolkitFoodAge=nil; if render()~=3 then error('removed updater lost vanilla fallback') end; "
            + "return corrected")),
            "vanilla renderer did not pick up the reviewed updater with the exact group and conservative admission");
        LuaManager.env.rawset("CleanUI_ToolkitFoodAge", null);
    }

    private static byte[] dump(LuaClosure closure) throws IOException {
        ByteArrayOutputStream result = new ByteArrayOutputStream();
        closure.prototype.dump(result);
        return result.toByteArray();
    }

    private static final class DelayedFailureStream extends InputStream {
        private final String source;
        private boolean failed;
        private int position;
        private int closes;
        private DelayedFailureStream(String source) { this.source = source; }
        private void failIfReached() throws IOException {
            if (position >= 8192 && !failed) {
                failed = true;
                throw new IOException("delayed fixture IO");
            }
        }
        @Override public int read() throws IOException {
            failIfReached();
            return position == source.length() ? -1 : source.charAt(position++);
        }
        @Override public int read(byte[] buffer, int offset, int length) throws IOException {
            if (length == 0) return 0;
            failIfReached();
            if (position == source.length()) return -1;
            int count = Math.min(length, Math.min(source.length() - position,
                failed ? Integer.MAX_VALUE : 8192 - position));
            for (int index = 0; index < count; index++) buffer[offset + index] = (byte) source.charAt(position++);
            return count;
        }
        @Override public void close() { closes++; }
    }

    private record CompilerObservation(LuaClosure closure, Throwable failure, boolean ioDiagnostic) { }

    private static CompilerObservation observeReaderFailure(String source, boolean scoped) throws Exception {
        DelayedFailureStream stream = new DelayedFailureStream(source);
        ByteArrayOutputStream diagnostics = new ByteArrayOutputStream();
        PrintStream previousError = System.err;
        LuaClosure closure = null;
        Throwable failure = null;
        System.setErr(new PrintStream(diagnostics, true, StandardCharsets.UTF_8));
        try (Reader reader = new BufferedReader(new InputStreamReader(stream, StandardCharsets.US_ASCII))) {
            CompilerLoadScope.Scope previous = scoped ? CleanUIFoodAge.begin(CleanUIFoodAge.TARGET, true) : null;
            try { closure = LuaCompiler.loadis(reader, "ISInventoryPane.lua", LuaManager.env, ChunkOrigin.NONE); }
            finally { if (scoped) CleanUIFoodAge.end(previous); }
        } catch (IOException | RuntimeException observed) {
            failure = observed;
        } finally { System.setErr(previousError); }
        require(stream.closes == 1 && scope() == null, "error-order original Reader close/TLS cleanup");
        return new CompilerObservation(closure, failure,
            diagnostics.toString(StandardCharsets.UTF_8).contains("java.io.IOException: delayed fixture IO"));
    }

    private static void readerErrorOrderChecks() throws Exception {
        for (String prefix : new String[]{"return ]", "return 1"}) {
            String source = prefix + " ".repeat(20000) + "\n";
            CompilerObservation ordinary = observeReaderFailure(source, false);
            CompilerObservation owned = observeReaderFailure(source, true);
            require((ordinary.failure == null) == (owned.failure == null), "capture changed native syntax/IO outcome");
            if (ordinary.failure != null) {
                require(ordinary.failure.getClass() == owned.failure.getClass()
                    && java.util.Objects.equals(ordinary.failure.getMessage(), owned.failure.getMessage()),
                    "capture changed native syntax/IO failure order");
            }
            require((ordinary.closure == null) == (owned.closure == null)
                && ordinary.ioDiagnostic == owned.ioDiagnostic, "capture changed native IO reachability");
            if (prefix.equals("return ]")) {
                require(ordinary.failure instanceof se.krka.kahlua.vm.KahluaException && !ordinary.ioDiagnostic,
                    "malformed prefix did not fail before delayed IO");
            } else {
                // The native lexer logs reached IOException and treats it as EOF.
                require(ordinary.closure != null && ordinary.ioDiagnostic, "native valid-prefix IO-as-EOF not reached");
                require(Arrays.equals(dump(ordinary.closure), dump(owned.closure)),
                    "capture changed the native valid-prefix prototype after IO");
            }
        }
        System.out.println("CLEANUI_READER_ERROR_ORDER_PASS (woven native syntax-before-IO and reachable IO-as-EOF parity)");
    }

    public static void main(String[] args) throws Exception {
        ZomboidFileSystem files = ZomboidFileSystem.instance;
        files.setCacheDir(System.getProperty("pz.test.cache"));
        files.init();
        Path root = Path.of(System.getProperty("pz.test.cache"), "mods/CleanUI");
        Path version = root.resolve("42");
        Path pane = version.resolve(CleanUIFoodAge.TARGET);
        Path vanillaPane = version.resolve(CleanUIFoodAge.VANILLA_TARGET);
        Files.createDirectories(pane.getParent());
        Files.createDirectories(vanillaPane.getParent());
        Files.createDirectories(root.resolve("common"));
        Files.writeString(root.resolve("common/mod.info"), "id=CleanUI\n");
        Files.writeString(version.resolve("mod.info"), "id=CleanUI\nmodversion=fixture\n");
        Files.writeString(pane, "return verifyScope()\n");
        Files.writeString(vanillaPane, "return verifyScope()\n");
        files.setModIdToDir("CleanUI", root.toString());
        require(Path.of(ChooseGameInfo.getModDetails("CleanUI").getVersionDir()).equals(version), "native active version not selected");
        files.getModIDs().add("CleanUI");
        files.activeFileMap.put(CleanUIFoodAge.TARGET.toLowerCase(Locale.ROOT), pane.toString());
        files.activeFileMap.put(CleanUIFoodAge.VANILLA_TARGET.toLowerCase(Locale.ROOT), vanillaPane.toString());
        require(CleanUIFoodAge.SUPPORTED, "unsupported installed loader/compiler bytecode");
        LuaManager.platform = new J2SEPlatform();
        LuaManager.env = LuaManager.platform.newEnvironment();
        LuaManager.thread = new KahluaThread(LuaManager.platform, LuaManager.env);
        LuaManager.thread.debugOwnerThread = Thread.currentThread();
        LuaManager.caller = new LuaCaller(new KahluaConverterManager());

        String unknown = "return 'unknown source'\n";
        require(CleanUIFoodAge.transformSource(unknown) == unknown, "unknown source changed");
        require(CleanUIFoodAge.transformSource(null) == null, "null source changed");
        Reader bomb = new Reader() {
            @Override public int read(char[] b, int o, int n) { throw new AssertionError("noncandidate reader consumed"); }
            @Override public void close() { throw new AssertionError("borrowed reader closed"); }
        };
        require(CleanUIFoodAge.compilerInput(bomb, "ISInventoryPane.lua", true) == bomb, "unscoped reader changed");
        for (String target : new String[] {CleanUIFoodAge.TARGET, CleanUIFoodAge.VANILLA_TARGET}) {
            String name = basename(target);
            String key = target.toLowerCase(Locale.ROOT);
            for (String resolved : providerPaths(version.resolve(target))) {
                files.activeFileMap.put(key, resolved);
                for (String compilerName : new String[] {name, basename(resolved)}) {
                    var prior = CleanUIFoodAge.begin(target, true);
                    try {
                        require(CleanUIFoodAge.compilerInput(bomb, "C:\\foreign\\" + name, true) == bomb,
                            "foreign Windows same-basename compiler claimed scope");
                        require(CleanUIFoodAge.compilerInput(bomb, "C:/foreign\\" + name, true) == bomb,
                            "foreign mixed-separator compiler claimed scope");
                        require(CleanUIFoodAge.compilerInput(bomb, "/foreign/" + name, true) == bomb,
                            "foreign POSIX same-basename compiler claimed scope");
                        require(text(CleanUIFoodAge.compilerInput(new StringReader(unknown), compilerName, true)).equals(unknown),
                            "validated native compiler label rejected: " + compilerName);
                        require(scope().claimed, "native label not claimed");
                        require(CleanUIFoodAge.compilerInput(bomb, compilerName, true) == bomb, "native label claimed twice");
                    } finally { CleanUIFoodAge.end(prior); }
                }
            }
            files.activeFileMap.put(key, version.resolve(target).toString());
            require(CleanUIFoodAge.transformSource(target, unknown) == unknown, "unknown target input changed");
            var parent = CleanUIFoodAge.begin(target, true);
            try {
                require(target.equals(scope().source.target()), "candidate target identity lost");
                String other = target.equals(CleanUIFoodAge.TARGET) ? basename(CleanUIFoodAge.VANILLA_TARGET) : basename(CleanUIFoodAge.TARGET);
                require(CleanUIFoodAge.compilerInput(bomb, other, true) == bomb, "other target compiler claimed scope");
                require(text(CleanUIFoodAge.compilerInput(new StringReader(unknown), name, true)).equals(unknown), "target replay failed");
                require(CleanUIFoodAge.compilerInput(bomb, name, true) == bomb, "target scope claimed twice");
            } finally { CleanUIFoodAge.end(parent); }
        }
        files.activeFileMap.put(CleanUIFoodAge.VANILLA_TARGET.toLowerCase(Locale.ROOT), pane.toString());
        var wrongVanillaProvider = CleanUIFoodAge.begin(CleanUIFoodAge.VANILLA_TARGET, true);
        try {
            require(CleanUIFoodAge.compilerInput(bomb, basename(CleanUIFoodAge.VANILLA_TARGET), true) == bomb,
                "vanilla foreign provider consumed source");
        } finally { CleanUIFoodAge.end(wrongVanillaProvider); }
        files.activeFileMap.put(CleanUIFoodAge.VANILLA_TARGET.toLowerCase(Locale.ROOT), vanillaPane.toString());
        var unsupported = CleanUIFoodAge.begin(CleanUIFoodAge.TARGET, false);
        try {
            require(CleanUIFoodAge.compilerInput(bomb, "ISInventoryPane.lua", true) == bomb, "unsupported native loader consumed source");
        } finally { CleanUIFoodAge.end(unsupported); }
        files.getModIDs().remove("CleanUI");
        var inactive = CleanUIFoodAge.begin(CleanUIFoodAge.TARGET, true);
        try {
            require(CleanUIFoodAge.compilerInput(bomb, "ISInventoryPane.lua", true) == bomb, "inactive CleanUI consumed source");
        } finally {
            CleanUIFoodAge.end(inactive);
            files.getModIDs().add("CleanUI");
        }
        Path foreign = root.resolve("OtherInventoryPane.lua");
        Files.writeString(foreign, "return 0\n");
        files.activeFileMap.put(CleanUIFoodAge.TARGET.toLowerCase(Locale.ROOT), foreign.toString());
        var overridden = CleanUIFoodAge.begin(CleanUIFoodAge.TARGET, true);
        try {
            require(CleanUIFoodAge.compilerInput(bomb, "ISInventoryPane.lua", true) == bomb, "foreign active provider consumed source");
        } finally {
            CleanUIFoodAge.end(overridden);
            files.activeFileMap.put(CleanUIFoodAge.TARGET.toLowerCase(Locale.ROOT), pane.toString());
        }
        var previous = CleanUIFoodAge.begin(CleanUIFoodAge.TARGET, true);
        try {
            require(CleanUIFoodAge.compilerInput(bomb, "Other.lua", true) == bomb, "unrelated compiler name consumed");
            require(CleanUIFoodAge.compilerInput(bomb, "ISInventoryPane.lua", false) == bomb, "unsupported compiler consumed");
            require(text(CleanUIFoodAge.compilerInput(new StringReader(unknown), "ISInventoryPane.lua", true)).equals(unknown), "unknown source lost its consumed prefix");
            require(CleanUIFoodAge.compilerInput(bomb, "ISInventoryPane.lua", true) == bomb, "same load claimed twice");
        } finally { CleanUIFoodAge.end(previous); }
        passed("source-ownership", "generated CleanUI provider fixtures; native loader/compiler bytecode");

        String oversized = "x".repeat(1024 * 1024 + 13);
        previous = CleanUIFoodAge.begin(CleanUIFoodAge.TARGET, true);
        try {
            require(text(CleanUIFoodAge.compilerInput(new StringReader(oversized), "ISInventoryPane.lua", true)).equals(oversized), "oversized source lost prefix/tail");
        } finally { CleanUIFoodAge.end(previous); }
        passed("unsupported-replay", "generated unknown/null and oversized source Readers");
        previous = CleanUIFoodAge.begin(CleanUIFoodAge.TARGET, true);
        IOException failure = new IOException("fixture read failure");
        try {
            Reader broken = new Reader() {
                @Override public int read(char[] b, int o, int n) throws IOException { throw failure; }
                @Override public void close() { throw new AssertionError("reader closed before native owner"); }
            };
            try {
                Reader prepared = CleanUIFoodAge.compilerInput(broken, "ISInventoryPane.lua", true);
                require(prepared.read(new char[0], 0, 0) == 0, "zero-length replay consumed read failure");
                prepared.read();
                throw new AssertionError("read failure swallowed after consuming replay");
            } catch (IOException observed) { require(observed == failure, "read failure replaced"); }
        } finally { CleanUIFoodAge.end(previous); }
        passed("reader-failure", "generated failing Reader; exception identity and zero-length read");

        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches", CleanUIFoodAgeChecks.class.getClassLoader());
        readerErrorOrderChecks();
        passed("reader-error-order", "woven native compiler; generated malformed/valid prefix with delayed IO failure");
        Path inner = version.resolve("media/lua/client/inner.lua");
        Files.writeString(inner, "return innerProbe()\n");
        files.activeFileMap.put("media/lua/client/inner.lua", inner.toString());
        AtomicReference<Throwable> probeFailure = new AtomicReference<>();
        LuaManager.env.rawset("innerProbe", (JavaFunction) (frame, count) -> {
            try {
                require(scope() != null && scope().source == null, "unrelated nested load inherited candidate scope");
                frame.push(19.0);
                return 1;
            } catch (Throwable error) { probeFailure.set(error); throw new RuntimeException(error); }
        });
        LuaManager.env.rawset("verifyScope", (JavaFunction) (frame, count) -> {
            try {
                CompilerLoadScope.Scope active = scope();
                require(active != null && active.source != null, "woven RunLua did not verify selected mod input");
                require(active.claimed, "woven Reader compiler advice did not claim the input");
                CompilerLoadScope.Scope salvage = WorkshopLuaSources.LOADING.current();
                require(salvage != null && salvage.source == null, "CleanUI load inherited salvage ownership");
                require(Double.valueOf(19).equals(LuaManager.RunLua("media/lua/client/inner.lua", false)), "nested RunLua failed");
                require(scope() == active, "nested load did not restore its parent scope");
                try { LuaManager.RunLua(null, false); } catch (NullPointerException expected) { }
                require(scope() == active, "throwing nested load did not restore its parent scope");
                require(CleanUIFoodAge.compilerInput(bomb, "ISInventoryPane.lua", true) == bomb, "dynamic compiler reused consumed load scope");
                frame.push(71.0);
                return 1;
            } catch (Throwable error) { probeFailure.set(error); throw new RuntimeException(error); }
        });
        for (String target : new String[] {CleanUIFoodAge.TARGET, CleanUIFoodAge.VANILLA_TARGET}) {
            for (String resolved : providerPaths(version.resolve(target))) {
                files.activeFileMap.put(target.toLowerCase(Locale.ROOT), resolved);
                LuaManager.loaded.remove(target);
                require(Double.valueOf(71).equals(LuaManager.RunLua(target, false)),
                    "woven native RunLua fixture failed: " + resolved + "; probe failure=" + probeFailure.get());
                require(scope() == null, "native RunLua leaked thread scope");
                require(Double.valueOf(71).equals(LuaManager.RunLua(target, false)), "cached RunLua result changed: " + target);
                require(scope() == null, "cached RunLua leaked scope");
            }
            files.activeFileMap.put(target.toLowerCase(Locale.ROOT), version.resolve(target).toString());
        }
        passed("native-scope-cleanup", "woven RunLua and Reader fixtures; nested, throwing and cached loads");

        String external = System.getenv("PZ_CLEANUI_SOURCE");
        if (external != null && !external.isBlank()) {
            Path externalRoot = Path.of(external);
            Path enhancedPane = externalRoot.resolve(CleanUIFoodAge.TARGET);
            String enhancedOriginal = Files.readString(enhancedPane);
            String enhancedDigest = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(enhancedPane)));
            String enhancedFixed = CleanUIFoodAge.transformSource(enhancedOriginal);
            require(enhancedFixed.contains("updateCollapsedStack = CleanUI_updateCollapsedFoodStackAge,"), "export is not the exact enhanced helper");
            for (String target : new String[] {CleanUIFoodAge.TARGET, CleanUIFoodAge.VANILLA_TARGET}) {
                Path externalPane = externalRoot.resolve(target);
                Path localPane = version.resolve(target);
                String name = basename(target);
                String original = Files.readString(externalPane);
                String fixed = CleanUIFoodAge.transformSource(target, original);
                String otherTarget = target.equals(CleanUIFoodAge.TARGET) ? CleanUIFoodAge.VANILLA_TARGET : CleanUIFoodAge.TARGET;
                require(fixed != original, "external CleanUI source differs from reviewed input: " + target);
                require(CleanUIFoodAge.transformSource(otherTarget, original) == original, "source crossed target scope");
                require(CleanUIFoodAge.transformSource("unknown", original) == original, "unknown target transformed source");
                require(CleanUIFoodAge.transformSource(target, fixed) == fixed, "already-corrected input changed");
                String modified = original + "\n";
                require(CleanUIFoodAge.transformSource(target, modified) == modified, "modified source accepted");
                byte[] originalCode = LuaCompilerProbe.dump(original, name);
                byte[] expectedCode = LuaCompilerProbe.dump(fixed, name);
                require(!Arrays.equals(originalCode, expectedCode), "correction did not alter compiled prototype");
                Files.writeString(localPane, original);
                previous = CleanUIFoodAge.begin(target, true);
                try {
                    ChunkOrigin origin = new ChunkOrigin(name, localPane.toString(), "CleanUI");
                    LuaClosure actual = LuaCompiler.loadis(new StringReader(original), name, LuaManager.env, origin);
                    require(actual.prototype.origin == origin, "compiler lost CleanUI source origin");
                    require(Arrays.equals(dump(actual), expectedCode), "woven compiler did not write back corrected Reader argument");
                } finally { CleanUIFoodAge.end(previous); }
                previous = CleanUIFoodAge.begin(otherTarget, true);
                try {
                    require(text(CleanUIFoodAge.compilerInput(new StringReader(original), basename(otherTarget), true)).equals(original),
                        "reviewed source transformed under other target identity");
                } finally { CleanUIFoodAge.end(previous); }
                require(Arrays.equals(LuaCompilerProbe.dump(original, name), originalCode), "compiler transformed input outside native load scope");
                require(Files.readString(externalPane).equals(original), "Workshop source changed");
                String input = "PZ_CLEANUI_SOURCE/" + target + "; sha256="
                    + HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(externalPane)));
                passed(target.equals(CleanUIFoodAge.TARGET) ? "reviewed-enhanced-renderer" : "reviewed-vanilla-renderer", input);
                if (target.equals(CleanUIFoodAge.VANILLA_TARGET)) {
                    dispatchChecks(original, fixed, enhancedDigest);
                    passed("reviewed-vanilla-dispatch", input);
                }
            }
            System.out.println("CLEANUI_FOOD_AGE_REVIEWED_SOURCE_PASS (woven Reader prototype, unscoped unchanged, Workshop unchanged)");
        } else {
            String reason = "Set PZ_CLEANUI_SOURCE to the reviewed CleanUI version directory";
            for (String id : new String[]{"reviewed-enhanced-renderer", "reviewed-vanilla-renderer", "reviewed-vanilla-dispatch"}) {
                coverage(id, "skipped", "PZ_CLEANUI_SOURCE", reason);
            }
            System.out.println("CLEANUI_FOOD_AGE_REVIEWED_SOURCE_SKIP (" + reason + ")");
        }
        String unreviewed = System.getenv("PZ_CLEANUI_UNREVIEWED_SOURCE");
        if (unreviewed != null && !unreviewed.isBlank()) {
            Path externalPane = Path.of(unreviewed).resolve("42.19").resolve(CleanUIFoodAge.TARGET);
            byte[] before = Files.readAllBytes(externalPane);
            String original = Files.readString(externalPane);
            require(CleanUIFoodAge.transformSource(original) == original, "unreviewed fixture must not be a reviewed source");
            for (String resolved : providerPaths(pane)) {
                files.activeFileMap.put(CleanUIFoodAge.TARGET.toLowerCase(Locale.ROOT), resolved);
                String name = basename(resolved);
                byte[] expected = LuaCompilerProbe.dump(original, name);
                previous = CleanUIFoodAge.begin(CleanUIFoodAge.TARGET, true);
                try {
                    require(Arrays.equals(LuaCompilerProbe.dump(original, name), expected), "unreviewed native-label prototype changed");
                    require(scope().claimed, "unreviewed native-label input not claimed");
                } finally { CleanUIFoodAge.end(previous); }
            }
            require(Arrays.equals(before, Files.readAllBytes(externalPane)), "unreviewed Workshop source changed");
            passed("unreviewed-renderer", "PZ_CLEANUI_UNREVIEWED_SOURCE/42.19/" + CleanUIFoodAge.TARGET
                + "; sha256=" + HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(before)));
            System.out.println("CLEANUI_FOOD_AGE_UNREVIEWED_SOURCE_PASS (native-label compiler fallback and Workshop bytes unchanged)");
        } else {
            coverage("unreviewed-renderer", "skipped", "PZ_CLEANUI_UNREVIEWED_SOURCE",
                "Set PZ_CLEANUI_UNREVIEWED_SOURCE to the unreviewed CleanUI fixture root (containing 42.19)");
        }
        System.out.println("CLEANUI_FOOD_AGE_CHECKS_PASS (native RunLua and Reader hooks, nested/cached/throwing scope cleanup, unknown/oversized replay, read failure)");
    }
}
