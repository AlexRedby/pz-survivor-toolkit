package net.alexredby.pztoolkitjavapatches

import se.krka.kahlua.integration.annotations.LuaMethod
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.core.skinnedmodel.animation.AnimationTrack
import zombie.inventory.InventoryItem
import zombie.scripting.objects.VehicleScript
import zombie.vehicles.BaseVehicle

/** Read-only opening progress; nil leaves native or third-party action scheduling in charge. */
object VehicleDoorwayReadiness {
    internal fun progress(track: AnimationTrack?, opening: VehicleScript.Anim?): Double? {
        if (track == null || opening == null || !opening.animate || opening.anim.isNullOrEmpty() ||
            !opening.rate.isFinite() || opening.rate <= 0f || !track.isPlaying || track.looping ||
            track.currentClip?.name != opening.anim || track.reverse != opening.reverse ||
            !track.getSpeedDelta().isFinite() || track.getSpeedDelta() <= 0f) return null
        val duration = track.getDuration()
        val elapsed = track.getCurrentTimeValue()
        if (!duration.isFinite() || duration <= 0f || !elapsed.isFinite() || elapsed !in 0f..duration)
            return null
        // The raw track clock always advances; effective clip time runs backwards for Open.
        val fraction = elapsed / duration
        return if (fraction < .9999f) fraction.toDouble() else null
    }

    @JvmStatic
    @LuaMethod(name = "toolkitVehicleDoorOpeningProgress", global = true)
    fun opening(
        character: IsoGameCharacter?, vehicle: BaseVehicle?, seat: Int, entering: Boolean,
    ): Double? {
        if (!VehicleTransitionRender.SUPPORTED || character !is IsoPlayer || !character.isLocalPlayer ||
            character.isDead || vehicle == null || seat < 0 || seat >= vehicle.getMaxPassengers())
            return null
        if (entering) {
            if (character.getVehicle() != null) return null
        } else if (character.getVehicle() !== vehicle || vehicle.getSeat(character) != seat) return null
        val part =
            if (entering && vehicle.isPassengerUseDoor2(character, seat)) vehicle.getPassengerDoor2(seat)
            else vehicle.getPassengerDoor(seat)
        if (part == null || part.getDoor() == null || part.getInventoryItem<InventoryItem>() == null)
            return null
        val opening = part.getAnimById("Open") ?: return null
        var result: Double? = null
        for (model in vehicle.models) {
            if (model.part !== part) continue
            val value = progress(model.track, opening) ?: continue
            result = result?.let { minOf(it, value) } ?: value
        }
        return result
    }
}
