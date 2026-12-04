package net.alexredby.pztoolkitjavapatches

import java.lang.ref.WeakReference
import java.util.WeakHashMap
import java.util.Collections
import kotlin.math.exp
import org.joml.Matrix4f
import org.joml.Vector2f
import org.joml.Vector3f
import zombie.characters.IsoPlayer
import zombie.core.Core
import zombie.core.SpriteRenderer
import zombie.core.opengl.MatrixStack
import zombie.core.skinnedmodel.animation.AnimationTrack
import zombie.core.skinnedmodel.advancedanimation.AnimNode
import zombie.core.skinnedmodel.advancedanimation.AnimationSet
import zombie.iso.IsoCamera
import zombie.iso.IsoUtils
import zombie.iso.PlayerCamera
import zombie.vehicles.BaseVehicle

/** Camera-only follow origin. Occupancy, actor coordinates and native camera panning stay native. */
internal object VehicleTransitionCamera {
    @JvmField
    val SUPPORTED =
        VehicleTransitionRender.SUPPORTED && BytecodeSupport.supports(
            "zombie/iso/PlayerCamera.class",
            "f76d6c29f77469af13e2f85fd3b9f80bf82aedaa5707c03a7d9b2b495dc29474",
        ) && BytecodeSupport.supports(
            "zombie/iso/IsoCamera\$FrameState.class",
            "4845ead6d63905475e396c88511ace8e0c83c591961df20a457cbecee6edbcd3",
        ) && BytecodeSupport.supports(
            "zombie/core/Core.class",
            "dcf8345b049013b0b40a768f7f1501bc595e5389ad6f20e3c83879dc98588f04",
        ) && BytecodeSupport.supports(
            "zombie/iso/fboRenderChunk/FBORenderShadows.class",
            "f7c408a6cf4dcb8ac0f0c8ebeb01041a7daf4069e60f33887a48db8e95cf7638",
        ) && BytecodeSupport.supports(
            "zombie/core/opengl/MatrixStack.class",
            "abe99d99b81aea89372a4b0f80171fca6845b9daf607ff25ed4830a561a248b5",
        )

    /** World-space residual avoids caching screen pixels across zoom or viewport changes. */
    internal class Follow {
        private var nativeX = Float.NaN
        private var nativeY = Float.NaN
        private var following = false
        private var leased = false
        private val residual = Vector2f()
        val offset = Vector2f()
        val active: Boolean get() = leased

        fun update(
            x: Float, y: Float, target: Vector2f?, seconds: Float,
            originX: Float = x, originY: Float = y, originChanged: Boolean = false,
        ): Vector2f {
            if (!x.isFinite() || !y.isFinite() || !originX.isFinite() || !originY.isFinite() ||
                !seconds.isFinite() || seconds < 0f ||
                seconds > 1f ||
                (nativeX.isFinite() && (kotlin.math.abs(originX - nativeX) > 4f ||
                    kotlin.math.abs(originY - nativeY) > 4f))) {
                residual.zero()
                following = false
                leased = false
            } else if (target != null) {
                residual.set(target.x - originX, target.y - originY)
                following = true
                leased = true
            } else {
                // Release and cancellation can both replace the actor's native origin. Preserve
                // the last displayed point once, then let normal movement carry the residual.
                if (leased && (following || originChanged)) residual.add(nativeX - originX, nativeY - originY)
                residual.mul(exp((-seconds / .12f).toDouble()).toFloat())
                if (residual.lengthSquared() < .00000001f) residual.zero()
                following = false
            }
            nativeX = originX
            nativeY = originY
            // setCharacterPosition updates passenger.offset before the character's next update.
            // Compensate that native delay independently of the retiring animation flags.
            if (leased) offset.set(originX - x, originY - y).add(residual) else offset.zero()
            if (!following && residual.lengthSquared() == 0f && offset.lengthSquared() < .00000001f)
                leased = false
            if (!offset.x.isFinite() || !offset.y.isFinite() || offset.lengthSquared() > 16f) {
                offset.zero()
                residual.zero()
                following = false
                leased = false
            }
            return offset
        }
    }

