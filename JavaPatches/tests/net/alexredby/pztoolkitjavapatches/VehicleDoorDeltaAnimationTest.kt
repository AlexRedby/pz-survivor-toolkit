package net.alexredby.pztoolkitjavapatches

import java.nio.ByteBuffer
import me.zed_0xff.zombie_buddy.PatchEngine
import org.lwjgl.util.vector.Matrix4f
import sun.misc.Unsafe
import zombie.GameTime
import zombie.asset.Asset
import zombie.core.network.ByteBufferReader
import zombie.core.skinnedmodel.animation.AnimationClip
import zombie.core.skinnedmodel.animation.AnimationPlayer
import zombie.core.skinnedmodel.animation.AnimationTrack
import zombie.core.skinnedmodel.model.Model
import zombie.core.skinnedmodel.model.SkinningData
import zombie.inventory.InventoryItem
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.fields.vehicle.VehicleID
import zombie.network.fields.vehicle.VehiclePartDoor
import zombie.scripting.ScriptManager
import zombie.scripting.objects.ModelScript
import zombie.scripting.objects.ScriptModule
import zombie.scripting.objects.VehicleScript
import zombie.vehicles.BaseVehicle
import zombie.vehicles.VehicleDoor
import zombie.vehicles.VehiclePart
import zombie.vehicles.VehicleParts

