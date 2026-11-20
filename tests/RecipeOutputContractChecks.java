import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.KahluaThread;
import se.krka.kahlua.vm.LuaClosure;
import se.krka.kahlua.vm.Prototype;
import zombie.Lua.LuaManager;

/** Actual installed Lua compiler/interpreter and game closure metadata, without a game window. */
public final class RecipeOutputContractChecks {
    private static void filenames(Prototype prototype, String filename) {
        prototype.filename = filename;
        for (Prototype child : prototype.prototypes) filenames(child, filename);
    }
    private static LuaClosure compile(String source, String filename, KahluaTable environment) throws Exception {
        LuaClosure closure = LuaCompiler.loadstring(source, filename, environment);
        filenames(closure.prototype, filename.startsWith("@") ? filename.substring(1) : filename);
        return closure;
    }
    public static void main(String[] args) throws Exception {
        if (args.length < 2) throw new IllegalArgumentException("game-java-root fixture...");
        Path game = Path.of(args[0]);
        for (int index = 1; index < args.length; index++) {
            var platform = J2SEPlatform.getInstance();
            var environment = platform.newTable();
            environment.rawset("_G", environment);
            se.krka.kahlua.stdlib.BaseLib.register(environment);
            se.krka.kahlua.j2se.MathLib.register(platform, environment);
            se.krka.kahlua.stdlib.RandomLib.register(platform, environment);
            se.krka.kahlua.stdlib.StringLib.register(platform, environment);
            se.krka.kahlua.stdlib.CoroutineLib.register(platform, environment);
            se.krka.kahlua.stdlib.OsLib.register(platform, environment);
            se.krka.kahlua.stdlib.TableLib.register(platform, environment);
            LuaCompiler.register(environment);
            var thread = new KahluaThread(System.out, platform, environment);
            thread.debugOwnerThread = Thread.currentThread();
            try (var stream = Files.newInputStream(game.resolve("stdlib.lbc"))) {
                thread.call(Prototype.loadByteCode(stream, environment), new Object[0]);
            }
            environment.rawset("NativeReadText", (JavaFunction)(frame, count) -> {
                try { return frame.push(Files.readString(Path.of((String)frame.get(0)))); }
                catch (Exception error) { throw new RuntimeException(error); }
            });
            environment.rawset("NativeFileExists", (JavaFunction)(frame, count) ->
                frame.push(Files.isRegularFile(Path.of((String)frame.get(0)))));
            environment.rawset("NativeMetatableMatches", (JavaFunction)(frame, count) ->
                frame.push(frame.get(0) instanceof KahluaTable table && table.getMetatable() == frame.get(1)));
            environment.rawset("dofile", (JavaFunction)(frame, count) -> {
                try {
                    String filename = (String)frame.get(0);
                    return frame.push(frame.getThread().call(compile(Files.readString(Path.of(filename)), filename, environment), new Object[0]));
                } catch (Exception error) { throw new RuntimeException(error); }
            });
            environment.rawset("NativeFirstLineOfClosure", (JavaFunction)(frame, count) ->
                frame.push((double)LuaManager.GlobalObject.getFirstLineOfClosure((LuaClosure)frame.get(0))));
            environment.rawset("NativeFilenameOfClosure", (JavaFunction)(frame, count) ->
                frame.push(LuaManager.GlobalObject.getFilenameOfClosure((LuaClosure)frame.get(0))));
            environment.rawset("loadfile", (JavaFunction)(frame, count) -> {
                try {
                    String filename = (String)frame.get(0);
                    return frame.push(compile(Files.readString(Path.of(filename)), filename, environment));
                } catch (Exception error) { throw new RuntimeException(error); }
            });
            environment.rawset("loadstring", (JavaFunction)(frame, count) -> {
                try { return frame.push(compile((String)frame.get(0), count > 1 ? (String)frame.get(1) : "fixture", environment)); }
                catch (Exception error) { throw new RuntimeException(error); }
            });
            Path fixture = Path.of(args[index]);
            Object[] result = thread.pcall(compile(Files.readString(fixture), fixture.toString(), environment), new Object[0]);
            if (!Boolean.TRUE.equals(result[0])) throw new AssertionError(Arrays.toString(result));
            System.out.println("RECIPE_OUTPUT_STOCK_KAHLUA_CONTRACT_PASS " + fixture.getFileName());
        }
    }
}
