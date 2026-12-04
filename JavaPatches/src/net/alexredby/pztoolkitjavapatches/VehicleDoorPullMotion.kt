package net.alexredby.pztoolkitjavapatches

import java.lang.ref.WeakReference
import java.util.WeakHashMap
import org.joml.Vector3f
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.vm.KahluaTable
import zombie.GameTime
import zombie.MovingObjectUpdateScheduler
import zombie.characters.CharacterTimedActions.LuaTimedActionNew
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.inventory.InventoryItem
import zombie.pathfind.PolygonalMap2
import zombie.vehicles.BaseVehicle
import zombie.vehicles.VehiclePart

/** Owns only a checked local exterior approach; native Open and Enter keep their authority. */
object VehicleDoorPullMotion {
    @JvmField
    val SUPPORTED = VehicleDoorPullRender.SUPPORTED && VehicleTransitionCamera.SUPPORTED &&
        BytecodeSupport.supports("zombie/characters/IsoPlayer.class",
            "643585044a88ad1b29e8d5173774f66085c685c363ed10a89c0b79018de2874e") &&
        BytecodeSupport.supports("zombie/iso/IsoMovingObject.class",
            "70c0249c3bdb7b4c4fc335e644c74bc98c37aa0e4bfdc0665a75521460ea0900") &&
        BytecodeSupport.supports("zombie/MovingObjectUpdateScheduler.class",
            "45aa74692443ae54b477867509a28eb1928defa9be1deda7666426312e4f0f66")

    private const val REACH = VehicleDoorPullPoses.REACH_TIME
    private const val END = VehicleDoorPullPoses.END_TIME
    private const val POSITION_EPSILON = .008f
    private const val MAX_APPROACH = .75f

    data class Sample(val vehicle: BaseVehicle, val time: Float, val origin: Vector3f)
    private class State(
        val vehicle: BaseVehicle,
        val part: VehiclePart,
        val item: InventoryItem,
        val open: WeakReference<LuaTimedActionNew>,
        val enter: WeakReference<KahluaTable>,
        val openDuration: Int,
        val base: Vector3f,
        val axis: Vector3f,
        val first: Vector3f,
        val last: Vector3f,
    ) {
        var time = 0f
        var reaching = false
        var opened = false
        var ready = false
        var elapsed = 0f
        var frame = Long.MIN_VALUE
        var handoffFrame: Long? = null
        var pendingTime: Float? = null
        var pendingWorld: Vector3f? = null
        var panel: VehicleDoorPullPanel? = null
        var raw = 0f
        var stalled = 0f
    }
    private val states = WeakHashMap<IsoGameCharacter, State>()

    private fun player(actor: IsoGameCharacter?): IsoPlayer? {
        val p = actor as? IsoPlayer ?: return null
        if (!p.isLocalPlayer || p.isDead || p.isAiming || p.hasHitReaction() || p.isKnockedDown ||
            p.isGettingUp || p.isGrappling || p.isBeingGrappled || p.isRagdollSimulationActive ||
            p.isSitOnGround || p.isRunning || p.isSprinting || p.getSlowFactor() > 0f) return null
        return p
    }

    private fun action(p: IsoGameCharacter, allowFinishing: Boolean = false): LuaTimedActionNew? {
        val actions = p.getCharacterActions()
        if (actions.size != 1) return null
        val a = actions[0] as? LuaTimedActionNew ?: return null
        if (a.chr !== p || a.forceStop ||
            !allowFinishing && (a.forceComplete || a.isStarted() && a.finished()) ||
            a.getTable()?.rawget("character") !== p) return null
        return a
    }

    private fun owns(p: IsoGameCharacter, s: State): Boolean {
        val a = action(p, true) ?: return false
        if ((a.forceComplete || a.isStarted() && a.finished()) &&
            (a !== s.open.get() || !s.opened)) return false
        if (a.getTable().rawget("vehicle") !== s.vehicle) return false
        return when (a.getMetaType()) {
            "ISOpenVehicleDoor" -> a === s.open.get() && a.getTable().rawget("part") === s.part
            "ISEnterVehicle" -> s.opened && a.getTable() === s.enter.get()
            else -> false
        }
    }

