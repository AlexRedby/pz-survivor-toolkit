import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.lang.instrument.Instrumentation;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import me.zed_0xff.zombie_buddy.Patch;
import net.alexredby.optimizertrial.Main;
import net.bytebuddy.ByteBuddy;
import net.bytebuddy.asm.Advice;
import net.bytebuddy.dynamic.loading.ClassLoadingStrategy;
import net.bytebuddy.implementation.MethodCall;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaThread;
import se.krka.kahlua.vm.LuaClosure;
import zombie.Lua.Event;
import zombie.Lua.LuaEventManager;
import zombie.Lua.LuaManager;
import zombie.network.GameServer;

import static net.bytebuddy.matcher.ElementMatchers.named;

public final class GridReceiptChecks {
    private static final String PREFIX = "[OptimizerTrial] LoadGridsquare handlers phase=";
    private static final List<Object> flushReasons = new ArrayList<>();
    private static LuaClosure compiled;

    public static void main(String[] args) throws Exception {
        var originalOut = System.out;
        var originalErr = System.err;
        var output = new ByteArrayOutputStream();
        var log = new PrintStream(output, true, StandardCharsets.UTF_8);
        var platform = J2SEPlatform.getInstance();
        LuaManager.env = platform.newTable();
        LuaManager.thread = new KahluaThread(platform, LuaManager.env);
        LuaManager.env.rawset("PZOptimizerTrialTelemetryFlush", (JavaFunction) (frame, count) -> {
            flushReasons.add(frame.get(0));
            return 0;
        });
        compiled = closure("Example.lua", "Example.Mod-1");
        Method enter = applyEnterAdvice();
        GameServer.server = "server".equals(args[0]);
        try {
            System.setOut(log);
            System.setErr(log);
            Main.main(new String[0]);
            if ("client".equals(args[0])) {
                checkClient(enter, output, log);
            } else {
                enter.invoke(null, false);
                Main.WorldExit.enter();
                require(flushReasons.isEmpty(), "Ineligible process called the telemetry hook");
                String expected = "unknown".equals(args[0])
                        ? "[OptimizerTrial] current bridge failed: unsupported arm\n" : "";
                require(output.toString(StandardCharsets.UTF_8).equals(expected), "Ineligible process wrote a snapshot");
            }
        } finally {
            System.setOut(originalOut);
            System.setErr(originalErr);
        }
        DriveEventsChecks.run("client".equals(args[0]));
        System.out.println("GRID_RECEIPT_CHECKS_PASS");
    }

