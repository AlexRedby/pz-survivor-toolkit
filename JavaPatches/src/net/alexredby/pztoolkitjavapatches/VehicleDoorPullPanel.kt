package net.alexredby.pztoolkitjavapatches

import zombie.core.skinnedmodel.animation.AnimationTrack
import zombie.vehicles.BaseVehicle
import zombie.vehicles.VehiclePart

/** Owns the moving VVA panel until the engine installs its stationary Opened animation. */
internal class VehicleDoorPullPanel private constructor(
    private val vehicle: BaseVehicle,
    private val part: VehiclePart,
    private val clocks: List<Clock>,
) {
    private data class Clock(
        val model: BaseVehicle.ModelInfo,
        val track: AnimationTrack,
        val rate: Float,
        val previousRate: Float,
    )

    companion object {
        private const val CLIP = "DoorFrontLeft_closing"
        private const val OPEN_SECONDS = .225f

        private fun moving(track: AnimationTrack): Boolean =
            track.reverse && !track.looping && track.getName() == CLIP && track.isPlaying

        fun acquire(vehicle: BaseVehicle, part: VehiclePart): VehicleDoorPullPanel? {
            val clocks = ArrayList<Clock>()
            for (model in vehicle.models) {
                if (model.part !== part) continue
                val track = model.track ?: continue
                if (!moving(track) || !track.getDuration().isFinite() || track.getDuration() <= 0f ||
                    track.getCurrentTimeValue() !in 0f..track.getDuration() ||
                    !track.getSpeedDelta().isFinite() || track.getSpeedDelta() <= 0f) return null
                if (clocks.any { it.track === track }) continue
                val animator = model.getAnimationPlayer() ?: return null
                val consumers = vehicle.models.count { it.getAnimationPlayer() === animator }
                // The game advances a shared animator for each model that uses it.
                val rate = track.getDuration() / (.8f * consumers * OPEN_SECONDS)
                clocks.add(Clock(model, track, rate, track.getSpeedDelta()))
            }
            if (clocks.isEmpty()) return null
            clocks.forEach { it.track.setSpeedDelta(it.rate) }
            return VehicleDoorPullPanel(vehicle, part, clocks)
        }
    }

    fun phase(previous: Float): Float? {
        var phase = 1f
        for ((model, track, rate) in clocks) {
            if (model !in vehicle.models) return null
            val current = model.track
            val active = current != null && current.isPlaying &&
                model.getAnimationPlayer()?.getMultiTrack()?.getIndexOfTrack(current)?.let { it >= 0 } == true
            // In one native update the moving track can be pooled before the held Opened pose is
            // installed. The authoritative open door and a previously observed sweep mark its end.
            if (!active && previous > 0f && part.getDoor()?.isOpen == true) continue
            if (!active || current !== track || !moving(track) ||
                kotlin.math.abs(track.getSpeedDelta() - rate) > .0001f) return null
            val raw = track.getCurrentTimeValue() / track.getDuration()
            if (!raw.isFinite() || raw !in 0f..1.0001f) return null
            phase = minOf(phase, raw.coerceAtMost(1f))
        }
        if (phase + .0001f < previous) return null
        return maxOf(phase, previous)
    }

    fun restore() {
        for ((model, track, rate, previousRate) in clocks) {
            if (model in vehicle.models && model.track === track && moving(track) &&
                kotlin.math.abs(track.getSpeedDelta() - rate) <= .0001f) track.setSpeedDelta(previousRate)
        }
    }
}
