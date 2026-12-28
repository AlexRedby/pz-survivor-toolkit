package net.alexredby.bookcontrolsprobe;

import java.lang.instrument.Instrumentation;
import java.util.Arrays;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaThread;

public final class EquipmentProfileChecks {
    private static Instrumentation instrumentation;

    public static void premain(String ignored, Instrumentation installed) { instrumentation = installed; }

    public static void main(String[] args) throws Exception {
        var platform = new J2SEPlatform();
        var env = platform.newEnvironment();
        java.lang.invoke.MethodHandles.publicLookup().unreflect(EquipmentProfile.class.getMethod(
                "install", se.krka.kahlua.vm.KahluaTable.class));
        EquipmentProfile.install(env);
        var thread = new KahluaThread(platform, env);
        thread.debugOwnerThread = Thread.currentThread();
        env.rawset("observe", (JavaFunction) (frame, count) -> {
            try { return frame.push(EquipmentProfile.trace(frame, instrumentation)); }
            catch (Exception failure) { throw new IllegalStateException("test attachment", failure); }
        });
        env.rawset("sample", env.rawget("bookControlsEquipmentSample"));
        var source = new ChunkOrigin("ActionQueuePolicy.lua", "ActionQueuePolicy.lua", "PZSurvivorToolkit");
        var checks = LuaCompiler.loadstring("""
            local function owned()return true end
            local function work() assert(owned());assert(owned());return {allowed=true} end
            local roles={policyInspect=owned,definitionsInspect=owned,matchesNative=owned,executionInspect=owned,
                capacityDeferred=owned,returnExecutionSupported=owned,cartInvolvement=owned,compatTransferPerform=owned}
            local producers={equip=owned,read=owned,transfer=owned,transferPerform=owned,cleanPane=owned}
            local calls={evaluateMove=work,previewMove=work}
            local proof=observe(calls,roles,producers)
            assert(proof.restored and proof.roles.policyInspect.mod=='PZSurvivorToolkit')
            assert(proof.counts.evaluateMove.roles.returnExecutionSupported==2)
            assert(proof.counts.previewMove.roles.returnExecutionSupported==2)
            assert(proof.decisions.evaluateMove.allowed and proof.decisions.previewMove.allowed)
            local captured,ms,bytes=sample(work)
            assert(captured.allowed and type(ms)=='number'and ms>=0 and(bytes==false or bytes>=0))
            calls.evaluateMove=function()error('expected fixture failure')end
            assert(not pcall(observe,calls,roles,producers))
            calls.evaluateMove=work
            proof=observe(calls,roles,producers)
            assert(proof.restored and proof.counts.evaluateMove.roles.returnExecutionSupported==2)
            """, "ActionQueuePolicy.lua", env, source);
        var outcome = thread.pcall(checks, new Object[0]);
        if (outcome[0] != Boolean.TRUE) throw new AssertionError(Arrays.toString(outcome));
        System.out.println("BOOK_CONTROLS_EQUIPMENT_PROFILE_PASS");
    }
}
