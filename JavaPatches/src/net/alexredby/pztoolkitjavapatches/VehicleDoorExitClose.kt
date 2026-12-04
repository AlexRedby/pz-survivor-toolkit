package net.alexredby.pztoolkitjavapatches

import java.lang.ref.WeakReference
import java.util.WeakHashMap
import org.joml.Vector3f
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.vm.KahluaTable
import zombie.characters.CharacterTimedActions.LuaTimedActionNew
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.vehicles.BaseVehicle
import zombie.vehicles.VehiclePart

/** Reserves the measured exterior route for the exact driver Exit, Walk, Close sequence. */
object VehicleDoorExitClose {
    private const val STANCE_TOLERANCE = .085f
    private const val ROUTE_TOLERANCE = .09f
    private const val SKIP = "skip"

    private class Route(
        val vehicle: BaseVehicle,
        val part: VehiclePart,
        val exit: WeakReference<LuaTimedActionNew>,
        val close: WeakReference<KahluaTable>,
        val outside: Vector3f,
        val landing: Vector3f,
        val stance: Vector3f,
    ) {
        var walk: WeakReference<KahluaTable>? = null
        var placed = false
    }

    private val routes = WeakHashMap<IsoGameCharacter, Route>()

    private fun ground(vehicle: BaseVehicle, local: Vector3f): Vector3f =
        vehicle.getPassengerPositionWorldPos(local.x, local.y, local.z, Vector3f())

    private fun position(actor: IsoGameCharacter) = Vector3f(actor.getX(), actor.getY(), actor.getZ())

    private fun routeStillFits(actor: IsoPlayer, route: Route): Boolean {
        if (!VehicleDoorPullMotion.eligibleStandingPlayer(actor) || !VehicleDoorPullMotion.parked(route.vehicle) ||
            route.vehicle.getPassengerDoor(0) !== route.part || route.part.getCondition() <= 0 ||
            route.part.getDoor()?.isOpen != true || route.part.getDoor()?.isLocked != false) return false
        val basis = ground(route.vehicle, route.outside)
        if (basis.distance(route.landing) > .02f) return false
        return route.vehicle.models.none {
            val track = it.track
            it.part === route.part && track != null && track.isPlaying && !track.reverse &&
                it.getAnimationPlayer()?.getMultiTrack()?.getIndexOfTrack(track)?.let { index -> index >= 0 } == true
        }
    }