    private class State(player: IsoPlayer, cell: Any?, val z: Float, var time: Long) {
        val player = WeakReference(player)
        val cell = WeakReference(cell)
        val follow = Follow()
        var vehicle = WeakReference<BaseVehicle>(null)
        var seat = -1
        var passengerOffset: Vector3f? = null
    }

    private val states = WeakHashMap<PlayerCamera, State>()

    /** Immutable correction copied with the exact native camera frame, never from a later update. */
    internal class ProjectionSnapshot(
        val index: Int, val offX: Float, val offY: Float, val pixelsX: Float, val pixelsY: Float,
    ) {
        fun matches(camera: PlayerCamera): Boolean =
            camera.playerIndex == index && camera.offX == offX && camera.offY == offY

        fun shift(projection: Matrix4f, width: Int, height: Int) {
            if (width <= 0 || height <= 0) return
            // Native worldToUI and Core.DoPushIsoStuff use separate orthographic matrices.
            // Shift clip X/Y in both. Moving modelview would also change physical fragment depth.
            projection.m30(projection.m30() - 2f * pixelsX / width)
            projection.m31(projection.m31() + 2f * pixelsY / height)
        }
    }

    private class Pending(player: IsoPlayer, val time: Long, val pixelsX: Float, val pixelsY: Float) {
        val player = WeakReference(player)
        val cell = WeakReference(player.getCell())
        val z = player.getZ()
    }
    private class Correction(val pending: Pending, val projection: ProjectionSnapshot)
    private val pending = Collections.synchronizedMap(WeakHashMap<PlayerCamera, Pending>())
    private val corrections = Collections.synchronizedMap(WeakHashMap<PlayerCamera, Correction>())

    @JvmStatic
    fun centered(camera: PlayerCamera, succeeded: Boolean) {
        val captured = pending.remove(camera)
        if (!succeeded || captured == null) {
            corrections.remove(camera)
            return
        }
        corrections[camera] = Correction(captured, ProjectionSnapshot(
            camera.playerIndex, camera.offX, camera.offY, captured.pixelsX, captured.pixelsY,
        ))
    }

    @JvmStatic
    fun copied(camera: PlayerCamera, source: PlayerCamera) {
        val captured = corrections[source]
        if (captured != null && captured.projection.matches(source) && captured.projection.matches(camera))
            corrections[camera] = captured
        else corrections.remove(camera)
    }

    private fun correction(camera: PlayerCamera): ProjectionSnapshot? {
        val captured = corrections[camera] ?: return null
        val owner = captured.pending.player.get() ?: return null
        if (!SUPPORTED || !captured.projection.matches(camera) || !owner.isLocalPlayer || owner.isDead ||
            camera.playerIndex !in IsoPlayer.players.indices || IsoPlayer.players[camera.playerIndex] !== owner ||
            captured.pending.cell.get() !== owner.getCell() || captured.pending.z != owner.getZ() ||
            System.nanoTime() - captured.pending.time > 1_000_000_000L) return null
        return captured.projection
    }

    @JvmStatic
    fun project(camera: PlayerCamera) {
        val shift = correction(camera) ?: return
        if (IsoCamera.getCameraCharacter() !== corrections[camera]?.pending?.player?.get()) return
        shift.shift(camera.projection, camera.offscreenWidth, camera.offscreenHeight)
    }

    @JvmStatic
    fun projectRender(core: Core) {
        val state = SpriteRenderer.instance.getRenderingState() ?: return
        val index = state.playerIndex
        if (index !in state.playerCamera.indices || core.projectionMatrixStack.isEmpty()) return
        val camera = state.playerCamera[index]
        val shift = correction(camera) ?: return
        shift.shift(core.projectionMatrixStack.peek(), camera.offscreenWidth, camera.offscreenHeight)
    }

    /** The shadow renderer builds its own projection instead of calling Core.DoPushIsoStuff. */
    internal class ShadowProjectionScope(
        private val projectionStack: MatrixStack,
        private val projection: ProjectionSnapshot,
        private val width: Int,
        private val height: Int,
    ) {
        private var applied = false

        fun push(stack: MatrixStack, matrix: Matrix4f) {
            if (applied || stack !== projectionStack) return
            applied = true
            projection.shift(matrix, width, height)
        }
    }

