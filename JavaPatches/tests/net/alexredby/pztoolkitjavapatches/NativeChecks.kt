package net.alexredby.pztoolkitjavapatches

import zombie.vehicles.*

import me.zed_0xff.zombie_buddy.PatchEngine
import net.alexredby.pztoolkitjavapatches.BytecodeSupport
import net.alexredby.pztoolkitjavapatches.Main
import org.joml.Vector3f
import sun.misc.Unsafe
import zombie.GameTime
import zombie.characters.IsoZombie
import zombie.characters.NetworkZombieAI
import zombie.characters.component.NetworkComponent
import zombie.characters.component.NetworkZombieComponent
import zombie.characters.component.StateMachineComponent
import zombie.core.physics.Transform
import zombie.core.physics.WorldSimulation
import zombie.core.raknet.UdpConnection
import zombie.core.skinnedmodel.animation.debug.AnimationPlayerRecorder
import zombie.iso.Vector2
import zombie.network.NetworkVariables
import zombie.network.packets.character.ZombiePacket

object NativeChecks {
    private fun newInterpolation(): VehicleInterpolation =
        VehicleInterpolation::class.java.getDeclaredConstructor().apply { isAccessible = true }.newInstance()

    @JvmStatic
    fun point(time: Long, x: Float): VehicleInterpolationData =
        VehicleInterpolationData().apply {
            NativeFixtureAccess.set(this, "time", time)
            NativeFixtureAccess.set(this, "x", x)
            NativeFixtureAccess.set(this, "qw", 1f)
        }

    @JvmStatic
    fun set(target: Any?, name: String, value: Any?) {
        val field = BaseVehicle::class.java.getDeclaredField(name).apply { isAccessible = true }
        field.set(target, value)
    }