    private fun owns(actor: IsoGameCharacter, action: LuaTimedActionNew?, table: KahluaTable?): Boolean =
        action != null && table != null && action.chr === actor && action.getTable() === table && !action.forceStop &&
            actor.getCharacterActions().let { it.size == 1 && it[0] === action }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorExitCloseBegin", global = true)
    fun begin(actor: IsoGameCharacter?, vehicle: BaseVehicle?, part: VehiclePart?,
              exit: LuaTimedActionNew?, close: KahluaTable?): String? {
        val player = actor as? IsoPlayer ?: return null
        if (!VehicleDoorPullMotion.SUPPORTED || !player.isLocalPlayer || vehicle == null || part == null ||
            player.getVehicle() !== vehicle || vehicle.getCharacter(0) !== player || vehicle.getPassengerDoor(0) !== part ||
            !owns(player, exit, exit?.getTable()) ||
            exit?.getMetaType() != "ISExitVehicle" || close == null || close.rawget("character") !== player ||
            close.rawget("vehicle") !== vehicle || close.rawget("part") !== part) return null
        // Native egress uses the interaction area. The checked landing follows the rendered
        // offset so the feet reach the same position before the native walk takes over.
        val landing = VehicleDoorPullPoses.doorwayOutside(vehicle, 0) ?: return null
        val normal = vehicle.getScript().getFullName() == "Base.CarNormal"
        // The longer sports door needs a farther stance along the same side of the car.
        val stance = Vector3f(landing.x, landing.y, if (normal) -.70f else -1.35f)
        val route = Route(vehicle, part, WeakReference(exit), WeakReference(close), landing,
            ground(vehicle, landing), ground(vehicle, stance))
        if (!routeStillFits(player, route) || route.stance.distance(route.landing) >= 1.65f ||
            !VehicleDoorPullMotion.canWalkStraight(player, route.landing, route.stance)) return SKIP
        routes[player] = route
        return "move"
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorExitCloseWaypoint", global = true)
    fun waypoint(actor: IsoGameCharacter?, vehicle: BaseVehicle?): Vector3f? =
        routes[actor]?.takeIf { it.vehicle === vehicle }?.let { Vector3f(it.stance) }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorExitCloseWalk", global = true)
    fun bindWalk(actor: IsoGameCharacter?, vehicle: BaseVehicle?, walk: KahluaTable?): Boolean {
        val route = routes[actor] ?: return false
        if (route.vehicle !== vehicle || walk == null || walk.rawget("character") !== actor || route.walk != null) return false
        route.walk = WeakReference(walk)
        return true
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorExitCloseWalking", global = true)
    fun walking(actor: IsoGameCharacter?, vehicle: BaseVehicle?, action: LuaTimedActionNew?): Boolean {
        val player = actor as? IsoPlayer ?: return false
        val route = routes[actor] ?: return false
        if (route.vehicle !== vehicle || !route.placed || player.getVehicle() != null ||
            !owns(player, action, route.walk?.get()) || !routeStillFits(player, route)) return false
        val here = position(player)
        val direction = Vector3f(route.stance).sub(route.landing)
        val along = Vector3f(here).sub(route.landing).dot(direction) / direction.lengthSquared()
        val nearest = Vector3f(route.landing).fma(along.coerceIn(0f, 1f), direction)
        return here.distance(nearest) <= ROUTE_TOLERANCE &&
            VehicleDoorPullMotion.canWalkStraight(player, here, route.stance)
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorExitClosePending", global = true)
    fun pending(actor: IsoGameCharacter?, vehicle: BaseVehicle?, close: LuaTimedActionNew?): String {
        val player = actor as? IsoPlayer ?: return SKIP
        val route = routes[actor] ?: return SKIP
        if (route.vehicle !== vehicle || !route.placed || player.getVehicle() != null ||
            !owns(player, close, route.close.get()) || !routeStillFits(player, route) ||
            position(player).distance(route.stance) > STANCE_TOLERANCE) return SKIP
        return "ready"
    }

    @JvmStatic @Synchronized
    fun outside(actor: IsoGameCharacter, vehicle: BaseVehicle, seat: Int): Vector3f? {
        val route = routes[actor] ?: return null
        val player = actor as? IsoPlayer ?: return null
        if (seat != 0 || route.vehicle !== vehicle || route.placed || !routeStillFits(player, route)) return null
        val exit = route.exit.get() ?: return null
        return Vector3f(route.outside).takeIf { owns(actor, exit, exit.getTable()) }
    }

    /** Keep the native release, then place the exact local actor at the rendered landing. */
    @JvmStatic @Synchronized
    fun place(actor: IsoGameCharacter, vehicle: BaseVehicle, seat: Int, id: String?) {
        val player = actor as? IsoPlayer ?: return
        val route = routes[actor] ?: return
        if (id != "outside" || player.getVehicle() != null || outside(player, vehicle, seat) == null ||
            !VehicleDoorPullMotion.canWalkStraight(player, route.landing, route.stance)) return
        val world = ground(vehicle, route.outside)
        player.setX(world.x)
        player.setY(world.y)
        player.setZ(world.z)
        route.placed = true
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorExitCloseCancel", global = true)
    fun cancel(actor: IsoGameCharacter?, vehicle: BaseVehicle?) {
        if (routes[actor]?.vehicle === vehicle) routes.remove(actor)
    }
}
