package net.alexredby.pztoolkitjavapatches

import java.lang.ref.WeakReference
import java.util.Collections
import java.util.WeakHashMap
import org.joml.Matrix4f
import org.joml.Vector3f
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.core.math.PZMath
import zombie.core.skinnedmodel.ModelManager
import zombie.core.skinnedmodel.animation.AnimationTrack
import zombie.core.skinnedmodel.model.ModelSlotRenderData
import zombie.core.skinnedmodel.model.SkinningData
import zombie.iso.IsoDepthHelper
import zombie.network.GameClient
import zombie.vehicles.BaseVehicle

/**
 * Synchronize the cosmetic seat transfer without moving the reserved passenger or sending packets.
 */
internal object VehicleTransitionRender {
    const val CLIP = "Bob_ToolkitVehicleEnter"
    const val EXIT_CLIP = "Bob_ToolkitVehicleExit"
    private val references = WeakHashMap<SkinningData, VehicleStepPose.References>()
    private class SeatRef(val vehicle: WeakReference<BaseVehicle>, val seat: Int) {
        fun matches(vehicle: BaseVehicle, seat: Int): Boolean =
            this.vehicle.get() === vehicle && this.seat == seat
    }

    private val arrivals = Collections.synchronizedMap(WeakHashMap<IsoGameCharacter, SeatRef>())
    private val localEntries = Collections.synchronizedMap(WeakHashMap<IsoGameCharacter, SeatRef>())
    private const val BODY_SCALE = 1.5f // Model.CharacterModelCameraBegin
    private const val LEVEL_HEIGHT = 2.44949f // Core.DoPushIsoStuff
    private fun cameraField(name: String) =
        runCatching {
            ModelSlotRenderData::class.java.getDeclaredField(name).apply { isAccessible = true }
        }.getOrNull()
    private val cameraX = cameraField("camCharacterX")
    private val cameraY = cameraField("camCharacterY")
    @JvmField
    val SUPPORTED =
        BytecodeSupport.supports(
            "zombie/core/skinnedmodel/model/ModelSlotRenderData.class",
            "83fab9cb79f1c2ba270d8b49e8cf2c166ca36e08986c52517ba73d15cd34f76d",
        ) &&
            BytecodeSupport.supports(
                "zombie/vehicles/BaseVehicle.class",
                "354b166db919f8de692a5327b7afd01fefdbfb8021f0c99e2b2b44a3fe606de3",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/animation/AnimationPlayer.class",
                "06fc56e5aa626c808e8c6c0870dc87c10a957d86c7c22782be1d437d52b8bc28",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/Model.class",
                "3dd5e7b618cecf3c27e216a386e07937b1be694a7fc083b1bc2f7c993cbee3d9",
            )

    @JvmStatic
    fun isRemoteArrival(player: IsoGameCharacter?): Boolean =
        SUPPORTED && GameClient.client && player is IsoPlayer && !player.isLocalPlayer &&
            player.getVehicle() == null

    @JvmStatic
    fun trackRemoteArrival(player: IsoGameCharacter, vehicle: BaseVehicle, seat: Int) {
        if (seat >= 0 && vehicle.getCharacter(seat) === player && vehicle.hasRoof(seat)) {
            arrivals[player] = SeatRef(WeakReference(vehicle), seat)
        }
    }

    private fun arriving(player: IsoGameCharacter, vehicle: BaseVehicle, seat: Int): Boolean {
        val arrival = arrivals[player] ?: return false
        if (arrival.matches(vehicle, seat)) return true
        arrivals.remove(player)
        return false
    }

    private fun settleRemoteArrival(
        slot: ModelSlotRenderData,
        player: IsoGameCharacter,
        tracks: List<AnimationTrack>,
        rootY: Float,
    ) {
        val idle = tracks.firstOrNull { it.looping && it.currentClip?.name == "Bob_IdleDriving" }
        val weight = idle?.getBlendWeight() ?: 0f
        if (player.isAiming() || player.getVariableBoolean("bSwitchingSeat") ||
            !weight.isFinite() || weight >= .999f || !rootY.isFinite()) {
            arrivals.remove(player)
            return
        }
        // The native seat packet places the actor inside before the cached standing root blends out.
        if (weight > 0f && rootY > 0f) {
            val height = slot.inVehicleY - BODY_SCALE * rootY
            if (height.isFinite()) slot.inVehicleY = height
        }
    }