    private val shadowProjection = ThreadLocal<ShadowProjectionScope>()

    @JvmStatic
    fun beginShadows(): ShadowProjectionScope? {
        val previous = shadowProjection.get()
        shadowProjection.remove()
        if (!SUPPORTED) return previous
        val state = SpriteRenderer.instance.getRenderingState() ?: return previous
        val index = state.playerIndex
        if (index !in state.playerCamera.indices) return previous
        val camera = state.playerCamera[index]
        val shift = correction(camera) ?: return previous
        shadowProjection.set(ShadowProjectionScope(
            Core.getInstance().projectionMatrixStack, shift,
            camera.offscreenWidth, camera.offscreenHeight,
        ))
        return previous
    }

    @JvmStatic
    fun endShadows(previous: ShadowProjectionScope?) {
        if (previous == null) shadowProjection.remove() else shadowProjection.set(previous)
    }

    @JvmStatic
    fun pushShadowProjection(stack: MatrixStack, matrix: Matrix4f) {
        shadowProjection.get()?.push(stack, matrix)
    }

    /** Equal deferred X/Y has no horizontal projection and carries camera Z on the vertical axis. */
    internal fun plane(x: Float, y: Float, z: Float): Vector2f {
        val vertical = IsoUtils.YToScreen(0f, 0f, z, 0) / IsoUtils.YToScreen(1f, 1f, 0f, 0)
        return Vector2f(x + vertical, y + vertical)
    }

    internal fun compatibleNodes(nodes: List<AnimNode>, entering: Boolean): Boolean {
        val clip = if (entering) VehicleTransitionRender.CLIP else VehicleTransitionRender.EXIT_CLIP
        return nodes.isNotEmpty() && nodes.all {
            it.animName == clip && !it.isLooped && !it.isAnimReverse &&
                it.alternateAnims.isNullOrEmpty() && it.blends2d.isNullOrEmpty()
        }
    }

    internal fun awaitingTransition(tracks: List<AnimationTrack>, entering: Boolean): Boolean {
        val clip = if (entering) VehicleTransitionRender.CLIP else VehicleTransitionRender.EXIT_CLIP
        val opposite = if (entering) VehicleTransitionRender.EXIT_CLIP else VehicleTransitionRender.CLIP
        return tracks.none {
            val name = it.currentClip?.name
            name == opposite || !it.looping && it.getBlendWeight() > 0f ||
                name == clip && (it.looping || it.reverse || it.getCurrentAnimationTime() != 0f || it.getBlendWeight() != 0f)
        }
    }

    internal fun anticipated(player: IsoPlayer, entering: Boolean): Boolean {
        // Ask the native selector before the first track is allocated. Custom vehicle nodes keep
        // their original camera, including third-party entries that override the default node.
        val set = AnimationSet.GetAnimationSet("player-vehicle", false) ?: return false
        val state = set.states[if (entering) "enter" else "exit"] ?: return false
        return compatibleNodes(state.getAnimNodes(player, ArrayList()), entering)
    }

