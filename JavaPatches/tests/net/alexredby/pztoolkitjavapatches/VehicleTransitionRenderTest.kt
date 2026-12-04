package net.alexredby.pztoolkitjavapatches

import me.zed_0xff.zombie_buddy.Patch
import net.bytebuddy.jar.asm.ClassReader
import net.bytebuddy.jar.asm.ClassVisitor
import net.bytebuddy.jar.asm.MethodVisitor
import net.bytebuddy.jar.asm.Opcodes
import org.joml.Matrix4f
import org.joml.Vector3f
import zombie.core.skinnedmodel.animation.AnimationClip
import zombie.core.skinnedmodel.animation.AnimationTrack
import zombie.core.skinnedmodel.model.ModelSlotRenderData
import zombie.iso.IsoDepthHelper
import zombie.vehicles.BaseVehicle

object VehicleTransitionRenderTest {
    private fun check(value: Boolean, message: String) {
        if (!value) throw AssertionError(message)
    }

    private fun close(expected: Float, actual: Float, message: String) =
        check(kotlin.math.abs(expected - actual) < 2e-6f, "$message: $expected != $actual")

    private fun nativeSnapshotBoundary() {
        val patch = Main.VehicleTransitionSlot::class.java.getAnnotation(Patch::class.java)
        val nativeOwner = "zombie/core/skinnedmodel/model/ModelSlotRenderData"
        val copied = mutableSetOf<String>()
        var paletteReady = false
        // initModel only allocates body entries. The later synchronized init
        // overwrites the pooled slot's native vehicle fields before drawing.
        val source =
            ModelSlotRenderData::class.java.getResourceAsStream("/" + nativeOwner + ".class")!!
        source.use {
            ClassReader(it)
                .accept(
                    object : ClassVisitor(Opcodes.ASM9) {
                        override fun visitMethod(
                            access: Int,
                            name: String,
                            descriptor: String,
                            signature: String?,
                            exceptions: Array<out String>?,
                        ): MethodVisitor? {
                            if (
                                name != patch.methodName ||
                                    !descriptor.startsWith(
                                        "(Lzombie/core/skinnedmodel/ModelManager\$ModelSlot;)",
                                    )
                            )
                                return null
                            return object : MethodVisitor(Opcodes.ASM9) {
                                override fun visitFieldInsn(
                                    opcode: Int,
                                    owner: String,
                                    name: String,
                                    descriptor: String,
                                ) {
                                    if (opcode == Opcodes.PUTFIELD && owner == nativeOwner)
                                        copied.add(name)
                                }

                                override fun visitMethodInsn(
                                    opcode: Int,
                                    owner: String,
                                    name: String,
                                    descriptor: String,
                                    isInterface: Boolean,
                                ) {
                                    if (owner == nativeOwner && name == "initRenderData") {
                                        check(
                                            copied.containsAll(
                                                listOf(
                                                    "inVehicle",
                                                    "inVehicleX",
                                                    "inVehicleY",
                                                    "inVehicleZ",
                                                ),
                                            ),
                                            "render hook runs before the native vehicle snapshot is populated",
                                        )
                                        paletteReady = true
                                    }
                                }
                            }
                        }
                    },
                    ClassReader.SKIP_DEBUG or ClassReader.SKIP_FRAMES,
                )
        }
        check(
            paletteReady,
            "render hook targets a method before native offset and palette initialization",
        )
    }

    private fun immutablePhaseSnapshot() {
        var phaseReads = 0
        var fallbackCalls = 0
        var solveCalls = 0
        val owner = "net/alexredby/pztoolkitjavapatches/VehicleTransitionRender"
        VehicleTransitionRender::class.java.getResourceAsStream("/$owner.class")!!.use {
            ClassReader(it)
                .accept(
                    object : ClassVisitor(Opcodes.ASM9) {
                        override fun visitMethod(
                            access: Int,
                            name: String,
                            descriptor: String,
                            signature: String?,
                            exceptions: Array<out String>?,
                        ): MethodVisitor? {
                            if (name != "capture") return null
                            return object : MethodVisitor(Opcodes.ASM9) {
                                override fun visitMethodInsn(
                                    opcode: Int,
                                    callOwner: String,
                                    name: String,
                                    descriptor: String,
                                    isInterface: Boolean,
                                ) {
                                    if (
                                        callOwner ==
                                            "zombie/core/skinnedmodel/animation/AnimationTrack" &&
                                            name == "getCurrentAnimationTime"
                                    )
                                        phaseReads++
                                    if (callOwner == owner && name == "fallbackPosition")
                                        fallbackCalls++
                                    if (
                                        callOwner ==
                                            "net/alexredby/pztoolkitjavapatches/VehicleStepPose" &&
                                            name == "solve"
                                    )
                                        solveCalls++
                                }
                            }
                        }
                    },
                    ClassReader.SKIP_DEBUG or ClassReader.SKIP_FRAMES,
                )
        }
        check(phaseReads == 1, "draw snapshot reads its mutable track phase $phaseReads times")
        check(fallbackCalls == 1 && solveCalls == 1, "phase regression omitted a draw path")
    }

