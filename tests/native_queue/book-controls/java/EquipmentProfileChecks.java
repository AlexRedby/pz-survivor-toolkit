package net.alexredby.bookcontrolsprobe;

import java.lang.instrument.Instrumentation;
import java.lang.management.ManagementFactory;
import java.util.Arrays;
import java.util.concurrent.FutureTask;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaThread;

public final class EquipmentProfileChecks {
    private static Instrumentation instrumentation;

    public static void premain(String ignored, Instrumentation installed) { instrumentation = installed; }

    private static void checkCpuDeltas() {
        if (EquipmentProfile.cpuMillis(-1, -1) != Boolean.FALSE
                || !EquipmentProfile.cpuMillis(10, 10).equals(0.0)
                || !EquipmentProfile.cpuMillis(10, 500_010).equals(0.5))
            throw new AssertionError("Unexpected calling-thread CPU conversion");
        for (long[] incomplete : new long[][] {{-1, 10}, {10, -1}, {11, 10}, {-2, -2}}) {
            try {
                EquipmentProfile.cpuMillis(incomplete[0], incomplete[1]);
                throw new AssertionError("Accepted invalid CPU pair: " + Arrays.toString(incomplete));
            } catch (IllegalStateException expected) {
            }
        }
    }

    public static void main(String[] args) throws Exception {
        checkCpuDeltas();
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
        var cpu = ManagementFactory.getThreadMXBean();
        env.rawset("expectCpu", cpu.isCurrentThreadCpuTimeSupported() && cpu.isThreadCpuTimeEnabled()
                && cpu.getCurrentThreadCpuTime() >= 0);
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
            local captured,ms,bytes,cpu=sample(work)
            assert(captured.allowed and type(ms)=='number'and ms>=0 and(bytes==false or bytes>=0))
            assert((expectCpu and type(cpu)=='number'and cpu>=0)or(not expectCpu and cpu==false))
            calls.evaluateMove=function()error('expected fixture failure')end
            assert(not pcall(observe,calls,roles,producers))
            calls.evaluateMove=work
            proof=observe(calls,roles,producers)
            assert(proof.restored and proof.counts.evaluateMove.roles.returnExecutionSupported==2)
            """, "ActionQueuePolicy.lua", env, source);
        var outcome = thread.pcall(checks, new Object[0]);
        if (outcome[0] != Boolean.TRUE) throw new AssertionError(Arrays.toString(outcome));
        var unavailable = new FutureTask<Void>(() -> {
            var virtualThread = new KahluaThread(platform, env);
            virtualThread.debugOwnerThread = Thread.currentThread();
            var check = LuaCompiler.loadstring("""
                local result,elapsed,_,cpu=sample(function()return 'result'end)
                assert(result=='result'and elapsed>=0 and cpu==false)
                """, "ActionQueuePolicy.lua", env, source);
            var result = virtualThread.pcall(check, new Object[0]);
            if (result[0] != Boolean.TRUE) throw new AssertionError(Arrays.toString(result));
            return null;
        });
        Thread.startVirtualThread(unavailable);
        unavailable.get();
        System.out.println("BOOK_CONTROLS_EQUIPMENT_PROFILE_PASS");
    }
}
