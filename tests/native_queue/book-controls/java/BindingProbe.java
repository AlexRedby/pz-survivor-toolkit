package net.alexredby.bookcontrolsprobe;

import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.Collections;
import java.util.EnumMap;
import java.util.IdentityHashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import me.zed_0xff.zombie_buddy.Patch;
import org.luaj.kahluafork.compiler.FuncState;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.j2se.KahluaTableImpl;
import se.krka.kahlua.stdlib.BaseLib;
import se.krka.kahlua.stdlib.TableLib;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.LuaCallFrame;
import se.krka.kahlua.vm.LuaClosure;
import se.krka.kahlua.vm.Prototype;
import se.krka.kahlua.vm.UpValue;
import zombie.Lua.LuaManager;
import zombie.core.Core;

/** Counts actual production checker results during a disposable, untimed Lua call bank. */
public final class BindingProbe {
    private static final String COMPILER = "net.alexredby.pztoolkitjavapatches.QueueBindingCompiler";
    private static final String[] SCOPES = {"evaluateMove", "evaluateCancel", "previewMove", "previewCancel",
            "panelUpdate", "observeActiveEdit", "transferSource", "cartStatus"};
    private static final Object ABSENT = new Object();
    private static final Object FOREIGN = new Object();
    private static final J2SEPlatform PLATFORM = new J2SEPlatform();
    private static final Object PAIRS, IPAIRS, META;
    static {
        KahluaTable standard = PLATFORM.newTable();
        TableLib.register(PLATFORM, standard);
        PAIRS = own(own(standard, "table"), "pairs");
        IPAIRS = own(own(standard, "table"), "ipairs");
        BaseLib.register(standard);
        META = own(standard, "getmetatable");
    }

    enum Site {
        BC("Compat", 2), Fridge("Compat", 3), Class("Compat", 0), ClassLifecycle("Compat", 0),
        Carts("Carts", 4), Radio("Policy", 0), NativeHelpers("Policy", 0), NativeLifecycle("Policy", 0);
        final String filename;
        final int captureArity;
        Site(String module, int captureArity) {
            this.filename = "ActionQueue" + module + ".lua";
            this.captureArity = captureArity;
        }
        boolean lifecycle() { return this == ClassLifecycle || this == NativeLifecycle; }
    }

    private record Factory(Site site, Prototype owner, int index, int cell, JavaFunction original) {}
    private record Cached(Site site, UpValue cell, JavaFunction original, JavaFunction wrapper) {}
    private static final class Counts {
        int captures, hits, fallbacks, eligible, environmentRejected, inputRejected, transferStopFallbacks;
    }

    private static KahluaTableImpl ordinary(Object value) {
        if (value == null || value.getClass() != KahluaTableImpl.class) return null;
        KahluaTableImpl table = (KahluaTableImpl) value;
        return table.getRewriteTable() == null && table.delegate.getClass() == LinkedHashMap.class ? table : null;
    }

    /** Inspect exact table storage without a Lua getter or access-order map read. */
    private static Object stored(KahluaTableImpl table, Object key) {
        for (var entry : table.delegate.entrySet()) {
            if (key.equals(entry.getKey())) return entry.getValue();
        }
        return ABSENT;
    }

    private static Object own(Object owner, Object key) {
        KahluaTableImpl table = ordinary(owner);
        Object value = table == null ? ABSENT : stored(table, key);
        return value == ABSENT ? null : value;
    }

    private static boolean plain(Object value) {
        KahluaTableImpl table = ordinary(value);
        return table != null && table.getMetatable() == null;
    }

    private static Map<String, Boolean> environment(KahluaTable env) {
        Map<String, Boolean> flags = new LinkedHashMap<>();
        flags.put("exactTable", env.getClass() == KahluaTableImpl.class);
        flags.put("linkedHashMap", env instanceof KahluaTableImpl table && table.delegate.getClass() == LinkedHashMap.class);
        flags.put("noRewrite", env instanceof KahluaTableImpl table && table.getRewriteTable() == null);
        flags.put("noMetatable", env.getMetatable() == null);
        flags.put("globalSelf", own(env, "_G") == env);
        flags.put("canonicalPairs", own(env, "pairs") == PAIRS);
        flags.put("canonicalIpairs", own(env, "ipairs") == IPAIRS);
        flags.put("canonicalGetmetatable", own(env, "getmetatable") == META);
        flags.put("debugDisabled", !Core.debug);
        return flags;
    }