    private fun world(vehicle: BaseVehicle, time: Float): Vector3f? {
        val local = VehicleDoorPullPoses.origin(vehicle, time) ?: return null
        val point = vehicle.getWorldPos(local, Vector3f())
        point.z = kotlin.math.floor(vehicle.getZ())
        return point.takeIf { it.isFinite }
    }

    private fun distance(a: Vector3f, b: Vector3f): Float =
        Math.hypot((a.x - b.x).toDouble(), (a.y - b.y).toDouble()).toFloat()
    private fun position(p: IsoGameCharacter) = Vector3f(p.getX(), p.getY(), p.getZ())

    private fun stable(vehicle: BaseVehicle, s: State? = null): Boolean {
        if (!vehicle.addedToWorld || vehicle.isRemovedFromWorld || vehicle.isBurntOrSmashed ||
            vehicle.getScript() == null ||
            !vehicle.getCurrentSpeedKmHour().isFinite() ||
            kotlin.math.abs(vehicle.getCurrentSpeedKmHour()) > .05f ||
            !vehicle.jniLinearVelocity.isFinite || vehicle.jniLinearVelocity.lengthSquared() > .0001f)
            return false
        val base = vehicle.getWorldPos(Vector3f(), Vector3f())
        val axis = vehicle.getWorldPos(Vector3f(1f, 0f, 0f), Vector3f()).sub(base)
        // Authored poses are grounded and cannot follow a tipped or falling chassis.
        if (!base.isFinite || !axis.isFinite || kotlin.math.abs(axis.z) > .015f) return false
        val up = vehicle.getWorldPos(Vector3f(0f, 1f, 0f), Vector3f()).sub(base)
        if (!up.isFinite || up.z < .995f) return false
        return s == null || base.distance(s.base) < .004f && axis.distance(s.axis) < .003f
    }

    /** Native wall/door and vehicle queries inspect both caps and every segment of the path. */
    private fun clear(p: IsoPlayer, from: Vector3f, to: Vector3f, includeOwnVehicle: Boolean = false): Boolean {
        if (!from.isFinite || !to.isFinite || kotlin.math.abs(from.z - to.z) > .02f) return false
        val z = kotlin.math.floor(from.z).toInt()
        val map = PolygonalMap2.instance
        val steps = maxOf(1, kotlin.math.ceil(distance(from, to) / .04f).toInt())
        if (steps > 32) return false
        val ignoredVehicleOwner = if (includeOwnVehicle) null else p
        var previous = from
        for (i in 0..steps) {
            val next = Vector3f(from).lerp(to, i.toFloat() / steps)
            val square = p.getCell().getGridSquare(kotlin.math.floor(next.x).toInt(),
                kotlin.math.floor(next.y).toInt(), z) ?: return false
            if (!square.TreatAsSolidFloor() ||
                !map.canStandAt(next.x, next.y, z, ignoredVehicleOwner, false, false) ||
                map.lineClearCollide(previous.x, previous.y, next.x, next.y, z, ignoredVehicleOwner,
                    PolygonalMap2.LCC_ZERO)) return false
            previous = next
        }
        return true
    }

    internal fun eligibleStandingPlayer(actor: IsoPlayer): Boolean = player(actor) != null

    internal fun parked(vehicle: BaseVehicle): Boolean = stable(vehicle)

    internal fun canWalkStraight(actor: IsoPlayer, from: Vector3f, to: Vector3f): Boolean =
        clear(actor, from, to, includeOwnVehicle = true)

    private fun pathClear(p: IsoPlayer, vehicle: BaseVehicle, first: Vector3f): Boolean {
        if (!clear(p, position(p), first)) return false
        var previous = first
        // The baked curve changes direction: do not replace this with an endpoint chord.
        for (i in 1..120) {
            val next = world(vehicle, END * i / 120f) ?: return false
            if (!clear(p, previous, next)) return false
            previous = next
        }
        return true
    }

