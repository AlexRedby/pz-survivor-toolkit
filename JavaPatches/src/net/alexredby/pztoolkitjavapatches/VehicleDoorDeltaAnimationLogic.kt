package net.alexredby.pztoolkitjavapatches

import zombie.core.skinnedmodel.animation.AnimationTrack
import zombie.inventory.InventoryItem
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.fields.vehicle.VehicleField
import zombie.network.fields.vehicle.VehicleID
import zombie.network.fields.vehicle.VehiclePartDoor
import zombie.scripting.objects.VehicleScript
import zombie.vehicles.BaseVehicle
import zombie.vehicles.VehiclePart

/** Cosmetic response to accepted VVA door deltas; native state and packets remain authoritative. */
internal object VehicleDoorDeltaAnimationLogic {
    @JvmField
    val SUPPORTED =
        Main.VEHICLE_OWNERSHIP_SUPPORTED &&
            BytecodeSupport.supports(
                "zombie/network/fields/vehicle/VehiclePartDoor.class",
                "f567479ddc7d0727fdac7ee02835ff0bd01df4854c3ec4f9153078a3d7ea263e",
            )

    // The narrow delta receiver has no public vehicle accessor. Resolve its inherited
    // ID once; neither packet bytes nor protected game fields are modified.
    private val vehicleID = runCatching {
        VehicleField::class.java.getDeclaredField("vehicleID").apply { isAccessible = true }
    }.getOrNull()

    internal fun vvaModel(file: String?): Boolean = file?.startsWith("VVA_Vehicles_") == true

    @JvmStatic
    fun receiving(field: VehiclePartDoor?): BaseVehicle? {
        if (!SUPPORTED || !GameClient.client || GameServer.server || field == null) return null
        val vehicle = runCatching { (vehicleID?.get(field) as? VehicleID)?.getVehicle() }.getOrNull()
            ?: return null
        return vehicle.takeIf { vvaModel(it.getScript()?.getModel()?.getFile()) }
    }

    @JvmStatic
    fun openBits(vehicle: BaseVehicle, start: Int): Long {
        var bits = 0L
        val end = minOf(start + 64, vehicle.getPartCount())
        for (index in start until end) {
            if (vehicle.getPartByIndex(index)?.getDoor()?.isOpen == true)
                bits = bits or (1L shl (index - start))
        }
        return bits
    }

    @JvmStatic
    fun received(vehicle: BaseVehicle, start: Int, before: Long) {
        val end = minOf(start + 64, vehicle.getPartCount())
        for (index in start until end) {
            val part = vehicle.getPartByIndex(index) ?: continue
            val opened = part.getDoor()?.isOpen ?: continue
            if (opened == (before and (1L shl (index - start)) != 0L)) continue
            animate(vehicle, part, opened)
        }
    }

    private fun movement(anim: VehicleScript.Anim?): Boolean =
        anim != null && anim.animate && !anim.loop && !anim.anim.isNullOrBlank() &&
            anim.rate.isFinite() && anim.rate > 0f

    private fun endpoint(anim: VehicleScript.Anim?): Boolean =
        anim != null && !anim.animate && !anim.loop && !anim.anim.isNullOrBlank()

    private fun matches(track: AnimationTrack, anim: VehicleScript.Anim?): Boolean =
        anim != null && track.currentClip?.name == anim.anim && track.reverse == anim.reverse

    /** -1 preserves an existing/foreign track; otherwise return the new advancing-clock fraction. */
    internal fun transition(
        track: AnimationTrack?, opened: Boolean, opening: VehicleScript.Anim?,
        closing: VehicleScript.Anim?, openPose: VehicleScript.Anim?, closedPose: VehicleScript.Anim?,
    ): Float {
        if (track == null || track.looping || !movement(opening) || !movement(closing) ||
            !endpoint(openPose) || !endpoint(closedPose)) return -1f
        val target = if (opened) opening!! else closing!!
        val opposite = if (opened) closing else opening
        val targetPose = if (opened) openPose else closedPose
        val previousPose = if (opened) closedPose else openPose
        // The initiating client already started this clip in its native timed action.
        if (track.isPlaying && matches(track, target)) return -1f
        if (!track.isPlaying) return if (matches(track, targetPose)) -1f
            else if (matches(track, previousPose)) 0f else -1f
        if (!matches(track, opposite)) return -1f
        val duration = track.getDuration()
        val time = track.getCurrentTimeValue()
        if (track.currentClip?.name != target.anim || !duration.isFinite() || duration <= 0f ||
            !time.isFinite() || time !in 0f..duration) return 0f
        val fraction = time / duration
        return if (track.reverse == target.reverse) fraction else 1f - fraction
    }

    private fun animate(vehicle: BaseVehicle, part: VehiclePart, opened: Boolean) {
        if (part.getInventoryItem<InventoryItem>() == null || part.getWindow() != null) return
        // Native playPartAnim uses the first model associated with this part too.
        for (info in vehicle.models) {
            if (info.part !== part) continue
            val fraction = transition(info.track, opened, part.getAnimById("Open"),
                part.getAnimById("Close"), part.getAnimById("Opened"), part.getAnimById("Closed"))
            if (fraction < 0f) return
            val player = info.getAnimationPlayer()
            if (player == null || !player.isReady) {
                // A renderer that becomes ready later must select the replicated endpoint,
                // rather than retaining the obsolete static track indefinitely.
                info.track?.let { (player ?: info.animPlayer)?.getMultiTrack()?.removeTrack(it) }
                info.track = null
                return
            }
            vehicle.playPartAnim(part, if (opened) "Open" else "Close")
            if (fraction > 0f) info.track?.let { it.setCurrentTimeValue(fraction * it.getDuration()) }
            // Stock updateAnimationPlayer replaces finished motion with Opened/Closed.
            return
        }
    }
}