    /** The same path in reverse keeps the head down until it has cleared the doorway. */
    @JvmStatic
    fun seating(phase: Float): Float {
        val t = ((phase - .30f) / .60f).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }

    @JvmStatic
    fun transition(track: AnimationTrack?, entering: Boolean, exiting: Boolean): Boolean =
        track != null &&
            (track.currentClip?.name == CLIP || track.currentClip?.name == EXIT_CLIP) &&
            !track.looping &&
            track.getBlendWeight().isFinite() &&
            track.getBlendWeight() > 0f &&
            track.getDuration().isFinite() &&
            track.getDuration() > 0f &&
            track.getCurrentAnimationTime().isFinite() &&
            track.getCurrentAnimationTime() in 0f..track.getDuration() &&
            !(entering && exiting) &&
            !track.reverse &&
            (!entering || track.currentClip.name == CLIP) &&
            (!exiting || track.currentClip.name == EXIT_CLIP)

    /**
     * Apply in native vehicle-local units. Bone coordinates are body-local, scaled and Z-flipped by
     * the camera.
     */
    @JvmStatic
    fun position(
        outside: Vector3f,
        inside: Vector3f,
        root: Vector3f,
        fraction: Float,
        out: Vector3f,
    ): Vector3f =
        out.set(outside)
            .lerp(inside, fraction)
            .add(
                -BODY_SCALE * root.x * fraction,
                -BODY_SCALE * root.y * fraction,
                BODY_SCALE * root.z * fraction,
            )

    /** Rejected IK retains the direction-correct cosmetic path; cancellation stays inside. */
    @JvmStatic
    fun fallbackPosition(
        outside: Vector3f,
        inside: Vector3f,
        root: Vector3f,
        phase: Float,
        entering: Boolean,
        exiting: Boolean,
    ): Vector3f {
        val fraction = if (entering || exiting) seating(if (exiting) 1f - phase else phase) else 1f
        return position(outside, inside, root, fraction, Vector3f())
    }

    @JvmStatic
    @Synchronized
    private fun references(actor: SkinningData): VehicleStepPose.References? {
        references[actor]?.let {
            return it
        }
        val standing = ModelManager.instance.getAnimationClip("Bob_SatChairIn") ?: return null
        val driving = ModelManager.instance.getAnimationClip("Bob_IdleDriving") ?: return null
        fun pose(clip: zombie.core.skinnedmodel.animation.AnimationClip, name: String): Matrix4f? {
            val result = Matrix4f()
            return if (CartGrounding.referencePose(clip, actor, name, result)) result else null
        }
        val result =
            VehicleStepPose.References(
                (pose(standing, "Bip01") ?: return null).getTranslation(Vector3f()),
                pose(standing, "Bip01_L_Foot") ?: return null,
                pose(standing, "Bip01_R_Foot") ?: return null,
                (pose(driving, "Bip01") ?: return null).getTranslation(Vector3f()),
                pose(driving, "Bip01_L_Foot") ?: return null,
                pose(driving, "Bip01_R_Foot") ?: return null,
            )
        references[actor] = result
        return result
    }

    /** The actual rendered origin, expressed in the native car's square-depth coordinates. */
    internal fun depthPosition(
        slot: ModelSlotRenderData, origin: Vector3f, out: Vector3f,
    ): Vector3f {
        val radians = (Math.PI / 180).toFloat()
        // Match CharacterModelCameraBegin's captured rotation and native model Z reflection.
        Matrix4f().rotateZ(slot.vehicleAngleZ * radians).rotateY(slot.vehicleAngleY * radians)
            .rotateX(slot.vehicleAngleX * radians).rotateY(Math.PI.toFloat())
            .transformPosition(out.set(origin.x, origin.y, -origin.z))
        // Core's isometric model view reflects X and then rotates by pi. Model Y is physical
        // height; depth queries use world levels. The native car COM subtracts its floor height,
        // whereas the passenger COM does not, so retain that difference in this depth reference.
        return out.set(
            slot.x - out.x,
            slot.y + out.z,
            (slot.centerOfMassY + BaseVehicle.centerOfMassMagic + out.y) / LEVEL_HEIGHT + slot.z,
        )
    }

    internal fun doorwayDepth(
        movingDepth: Float, nativeDepth: Float, actorGround: Float, seatGround: Float, drivingBlend: Float,
    ): Float {
        // The native snapshot follows the logical passenger. On entry that passenger can still
        // be outside when the rendered driver has reached the seat. Keep the native depth bias
        // at the inside position when the pose blends into (or out of) the driving animation.
        val seatedDepth = nativeDepth + (seatGround - actorGround)
        return PZMath.lerp(movingDepth, seatedDepth, drivingBlend)
    }