/** Native delta decoding and real playPartAnim tracks, without a renderer or socket. */
object VehicleDoorDeltaAnimationTest {
    private val unsafe = NativeFixtureAccess.field(Unsafe::class.java, "theUnsafe").get(null) as Unsafe
    private fun <T> allocate(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))
    private fun anim(id: String, reverse: Boolean, animated: Boolean) = VehicleScript.Anim().apply {
        this.id = id
        anim = "DoorFrontLeft_closing"
        this.reverse = reverse
        animate = animated
        rate = 2f
        loop = false
    }
    private val opening = anim("Open", true, true)
    private val closing = anim("Close", false, true)
    private val opened = anim("Opened", false, false)
    private val closed = anim("Closed", true, false)

    private fun phase(track: AnimationTrack?, open: Boolean): Float =
        VehicleDoorDeltaAnimationLogic.transition(track, open, opening, closing, opened, closed)

    private fun track(anim: VehicleScript.Anim, time: Float = 0f) = AnimationTrack.alloc().apply {
        startClip(AnimationClip(2f, emptyList(), anim.anim, true), false, 0f)
        isPlaying = anim.animate
        reverse = anim.reverse
        setSpeedDelta(anim.rate)
        setCurrentTimeValue(time)
    }

    private fun transitionGuards() {
        check(phase(track(closed), true) == 0f)
        check(phase(track(opened), false) == 0f)
        val local = track(opening, .5f)
        check(phase(local, true) < 0 && local.getCurrentTimeValue() == .5f)
        check(phase(local, false) == .75f) { "inverse motion must retain the effective clip pose" }
        check(phase(track(closing, 1.5f), true) == .25f)
        check(phase(track(opened), true) < 0 && phase(track(closed), false) < 0)
        check(phase(null, true) < 0)
        check(phase(track(opening).apply { looping = true }, true) < 0)
        check(phase(track(anim("foreign", true, false).apply { anim = "foreign_animation" }), true) < 0)
        opening.rate = Float.NaN
        check(phase(track(closed), true) < 0)
        opening.rate = 2f
        opened.animate = true
        check(phase(track(closed), true) < 0)
        opened.animate = false
        check(VehicleDoorDeltaAnimationLogic.vvaModel("VVA_Vehicles_Pickup"))
        check(VehicleDoorDeltaAnimationLogic.vvaModel("VVA_Vehicles_Pickup_nr"))
        check(!VehicleDoorDeltaAnimationLogic.vvaModel("Base.92jeepYJ"))
        check(!VehicleDoorDeltaAnimationLogic.vvaModel("Vehicles_Pickup"))
    }

    @JvmStatic
    fun main(args: Array<String>) {
        zombie.core.random.RandStandard.INSTANCE.init()
        zombie.core.random.RandLua.INSTANCE.init()
        transitionGuards()
        check(VehicleDoorDeltaAnimationLogic.SUPPORTED)
        val car = NativeChecks.vehicle()
        val script = VehicleScript()
        val body = VehicleScript.Model().apply { file = "VVA_Vehicles_Pickup" }
        NativeFixtureAccess.get<ArrayList<VehicleScript.Model>>(script, "models").add(body)
        NativeFixtureAccess.set(car, "script", script)
        NativeFixtureAccess.set(car, "models", ArrayList<BaseVehicle.ModelInfo>())
        val parts = NativeFixtureAccess.get<VehicleParts>(car, "parts")
        parts.setOwner(car)
        val part = VehiclePart(car)
        part.setScriptPart(VehicleScript.Part().apply {
            id = "DoorFrontLeft"
            anims = arrayListOf(opening, closing, opened, closed)
        })
        val door = VehicleDoor(part)
        NativeFixtureAccess.set(part, "door", door)
        NativeFixtureAccess.set(part, "item", allocate(InventoryItem::class.java))
        parts.add(part)
        val field = VehiclePartDoor(VehicleID().apply { set(car) })

        val module = ScriptModule().apply { name = "DoorDeltaFixture" }
        val manager = ScriptManager.instance
        manager.moduleMap[module.name] = module
        manager.moduleList.add(module)
        NativeFixtureAccess.get<zombie.scripting.ScriptBucketCollection<*>>(manager, "models").registerModule(module)
        val modelScript = ModelScript().apply {
            name = "Panel"
            InitLoadPP(name)
            setModule(module)
        }
        val model = allocate(Model::class.java)
        val ready = unsafe.allocateInstance(Class.forName("zombie.asset.Asset\$PRIVATE"))
        NativeFixtureAccess.set(ready, "currentState", Asset.State.READY)
        NativeFixtureAccess.set(model, "priv", ready)
        val identity = Matrix4f()
        model.tag = SkinningData(hashMapOf(opening.anim to AnimationClip(2f, emptyList(), opening.anim, true)),
            listOf(identity), listOf(identity), listOf(identity), listOf(-1), hashMapOf("root" to 0))
        modelScript.loadedModel = model
        manager.addModelScript(modelScript)
        val info = BaseVehicle.ModelInfo().apply {
            this.part = part
            this.modelScript = modelScript
            scriptModel = VehicleScript.Model().apply { file = "DoorDeltaFixture.Panel" }
        }
        car.models.add(info)
        check(info.getAnimationPlayer().isReady)
        car.playPartAnim(part, "Closed")
        check(info.track != null && !info.track.isPlaying)

        fun receive(open: Boolean, locked: Boolean = false) {
            val data = ByteBuffer.allocate(16)
            data.put(1).putShort(6).put(0).putShort(3)
                .put(if (open) 1 else 0).put(if (locked) 1 else 0).put(0).put(255.toByte()).flip()
            field.parse(ByteBufferReader(data), null)
            check(door.isOpen == open && door.isLocked == locked)
            check(data.position() == 10) { "delta receiver changed packet consumption" }
        }

        GameClient.client = true
        GameServer.server = false
        receive(true)
        check(!info.track.isPlaying) { "stock baseline must reproduce the stale Closed pose" }
        door.setOpen(false)
        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches", javaClass.classLoader)
        receive(true)
        check(info.track.isPlaying && info.track.reverse) { "received Open must start native VVA motion" }
        val moving = info.track
        moving.setCurrentTimeValue(.5f)
        receive(true, true)
        check(info.track === moving && info.track.getCurrentTimeValue() == .5f) { "lock-only update restarted motion" }
        receive(false)
        check(info.track.isPlaying && !info.track.reverse && info.track.getCurrentTimeValue() == 1.5f)
        val closingTrack = info.track
        receive(false)
        check(info.track === closingTrack && closingTrack.getCurrentTimeValue() == 1.5f)

        val update = BaseVehicle::class.java.getDeclaredMethod("updateAnimationPlayer",
            AnimationPlayer::class.java, VehiclePart::class.java).apply { isAccessible = true }
        if (GameTime.instance == null) GameTime.instance = GameTime()
        val player = info.getAnimationPlayer()
        player.updateBones = false
        fun settled(open: Boolean) {
            info.track.setCurrentTimeValue(info.track.getDuration())
            update.invoke(car, player, part)
            check(!info.track.isPlaying && info.track.reverse == !open) {
                "native animation completion did not select the replicated endpoint"
            }
            val expectedTime = if (open) 0f else info.track.getDuration()
            check(info.track.getCurrentAnimationTime() == expectedTime)
        }
        settled(false)
        receive(true)
        check(info.track.isPlaying)
        settled(true)

        // A local action can already be opening while its old authoritative state is closed.
        car.playPartAnim(part, "Open")
        val local = info.track
        local.setCurrentTimeValue(.4f)
        receive(true)
        check(info.track === local && local.getCurrentTimeValue() == .4f)

        for (excluded in listOf("92jeepYJ", "Vehicles_Pickup")) {
            body.file = excluded
            car.playPartAnim(part, "Opened")
            val prior = info.track
            receive(false)
            check(info.track === prior && !info.track.isPlaying)
            door.setOpen(true)
        }
        body.file = "VVA_Vehicles_Pickup"
        for (client in listOf(false, true)) {
            GameClient.client = client
            GameServer.server = client
            car.playPartAnim(part, "Opened")
            val prior = info.track
            receive(false)
            check(info.track === prior && !info.track.isPlaying) { "SP/server must keep native behavior" }
            door.setOpen(true)
        }
        GameClient.client = true
        GameServer.server = false
        car.playPartAnim(part, "Opened")
        val fullLoadTrack = info.track
        door.load(ByteBuffer.wrap(byteArrayOf(0, 0, 0)), 251)
        check(info.track === fullLoadTrack) { "save/full door load must not animate" }

        car.playPartAnim(part, "Closed")
        val stale = info.track
        model.isStatic = true // The asset lookup can temporarily provide no animation player.
        receive(true)
        check(info.track == null && player.getMultiTrack().getIndexOfTrack(stale) == -1) {
            "unready renderer retained an obsolete static pose"
        }
        model.isStatic = false
        update.invoke(car, player, part)
        check(info.track != null && !info.track.isPlaying && !info.track.reverse)

        // The native wire addresses parts with an unsigned byte; no 64-bit boundary may alias.
        for (index in 1..255) {
            parts.add(VehiclePart(car).apply {
                NativeFixtureAccess.set(this, "partId", "Part$index")
                NativeFixtureAccess.set(this, "door", VehicleDoor(this).apply {
                    setOpen(index == 63 || index == 64 || index == 127 || index == 128 || index == 191 || index == 192 || index == 255)
                })
            })
        }
        check(VehicleDoorDeltaAnimationLogic.openBits(car, 0) == (Long.MIN_VALUE or 1L))
        check(VehicleDoorDeltaAnimationLogic.openBits(car, 64) == (Long.MIN_VALUE or 1L))
        check(VehicleDoorDeltaAnimationLogic.openBits(car, 128) == (Long.MIN_VALUE or 1L))
        check(VehicleDoorDeltaAnimationLogic.openBits(car, 192) == (Long.MIN_VALUE or 1L))
        println("VEHICLE_DOOR_DELTA_ANIMATION_PASS")
    }
}
