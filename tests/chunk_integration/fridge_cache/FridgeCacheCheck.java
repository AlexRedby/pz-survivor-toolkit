import java.io.ByteArrayOutputStream;
import java.io.StringReader;
import java.lang.management.ManagementFactory;
import java.lang.instrument.Instrumentation;
import java.lang.reflect.Field;
import java.lang.reflect.Modifier;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.TreeMap;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.KahluaThread;
import se.krka.kahlua.vm.LuaClosure;

/** Native game Kahlua executes exact upstream sources against explicit world doubles. */
public final class FridgeCacheCheck {
    private static Instrumentation instrumentation;
    public static void premain(String arguments, Instrumentation agent) { instrumentation = agent; }
    record VM(KahluaThread thread, KahluaTable env) {
        Object call(String function, Object... args) { return thread.call(env.rawget(function), args); }
    }
    static VM load(Path source) throws Exception {
        J2SEPlatform platform = new J2SEPlatform();
        KahluaTable env = platform.newEnvironment();
        KahluaThread thread = new KahluaThread(platform, env);
        thread.debugOwnerThread = Thread.currentThread();
        for (String name : new String[]{"fixture.lua", "TOF_Core.lua", "TOF_Light.lua", "TOF_Client.lua"}) {
            LuaClosure code = LuaCompiler.loadis(new StringReader(Files.readString(source.resolve(name))), name, env);
            ByteArrayOutputStream bytecode = new ByteArrayOutputStream();
            code.prototype.dump(bytecode);
            Files.write(source.resolve(name + ".luac"), bytecode.toByteArray());
            thread.call(code, new Object[0]);
        }
        return new VM(thread, env);
    }
    // Closed upvalues are public native Kahlua API. Never traverse a closure's
    // env: that would include the fixture and the complete standard library.
    static KahluaTable emptyCache(VM vm) {
        KahluaTable events = (KahluaTable)vm.env.rawget("Events");
        Object tick = ((KahluaTable)events.rawget("OnTick")).rawget("callback");
        var seen = new IdentityHashMap<Object, Boolean>();
        var pending = new ArrayDeque<Object>();
        var candidates = new ArrayList<KahluaTable>();
        pending.add(tick);
        while (!pending.isEmpty()) {
            Object value = pending.remove();
            if (seen.put(value, true) != null) continue;
            if (value instanceof LuaClosure closure) {
                for (var upvalue : closure.upvalues) {
                    Object captured = upvalue.getValue();
                    if (captured instanceof LuaClosure || captured instanceof KahluaTable) pending.add(captured);
                }
            } else if (value instanceof KahluaTable table && table.isEmpty()) candidates.add(table);
        }
        if (candidates.size() != 1) throw new AssertionError("ambiguous empty negative cache: " + candidates.size());
        return candidates.getFirst();
    }
    static void validateCell(int x, int y, int z, int steps, boolean resolved) {
        if (x<19985 || x>20015 || y<30000-4*(steps-1)-15 || y>30015 || z!=6
                || (!resolved && Math.floorMod(x+y,7)==0) || (x%5==0 && Math.floorMod(y,9)==0))
            throw new AssertionError("unexpected negative coordinate: "+x+","+y+","+z);
    }
    static long negativeCells(KahluaTable root, int steps, boolean resolved) {
        long count = 0;
        var it = root.iterator();
        while (it.advance()) {
            if (it.getKey() instanceof String key && Boolean.TRUE.equals(it.getValue())) {
                String[] xyz=key.split(",");
                validateCell(Integer.parseInt(xyz[0]),Integer.parseInt(xyz[1]),Integer.parseInt(xyz[2]),steps,resolved);
                count++;
            }
            else if (it.getKey() instanceof Double && it.getValue() instanceof KahluaTable plane) {
                var columns = plane.iterator();
                while (columns.advance()) {
                    if (!(columns.getValue() instanceof KahluaTable column)) throw new AssertionError("invalid column");
                    var cells = column.iterator();
                    while (cells.advance()) {
                        if (!(cells.getKey() instanceof Double) || !(cells.getValue() instanceof Double))
                            throw new AssertionError("invalid interval entry");
                        validateCell(((Double)columns.getKey()).intValue(),((Double)cells.getKey()).intValue(),
                            ((Double)it.getKey()).intValue(),steps,resolved);
                        count++;
                    }
                }
            } else throw new AssertionError("unexpected cache entry");
        }
        return count;
    }
    static long expectedCells(int steps, boolean resolved) {
        long count = 0;
        for (int x=19985; x<=20015; x++) {
            for (int y=30000-4*(steps-1)-15; y<=30015; y++) {
                if ((!resolved && Math.floorMod(x+y,7)==0) || (x%5==0 && Math.floorMod(y,9)==0)) continue;
                count++;
            }
        }
        return count;
    }
    static long settledHeap() throws Exception {
        System.gc(); Thread.sleep(30); System.gc(); Thread.sleep(30);
        return ManagementFactory.getMemoryMXBean().getHeapMemoryUsage().getUsed();
    }
    // Identity-based deep reachable size of this cache only. This is not a
    // heap-dominator calculation: report immutable scalar leaves separately.
    // No constant shallow-size assumptions or allocation-as-retention proxy.
    static String cacheGraph(KahluaTable cache) throws Exception {
        var seen = new IdentityHashMap<Object,Boolean>();
        var pending = new ArrayDeque<Object>();
        var classes = new TreeMap<String,long[]>();
        long bytes=0, scalarBytes=0;
        pending.add(cache);
        while (!pending.isEmpty()) {
            Object obj=pending.remove();
            if (seen.put(obj,true)!=null) continue;
            Class<?> type=obj.getClass();
            long size=instrumentation.getObjectSize(obj);
            bytes+=size;
            long[] totals=classes.computeIfAbsent(type.getName(), key -> new long[2]);
            totals[0]++; totals[1]+=size;
            if (obj instanceof Number || obj instanceof Boolean) { scalarBytes+=size; continue; }
            if (type.isArray()) {
                if (!type.componentType().isPrimitive()) for (Object value : (Object[])obj) if (value!=null) pending.add(value);
            } else {
                if (!(obj instanceof KahluaTable) && !(obj instanceof String) && !type.getName().startsWith("java.util."))
                    throw new AssertionError("unexpected cache graph class " + type.getName());
                for (Class<?> current=type; current!=null; current=current.getSuperclass()) {
                    for (Field field : current.getDeclaredFields()) {
                        if (Modifier.isStatic(field.getModifiers()) || field.getType().isPrimitive()) continue;
                        field.setAccessible(true);
                        Object value=field.get(obj);
                        if (value!=null) pending.add(value);
                    }
                }
            }
        }
        StringBuilder result=new StringBuilder("{\"reachable_bytes\":").append(bytes)
            .append(",\"scalar_leaf_bytes\":").append(scalarBytes)
            .append(",\"structural_bytes\":").append(bytes-scalarBytes).append(",\"classes\":{");
        boolean comma=false;
        for (var entry : classes.entrySet()) {
            if (comma) result.append(','); comma=true;
            result.append('"').append(entry.getKey()).append("\":{\"objects\":").append(entry.getValue()[0])
                .append(",\"bytes\":").append(entry.getValue()[1]).append('}');
        }
        return result.append("}}").toString();
    }
    static void retained(Path source, int steps) throws Exception {
        if (instrumentation==null || steps<1 || steps>4000) throw new IllegalArgumentException("agent and bounded steps required");
        VM vm=load(source);
        KahluaTable cache=emptyCache(vm);
        vm.call("fixtureRetainedPrepare");
        long base=settledHeap();
        var bean=(com.sun.management.ThreadMXBean)ManagementFactory.getThreadMXBean();
        bean.setThreadAllocatedMemoryEnabled(true);
        long tid=Thread.currentThread().threadId();
        System.out.println("RETAINED_BASE {\"heap_used_bytes\":"+base+",\"cache\":"+cacheGraph(cache)+"}");
        for (int phase=0;phase<4;phase++) {
            long allocation=bean.getThreadAllocatedBytes(tid);
            Object vector=vm.call("fixtureRetainedSegment",Double.valueOf(phase),Double.valueOf(steps));
            allocation=bean.getThreadAllocatedBytes(tid)-allocation;
            long heap=settledHeap(), cells=negativeCells(cache,steps,phase>=2), expected=expectedCells(steps,phase>=2);
            if (cells!=expected) throw new AssertionError("negative membership cardinality: "+cells+" != "+expected);
            System.out.printf("RETAINED {\"phase\":%d,\"steps\":%d,\"vector\":\"%s\",\"negative_cells\":%d,\"allocated_bytes\":%d,\"heap_used_bytes\":%d,\"heap_delta_bytes\":%d,\"cache\":%s}%n",
                phase,steps,vector,cells,allocation,heap,heap-base,cacheGraph(cache));
        }
    }
    public static void main(String[] args) throws Exception {
        Path source = Path.of(args[0]);
        if (args.length==3 && args[1].equals("--retained")) { retained(source,Integer.parseInt(args[2])); return; }
        VM checked = load(source);
        System.out.println("VECTOR " + checked.call("fixtureCheck"));
        if (args.length==1) return;
        int count=Integer.parseInt(args[1]), rounds=Integer.parseInt(args[2]), warmup=Integer.parseInt(args[3]);
        var bean=(com.sun.management.ThreadMXBean)ManagementFactory.getThreadMXBean();
        bean.setThreadAllocatedMemoryEnabled(true); bean.setThreadCpuTimeEnabled(true);
        long tid=Thread.currentThread().threadId();
        String[] patterns={"warm","cold","mixed","moving","north"};
        // Exercise all runtime branches before the first timed case, including the mixed path.
        for (String label : patterns) {
            for (int r=0;r<warmup;r++) {
                VM vm=load(source); vm.call("fixturePrepare",label);
                vm.call("fixtureLoop",label,Double.valueOf(count));
            }
        }
        for (String label : patterns) {
            for (int r=-warmup;r<rounds;r++) {
                VM vm=load(source); vm.call("fixturePrepare",label);
                // Setup may synchronously compile a method in this same
                // rounded millisecond. Leave the inclusive JIT audit intact.
                if (r >= 0) Thread.sleep(5);
                long cpu=bean.getCurrentThreadCpuTime(), allocated=bean.getThreadAllocatedBytes(tid);
                long begin=ManagementFactory.getRuntimeMXBean().getUptime(), wall=System.nanoTime();
                Object result=vm.call("fixtureLoop",label,Double.valueOf(count));
                wall=System.nanoTime()-wall;
                long end=ManagementFactory.getRuntimeMXBean().getUptime();
                cpu=bean.getCurrentThreadCpuTime()-cpu; allocated=bean.getThreadAllocatedBytes(tid)-allocated;
                if(r>=0) {
                    System.out.printf("CONSUMED %s %d %s%n",label,r,result);
                    System.out.printf("WINDOW %s %d %d %d%n",label,r,begin,end);
                    System.out.printf("MEASURE %s %d %d %d %d %d%n",label,r,count,wall,cpu,allocated);
                }
            }
        }
    }
}
