package net.alexredby.bookcontrolsprobe;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.j2se.KahluaTableImpl;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.KahluaThread;
import se.krka.kahlua.vm.LuaClosure;

/** Exercises the disposable observation against real Kahlua and the shipped compiler. */
public final class BindingProbeChecks {
    private static void check(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    private static Object[] call(KahluaThread thread, LuaClosure callback, Object... args) {
        var result = thread.pcall(callback, args);
        check(result[0] == Boolean.TRUE, Arrays.toString(result));
        return result;
    }

    private static void checkTransferStop(J2SEPlatform platform, List<LuaClosure> roots) {
        var transfer = platform.newTable();
        var methods = platform.newTable();
        var fields = platform.newTable();
        var guard = platform.newTable();
        fields.rawset(1, "start");
        fields.rawset(2, "stop");
        transfer.rawset("Type", "ISInventoryTransferAction");
        transfer.rawset("toolkitTransferGuard", guard);
        transfer.rawset("stop", roots.get(0));
        guard.rawset("stop", roots.get(0));
        guard.rawset("original", roots.get(1));
        methods.rawset("stop", roots.get(1));
        check(BindingProbe.transferStopDifference(transfer, methods, fields), "missed transfer stop difference");
        methods.rawset("start", roots.get(2));
        check(!BindingProbe.transferStopDifference(transfer, methods, fields), "ignored earlier lifecycle difference");
        transfer.rawset("start", roots.get(2));
        guard.rawset("original", roots.get(2));
        check(!BindingProbe.transferStopDifference(transfer, methods, fields), "accepted a foreign stop");
    }

    public static void main(String[] args) throws Exception {
        var platform = new J2SEPlatform();
        var env = platform.newEnvironment();
        var thread = new KahluaThread(platform, env);
        thread.debugOwnerThread = Thread.currentThread();
        zombie.Lua.LuaManager.env = env;
        Class<?> compiler = Class.forName("net.alexredby.pztoolkitjavapatches.QueueBindingCompiler");
        var compile = compiler.getMethod("compile", String.class, String.class, KahluaTable.class, boolean.class, ChunkOrigin.class);
        var roots = new java.util.ArrayList<LuaClosure>();
        var texts = new LinkedHashMap<String, String>();
        for (String file : List.of("ActionQueueCompat.lua", "ActionQueueCarts.lua", "ActionQueuePolicy.lua")) {
            String text = Files.readString(Path.of(args[0]).resolve(file));
            texts.put(file, text);
            roots.add((LuaClosure) compile.invoke(null, text, file, env, true,
                    new ChunkOrigin(file, file, "PZSurvivorToolkit")));
        }
        var fullProbe = new BindingProbe(env, roots);
        checkTransferStop(platform, roots);
        env.rawset("testFullProbe", (JavaFunction) (frame, n) -> {
            try { return frame.push(fullProbe.run(frame, frame.get(0))); }
            catch (ReflectiveOperationException error) { throw new IllegalStateException(error); }
        });
        String filename = "ActionQueueCompat.lua";
        String compat = texts.get(filename);
        int lifecycle = compat.indexOf("local lifecycle = {");
        int guard = compat.indexOf("local function classUnchanged(class, methods)");
        String text = compat.substring(lifecycle, compat.indexOf("\nlocal projectCookActionSources", lifecycle)) + "\n" +
                compat.substring(guard, compat.indexOf("\n-- BulkActions", guard)) + "\nreturn classUnchanged";
        var sitesMethod = compiler.getDeclaredMethod("sites", String.class);
        sitesMethod.setAccessible(true);
        @SuppressWarnings("unchecked") var sites = (List<Object>) sitesMethod.invoke(compiler.getField("INSTANCE").get(null), filename);
        var bind = compiler.getDeclaredMethod("bind", String.class, String.class, KahluaTable.class, List.class, ChunkOrigin.class);
        bind.setAccessible(true);
        var closure = (LuaClosure) bind.invoke(compiler.getField("INSTANCE").get(null), text, filename, env,
                sites.subList(2, 4), new ChunkOrigin(filename, filename, "PZSurvivorToolkit"));
        check(closure != null, "stock class guards failed native test binding");
        var checkClass = (LuaClosure) call(thread, closure)[1];
        var toolkit = platform.newTable();
        var compatModule = platform.newTable();
        toolkit.rawset("ActionQueueCompat", compatModule);
        compatModule.rawset("checkClass", checkClass);
        env.rawset("PZSurvivorToolkit", toolkit);
        env.rawset("newClassGuard", (JavaFunction) (frame, n) -> frame.push(call(thread, closure)[1]));
        env.rawset("foreignClass", new KahluaTableImpl(new java.util.HashMap<>()));
        java.lang.invoke.MethodHandles.publicLookup().unreflect(
                BindingProbe.class.getMethod("install", KahluaTable.class));
        BindingProbe.install(env);
        call(thread, LuaCompiler.loadstring("""
            local names={'evaluateMove','evaluateCancel','previewMove','previewCancel','panelUpdate','observeActiveEdit','transferSource','cartStatus'}
            local callbacks={}
            for _,name in ipairs(names) do callbacks[name]=function()end end
            local full=testFullProbe(callbacks)
            for _,name in ipairs{'BC','Fridge','Class','ClassLifecycle','Carts','Radio','NativeHelpers','NativeLifecycle'} do
                assert(full.factorySites[name],name..' factory missing')
            end
            assert(full.restored and full.environmentBefore.exactTable and full.environmentBefore.linkedHashMap)
            local check=PZSurvivorToolkit.ActionQueueCompat.checkClass
            local current={Type='action'}
            local matching={Type=current.Type}
            assert(check(current,matching)) -- Class and lifecycle checkers are already cached.
            callbacks.evaluateMove=function()
                assert(check(current,matching))
                assert(not check(current,{Type='changed'}))
                assert(check(foreignClass,{})) -- Strict eligibility fails; original Lua succeeds.
            end
            local original=pairs
            callbacks.evaluateCancel=function()
                assert(not check({Type=current.Type, perform=0/0},matching))
            end
            callbacks.previewMove=function()
                pairs=function(value)return original(value)end
                local ok=check(current,matching)
                pairs=original
                assert(ok)
            end
            local result=bookControlsBindingProbe(callbacks)
            local a=result.entrypoints.evaluateMove
            assert(a.Class.factoryCalls==0 and a.Class.hits==1 and a.Class.fallbacks==2 and a.Class.inputRejected==1)
            assert(a.ClassLifecycle.hits==1 and a.ClassLifecycle.inputRejected==1)
            local invalid=result.entrypoints.evaluateCancel
            assert(invalid.Class.hits==1 and invalid.ClassLifecycle.inputRejected==1 and invalid.ClassLifecycle.eligible==0)
            assert(result.entrypoints.previewMove.Class.environmentRejected==1)
            assert(result.restored and check(current,matching))
            callbacks.evaluateCancel=function()end
            callbacks.evaluateMove=function()error('expected failed probe callback')end
            assert(not pcall(bookControlsBindingProbe,callbacks))
            assert(pairs==original and check(current,matching)) -- Error restored original upvalues and constants.
            local fresh=newClassGuard()
            PZSurvivorToolkit.ActionQueueCompat.checkClass=fresh
            callbacks.previewMove=function()end
            callbacks.evaluateMove=function()assert(fresh(current,matching))end
            result=bookControlsBindingProbe(callbacks)
            assert(result.entrypoints.evaluateMove.Class.factoryCalls==1 and result.entrypoints.evaluateMove.Class.hits==1)
            assert(result.entrypoints.evaluateMove.ClassLifecycle.factoryCalls==1 and result.restored)
            assert(fresh(current,matching)) -- The genuinely created original checker survived cleanup.
            result=bookControlsBindingProbe(callbacks)
            assert(result.entrypoints.evaluateMove.Class.factoryCalls==0 and result.entrypoints.evaluateMove.Class.hits==1)
            """, "book-binding-probe-checks", env));
        System.out.println("BOOK_CONTROLS_BINDING_PROBE_PASS");
    }
}