    private fun sharedVehicleDepth() {
        val slot = ModelSlotRenderData()
        val radians = (Math.PI / 180).toFloat()
        val levelHeight = 2.44949f
        // The real Core.DoPushIsoStuff projection and basis, before per-object transforms.
        val projection = Matrix4f().setOrtho(-1f, 1f, -1f, 1f, -10f, 10f)
        val coreScale = (Math.sqrt(2.0) / 2.0 / 10.0 / 1.5).toFloat()
        val base = Matrix4f().scaling(coreScale).rotateX(Math.PI.toFloat() / 6f)
            .rotateY(3f * Math.PI.toFloat() / 4f).scale(-1f, 1f, 1f)
            .rotateY(Math.PI.toFloat())
        for (floor in listOf(-1f, 0f, 2f)) for (side in listOf(-1f, 1f)) {
            slot.x = 10588f
            slot.y = 9278f
            slot.z = floor
            slot.centerOfMassY = floor * levelHeight + .28f
            for (yaw in listOf(0f, 45f, 180f, 270f)) for (tilt in listOf(-12f, 0f, 9f)) {
                slot.vehicleAngleX = tilt
                slot.vehicleAngleY = yaw
                slot.vehicleAngleZ = tilt * .4f
                val car = Matrix4f(projection).mul(base)
                    .translate(0f, slot.centerOfMassY - floor * levelHeight, 0f)
                val carDepth = IsoDepthHelper.getSquareDepthData(
                    10589, 9278, slot.x, slot.y,
                    (slot.centerOfMassY + BaseVehicle.centerOfMassMagic) / levelHeight,
                ).depthStart
                val targetCar = carDepth - (car.m32() + 1f) * .5f + .5f
                // Include approach, ducking, seated and outward landing origins on either side.
                for (origin in listOf(
                    Vector3f(side * 1.13f, -.26f, .22f),
                    Vector3f(side * .75f, -.31f, .28f),
                    Vector3f(side * .32f, .24f, .16f),
                    Vector3f(side * 1.14f, -.25f, .21f),
                )) {
                    val unchanged = Vector3f(origin)
                    val actor = Matrix4f(projection).mul(base)
                        .translate(0f, slot.centerOfMassY, 0f)
                        .rotateZ(slot.vehicleAngleZ * radians).rotateY(slot.vehicleAngleY * radians)
                        .rotateX(slot.vehicleAngleX * radians).rotateY(Math.PI.toFloat())
                        .translate(origin.x, origin.y, -origin.z).scale(1.5f)
                    val world = VehicleTransitionRender.depthPosition(slot, origin, Vector3f())
                    val depth = IsoDepthHelper.getSquareDepthData(
                        10589, 9278, world.x, world.y, world.z,
                    ).depthStart
                    val targetActor = depth - (actor.m32() + 1f) * .5f + .5f - .0001f
                    close(targetCar, targetActor + .0001f,
                        "passenger/car shader anchors differ at floor=$floor yaw=$yaw tilt=$tilt origin=$origin")
                    check(origin == unchanged, "depth query changed the immutable draw origin")
                }
            }
        }
    }

    private fun seatedDepthHandoff() {
        fun ground(x: Float, y: Float) = IsoDepthHelper.getSquareDepthData(10588, 9278, x, y, 0f).depthStart
        val seat = ground(10588.27f, 9277.69f)
        val outside = ground(10589.01f, 9277.74f)
        val nativeBias = .00001f
        val moving = seat - .00046f
        for (exiting in listOf(false, true)) {
            val actor = if (exiting) seat else outside
            fun sample(phase: Float) = VehicleTransitionRender.doorwayDepth(
                moving, actor + nativeBias, actor, seat, VehicleStepPose.drivingBlend(phase, exiting),
            )
            close(seat + nativeBias, sample(if (exiting) 0f else 1f), "seat handoff changed native occlusion")
            close(moving, sample(if (exiting) 1f else 0f), "driving depth affected the open doorway")
        }
    }