    @JvmStatic
    fun vehicle(): BaseVehicle {
        val field = Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible = true }
        val car =
            (field.get(null) as Unsafe).allocateInstance(BaseVehicle::class.java) as BaseVehicle
        val transform = Transform()
        transform.setIdentity()
        set(car, "jniTransform", transform)
        set(car, "jniLinearVelocity", Vector3f())
        set(car, "wheelInfo", emptyArray<BaseVehicle.WheelInfo>())
        set(car, "parts", VehicleParts())
        return car
    }

    @JvmStatic
    fun run(): FloatArray {
        val interpolation = newInterpolation()
        val pose = FloatArray(27)
        val engine = FloatArray(2)
        val resumed = GameTime.getServerTimeMills() - NativeFixtureAccess.get<Int>(interpolation, "delay")
        val frozen = resumed - 500
        NativeFixtureAccess.get<java.util.TreeSet<VehicleInterpolationData>>(interpolation, "buffer").add(point(frozen - 100, 0f))
        NativeFixtureAccess.get<java.util.TreeSet<VehicleInterpolationData>>(interpolation, "buffer").add(point(frozen, 0f))
        if (!interpolation.interpolationDataGet(pose, engine, frozen - 50, interpolation))
            throw AssertionError("initial bracket")
        if (!interpolation.interpolationDataGet(pose, engine, frozen + 1, interpolation))
            throw AssertionError("starvation freeze")
        if (!NativeFixtureAccess.get<Boolean>(interpolation, "wasNull") || !NativeFixtureAccess.get<java.util.TreeSet<VehicleInterpolationData>>(interpolation, "buffer").isEmpty())
            throw AssertionError("native recovery state")
        interpolation.interpolationDataAdd(
            vehicle(),
            point(resumed + 500, 10f),
            resumed + NativeFixtureAccess.get<Int>(interpolation, "delay"),
        )
        val seed = NativeFixtureAccess.get<Long>(NativeFixtureAccess.get<java.util.TreeSet<VehicleInterpolationData>>(interpolation, "buffer").first(), "time")
        if (!interpolation.interpolationDataGet(pose, engine, seed + 1, interpolation))
            throw AssertionError("first recovery frame")
        val first = pose[0]
        if (!interpolation.interpolationDataGet(pose, engine, seed + 34, interpolation))
            throw AssertionError("second recovery frame")
        return floatArrayOf(first, pose[0])
    }

    @JvmStatic
    fun nonemptyBuffer() {
        val interpolation = newInterpolation()
        val now = GameTime.getServerTimeMills()
        val first = point(now - 100, 5f)
        NativeFixtureAccess.get<java.util.TreeSet<VehicleInterpolationData>>(interpolation, "buffer").add(first)
        val cache = FloatArray(27)
        NativeFixtureAccess.set(interpolation, "lastBuf1", cache)
        NativeFixtureAccess.set(interpolation, "lastTime", 1234L)
        interpolation.interpolationDataAdd(vehicle(), point(now + 500, 10f), now)
        if (
            NativeFixtureAccess.get<FloatArray>(interpolation, "lastBuf1") !== cache ||
                NativeFixtureAccess.get<Long>(interpolation, "lastTime") != 1234L ||
                !NativeFixtureAccess.get<java.util.TreeSet<VehicleInterpolationData>>(interpolation, "buffer").contains(first)
        )
            throw AssertionError("nonempty buffer/cache unexpectedly reset")
    }

    // Exercise the real decoder without spawning a zombie in the world or opening a socket.
    private fun zombieUpdate(encoded: Short, expected: Float, remote: Boolean = true) {
        val unsafe = NativeFixtureAccess.field(Unsafe::class.java, "theUnsafe").get(null) as Unsafe
        fun <T> bare(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))
        val actor = bare(IsoZombie::class.java)
        NativeFixtureAccess.set(actor, "ecsComponentMap", HashMap<Any, Any>())
        NativeFixtureAccess.set(actor, "forwardDirection", Vector2())
        NativeFixtureAccess.set(actor, "animationRecorder", bare(AnimationPlayerRecorder::class.java))
        val state = bare(StateMachineComponent::class.java)
        NativeFixtureAccess.set(state, "stateMachineParams", HashMap<Any, Any>())
        actor.getECSComponentMap()[StateMachineComponent::class.java] = state
        val ai = bare(NetworkZombieAI::class.java)
        NativeFixtureAccess.set(ai, "zombie", actor)
        val network = bare(NetworkZombieComponent::class.java)
        NativeFixtureAccess.set(network, "networkAi", ai)
        if (!remote) NativeFixtureAccess.set(network, "authOwner", bare(UdpConnection::class.java))
        actor.getECSComponentMap()[NetworkComponent::class.java] = network
        check(actor.isRemoteZombie() == remote)
        actor.setSpeedMod(0.25f)
        val packet = ZombiePacket().apply {
            target = -1
            walkType = NetworkVariables.WalkType.values().first()
            realState = NetworkVariables.ZombieState.values().first()
            speedMod = encoded
        }
        ai.parse(packet)
        check(actor.getSpeedMod() == expected && packet.speedMod == encoded) {
            "Zombie speed ${actor.getSpeedMod()} for packet $encoded, expected $expected"
        }
    }

    @JvmStatic
    fun main(args: Array<String>) {
        zombie.network.GameClient.client = true
        WorldSimulation.instance.offsetX = 0f
        WorldSimulation.instance.offsetY = 0f
        zombieUpdate(850, 850f)
        val baseline = run()
        if (!(baseline[0] > baseline[1]))
            throw AssertionError("baseline did not reproduce backward step")
        // Match the loader. Register the native transformers before applying advice.
        Main.main(emptyArray())
        PatchEngine.applyPatches(
            "net.alexredby.pztoolkitjavapatches",
            NativeChecks::class.java.classLoader,
        )
        if (!Main.ZOMBIE_SUPPORTED || !Main.VEHICLE_SUPPORTED)
            throw AssertionError("unsupported native engine")
        if (BytecodeSupport.supports("zombie/vehicles/VehicleInterpolation.class", "unknown"))
            throw AssertionError("unknown engine fingerprint accepted")
        zombieUpdate(850, 0.85f)
        zombieUpdate(1200, 1.2f)
        zombieUpdate(850, 0.25f, remote = false)
        val patched = run() // Actual woven helper prefix; no manual clearLast here.
        if (!(patched[0] <= patched[1])) throw AssertionError("patch did not remove backward step")
        println("vehicle original: ${baseline[0]} -> ${baseline[1]}")
        println("vehicle patched: ${patched[0]} -> ${patched[1]}")
        nonemptyBuffer()
        zombie.network.GameClient.client = false
        zombieUpdate(850, 850f)
        val server = run()
        if (!(server[0] > server[1])) throw AssertionError("client patch changed server behavior")
        println(
            "NATIVE_CHECKS_PASS (remote and owned zombie speeds, recovery, nonempty buffer, server guard, unsupported fingerprint)",
        )
    }
}
