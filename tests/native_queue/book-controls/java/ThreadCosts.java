package net.alexredby.bookcontrolsprobe;

import java.lang.management.GarbageCollectorMXBean;
import java.lang.management.ManagementFactory;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.LuaCallFrame;

/** Read counters without enabling management features or requesting GC.
 *  Thread counters describe the calling UI thread. GC counters cover the whole JVM.
 */
public final class ThreadCosts implements JavaFunction {
    private final com.sun.management.ThreadMXBean threads =
            ManagementFactory.getPlatformMXBean(com.sun.management.ThreadMXBean.class);
    private final GarbageCollectorMXBean[] collectors =
            ManagementFactory.getGarbageCollectorMXBeans().toArray(GarbageCollectorMXBean[]::new);

    @Override public int call(LuaCallFrame frame, int arguments) {
        if (arguments != 0 || threads == null || !threads.isCurrentThreadCpuTimeSupported()
                || !threads.isThreadCpuTimeEnabled() || !threads.isThreadAllocatedMemorySupported()
                || !threads.isThreadAllocatedMemoryEnabled() || collectors.length == 0) return 0;
        long collections = 0, collectionMs = 0;
        for (var collector : collectors) {
            long n = collector.getCollectionCount(), ms = collector.getCollectionTime();
            if (n < 0 || ms < 0) return 0;
            collections += n;
            collectionMs += ms;
        }
        long cpu = threads.getCurrentThreadCpuTime();
        long allocated = threads.getThreadAllocatedBytes(Thread.currentThread().threadId());
        if (cpu < 0 || allocated < 0) return 0;
        frame.push((double) cpu, (double) allocated);
        frame.push((double) collections, (double) collectionMs);
        return 4;
    }
}
