package net.alexredby.pztoolkitjavapatches

import zombie.core.skinnedmodel.animation.AnimationClip
import zombie.core.skinnedmodel.animation.AnimationTrack
import zombie.scripting.objects.VehicleScript

object VehicleDoorwayReadinessTest {
    private fun check(value: Boolean, message: String) {
        if (!value) throw AssertionError(message)
    }

    @JvmStatic
    fun main(args: Array<String>) {
        val opening = VehicleScript.Anim().apply {
            anim = "foreign_door_open"
            rate = 1f
            animate = true
            reverse = true
        }
        val track = AnimationTrack.alloc().apply {
            startClip(AnimationClip(2f, emptyList(), opening.anim, true), false, 0f)
            isPlaying = true
            reverse = true
            setSpeedDelta(1f)
            setCurrentTimeValue(.5f)
        }
        fun progress() = VehicleDoorwayReadiness.progress(track, opening)
        check(progress() == .25, "opening progress must use the advancing clock, including reverse clips")
        opening.reverse = false
        check(progress() == null, "a closing track must not postpone entry")
        track.reverse = false
        check(progress() == .25, "a distinct forward opening clip must also work")
        opening.anim = "different_open"
        check(progress() == null, "unrelated part animation must not postpone entry")
        opening.anim = "foreign_door_open"
        track.isPlaying = false
        check(progress() == null, "static opened/closed poses must not postpone entry")
        track.isPlaying = true
        track.looping = true
        check(progress() == null, "foreign looping animation must not trap a transfer")
        track.looping = false
        for (speed in listOf(0f, -1f, Float.NaN, Float.POSITIVE_INFINITY)) {
            track.setSpeedDelta(speed)
            check(progress() == null, "invalid or stopped playback must fail open")
        }
        track.setSpeedDelta(1f)
        for (time in listOf(-1f, 3f, Float.NaN, Float.POSITIVE_INFINITY)) {
            track.setCurrentTimeValue(time)
            check(progress() == null, "invalid clock must fail open")
        }
        track.setCurrentTimeValue(2f)
        check(progress() == null, "completed opening must release the native transfer")
        track.setCurrentTimeValue(.5f)
        opening.animate = false
        check(progress() == null, "nonanimated definitions must preserve native scheduling")
        opening.animate = true
        opening.rate = 0f
        check(progress() == null, "invalid definition rate must fail open")
        check(VehicleDoorwayReadiness.progress(null, opening) == null, "missing part track must fail open")
        check(VehicleDoorwayReadiness.progress(track, null) == null, "missing Open definition must fail open")
        println("VEHICLE_DOORWAY_READINESS_PASS")
    }
}