    private static String source(Prototype prototype) {
        String name = prototype.origin.filename();
        if (name == null) return "";
        name = name.replace('\\', '/');
        return name.substring(name.lastIndexOf('/') + 1).replaceFirst("^@", "");
    }

    private static boolean ownedSource(Prototype prototype) {
        String source = source(prototype);
        return "PZSurvivorToolkit".equals(prototype.origin.modId()) &&
                (source.equals("ActionQueueCompat.lua") || source.equals("ActionQueuePolicy.lua")
                        || source.equals("ActionQueueCarts.lua"));
    }

    private static boolean compilerFunction(Object value) {
        return value instanceof JavaFunction && value.getClass().getNestHost().getName().equals(COMPILER);
    }

    private static Object field(Object owner, String name) throws ReflectiveOperationException {
        Field member = owner.getClass().getDeclaredField(name);
        member.setAccessible(true);
        return member.get(owner);
    }

    private static Object capture(Object callback, String className) throws ReflectiveOperationException {
        Field found = null;
        for (Field member : callback.getClass().getDeclaredFields()) {
            if (!member.getType().getName().equals(className)) continue;
            if (found != null) throw new IllegalStateException("Ambiguous compiler capture: " + className);
            found = member;
        }
        if (found == null) throw new IllegalStateException("Missing compiler capture: " + className);
        found.setAccessible(true);
        return found.get(callback);
    }

    private static Site site(JavaFunction callback) throws ReflectiveOperationException {
        Object specification = capture(callback, COMPILER + "$Site");
        return Site.valueOf((String) field(specification, "key"));
    }

    /** Verified transform emits LOADK factory, argument reads, CALL, SETUPVAL checker. */
    private static int checkerCell(Prototype prototype, int index, int arity) {
        int slot = -1;
        int[] code = prototype.code;
        for (int pc = 0; pc < code.length; pc++) {
            int load = code[pc];
            if (FuncState.GET_OPCODE(load) != FuncState.OP_LOADK || FuncState.GETARG_Bx(load) != index) continue;
            if (slot != -1 || pc + arity + 2 >= code.length)
                throw new IllegalStateException("Ambiguous factory instruction");
            int call = code[pc + arity + 1], save = code[pc + arity + 2];
            int register = FuncState.GETARG_A(load);
            slot = FuncState.GETARG_B(save);
            if (FuncState.GET_OPCODE(call) != FuncState.OP_CALL || FuncState.GETARG_A(call) != register
                    || FuncState.GETARG_B(call) != arity + 1 || FuncState.GETARG_C(call) != 2
                    || FuncState.GET_OPCODE(save) != FuncState.OP_SETUPVAL || FuncState.GETARG_A(save) != register
                    || slot >= prototype.numUpvalues)
                throw new IllegalStateException("Unknown factory/checker instruction layout");
        }
        if (slot < 0) throw new IllegalStateException("Factory instruction missing");
        return slot;
    }

    private final KahluaTable env;
    private final Set<LuaClosure> closures = Collections.newSetFromMap(new IdentityHashMap<>());
    private final Set<Prototype> prototypes = Collections.newSetFromMap(new IdentityHashMap<>());
    private final Map<Site, Factory> factories = new EnumMap<>(Site.class);
    private final Map<Factory, JavaFunction> patched = new LinkedHashMap<>();
    private final Map<UpValue, Cached> cached = new IdentityHashMap<>();
    private final Map<String, Map<Site, Counts>> observations = new LinkedHashMap<>();
    private Map<Site, Counts> current;
    private boolean running;

    BindingProbe(KahluaTable env, List<LuaClosure> roots) throws ReflectiveOperationException {
        this.env = env;
        for (LuaClosure root : roots) discover(root, 0);
    }

    private void discover(LuaClosure closure, int depth) throws ReflectiveOperationException {
        if (!ownedSource(closure.prototype) || !closures.add(closure)) return;
        if (closures.size() > 1024 || depth > 64 || closure.env != env)
            throw new IllegalStateException("Unverified binding closure graph");
        discover(closure.prototype, depth);
        for (UpValue cell : closure.upvalues) {
            if (cell != null && cell.getValue() instanceof LuaClosure child) discover(child, depth + 1);
        }
    }