    private fun target(player: IsoPlayer, nativeZ: Float): Vector2f? {
        val entering = player.getVariableBoolean("bEnteringVehicle")
        val exiting = player.getVariableBoolean("bExitingVehicle")
        if (entering == exiting || player.getVariableBoolean("bSwitchingSeat")) return null
        val vehicle = player.getVehicle() ?: return null
        val seat = vehicle.getSeat(player)
        if (seat < 0 || vehicle.getCharacter(seat) !== player || !vehicle.hasRoof(seat)) return null
        val tracks = player.getAnimationPlayer()
            ?.takeIf { it.isReady() && !it.isBoneTransformsNeedFirstFrame() }?.getMultiTrack()?.getTracks().orEmpty()
        var chosen: AnimationTrack? = null
        for (track in tracks) {
            if (VehicleTransitionRender.transition(track, entering, exiting) &&
                (chosen == null || track.getBlendWeight() > chosen.getBlendWeight())) chosen = track
        }
        val track = chosen
        val phase =
            if (track != null) track.getCurrentAnimationTime() / track.getDuration()
            else {
                if (!awaitingTransition(tracks, entering) || !anticipated(player, entering)) return null
                // Occupancy changes calculateCameraZ before the entry track's first update.
                0f
            }
        val inside = vehicle.getPassengerPosition(seat, "inside") ?: return null
        val exterior = if (entering)
            VehicleDoorPullMotion.entryOutside(player, vehicle, seat) ?: VehicleDoorPullPoses.doorwayOutside(vehicle, seat)
        else VehicleDoorExitClose.outside(player, vehicle, seat) ?: VehicleDoorPullPoses.nativeExitOutside(vehicle, seat)
        val outside = exterior ?: vehicle.getPassengerPosition(seat, "outside")?.getOffset() ?: return null
        // The native helper includes script model offsets and the current vehicle transform.
        val a = vehicle.getPassengerPositionWorldPos(outside.x, outside.y, outside.z, Vector3f())
        val b = vehicle.getPassengerPositionWorldPos(inside, Vector3f())
        val seated = VehicleTransitionRender.seating(if (exiting) 1f - phase else phase)
        a.lerp(b, seated)
        val groundZ = player.getZ() + if (player.isHeadCameraZ()) .6f else 0f
        val height = groundZ + (nativeZ - groundZ) * seated
        return if (a.x.isFinite() && a.y.isFinite() && height.isFinite()) plane(a.x, a.y, height)
            else null
    }

    /** Temporarily augment the native deferred origin only while center() calculates its offsets. */
    @JvmStatic
    fun prepare(camera: PlayerCamera) {
        pending.remove(camera)
        corrections.remove(camera)
        val player = IsoCamera.getCameraCharacter() as? IsoPlayer
        val index = camera.playerIndex
        if (!SUPPORTED || player == null || !player.isLocalPlayer || player.isDead ||
            index !in IsoPlayer.players.indices || IsoPlayer.players[index] !== player ||
            player.getIndex() != index || IsoCamera.cameras[index] !== camera) {
            states.remove(camera)
            return
        }
        val nativeZ = IsoCamera.frameState.calculateCameraZ(player)
        val desired = target(player, nativeZ)
        var state = states[camera]
        if (desired == null && (state == null || !state.follow.active)) {
            states.remove(camera)
            return
        }
        val now = System.nanoTime()
        if (state == null || state.player.get() !== player || state.cell.get() !== player.getCell() ||
            state.z != player.getZ() || now - state.time > 1_000_000_000L) {
            state = State(player, player.getCell(), player.getZ(), now)
            states[camera] = state
        }
        val seconds = ((now - state.time).toDouble() / 1_000_000_000.0).toFloat()
        state.time = now
        val vehicle = player.getVehicle()
        val seat = vehicle?.getSeat(player) ?: -1
        val occupied = vehicle != null && seat >= 0 && vehicle.getCharacter(seat) === player
        val origin = if (occupied) vehicle.getPassengerWorldPos(seat, Vector3f()) else null
        val local = if (occupied) vehicle.getPassengerLocalPos(seat, Vector3f()) else null
        val originChanged = state.vehicle.get() !== vehicle || state.seat != seat ||
            state.passengerOffset != local
        state.vehicle = WeakReference(vehicle)
        state.seat = seat
        state.passengerOffset = local
        val actual = plane(player.getX(), player.getY(), nativeZ)
        val intended = plane(origin?.x ?: player.getX(), origin?.y ?: player.getY(), nativeZ)
        val offset = state.follow.update(
            actual.x, actual.y, desired, seconds, intended.x, intended.y, originChanged,
        )
        pending[camera] = Pending(
            player, now, IsoUtils.XToScreen(offset.x, offset.y, 0f, 0),
            IsoUtils.YToScreen(offset.x, offset.y, 0f, 0),
        )
        camera.deferedX += offset.x
        camera.deferedY += offset.y
    }
}
