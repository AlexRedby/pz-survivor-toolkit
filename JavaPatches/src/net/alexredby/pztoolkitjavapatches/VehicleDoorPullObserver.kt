package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import java.util.concurrent.TimeUnit
import se.krka.kahlua.integration.annotations.LuaMethod
import org.joml.Vector3f
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.network.GameClient
import zombie.vehicles.BaseVehicle

/** Nearby observer pose. Native packets still own vehicle, door, and seat state. */
object VehicleDoorPullObserver {
    private const val REACH = VehicleDoorPullPoses.REACH_TIME
    private const val END = VehicleDoorPullPoses.END_TIME
    private class Episode(val vehicle: BaseVehicle, val started: Long) {
        var opening = false
        var panel: VehicleDoorPullPanel? = null
        var stopped = 0L
        var phase = 0f
    }
    private val episodes = WeakHashMap<IsoGameCharacter, Episode>()

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorPullObserve", global = true)
    fun observe(actor: IsoPlayer?, vehicle: BaseVehicle?, stage: String?) {
        if (!VehicleDoorPullRender.SUPPORTED || !GameClient.client || actor == null || actor.isLocalPlayer || vehicle == null) return
        val previous = episodes[actor]
        if (stage == "stop") {
            if (previous?.vehicle === vehicle) {
                previous.panel?.restore()
                if (previous.opening) previous.stopped = System.nanoTime() else episodes.remove(actor)
            }
            return
        }
        if (actor.getVehicle() != null || !near(actor, vehicle) || !VehicleDoorPullPoses.recognizedModel(vehicle)) return
        if (stage == "reach") {
            previous?.panel?.restore()
            episodes[actor] = Episode(vehicle, System.nanoTime())
        }
        if (stage == "opening" && previous?.vehicle === vehicle && previous.stopped == 0L && !previous.opening) {
            val part = vehicle.getPassengerDoor(0) ?: return
            val door = part.getDoor() ?: return
            previous.opening = true
            // The door packet replicates the logical state. Drive only the nearby client's panel here.
            if (!door.isOpen && !door.isLocked) {
                previous.panel = VehicleDoorPullPanel.acquire(vehicle, part)
                if (previous.panel == null) {
                    vehicle.playPartAnim(part, "Open")
                    previous.panel = VehicleDoorPullPanel.acquire(vehicle, part)
                }
            }
        }
    }

    private fun near(actor: IsoGameCharacter, vehicle: BaseVehicle): Boolean =
        !actor.isDead && kotlin.math.abs(actor.getZ() - vehicle.getZ()) < .5f &&
            actor.DistToSquared(vehicle.getX(), vehicle.getY()) <= 36f

    @Synchronized
    internal fun sample(actor: IsoGameCharacter): VehicleDoorPullMotion.Sample? {
        val episode = episodes[actor] ?: return null
        val now = System.nanoTime()
        if (now - episode.started > TimeUnit.SECONDS.toNanos(5) || !near(actor, episode.vehicle)) {
            episode.panel?.restore()
            episodes.remove(actor)
            return null
        }
        if (episode.stopped != 0L || actor.getVehicle() != null) return null
        val vehicle = episode.vehicle
        val part = vehicle.getPassengerDoor(0) ?: return null
        val door = part.getDoor() ?: return null
        var time = ((now - episode.started) * 1e-9f).coerceIn(0f, REACH)
        if (episode.opening) {
            val phase = episode.panel?.phase(episode.phase) ?: vehicle.models.asSequence().filter { it.part === part }.mapNotNull { model ->
                val track = model.track ?: return@mapNotNull null
                if (!track.reverse || track.getName() != "DoorFrontLeft_closing" || track.getDuration() <= 0f)
                    return@mapNotNull null
                (track.getCurrentTimeValue() / track.getDuration()).takeIf(Float::isFinite)
            }.minOrNull() ?: if (door.isOpen) 1f else episode.phase
            episode.phase = phase.coerceIn(episode.phase, 1f)
            time = REACH + episode.phase * (END - REACH)
        }
        val origin = VehicleDoorPullPoses.origin(vehicle, time) ?: return null
        return VehicleDoorPullMotion.Sample(vehicle, time, origin)
    }

    @Synchronized
    internal fun entryOutside(actor: IsoGameCharacter, vehicle: BaseVehicle, seat: Int): Vector3f? {
        val episode = episodes[actor] ?: return null
        val now = System.nanoTime()
        if (seat != 0 || episode.vehicle !== vehicle || !episode.opening || actor.getVehicle() !== vehicle ||
            vehicle.getCharacter(0) !== actor || now - episode.started > TimeUnit.SECONDS.toNanos(5) ||
            (episode.stopped != 0L && now - episode.stopped > TimeUnit.SECONDS.toNanos(2))) return null
        val offset = vehicle.getScript()?.getModel()?.getOffset() ?: return null
        return VehicleDoorPullPoses.origin(vehicle, END)?.sub(offset)
    }
}