    private void discover(Prototype prototype, int depth) throws ReflectiveOperationException {
        if (!prototypes.add(prototype)) return;
        if (depth > 64 || prototypes.size() > 4096 || !ownedSource(prototype))
            throw new IllegalStateException("Unverified binding prototype graph");
        for (int index = 0; index < prototype.constants.length; index++) {
            if (!compilerFunction(prototype.constants[index])) continue;
            JavaFunction original = (JavaFunction) prototype.constants[index];
            Site site = site(original);
            if (!site.filename.equals(source(prototype)) || capture(original, Prototype.class.getName()) != prototype
                    || capture(original, KahluaTableImpl.class.getName()) != env)
                throw new IllegalStateException("Foreign native binding factory: " + site);
            Factory factory = new Factory(site, prototype, index, checkerCell(prototype, index, site.captureArity), original);
            if (factories.putIfAbsent(site, factory) != null) throw new IllegalStateException("Duplicate binding factory: " + site);
        }
        for (Prototype child : prototype.prototypes) discover(child, depth + 1);
    }

    private Cached checker(Factory factory, LuaClosure caller, JavaFunction original) throws ReflectiveOperationException {
        if (!compilerFunction(original) || site(original) != factory.site ||
                capture(original, LuaClosure.class.getName()) != caller)
            throw new IllegalStateException("Foreign cached checker: " + factory.site);
        Site site = factory.site;
        Object token = site.captureArity == 0 ? null : capture(original, COMPILER + "$Token");
        UpValue cell = caller.upvalues[factory.cell];
        JavaFunction wrapper = (frame, arguments) -> {
            if (!running || current == null) throw new IllegalStateException("Binding checker escaped its probe");
            Counts count = current.get(site);
            boolean trusted = trusted(frame, caller, site, arguments);
            boolean eligible = trusted && inputs(site, frame, arguments, token);
            if (eligible) count.eligible++;
            else if (!trusted) count.environmentRejected++;
            else count.inputRejected++;
            boolean wrappedStop = eligible && site == Site.NativeLifecycle
                    && transferStopDifference(frame.get(0), own(frame.get(1), "methods"), frame.get(2));
            int returns = original.call(frame, arguments);
            Object result = frame.get(frame.getTop() - 1);
            if (returns != 1 || result != null && result != Boolean.TRUE)
                throw new IllegalStateException("Unexpected checker result: " + site);
            if (result == Boolean.TRUE) {
                count.hits++;
                if (!eligible) throw new IllegalStateException("Hit lacked strict eligibility: " + site);
            } else {
                count.fallbacks++;
                if (wrappedStop) count.transferStopFallbacks++;
            }
            return returns;
        };
        return new Cached(site, cell, original, wrapper);
    }

    private void patch() throws ReflectiveOperationException {
        for (Factory factory : factories.values()) {
            for (LuaClosure closure : closures) {
                if (closure.prototype != factory.owner) continue;
                UpValue cell = closure.upvalues[factory.cell];
                Object value = cell.getValue();
                if (value == null || cached.containsKey(cell)) continue;
                if (!(value instanceof JavaFunction original)) throw new IllegalStateException("Foreign checker value");
                Cached binding = checker(factory, closure, original);
                cached.put(cell, binding);
                cell.setValue(binding.wrapper);
            }
            JavaFunction wrapper = (frame, arguments) -> {
                if (!running || current == null) throw new IllegalStateException("Binding factory escaped its probe");
                LuaClosure caller = frame.coroutine.getParentNoAssert(1).closure;
                if (caller.prototype != factory.owner || caller.env != env || arguments != factory.site.captureArity)
                    throw new IllegalStateException("Foreign factory caller: " + factory.site);
                current.get(factory.site).captures++;
                int returns = factory.original.call(frame, arguments);
                int slot = frame.getTop() - 1;
                if (returns != 1 || !(frame.get(slot) instanceof JavaFunction original))
                    throw new IllegalStateException("Missing compiler checker: " + factory.site);
                try {
                    Cached binding = checker(factory, caller, original);
                    if (binding.cell.getValue() != null || cached.putIfAbsent(binding.cell, binding) != null)
                        throw new IllegalStateException("Checker captured outside its original cache: " + factory.site);
                    frame.set(slot, binding.wrapper);
                } catch (ReflectiveOperationException failure) {
                    throw new IllegalStateException("Unrecognized checker capture", failure);
                }
                return returns;
            };
            patched.put(factory, wrapper);
            factory.owner.constants[factory.index] = wrapper;
        }
    }

