package net.alexredby.bookcontrolsprobe;

import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.lang.management.ManagementFactory;
import java.lang.management.ThreadMXBean;
import java.security.MessageDigest;
import java.security.ProtectionDomain;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.IdentityHashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import me.zed_0xff.zombie_buddy.Loader;
import me.zed_0xff.zombie_buddy.Patch;
import net.bytebuddy.ByteBuddy;
import net.bytebuddy.asm.Advice;
import net.bytebuddy.dynamic.ClassFileLocator;
import net.bytebuddy.pool.TypePool;
import static net.bytebuddy.matcher.ElementMatchers.*;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.LuaCallFrame;
import se.krka.kahlua.vm.LuaClosure;
import se.krka.kahlua.vm.Prototype;
import zombie.Lua.LuaManager;

/** Counts actual calls in one live reader/equipment comparison, then removes the JVM observer. */
public final class EquipmentProfile {
    private static final String BINARY = "se.krka.kahlua.vm.LuaCallFrame";
    private static final String TARGET = BINARY.replace('.', '/');
    private static final String SOURCE = "5262c43f69d463803a0dc1605e4e0edb8a6ae4d768b62c58feaab141a1c3c890";
    private static final List<String> ENTRYPOINTS = List.of("evaluateMove", "previewMove");
    private static final List<String> ROLES = List.of("policyInspect", "definitionsInspect", "matchesNative",
            "executionInspect", "capacityDeferred", "returnExecutionSupported", "cartInvolvement", "compatTransferPerform");
    private static final Object[] NO_ARGS = {};
    private static final ThreadMXBean THREADS = ManagementFactory.getThreadMXBean();
    private static final com.sun.management.ThreadMXBean ALLOCATION =
            THREADS instanceof com.sun.management.ThreadMXBean allocating ? allocating : null;
    private static volatile Trace active;

    private record Trace(Thread owner, IdentityHashMap<Prototype, Integer> counts) {
        Trace() { this(Thread.currentThread(), new IdentityHashMap<>()); }
    }

    public static void onFrame(LuaCallFrame frame) {
        Trace trace = active;
        LuaClosure closure = frame.closure;
        if (trace != null && Thread.currentThread() == trace.owner && closure != null) {
            trace.counts.merge(closure.prototype, 1, Integer::sum);
        }
    }

    public static final class Observer {
        @Advice.OnMethodEnter
        public static void enter(@Advice.This LuaCallFrame frame) { EquipmentProfile.onFrame(frame); }
    }

    static byte[] weave(byte[] source) {
        var locator = new ClassFileLocator.Compound(ClassFileLocator.Simple.of(BINARY, source),
                ClassFileLocator.ForClassLoader.of(LuaCallFrame.class.getClassLoader()));
        var type = TypePool.Default.of(locator).describe(BINARY).resolve();
        var method = named("init").and(takesArguments(0)).and(returns(void.class));
        if (type.getDeclaredMethods().filter(method).size() != 1)
            throw new IllegalStateException("Unsupported Kahlua frame-init descriptor");
        return new ByteBuddy().ignore(none()).redefine(type, locator).visit(Advice.to(Observer.class).on(method)).make().getBytes();
    }

    private static void validateSource() throws Exception {
        try (var source = LuaCallFrame.class.getResourceAsStream("LuaCallFrame.class")) {
            if (source == null || !SOURCE.equals(HexFormat.of().formatHex(
                    MessageDigest.getInstance("SHA-256").digest(source.readAllBytes()))))
                throw new IllegalStateException("Unsupported installed Kahlua frame source");
        }
    }

    private static final class Transform implements ClassFileTransformer {
        final boolean observe;
        byte[] source;
        RuntimeException failure;
        Transform(boolean observe) { this.observe = observe; }
        @Override public byte[] transform(ClassLoader loader, String name, Class<?> type,
                ProtectionDomain domain, byte[] bytes) {
            if (type != LuaCallFrame.class || !TARGET.equals(name)) return null;
            source = bytes.clone();
            if (!observe) return null;
            try { return weave(bytes); }
            catch (RuntimeException error) { failure = error; return null; }
        }
    }