    private static void checkClient(Method enter, ByteArrayOutputStream output, PrintStream log) throws Exception {
        String ready = "[OptimizerTrial] current bridge ready mode=" + System.getProperty("pz.optimizerTrial.arm") + "\n";
        require(output.toString(StandardCharsets.UTF_8).equals(ready), "Existing readiness marker changed");
        output.reset();
        try {
            enter.invoke(null, true);
            throw new AssertionError("Expected the fixture's entry failure");
        } catch (InvocationTargetException failure) {
            require(failure.getCause() instanceof IllegalStateException, "Entry failure changed");
        }
        require(output.size() == 0, "Captured a failed world entry");

        enter.invoke(null, false);
        Event event = LuaEventManager.AddEvent("LoadGridsquare");
        var unsafe = closure("C:\\private\\Hidden.lua", "unsafe\nINJECTED");
        var late = closure("Late.lua", "<untrusted>");
        event.callbacks.add(unsafe);
        event.callbacks.add(compiled);
        event.callbacks.add(late);
        LuaEventManager.AddEvent("AnotherEvent").callbacks.add(closure("OtherEvent.lua", "Other"));
        Main.Disconnect.enter();
        Main.WorldExit.enter();
        var events = new HashMap<String, Event>();
        LuaEventManager.getEvents(new ArrayList<>(), events);
        require(events.get("LoadGridsquare") == event, "Game event replaced");
        require(event.callbacks.equals(List.of(compiled, unsafe, compiled, late)), "Registration order or duplicates changed");
        require(LuaManager.env.rawget("GRID_TEST_CALLBACK_RAN") == null, "Read-only observation ran an event callback");
        require(flushReasons.equals(List.of("Disconnect", "WorldExit")), "Existing telemetry hooks did not both flush");
        String expected = PREFIX + "enter count=1\n"
                + PREFIX + "enter index=1 file=Example.lua modId=Example.Mod-1 firstLine=2\n"
                + PREFIX + "flush count=4\n"
                + PREFIX + "flush index=1 file=Example.lua modId=Example.Mod-1 firstLine=2\n"
                + PREFIX + "flush index=2 file=- modId=- firstLine=2\n"
                + PREFIX + "flush index=3 file=Example.lua modId=Example.Mod-1 firstLine=2\n"
                + PREFIX + "flush index=4 file=Late.lua modId=- firstLine=2\n";
        require(output.toString(StandardCharsets.UTF_8).equals(expected), "Unexpected ordered or sanitized receipt\n" + output);

        enter.invoke(null, false); // A new world gets its own flush snapshot.
        output.reset();
        System.setOut(new PrintStream(output) {
            @Override public void print(String value) { throw new IllegalStateException("private error details"); }
        });
        Main.WorldExit.enter();
        System.setOut(log);
        require(flushReasons.equals(List.of("Disconnect", "WorldExit", "WorldExit")), "Snapshot failure stopped telemetry");
        require(output.toString(StandardCharsets.UTF_8).equals(PREFIX + "flush status=unavailable\n"),
                "Snapshot failure leaked details or changed readiness status");
    }

    private static LuaClosure closure(String file, String modId) throws Exception {
        var origin = new ChunkOrigin(file, "/private/player-save/Actual.lua", modId);
        var script = "return function()\n    GRID_TEST_CALLBACK_RAN = true\nend";
        var chunk = LuaCompiler.loadstring(script, "arbitrary runtime chunk name", LuaManager.env, origin);
        return new LuaClosure(chunk.prototype.prototypes[0], LuaManager.env);
    }

    private static Method applyEnterAdvice() throws Exception {
        Patch patch = Main.WorldEnter.class.getAnnotation(Patch.class);
        var gameClass = Class.forName(patch.className(), false, GridReceiptChecks.class.getClassLoader());
        require(patch.strictMatch() && patch.methodName().equals("enter") && gameClass.getName().endsWith(".IngameState"),
                "Wrong native game lifecycle target");
        gameClass.getDeclaredMethod(patch.methodName());
        var field = Class.forName("me.zed_0xff.zombie_buddy.Loader").getDeclaredField("g_instrumentation");
        field.setAccessible(true);
        var instrumentation = (Instrumentation) field.get(null);
        require(instrumentation != null, "Native ZombieBuddy agent did not initialize");
        var transform = Class.forName("me.zed_0xff.zombie_buddy.PatchTransformer").getDeclaredMethod(
                "transformPatchClass", Class.class, Instrumentation.class, int.class, boolean.class);
        transform.setAccessible(true);
        var advice = (Class<?>) transform.invoke(null, Main.WorldEnter.class, instrumentation, 0, false);
        var target = new ByteBuddy().subclass(Object.class).name("foreign.grid.GridReceiptTarget")
                .defineMethod("enter", void.class, java.lang.reflect.Modifier.PUBLIC | java.lang.reflect.Modifier.STATIC)
                .withParameters(boolean.class)
                .intercept(MethodCall.invoke(GridReceiptChecks.class.getMethod("targetBody", boolean.class)).withAllArguments())
                .visit(Advice.to(advice).on(named("enter")))
                .make().load(GridReceiptChecks.class.getClassLoader(), ClassLoadingStrategy.Default.WRAPPER).getLoaded();
        return target.getMethod("enter", boolean.class);
    }

    public static void targetBody(boolean fails) {
        if (fails) throw new IllegalStateException("fixture entry failure");
        LuaEventManager.AddEvent("LoadGridsquare").callbacks.add(compiled);
    }

    private static void require(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
}