    private fun handoffGap(p: IsoPlayer, s: State): Boolean {
        val frame = s.handoffFrame ?: return false
        return p.getCharacterActions().isEmpty() && p.getVehicle() == null &&
            MovingObjectUpdateScheduler.instance.getFrameCounter() - frame in 0L..1L
    }

    private fun valid(p: IsoPlayer, s: State): Boolean =
        (owns(p, s) || handoffGap(p, s)) && p.getCurrentSquare() != null &&
            (p.getVehicle() != null || kotlin.math.abs(p.getZ() - s.first.z) < .02f) &&
            stable(s.vehicle, s) && s.part.getVehicle() === s.vehicle &&
            s.vehicle.getPassengerDoor(0) === s.part && s.part.getDoor() != null &&
            s.part.getInventoryItem<InventoryItem>() === s.item && s.part.getCondition() > 0 &&
            !s.part.getDoor().isLocked &&
            (p.getVehicle() == null && !s.vehicle.isSeatOccupied(0) ||
                p.getVehicle() === s.vehicle && s.vehicle.getSeat(p) == 0)

    private fun state(actor: IsoGameCharacter?, vehicle: BaseVehicle?, reclaim: Boolean = false): Pair<IsoPlayer, State>? {
        val s = states[actor] ?: return null
        val p = player(actor)
        if (p == null || s.vehicle !== vehicle || !valid(p, s)) {
            if (reclaim && s.vehicle === vehicle) remove(actor)
            return null
        }
        return p to s
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorPullBegin", global = true)
    fun begin(actor: IsoGameCharacter?, vehicle: BaseVehicle?, part: VehiclePart?, enter: KahluaTable?): Boolean {
        if (!SUPPORTED) return false
        if (states.containsKey(actor)) return state(actor, vehicle) != null
        val p = player(actor) ?: return false
        val v = vehicle ?: return false
        val door = part ?: return false
        val a = action(p) ?: return false
        if (enter == null || enter.rawget("vehicle") !== v || enter.rawget("character") !== p ||
            (enter.rawget("seat") as? Number)?.toInt() != 0 ||
            p.getVehicle() != null || p.getCurrentSquare() == null ||
            kotlin.math.abs(p.getZ() - kotlin.math.floor(v.getZ())) > .02f ||
            !stable(v) || v.isSeatOccupied(0) || v.getPassengerDoor(0) !== door ||
            door.getVehicle() !== v || door.getId() != "DoorFrontLeft" ||
            door.getDoor() == null || door.getDoor().isOpen || door.getDoor().isLocked ||
            door.getCondition() <= 0 || a.getMetaType() != "ISOpenVehicleDoor" ||
            a.getTable().rawget("vehicle") !== v || a.getTable().rawget("part") !== door)
            return false
        val item = door.getInventoryItem<InventoryItem>() ?: return false
        val opening = door.getAnimById("Open") ?: return false
        if (!opening.animate || !opening.reverse || opening.anim != "DoorFrontLeft_closing" ||
            !opening.rate.isFinite() || opening.rate <= 0f) return false
        val first = world(v, 0f) ?: return false
        val last = world(v, END) ?: return false
        if (distance(position(p), first) > MAX_APPROACH || !pathClear(p, v, first)) return false
        val base = v.getWorldPos(Vector3f(), Vector3f())
        val axis = v.getWorldPos(Vector3f(1f, 0f, 0f), Vector3f()).sub(base)
        states[p] = State(v, door, item, WeakReference(a), WeakReference(enter), a.getTime(), base, axis, first, last)
        // B42 otherwise completes a zero-time Open before its waiting phase can finish.
        // Native Open:start sets the normal duration before the authority transaction starts.
        a.setTime(-1)
        return true
    }

    private fun delta(s: State): Float {
        val frame = MovingObjectUpdateScheduler.instance.getFrameCounter()
        if (s.frame == frame) return 0f
        s.frame = frame
        return GameTime.getInstance().getTimeDelta().takeIf { it.isFinite() && it > 0f }
            ?.coerceAtMost(.1f) ?: 0f
    }

    /** Timed actions can start before preupdate resets NextXY. Submit inside native movement. */
    @JvmStatic @Synchronized
    fun submitMove(actor: IsoPlayer): Boolean {
        val (p, s) = state(actor, states[actor]?.vehicle, reclaim = true) ?: return false
        val target = s.pendingWorld ?: return false
        // The native stack may be empty after completing Open but before queuing Enter.
        // Keep the accepted pose during that gap, then submit only under the paired Enter.
        if (handoffGap(p, s)) return false
        val here = position(p)
        if (p.getVehicle() != null || distance(here, target) > .082f || !clear(p, here, target) ||
            kotlin.math.abs(p.getNextX() - here.x) > .012f ||
            kotlin.math.abs(p.getNextY() - here.y) > .012f) {
            remove(p)
            return false
        }
        p.moveUnmodded(target.x - p.getNextX(), target.y - p.getNextY())
        return true
    }

    /** Publish the pose only after the native collision step resolved the actual player position. */
    @JvmStatic @Synchronized
    fun resolveMove(actor: IsoPlayer) {
        val (_, s) = state(actor, states[actor]?.vehicle) ?: return
        val target = s.pendingWorld ?: return
        if (distance(position(actor), target) > POSITION_EPSILON) {
            remove(actor)
            return
        }
        s.pendingTime?.let { s.time = it }
        s.pendingWorld = null
        s.pendingTime = null
    }

    private fun requestMove(p: IsoPlayer, s: State, target: Vector3f, time: Float?, dt: Float) {
        val here = position(p)
        val distance = distance(here, target)
        if (distance <= .002f) {
            if (time != null) s.time = time
            return
        }
        val speed = if (time == null) 1.6f else 4f
        val step = minOf(distance, speed * dt, .08f)
        s.pendingWorld = here.lerp(target, step / distance)
        // A shortened catch-up step is not the final authored pose.
        s.pendingTime = if (step >= distance - .0001f) time else null
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorPullReachPending", global = true)
    fun reachPending(actor: IsoGameCharacter?, vehicle: BaseVehicle?): Boolean {
        val (p, s) = state(actor, vehicle, reclaim = true) ?: return false
        if (s.opened || s.ready) return false
        val dt = delta(s)
        if (dt <= 0f) return true
        s.elapsed += dt
        if (s.elapsed > 3f) { remove(p); return false }
        if (s.pendingWorld != null) return true
        if (!s.reaching) {
            if (distance(position(p), s.first) > .002f) {
                requestMove(p, s, s.first, null, dt)
                return true
            }
            s.reaching = true
        }
        val nextTime = minOf(REACH, s.time + dt)
        val target = world(s.vehicle, nextTime) ?: run { remove(p); return false }
        requestMove(p, s, target, nextTime, dt)
        return s.time < REACH || s.pendingWorld != null
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorPullReaching", global = true)
    fun reaching(actor: IsoGameCharacter?, vehicle: BaseVehicle?): Boolean =
        state(actor, vehicle)?.second?.reaching == true

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorPullOpen", global = true)
    fun open(actor: IsoGameCharacter?, vehicle: BaseVehicle?, part: VehiclePart?): Boolean {
        val (p, s) = state(actor, vehicle, reclaim = true) ?: return false
        if (s.part !== part || s.opened || !s.reaching || s.time < REACH ||
            s.pendingWorld != null) { remove(p); return false }
        s.panel = VehicleDoorPullPanel.acquire(s.vehicle, s.part) ?: run { remove(p); return false }
        s.opened = true
        s.stalled = 0f
        return true
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorPullHandoff", global = true)
    fun handoff(actor: IsoGameCharacter?, vehicle: BaseVehicle?, open: LuaTimedActionNew?): Boolean {
        val s = states[actor] ?: return false
        if (s.vehicle !== vehicle || !s.opened || open == null || s.open.get() !== open ||
            s.enter.get() == null || s.handoffFrame != null) return false
        s.handoffFrame = MovingObjectUpdateScheduler.instance.getFrameCounter()
        return true
    }

    private fun boundedTime(s: State, desired: Float, dt: Float): Float? {
        if (desired < s.time) return null
        var previousTime = s.time
        var previous = world(s.vehicle, previousTime) ?: return null
        var remaining = minOf(4f * dt, .08f)
        // Bound travel along the actual curve, including its outward and returning sections.
        for (i in 1..16) {
            val nextTime = s.time + (desired - s.time) * i / 16f
            val next = world(s.vehicle, nextTime) ?: return null
            val length = distance(previous, next)
            if (length > remaining && length > 0f)
                return previousTime + (nextTime - previousTime) * remaining / length
            remaining -= length
            previousTime = nextTime
            previous = next
        }
        return desired
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorPullAwaitEntry", global = true)
    fun awaitEntry(actor: IsoGameCharacter?, vehicle: BaseVehicle?): Boolean {
        val (p, s) = state(actor, vehicle, reclaim = true) ?: return false
        if (!s.opened || s.ready || p.getVehicle() != null) return false
        val dt = delta(s)
        if (dt <= 0f) return true
        s.elapsed += dt
        if (s.elapsed > 4f) { remove(p); return false }
        if (s.pendingWorld != null) return true
        val raw = s.panel?.phase(s.raw) ?: run { remove(p); return false }
        s.stalled = if (raw > s.raw + .00001f) 0f else s.stalled + dt
        s.raw = raw
        if (s.stalled > .75f) { remove(p); return false }
        val nextTime = boundedTime(s, REACH + (END - REACH) * raw, dt)
            ?: run { remove(p); return false }
        val target = world(s.vehicle, nextTime) ?: run { remove(p); return false }
        requestMove(p, s, target, nextTime, dt)
        if (s.time >= END - .00001f && s.pendingWorld == null &&
            distance(position(p), s.last) <= POSITION_EPSILON && s.part.getDoor().isOpen) {
            s.time = END
            s.ready = true
            return false
        }
        return true
    }

    /** Renderer access never advances clocks, moves the actor, or changes the shared script. */
    @JvmStatic @Synchronized
    fun sample(actor: IsoGameCharacter): Sample? {
        val (_, s) = state(actor, states[actor]?.vehicle) ?: return null
        if (!s.reaching || actor.getVehicle() != null) return null
        val origin = VehicleDoorPullPoses.origin(s.vehicle, s.time) ?: return null
        return Sample(s.vehicle, s.time, Vector3f(origin))
    }

    @JvmStatic @Synchronized
    fun suppressDeferred(actor: IsoGameCharacter?): Boolean =
        actor != null && actor.getVehicle() == null && state(actor, states[actor]?.vehicle) != null

    /** Native seat transfer and its renderer use one immutable per-actor outside anchor. */
    @JvmStatic @Synchronized
    fun entryOutside(actor: IsoGameCharacter, vehicle: BaseVehicle, seat: Int): Vector3f? {
        val (_, s) = state(actor, vehicle) ?: return null
        if (seat != 0 || !s.ready) return null
        val origin = VehicleDoorPullPoses.origin(vehicle, END) ?: return null
        val offset = vehicle.getScript()?.getModel()?.getOffset() ?: return null
        return Vector3f(origin).sub(offset)
    }

    private fun remove(actor: IsoGameCharacter?) {
        val s = states.remove(actor) ?: return
        val open = s.open.get()
        if (open != null && !open.isStarted() && open.getTime() == -1) open.setTime(s.openDuration)
        s.panel?.restore()
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDoorPullCancel", global = true)
    fun cancel(actor: IsoGameCharacter?, vehicle: BaseVehicle?) {
        val s = states[actor] ?: return
        if (s.vehicle === vehicle) remove(actor)
    }
}