    internal fun localSeatHandoffDepth(
        slot: ModelSlotRenderData, actor: Vector3f, seat: Vector3f,
    ): Float? {
        if (!actor.isFinite || !seat.isFinite || actor.equals(seat, .001f)) return null
        val x = cameraX?.getFloat(slot) ?: return null
        val y = cameraY?.getFloat(slot) ?: return null
        if (!x.isFinite() || !y.isFinite()) return null
        val camX = PZMath.fastfloor(x)
        val camY = PZMath.fastfloor(y)
        val actorDepth = IsoDepthHelper.getSquareDepthData(camX, camY, actor.x, actor.y, actor.z).depthStart
        val seatDepth = IsoDepthHelper.getSquareDepthData(camX, camY, seat.x, seat.y, actor.z).depthStart
        return (slot.squareDepth + (seatDepth - actorDepth)).takeIf { it.isFinite() }
    }

    private fun finishLocalEntry(
        slot: ModelSlotRenderData, player: IsoGameCharacter, vehicle: BaseVehicle, seat: Int,
    ) {
        val inside = vehicle.getPassengerPosition(seat, "inside") ?: return
        val modelOffset = vehicle.getScript()?.getModel()?.getOffset() ?: return
        val seatedOrigin = Vector3f(inside.getOffset()).add(modelOffset)
        // Native switches the passenger offset to inside before the next vehicle update moves
        // actor XYZ. Keep the existing seat-depth adjustment across that gap.
        if (slot.inVehicleX != seatedOrigin.x || slot.inVehicleY != seatedOrigin.y ||
            slot.inVehicleZ != seatedOrigin.z) return
        val depth = localSeatHandoffDepth(
            slot, Vector3f(player.getX(), player.getY(), player.getZ()),
            vehicle.getPassengerPositionWorldPos(inside, Vector3f()),
        )
        if (depth == null) localEntries.remove(player) else slot.squareDepth = depth
    }

    private fun updateTransitionDepth(
        slot: ModelSlotRenderData, origin: Vector3f, vehicle: BaseVehicle, player: IsoGameCharacter,
        inside: Vector3f, drivingBlend: Float,
    ) {
        val x = cameraX?.getFloat(slot) ?: return
        val y = cameraY?.getFloat(slot) ?: return
        if (!x.isFinite() || !y.isFinite()) return
        val world = depthPosition(slot, origin, Vector3f())
        if (!world.isFinite) return
        // Share the native car's 3D depth frame. Character jitter is a screen alignment
        // correction, not a displacement of the passenger relative to the opaque car panels.
        val camX = PZMath.fastfloor(x)
        val camY = PZMath.fastfloor(y)
        fun depthAt(wx: Float, wy: Float, wz: Float) =
            IsoDepthHelper.getSquareDepthData(camX, camY, wx, wy, wz).depthStart
        var depth = depthAt(world.x, world.y, world.z)
        if (drivingBlend > 0f) {
            val seat = vehicle.getPassengerPositionWorldPos(inside.x, inside.y, inside.z, world)
            depth = doorwayDepth(
                depth, slot.squareDepth, depthAt(player.getX(), player.getY(), player.getZ()),
                depthAt(seat.x, seat.y, player.getZ()), drivingBlend,
            )
        }
        if (depth.isFinite()) slot.squareDepth = depth
    }