    private static Object invoke(LuaCallFrame frame, Object callback) {
        var result = frame.getThread().pcall(callback, NO_ARGS);
        if (result.length != 2 || result[0] != Boolean.TRUE)
            throw new IllegalStateException("Equipment decision callback failed: " + (result.length > 1 ? result[1] : "missing result"));
        return result[1];
    }

    private static KahluaTable table(LuaCallFrame frame) { return frame.getPlatform().newTable(); }

    private static KahluaTable origins(LuaCallFrame frame, Object roots, List<String> required) {
        if (!(roots instanceof KahluaTable callbacks)) throw new IllegalStateException("Missing equipment source callbacks");
        KahluaTable result = table(frame);
        for (String name : required) {
            if (!(callbacks.rawget(name) instanceof LuaClosure closure))
                throw new IllegalStateException("Missing source-owned equipment callback: " + name);
            KahluaTable source = table(frame);
            source.rawset("source", filename(closure.prototype));
            source.rawset("mod", closure.prototype.origin.modId() == null ? Boolean.FALSE : closure.prototype.origin.modId());
            result.rawset(name, source);
        }
        return result;
    }

    private static String filename(Prototype prototype) {
        String name = prototype.origin.filename();
        if (name == null) return "";
        name = name.replace('\\', '/');
        return name.substring(name.lastIndexOf('/') + 1).replaceFirst("^@", "");
    }

    private static KahluaTable counts(LuaCallFrame frame, Trace trace, KahluaTable roles) {
        KahluaTable result = table(frame), byRole = table(frame), bySource = table(frame);
        for (String role : ROLES) {
            LuaClosure callback = (LuaClosure) roles.rawget(role);
            byRole.rawset(role, (double) trace.counts.getOrDefault(callback.prototype, 0));
        }
        Map<String, Integer> files = new LinkedHashMap<>();
        for (var entry : trace.counts.entrySet()) {
            String name = filename(entry.getKey());
            if (!name.isEmpty()) files.merge(name, entry.getValue(), Integer::sum);
        }
        files.forEach((name, calls) -> bySource.rawset(name, calls.doubleValue()));
        result.rawset("roles", byRole);
        result.rawset("sources", bySource);
        return result;
    }

    static KahluaTable trace(LuaCallFrame frame, Instrumentation instrumentation) throws Exception {
        validateSource();
        if (active != null || instrumentation == null || !instrumentation.isRetransformClassesSupported() || !instrumentation.isModifiableClass(LuaCallFrame.class))
            throw new IllegalStateException("Cannot attach disposable equipment observer");
        if (!(frame.get(0) instanceof KahluaTable callbacks) || !(frame.get(1) instanceof KahluaTable roles))
            throw new IllegalStateException("Missing equipment profile callbacks");
        KahluaTable sourceRoles = origins(frame, roles, ROLES);
        KahluaTable producers = origins(frame, frame.get(2), List.of("equip", "read", "transfer", "transferPerform", "cleanPane"));
        Transform attach = new Transform(true), verifyRestore = new Transform(false);
        Map<String, Trace> traces = new LinkedHashMap<>();
        Map<String, Object> decisions = new LinkedHashMap<>();
        instrumentation.addTransformer(attach, true);
        try {
            instrumentation.retransformClasses(LuaCallFrame.class);
            if (attach.source == null || attach.failure != null) throw new IllegalStateException("Equipment observer installation failed", attach.failure);
            for (String name : ENTRYPOINTS) {
                Trace trace = new Trace();
                active = trace;
                decisions.put(name, invoke(frame, callbacks.rawget(name)));
                active = null;
                if (trace.counts.isEmpty() || trace.counts.size() > 4096)
                    throw new IllegalStateException("Missing or unbounded equipment profile: " + name);
                traces.put(name, trace);
            }
        } finally {
            active = null;
            boolean removed = instrumentation.removeTransformer(attach);
            instrumentation.addTransformer(verifyRestore, true);
            try { instrumentation.retransformClasses(LuaCallFrame.class); }
            finally { instrumentation.removeTransformer(verifyRestore); }
            if (!removed || attach.source == null || !Arrays.equals(attach.source, verifyRestore.source))
                throw new IllegalStateException("Original Kahlua frame observer bytes not restored");
        }
        KahluaTable result = table(frame), rows = table(frame), results = table(frame);
        for (String name : ENTRYPOINTS) {
            rows.rawset(name, counts(frame, traces.get(name), roles));
            results.rawset(name, decisions.get(name));
        }
        result.rawset("restored", true);
        result.rawset("scope", "disposable-native-lua-frame-entry");
        result.rawset("frameSource", SOURCE);
        result.rawset("roles", sourceRoles);
        result.rawset("producers", producers);
        result.rawset("counts", rows);
        result.rawset("decisions", results);
        return result;
    }

