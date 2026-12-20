package net.alexredby.hostdrivefixture;

import java.nio.file.*;
import java.io.*;
import java.lang.management.ManagementFactory;
import java.lang.management.ThreadMXBean;
import java.util.ArrayList;
import me.zed_0xff.zombie_buddy.Patch;
import org.joml.Vector3f;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.ZomboidFileSystem;
import zombie.characters.IsoPlayer;
import zombie.core.Core;
import zombie.core.physics.CarController;
import zombie.network.GameClient;
import zombie.network.GameServer;
import zombie.vehicles.BaseVehicle;

/** Test-only owned Host driver. No physics, population, world-time or network changes. */
public final class Main {
    private static final int CAPACITY = 60000;
    private static final ThreadMXBean CPU = ManagementFactory.getThreadMXBean();
    // Swap runs on the render thread. Sharing the game-thread monitor here can
    // manufacture the very stalls the fixture is trying to attribute.
    private static final ArrayList<Row> rows = new ArrayList<>();
    private static final ArrayList<Row> swaps = new ArrayList<>();
    private static final Vector3f direction = new Vector3f();
    private static BaseVehicle owned;
    private static IsoPlayer actor;
    private static Thread owner;
    private static Path cache;
    private static volatile int phase;
    private static jdk.jfr.Recording recording;

    @LuaMethod(name="drivingPerfAssessApproach", global=true)
    public static se.krka.kahlua.vm.KahluaTable approach(double x, double y, double distance) throws Exception {
        gate();
        if (GameServer.server || owned != null) throw new IllegalStateException("Approach must precede client capture");
        return net.alexredby.drivingperf.ApproachClearance.assess(x, y, distance);
    }
    private static volatile boolean overflow;
    private static double x0, y0, fx, fy, previousError, yawRate;
    private static long lastSteer, lastSwap, lastTick, lastGame;
    private static Float originalZoom;
    private static boolean originalAutoZoom;
    private static volatile double x, y, speed;
    private record Row(String channel, int phase, long start, long end, long cpuStart, long cpuEnd,
                       long wall, double x, double y, double speed, int driveFlags) {}

    static boolean observing(BaseVehicle vehicle) {
        return phase > 0 && !GameServer.server && vehicle == owned && Thread.currentThread() == owner;
    }

    private static Path gate() throws Exception {
        String expected = System.getenv("PZ_HOST_DRIVE_CACHE");
        if (expected == null || !Path.of(expected).isAbsolute()) throw new IllegalStateException("Owned Host cache required");
        Path actual = Path.of(ZomboidFileSystem.instance.getCacheDir()).toRealPath();
        if (!actual.equals(Path.of(expected).toRealPath())
                || !Files.readString(actual.resolve("host-drive-owned.txt")).equals("driving-muldraugh\n")
                || (!GameClient.client && !GameServer.server)) throw new IllegalStateException("Wrong Host test cache/mode");
        return actual;
    }
    private static String side() { return GameServer.server ? "server" : "client"; }
    public static long cpu() { return CPU.isCurrentThreadCpuTimeSupported() ? CPU.getCurrentThreadCpuTime() : -1; }
    private static void anchor(String event) {
        long before = System.nanoTime(), wall = System.currentTimeMillis(), after = System.nanoTime();
        System.out.println("[HOST_DRIVE] CLOCK side="+side()+" event="+event+" before_ns="+before
            +" wall_ms="+wall+" after_ns="+after+" pid="+ProcessHandle.current().pid()+" thread="+Thread.currentThread().threadId());
    }
    public static void row(String channel, long start, long end, long c0, long c1) {
        var buffer = "swap".equals(channel) ? swaps : rows;
        synchronized (buffer) {
            int current = phase;
            if (current <= 0) return;
            if (buffer.size() == CAPACITY) { overflow=true; return; }
            int flags = "tick".equals(channel) && !GameServer.server ? HostDriveMotion.take() : 0;
            buffer.add(new Row(channel,current,start,end,c0,c1,System.currentTimeMillis(),x,y,speed,flags));
        }
    }
    private static void sample() {
        x=owned.getX(); y=owned.getY(); speed=owned.getCurrentSpeedKmHour();
    }
    @LuaMethod(name="hostDriveAnimalEntry",global=true)
    public static void animalEntry() throws Exception {
        HostAnimalTrial.enter(gate());
    }