    private boolean restore() {
        boolean intact = true;
        for (Cached binding : cached.values()) {
            Object value = binding.cell.getValue();
            if (value != binding.wrapper) intact = false;
            binding.cell.setValue(binding.original);
            intact &= binding.cell.getValue() == binding.original;
        }
        for (var entry : patched.entrySet()) {
            Factory factory = entry.getKey();
            intact &= factory.owner.constants[factory.index] == entry.getValue();
            factory.owner.constants[factory.index] = factory.original;
            intact &= factory.owner.constants[factory.index] == factory.original;
        }
        cached.clear();
        patched.clear();
        return intact;
    }

    private boolean trusted(LuaCallFrame frame, LuaClosure caller, Site site, int args) {
        var parent = frame.coroutine.getParentNoAssert(1);
        return parent != null && parent.closure == caller && caller.env == env && !Core.debug && plain(env)
                && own(env, "_G") == env && own(env, "pairs") == PAIRS
                && (site != Site.Fridge || own(env, "getmetatable") == META)
                && (site != Site.NativeHelpers || args == 3 && frame.get(2) == PAIRS)
                && (!site.lifecycle() || args == 4 && own(env, "ipairs") == IPAIRS && frame.get(3) == IPAIRS);
    }

    private static Object raw(Object owner, Object key) {
        for (int hop = 0; hop < 16; hop++) {
            KahluaTableImpl table = ordinary(owner);
            if (table == null) return FOREIGN;
            Object value = stored(table, key);
            if (value != ABSENT) return value;
            owner = table.getMetatable();
            if (owner == null) return null;
        }
        return FOREIGN;
    }

    private static Object lookup(Object owner, String key) {
        for (int hop = 0; hop < 16; hop++) {
            Object direct = raw(owner, key);
            if (direct != null) return direct;
            KahluaTableImpl table = ordinary(owner);
            if (table == null) return FOREIGN;
            Object meta = table.getMetatable();
            if (meta == null) return null;
            owner = raw(meta, "__index");
            if (owner == null) return null;
        }
        return FOREIGN;
    }

    /** Attribute only the first differing reference. Lua alone validates the private guard and decides. */
    static boolean transferStopDifference(Object action, Object methods, Object fields) {
        Object guard = own(action, "toolkitTransferGuard");
        if (!plain(guard) || !"ISInventoryTransferAction".equals(lookup(action, "Type"))) return false;
        for (int index = 1; index <= 64; index++) {
            if (!(raw(fields, (double) index) instanceof String name)) return false;
            Object actual = lookup(action, name), expected = lookup(methods, name);
            if (unsupportedLifecycleValue(actual) || unsupportedLifecycleValue(expected)) return false;
            if (actual != expected)
                return name.equals("stop") && actual instanceof LuaClosure && expected instanceof LuaClosure
                        && own(guard, "stop") == actual && own(guard, "original") == expected;
        }
        return false;
    }

    private static boolean unsupportedLifecycleValue(Object value) {
        return value == FOREIGN || value instanceof Double number && number.isNaN();
    }

    private static boolean inputs(Site site, LuaCallFrame frame, int arguments, Object token) {
        if (site.captureArity != 0) return arguments == 0 && tokenTables(site, token);
        int expectedArity = site.lifecycle() ? 4 : site == Site.NativeHelpers ? 3 : 2;
        if (arguments != expectedArity || ordinary(frame.get(0)) == null) return false;
        Object owner = frame.get(0), expected = frame.get(1);
        if (site == Site.NativeLifecycle) {
            if (!plain(expected)) return false;
            expected = own(expected, "methods");
        }
        KahluaTableImpl methods = ordinary(expected);
        if (methods == null) return false;
        if (site.lifecycle()) {
            Object fields = frame.get(2);
            for (int index = 1; index <= 64; index++) {
                Object field = raw(fields, (double) index);
                if (field == null) return true;
                if (!(field instanceof String name) || unsupportedLifecycleValue(lookup(owner, name))
                        || unsupportedLifecycleValue(lookup(methods, name))) return false;
            }
            return false;
        }
        if (methods.getMetatable() != null || methods.delegate.size() > 128) return false;
        for (var entry : methods.delegate.entrySet()) {
            Object value = entry.getValue();
            if (!(entry.getKey() instanceof String name) || value == null || value instanceof Double number && number.isNaN()
                    || lookup(owner, name) == FOREIGN) return false;
        }
        return true;
    }