    private fun localDrivingBeforePassengerUpdate() {
        val snapshot = ModelSlotRenderData()
        for ((name, value) in listOf("camCharacterX" to 10588f, "camCharacterY" to 9278f)) {
            ModelSlotRenderData::class.java.getDeclaredField(name).apply { isAccessible = true }
                .setFloat(snapshot, value)
        }
        fun ground(position: Vector3f) =
            IsoDepthHelper.getSquareDepthData(10588, 9278, position.x, position.y, position.z).depthStart
        val outside = Vector3f(10589.26f, 9277.189f, 0f)
        val inside = Vector3f(10588.2705f, 9277.689f, 0f)
        val nativeBias = .00001f
        snapshot.squareDepth = ground(outside) + nativeBias
        val firstDrivingDepth = VehicleTransitionRender.localSeatHandoffDepth(snapshot, outside, inside)
            ?: error("first driving snapshot lost the entry depth before the actor reached the seat")
        val lastEntryDepth = VehicleTransitionRender.doorwayDepth(
            ground(outside), snapshot.squareDepth, ground(outside), ground(inside), 1f,
        )
        close(lastEntryDepth, firstDrivingDepth, "seat depth jumped at the end of the entry clip")
        close(ground(inside) + nativeBias, firstDrivingDepth, "handoff lost native depth bias")
        close(ground(outside) + nativeBias, snapshot.squareDepth, "depth calculation modified its input")
        snapshot.squareDepth = ground(inside) + nativeBias
        check(
            VehicleTransitionRender.localSeatHandoffDepth(snapshot, inside, inside) == null,
            "entry depth survived after the native actor reached the seat",
        )
    }

    private fun packagedDoorPullPoses() {
        val normal = checkNotNull(VehicleDoorPullPoses.read("normal"))
        val sports = checkNotNull(VehicleDoorPullPoses.read("sports"))
        for (pose in listOf(normal, sports)) {
            val start = pose.origin(0f)
            val end = pose.origin(VehicleDoorPullPoses.END_TIME)
            check(end.x > start.x + .1f && end.z < start.z, "door pose lost lateral footwork")
            check(pose.origin(-1f).equals(start) && pose.origin(1f).equals(end), "door pose failed to clamp")
            val reach = pose.pose(VehicleDoorPullPoses.REACH_TIME)
            check(reach.keys.containsAll(listOf("Bip01_Head", "Bip01_L_Hand", "Bip01_L_Foot", "Bip01_R_Foot")),
                "packaged pose lost attachment or contact bones")
            check(!pose.pose(0f).getValue("Bip01_L_Hand").equals(reach.getValue("Bip01_L_Hand"), .001f),
                "left hand stayed in its starting pose")
            reach.getValue("Bip01_Head").zero()
            check(pose.pose(VehicleDoorPullPoses.REACH_TIME).getValue("Bip01_Head").determinant() > .001f,
                "one draw modified subsequent attachment data")
        }
        check(normal.origin(0f).distance(sports.origin(0f)) > .2f, "the two models shared a door position")
    }