    /**
     * The synchronized init has copied the native passenger offset; only these draw-local fields
     * change.
     */
    @JvmStatic
    fun capture(slot: ModelSlotRenderData?, source: ModelManager.ModelSlot?, supported: Boolean) {
        if (!supported || slot == null || source == null) return
        val player = source.character ?: return
        if (slot.character !== player || slot.`object` !== player) return
        val local = player is IsoPlayer && player.isLocalPlayer
        val pending = if (local) localEntries[player] else null
        val vehicle = if (slot.inVehicle) player.getVehicle() else null
        val seat = vehicle?.getSeat(player) ?: -1
        if (vehicle == null || seat < 0 || vehicle.getCharacter(seat) !== player) {
            if (pending != null) localEntries.remove(player)
            return
        }
        val entering = player.getVariableBoolean("bEnteringVehicle")
        val exiting = player.getVariableBoolean("bExitingVehicle")
        if (pending != null) {
            if (exiting || !pending.matches(vehicle, seat) || player.getVariableBoolean("bSwitchingSeat"))
                localEntries.remove(player)
            else if (!entering) finishLocalEntry(slot, player, vehicle, seat)
        }
        if (entering && exiting) return
        val animation = source.model?.animPlayer ?: return
        if (
            animation !== player.getAnimationPlayer() ||
                !animation.isReady() ||
                animation.isBoneTransformsNeedFirstFrame()
        )
            return
        val tracks = animation.getMultiTrack().getTracks()
        var chosen: AnimationTrack? = null
        for (track in tracks) {
            if (
                transition(track, entering, exiting) &&
                    (chosen == null || track.getBlendWeight() > chosen.getBlendWeight())
            )
                chosen = track
        }
        val doorway = if (entering || exiting) VehicleDoorPullPoses.doorwayOutside(vehicle, seat) else null
        // Native takes the seat before the entry track contributes to the first draw.
        val firstEntry = chosen == null && entering && doorway != null && player is IsoPlayer &&
            !player.getVariableBoolean("bSwitchingSeat") &&
            VehicleTransitionCamera.awaitingTransition(tracks, true) && VehicleTransitionCamera.anticipated(player, true)
        val arriving = player is IsoPlayer && !player.isLocalPlayer && arriving(player, vehicle, seat)
        if (chosen == null && !firstEntry && !arriving) return
        val rootIndex = animation.getSkinningBoneIndex("Bip01", -1)
        if (rootIndex < 0 || rootIndex >= animation.getModelTransformsCount()) return
        // Native bone-model matrices use the transposed LWJGL storage convention.
        val rootMatrix = animation.getModelTransformAt(rootIndex)
        if (arriving) {
            if (chosen == null && !entering && !exiting) {
                settleRemoteArrival(slot, player, tracks, rootMatrix.m13)
                return
            }
            arrivals.remove(player)
        }
        // Use one phase for this immutable draw snapshot, including first-use reference work.
        val phase = chosen?.let { it.getCurrentAnimationTime() / it.getDuration() }
            ?: if (firstEntry) 0f else return
        val inside = vehicle.getPassengerPosition(seat, "inside")?.getOffset() ?: return
        val pullOutside = if (entering) {
            if (local) VehicleDoorPullMotion.entryOutside(player, vehicle, seat)
            else VehicleDoorPullObserver.entryOutside(player, vehicle, seat)
        } else null
        val exitLanding = if (local && exiting) VehicleDoorExitClose.outside(player, vehicle, seat) else null
        val exterior = when {
            entering -> pullOutside ?: doorway
            exiting -> exitLanding ?: VehicleDoorPullPoses.nativeExitOutside(vehicle, seat)
            else -> null
        }
        val outside = exterior ?: vehicle.getPassengerPosition(seat, "outside")?.getOffset() ?: return
        val modelOffset = vehicle.getScript()?.getModel()?.getOffset() ?: return
        val root = Vector3f(rootMatrix.m03, rootMatrix.m13, rootMatrix.m23)
        var origin =
            fallbackPosition(
                outside,
                inside,
                root,
                phase,
                entering,
                exiting,
            )
        if (entering || exiting) {
            val actor = animation.getSkinningData()
            val reference = references(actor)
            val poses = VehicleStepPalette.extract(slot, source.model, actor)
            if (reference != null && poses != null) {
                val stepOrigin =
                    VehicleStepPose.solve(
                        actor,
                        poses,
                        reference,
                        outside,
                        inside,
                        phase,
                        exiting,
                        openDoorCorridor = doorway != null,
                    )
                if (
                    stepOrigin != null && VehicleStepPalette.apply(slot, source.model, actor, poses)
                )
                    origin = stepOrigin
            }
        }
        origin.add(modelOffset)
        if (!origin.x.isFinite() || !origin.y.isFinite() || !origin.z.isFinite()) return
        // A cancelled exit returns to the native inside offset while its retiring clip blends away.
        slot.inVehicleX = origin.x
        slot.inVehicleY = origin.y
        slot.inVehicleZ = origin.z
        if (entering || exiting) {
            updateTransitionDepth(slot, origin, vehicle, player, inside, VehicleStepPose.drivingBlend(phase, exiting))
            if (entering && local && pending?.matches(vehicle, seat) != true && vehicle.hasRoof(seat))
                localEntries[player] = SeatRef(WeakReference(vehicle), seat)
        }
    }
}