    private static long allocated() {
        return ALLOCATION != null && ALLOCATION.isThreadAllocatedMemorySupported() && ALLOCATION.isThreadAllocatedMemoryEnabled()
                ? ALLOCATION.getThreadAllocatedBytes(Thread.currentThread().threadId()) : -1;
    }

    static Object cpuMillis(long before, long after) {
        if (before == -1 && after == -1) return Boolean.FALSE;
        if (before < 0 || after < before)
            throw new IllegalStateException("Incomplete or nonmonotonic calling-thread CPU counter");
        return (after - before) / 1_000_000.0;
    }

    static int sample(LuaCallFrame frame, int arguments) {
        if (active != null || arguments != 1 || !(frame.get(0) instanceof LuaClosure callback))
            throw new IllegalStateException("Clean equipment sample requires its uninstrumented Lua callback");
        boolean cpuEnabled = THREADS.isCurrentThreadCpuTimeSupported() && THREADS.isThreadCpuTimeEnabled();
        long beforeBytes = allocated();
        long beforeCpu = cpuEnabled ? THREADS.getCurrentThreadCpuTime() : -1;
        long start = System.nanoTime();
        Object result = invoke(frame, callback);
        long elapsed = System.nanoTime() - start;
        long afterCpu = cpuEnabled ? THREADS.getCurrentThreadCpuTime() : -1;
        long afterBytes = allocated();
        Object cpuMs = cpuMillis(beforeCpu, afterCpu);
        Object bytes = beforeBytes >= 0 && afterBytes >= beforeBytes ? (double) (afterBytes - beforeBytes) : Boolean.FALSE;
        return frame.push(result, elapsed / 1_000_000.0) + frame.push(bytes, cpuMs);
    }

    // Keep method references and lambda creation out of the inlined game method.
    public static void install(KahluaTable env) {
        env.rawset("bookControlsEquipmentSample", (JavaFunction) EquipmentProfile::sample);
        env.rawset("bookControlsEquipmentTrace", (JavaFunction) (frame, arguments) -> {
            if (arguments != 3 || frame.getEnvironment() != env)
                throw new IllegalStateException("Expected owned equipment fixture callback table");
            try {
                var field = Loader.class.getDeclaredField("g_instrumentation");
                field.setAccessible(true);
                return frame.push(trace(frame, (Instrumentation) field.get(null)));
            } catch (Exception failure) {
                throw new IllegalStateException("Disposable equipment profile failed", failure);
            }
        });
    }

    @Patch(className="zombie.gameStates.GameLoadingState", methodName="exit", warmUp=true, strictMatch=true)
    public static final class Install {
        @Patch.OnExit public static void exit() {
            if (LuaManager.env != null) EquipmentProfile.install(LuaManager.env);
        }
    }
}