    @JvmStatic
    fun main(args: Array<String>) {
        nativeSnapshotBoundary()
        packagedDoorPullPoses()
        immutablePhaseSnapshot()
        sharedVehicleDepth()
        seatedDepthHandoff()
        localDrivingBeforePassengerUpdate()
        check(VehicleTransitionRender.SUPPORTED, "supported native bytecode changed")
        val inside = Vector3f(.18f, -.14f, .09f)
        val outside = Vector3f(.62f, -.41f, .12f)
        val standing = Vector3f(.003f, .5045f, .0124f)
        val out = Vector3f()
        VehicleTransitionRender.position(outside, inside, standing, 0f, out)
        check(out.equals(outside, 2e-6f), "standing entry moved before the transition")
        VehicleTransitionRender.position(outside, inside, Vector3f(), 1f, out)
        check(out.equals(inside, 2e-6f), "driving endpoint differs from native seat")
        check(
            VehicleTransitionRender.fallbackPosition(outside, inside, standing, 0f, true, false)
                .equals(outside, 2e-6f),
            "rejected entry IK starts at the wrong doorway endpoint",
        )
        check(
            VehicleTransitionRender.fallbackPosition(outside, inside, Vector3f(), 1f, true, false)
                .equals(inside, 2e-6f),
            "rejected entry IK finishes outside",
        )
        check(
            VehicleTransitionRender.fallbackPosition(outside, inside, Vector3f(), 0f, false, true)
                .equals(inside, 2e-6f),
            "rejected exit IK starts outside",
        )
        check(
            VehicleTransitionRender.fallbackPosition(outside, inside, standing, 1f, false, true)
                .equals(outside, 2e-6f),
            "rejected exit IK finishes inside",
        )
        check(
            VehicleTransitionRender.fallbackPosition(outside, inside, Vector3f(), .5f, false, false)
                .equals(inside, 2e-6f),
            "cancelled IK path did not return inside",
        )
        val root = Vector3f(.01f, .32f, .15f)
        VehicleTransitionRender.position(outside, inside, root, 1f, out)
        close(inside.y - .48f, out.y, "chair root height was added above the roof")
        close(inside.z + .225f, out.z, "camera Z flip was not accounted for")
        for (phase in 0..100) {
            val f = phase / 100f
            val seated = VehicleTransitionRender.seating(f)
            check(seated in 0f..1f, "unbounded interpolation")
            if (phase > 0)
                check(seated >= VehicleTransitionRender.seating(f - .01f), "path reverses")
            val left =
                VehicleTransitionRender.position(outside, inside, Vector3f(), seated, Vector3f())
            val right =
                VehicleTransitionRender.position(
                    Vector3f(-outside.x, outside.y, outside.z),
                    Vector3f(-inside.x, inside.y, inside.z),
                    Vector3f(),
                    seated,
                    Vector3f(),
                )
            close(-left.x, right.x, "driver and passenger use different door paths")
        }
        val clip = AnimationClip(1f, emptyList(), VehicleTransitionRender.CLIP, true)
        val track = AnimationTrack.alloc()
        track.startClip(clip, false, 0f)
        track.setBlendWeight(0f)
        check(VehicleTransitionCamera.awaitingTransition(emptyList(), true), "entry before allocation needs an exterior anchor")
        check(VehicleTransitionCamera.awaitingTransition(listOf(track), true), "zero-weight entry start lost the exterior anchor")
        check(!VehicleTransitionCamera.awaitingTransition(listOf(track), false), "entry track was used for exit anticipation")
        track.setCurrentTimeValue(.2f)
        check(!VehicleTransitionCamera.awaitingTransition(listOf(track), true), "a retired entry track replayed the starting pose")
        track.setBlendWeight(1f)
        check(VehicleTransitionRender.transition(track, true, false), "entry was rejected")
        check(
            !VehicleTransitionRender.transition(track, false, true),
            "wrong direction used for exit",
        )
        track.setCurrentTimeValue(Float.NaN)
        check(
            !VehicleTransitionRender.transition(track, true, false),
            "invalid track phase moved the draw",
        )
        track.setCurrentTimeValue(.2f)
        track.reverse = true
        close(.8f, track.getCurrentAnimationTime(), "native reversed phase contract changed")
        check(
            !VehicleTransitionRender.transition(track, false, true),
            "reverse clip bypassed the independent exit contacts",
        )
        track.startClip(
            AnimationClip(1f, emptyList(), VehicleTransitionRender.EXIT_CLIP, true),
            false,
            0f,
        )
        track.setBlendWeight(1f)
        check(
            VehicleTransitionRender.transition(track, false, true),
            "independent exit was rejected",
        )
        check(
            VehicleTransitionRender.transition(track, false, false),
            "cancelled exit lost blend normalization",
        )
        check(
            !VehicleTransitionRender.transition(track, true, true),
            "contradictory action flags accepted",
        )
        track.looping = true
        check(
            !VehicleTransitionRender.transition(track, false, true),
            "looping override was changed",
        )
        track.looping = false
        track.setBlendWeight(0f)
        check(!VehicleTransitionRender.transition(track, false, true), "dead track moved the draw")
        track.startClip(AnimationClip(1f, emptyList(), "Bob_SatChairIn", true), false, 0f)
        track.setBlendWeight(1f)
        check(
            !VehicleTransitionRender.transition(track, true, false),
            "third-party/native override was changed",
        )
        val slot = ModelSlotRenderData()
        slot.inVehicle = true
        slot.inVehicleX = 4f
        slot.inVehicleY = 5f
        slot.inVehicleZ = 6f
        VehicleTransitionRender.capture(slot, null, false)
        close(4f, slot.inVehicleX, "unsupported engine changed rendering")
        close(5f, slot.inVehicleY, "unsupported engine changed height")
        close(6f, slot.inVehicleZ, "unsupported engine changed depth")
        println("VEHICLE_TRANSITION_RENDER_PASS")
    }
}