    @LuaMethod(name="hostDriveBegin",global=true)
    public static void begin(BaseVehicle vehicle, IsoPlayer player) throws Exception {
        if (owned != null) throw new IllegalStateException("One capture per owned JVM");
        cache=gate();
        if (!GameServer.server && Files.isRegularFile(cache.resolve("host-animal-trial.txt")))
            HostAnimalTrial.verify(cache);
        if (player==null || vehicle==null || !vehicle.isDriver(player) || !vehicle.isEngineRunning()
                || !"Base.SportsCar".equals(vehicle.getScriptName())) throw new IllegalStateException("Occupied running sports car required");
        actor=player; owned=vehicle; owner=Thread.currentThread();
        x0=vehicle.getX(); y0=vehicle.getY(); vehicle.getForwardVector(direction);
        double length=Math.hypot(direction.x,direction.z); fx=direction.x/length; fy=direction.z/length;
        if (fy > -.99 || Math.abs(fx) > .05) throw new IllegalStateException("North-facing Muldraugh car required");
        if (!GameServer.server) {
            Core core=Core.getInstance(); originalZoom=core.getZoom(0); originalAutoZoom=core.offscreenBuffer.autoZoom[0];
            core.offscreenBuffer.autoZoom[0]=false;
            core.offscreenBuffer.setZoomAndTargetZoom(0,core.getMaxZoom());
        }
        if (CPU.isCurrentThreadCpuTimeSupported() && !CPU.isThreadCpuTimeEnabled()) CPU.setThreadCpuTimeEnabled(true);
        // Independent, bounded per-JVM sampling. Start before the stationary interval,
        // dump only after driving and stopping the production vehicle trace.
        recording = new jdk.jfr.Recording();
        recording.setName("host-driving-" + side());
        recording.setMaxSize(64L << 20);
        recording.enable("jdk.ExecutionSample").withPeriod(java.time.Duration.ofMillis(10));
        recording.enable("jdk.NativeMethodSample").withPeriod(java.time.Duration.ofMillis(20));
        recording.enable("jdk.CPULoad").withPeriod(java.time.Duration.ofMillis(250));
        recording.enable("jdk.ThreadCPULoad").withPeriod(java.time.Duration.ofSeconds(1));
        recording.enable("jdk.GCPhasePause");
        recording.enable("jdk.GCHeapSummary");
        recording.enable("jdk.JavaMonitorEnter").withThreshold(java.time.Duration.ofMillis(5));
        recording.enable("jdk.ThreadPark").withThreshold(java.time.Duration.ofMillis(5));
        recording.enable("jdk.JavaMonitorWait").withThreshold(java.time.Duration.ofMillis(5));
        recording.enable("jdk.ThreadSleep").withThreshold(java.time.Duration.ofMillis(5));
        recording.enable("jdk.SafepointBegin");
        recording.enable("jdk.SafepointEnd");
        recording.enable("jdk.ExecuteVMOperation").withThreshold(java.time.Duration.ofMillis(2));
        if (!GameServer.server && Files.isRegularFile(cache.resolve("host-costs.txt"))) {
            recording.enable("jdk.Deoptimization").withStackTrace();
            recording.enable("jdk.Compilation").withThreshold(java.time.Duration.ofMillis(1));
            recording.enable("jdk.ClassLoad").withoutStackTrace();
            recording.enable("jdk.ObjectAllocationInNewTLAB").withoutStackTrace();
        }
        recording.start();
        HostDriveStages.begin(cache,GameServer.server);
        sample(); phase=1; anchor("begin");
        System.out.println("[HOST_DRIVE] BEGIN side="+side()+" vehicle="+owned.getId()+" driver="+actor.getOnlineID()
            +" x="+x+" y="+y+" fx="+fx+" fy="+fy+" population=native zoom="+(GameServer.server ? "none" : Core.getInstance().getZoom(0)));
    }
    @LuaMethod(name="hostDrivePhase",global=true)
    public static void phase(int value) throws Exception {
        gate(); if (owned==null || Thread.currentThread()!=owner || value<1 || value>4) throw new IllegalStateException("Invalid owned phase");
        if (value==3) HostDriveStages.braking();
        phase=value; anchor("phase-"+value);
    }
    @LuaMethod(name="hostDriveTick",global=true)
    public static void tick() {
        if (owned==null || phase<=0) return;
        if (Thread.currentThread()!=owner || !owned.isDriver(actor) || !owned.isEngineRunning() || overflow)
            throw new IllegalStateException("Driver, engine, capture owner or timing capacity changed");
        sample(); long now=System.nanoTime();
        if (lastTick!=0) row("tick",lastTick,now,-1,-1); lastTick=now;
        if (!GameServer.server && Math.abs(Core.getInstance().getZoom(0)-Core.getInstance().getMaxZoom())>.001)
            throw new IllegalStateException("Maximum zoom changed");
    }
    /** On-screen projection and player visibility flag, sampled only once per second. */
    @LuaMethod(name="hostDriveVisible",global=true)
    public static int visible() {
        if (phase<=0 || GameServer.server || Thread.currentThread()!=owner)
            throw new IllegalStateException("Active client capture required");
        int count=0, player=actor.getPlayerNum();
        var zombies=zombie.iso.IsoWorld.instance.getCell().getZombieList();
        for (int i=0; i<zombies.size(); i++) {
            var z=zombies.get(i);
            if (z!=null && !z.isDead() && z.isOnScreen() && player<z.isVisibleToPlayer.length
                    && z.isVisibleToPlayer[player]) count++;
        }
        return count;
    }
    @LuaMethod(name="hostDriveFinish",global=true)
    public static void finish() throws Exception {
        gate(); if (owned==null || Thread.currentThread()!=owner) throw new IllegalStateException("Missing capture owner");
        anchor("finish");
        // Close admission, then drain any in-flight appends before merging.
        phase=0;
        synchronized (rows) {
            synchronized (swaps) {
                if (rows.size() + swaps.size() > CAPACITY) overflow=true;
                rows.addAll(swaps);
            }
        }
        rows.sort(java.util.Comparator.comparingLong(Row::end));
        Path path=cache.resolve("host-drive-"+side()+".csv");
        try (BufferedWriter out=Files.newBufferedWriter(path,StandardOpenOption.CREATE_NEW)) {
            out.write("channel,phase,start_ns,end_ns,cpu_start_ns,cpu_end_ns,wall_ms,x,y,speed_kmh,drive_flags\n");
            for(Row r:rows) out.write(r.channel+","+r.phase+","+r.start+","+r.end+","+r.cpuStart+","+r.cpuEnd+","+r.wall+","+r.x+","+r.y+","+r.speed+","+r.driveFlags+"\n");
        }
        System.out.println("[HOST_DRIVE] CSV side="+side()+" path="+path+" overflow="+overflow);
        // An aborted drive can still be inside a measured tick. Keep its JFR
        // for diagnosis even when finish rejects the incomplete stage data.
        try {
            try (var capture = recording) {
                capture.stop();
                capture.dump(cache.resolve("host-drive-" + side() + ".jfr"));
            }
            HostDriveStages.finish();
        } finally {
            if (originalZoom!=null) {
                Core core=Core.getInstance(); core.offscreenBuffer.autoZoom[0]=originalAutoZoom;
                core.offscreenBuffer.setZoomAndTargetZoom(0,originalZoom);
            }
        }
    }
    public static void controls(CarController controller) {
        if (phase<=0 || GameServer.server || controller.vehicleObject!=owned) return;
        if (Thread.currentThread()!=owner) throw new IllegalStateException("Unexpected driver control thread");
        var input=controller.clientControls;
        input.forward=phase==2; input.backward=false; input.shift=false; input.brake=phase!=2;
        owned.setRegulator(false); owned.setRegulatorSpeed(0);
        if (phase==2) {
            owned.getForwardVector(direction);
            double error=Math.atan2(fx*direction.z-fy*direction.x,fx*direction.x+fy*direction.z);
            double lateral=(owned.getX()-x0)*-fy+(owned.getY()-y0)*fx;
            long now=System.nanoTime(); double dt=lastSteer==0?0:(now-lastSteer)/1e9;
            if(dt>0 && dt<.5) {
                double delta=Math.atan2(Math.sin(error-previousError),Math.cos(error-previousError));
                yawRate+=dt/(.15+dt)*(delta/dt-yawRate);
            } else yawRate=0;
            previousError=error; lastSteer=now;
            double steer=Math.max(-.45,Math.min(.45,-(1.8*error+.16*lateral+.35*yawRate)));
            if(Math.abs(steer)<=.025) steer=0; else if(Math.abs(steer)<=.1) steer=Math.copySign(.1001,steer);
            input.steering=(float)steer;
        } else {input.steering=0;lastSteer=0;yawRate=0;}
    }
    @Patch(className="zombie.core.physics.CarController",methodName="updateControls",strictMatch=true)
    public static class Controls { @Patch.OnExit public static void exit(@Patch.This CarController c) {controls(c);} }
    public static void framed(long start,long cpuStart) {
        if(GameServer.server || phase<=0) return;
        long now=System.nanoTime();
        row("game",start,now,cpuStart,cpu());
        if(lastGame!=0) row("game_interval",lastGame,now,-1,-1);
        lastGame=now;
    }
    @Patch(className="zombie.GameWindow",methodName="frameStep",strictMatch=true)
    public static class Frame {
        @Patch.OnEnter public static void enter(@Patch.Local("start") long start,@Patch.Local("cpuStart") long cpuStart) {start=System.nanoTime();cpuStart=cpu();}
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("start") long start,@Patch.Local("cpuStart") long cpuStart) {
            Main.framed(start,cpuStart);
        }
    }
    @Patch(className="zombie.iso.IsoWorld",methodName="update",strictMatch=true)
    public static class World {
        @Patch.OnEnter public static void enter(@Patch.Local("start") long start,@Patch.Local("cpuStart") long cpuStart) {start=System.nanoTime();cpuStart=cpu();}
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("start") long start,@Patch.Local("cpuStart") long cpuStart) {
            row("world",start,System.nanoTime(),cpuStart,cpu());
        }
    }
    public static void swapped() {
        if(phase<=0 || GameServer.server) return;
        long now=System.nanoTime(); if(lastSwap!=0) row("swap",lastSwap,now,-1,-1); lastSwap=now;
    }
    @Patch(className="org.lwjglx.opengl.Display",methodName="swapBuffers",strictMatch=true)
    public static class Swap {
        @Patch.OnExit public static void exit() {Main.swapped();}
    }
    public static void main(String[] args) {System.out.println("[HOST_DRIVE] HELPER_READY");}
}