    private static boolean tokenTables(Site site, Object token) {
        if (token == null) return false;
        try {
            for (Object binding : (Object[]) field(token, "bindings")) {
                if (ordinary(field(binding, "owner")) == null || !plain(field(binding, "expected"))) return false;
            }
            if (site != Site.Fridge) return true;
            Object tree = field(token, "tree");
            if (tree == null || !plain(field(tree, "constants"))) return false;
            for (Object map : (Object[]) field(tree, "maps")) {
                if (!plain(field(map, "descriptor")) || !plain(field(map, "map")) || !plain(field(map, "values"))) return false;
            }
            return true;
        } catch (ReflectiveOperationException failure) {
            throw new IllegalStateException("Unrecognized captured binding token", failure);
        }
    }

    KahluaTable run(LuaCallFrame frame, Object callbacks) throws ReflectiveOperationException {
        KahluaTable receipt = PLATFORM.newTable();
        receipt.rawset("schema", 2.0);
        receipt.rawset("scope", "disposable-same-frame-native-checkers");
        receipt.rawset("environmentBefore", asTable(environment(env)));
        boolean restored;
        try {
            running = true;
            patch();
            for (String name : SCOPES) {
                if (!(own(callbacks, name) instanceof LuaClosure callback) || callback.env != env)
                    throw new IllegalStateException("Missing source-owned fixture callback: " + name);
                current = new EnumMap<>(Site.class);
                for (Site site : Site.values()) current.put(site, new Counts());
                observations.put(name, current);
                Object[] result = frame.getThread().pcall(callback, new Object[0]);
                if (result.length == 0 || result[0] != Boolean.TRUE)
                    throw new IllegalStateException("Native binding fixture callback failed: " + name + ": " +
                            (result.length > 1 ? result[1] : "missing return"));
            }
        } finally {
            running = false;
            current = null;
            restored = restore();
        }
        receipt.rawset("restored", restored);
        receipt.rawset("environmentAfter", asTable(environment(env)));
        KahluaTable sites = PLATFORM.newTable();
        for (Site site : Site.values()) sites.rawset(site.name(), factories.containsKey(site));
        receipt.rawset("factorySites", sites);
        KahluaTable scopes = PLATFORM.newTable();
        for (var scope : observations.entrySet()) {
            KahluaTable values = PLATFORM.newTable();
            for (var entry : scope.getValue().entrySet()) {
                Counts c = entry.getValue();
                KahluaTable counters = asTable(Map.of("factoryCalls", (double) c.captures,
                        "hits", (double) c.hits, "fallbacks", (double) c.fallbacks, "eligible", (double) c.eligible,
                        "environmentRejected", (double) c.environmentRejected, "inputRejected", (double) c.inputRejected));
                if (entry.getKey() == Site.NativeLifecycle)
                    counters.rawset("transferStopFallbacks", (double) c.transferStopFallbacks);
                values.rawset(entry.getKey().name(), counters);
            }
            scopes.rawset(scope.getKey(), values);
        }
        receipt.rawset("entrypoints", scopes);
        return receipt;
    }

    private static KahluaTable asTable(Map<String, ?> values) {
        KahluaTable table = PLATFORM.newTable();
        values.forEach(table::rawset);
        return table;
    }

    private static void moduleRoots(List<LuaClosure> roots, Object owner) {
        KahluaTableImpl table = ordinary(owner);
        if (table == null) return;
        for (Object entry : table.delegate.values()) if (entry instanceof LuaClosure closure) roots.add(closure);
    }

    // OnExit runs from GameLoadingState in another package after inlining.
    public static void install(KahluaTable env) {
        env.rawset("bookControlsBindingProbe", (JavaFunction) (frame, arguments) -> {
            if (arguments != 1 || !plain(frame.get(0))) throw new IllegalStateException("Binding probe requires its fixed callback table");
            List<LuaClosure> roots = new ArrayList<>();
            Object toolkit = own(env, "PZSurvivorToolkit");
            for (String name : List.of("ActionQueueCompat", "ActionQueuePolicy", "ActionQueueCarts"))
                moduleRoots(roots, own(toolkit, name));
            Object radio = own(own(own(toolkit, "ActionQueueDefinitions"), "entries"), "native.ISRadioAction");
            moduleRoots(roots, own(radio, "behavior"));
            try {
                return frame.push(new BindingProbe(env, roots).run(frame, frame.get(0)));
            } catch (ReflectiveOperationException failure) {
                throw new IllegalStateException("Unrecognized compiler binding probe layout", failure);
            }
        });
    }

    @Patch(className="zombie.gameStates.GameLoadingState", methodName="exit", warmUp=true, strictMatch=true)
    public static final class Install {
        @Patch.OnExit
        public static void exit() {
            if (LuaManager.env != null) install(LuaManager.env);
        }
    }
}
