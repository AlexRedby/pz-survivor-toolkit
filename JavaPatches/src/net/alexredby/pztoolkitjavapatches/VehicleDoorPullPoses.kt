package net.alexredby.pztoolkitjavapatches

import java.io.DataInputStream
import java.io.IOException
import java.util.zip.GZIPInputStream
import org.joml.Matrix4f
import org.joml.Vector3f
import zombie.iso.Vector2
import zombie.vehicles.BaseVehicle

/** Car-local exterior poses sampled from the reviewed left-hand pull. */
internal object VehicleDoorPullPoses {
    const val REACH_TIME = .105f
    const val END_TIME = .405f
    private const val FORMAT = 0x44505231

    internal data class Frame(val time: Float, val origin: Vector3f, val bones: Map<String, Matrix4f>)

    internal class Clip(private val frames: List<Frame>) {
        private fun interval(time: Float): Int {
            val index = frames.binarySearchBy(time) { it.time }
            return (if (index < 0) -index - 2 else index).coerceIn(0, frames.lastIndex - 1)
        }

        fun origin(time: Float): Vector3f {
            val i = interval(time)
            val a = frames[i]
            val b = frames[i + 1]
            val amount = ((time - a.time) / (b.time - a.time)).coerceIn(0f, 1f)
            return Vector3f(a.origin).lerp(b.origin, amount)
        }

        fun pose(time: Float): Map<String, Matrix4f> {
            val i = interval(time)
            val a = frames[i]
            val b = frames[i + 1]
            val amount = ((time - a.time) / (b.time - a.time)).coerceIn(0f, 1f)
            return a.bones.mapValues { (bone, matrix) -> Matrix4f(matrix).lerp(b.bones.getValue(bone), amount) }
        }
    }

    private data class Geometry(val body: String, val offset: Vector3f, val extents: Vector3f)
    private val normalGeometry = Geometry("VVA_Vehicles_Normal", Vector3f(0f, .4899f, 0f), Vector3f(1.62f, 1.18f, 4.74f))
    private val sportsGeometry = Geometry("VVA_Vehicles_Sport", Vector3f(0f, .4501f, 0f), Vector3f(1.42f, .92f, 3.74f))
    private val normal by lazy { read("normal") }
    private val sports by lazy { read("sports") }

    fun clip(vehicle: BaseVehicle): Clip? {
        val part = vehicle.getPassengerDoor(0) ?: return null
        if (part.id != "DoorFrontLeft") return null
        val script = vehicle.getScript() ?: return null
        val geometry = when (script.getFullName()) {
            "Base.CarNormal" -> normalGeometry
            "Base.SportsCar" -> sportsGeometry
            else -> return null
        }
        val model = script.getModel() ?: return null
        if (model.getFile() != geometry.body || !model.getScale().isFinite() ||
            kotlin.math.abs(model.getScale() - 1.82f) > .001f ||
            !model.getOffset().equals(geometry.offset, .001f) || !script.getExtents().equals(geometry.extents, .001f) ||
            part.scriptPart?.models?.any { it.file == "${geometry.body}_DoorFrontLeft" } != true) return null
        return if (geometry === normalGeometry) normal else sports
    }

    fun recognizedModel(vehicle: BaseVehicle): Boolean = clip(vehicle) != null

    /** Driver's exterior contact that clears the raised window and the open door frame. */
    fun doorwayOutside(vehicle: BaseVehicle, seat: Int): Vector3f? {
        if (seat != 0 || !recognizedModel(vehicle) || vehicle.getPassengerDoor(seat)?.getDoor()?.isOpen != true) return null
        val outside = vehicle.getPassengerPosition(seat, "outside") ?: return null
        if (outside.getArea() != "SeatFrontLeft") return null
        val expected = if (vehicle.getScript().getFullName() == "Base.CarNormal") Vector3f(1.13f, -.75f, .22f)
            else Vector3f(1.01f, -.55f, -.26f)
        if (!outside.getOffset().equals(expected, .01f)) return null
        return Vector3f(outside.getOffset()).add(0f, 0f, -.10f)
    }

    /** The native area is the actual landing when the checked exit route cannot be taken. */
    fun nativeExitOutside(vehicle: BaseVehicle, seat: Int): Vector3f? {
        val doorway = doorwayOutside(vehicle, seat) ?: return null
        val outside = vehicle.getPassengerPosition(seat, "outside") ?: return null
        val area = vehicle.getScript().getAreaById(outside.getArea()) ?: return null
        val world = vehicle.areaPositionWorld4PlayerInteract(area, Vector2()) ?: return null
        val local = vehicle.getLocalPos(world.x, world.y, kotlin.math.floor(vehicle.getZ()), Vector3f())
        return local.set(local.x, doorway.y, local.z).takeIf { it.isFinite }
    }
    fun origin(vehicle: BaseVehicle, time: Float): Vector3f? = clip(vehicle)?.origin(time)
    fun endTime(vehicle: BaseVehicle): Float = if (recognizedModel(vehicle)) END_TIME else Float.NaN

    internal fun read(key: String): Clip? {
        val resource = VehicleDoorPullPoses::class.java.getResourceAsStream("vehicle-door-pull/$key.dpr.gz")
            ?: return null
        return try {
            resource.use { raw ->
                DataInputStream(GZIPInputStream(raw)).use { input ->
                    if (input.readInt() != FORMAT) return null
                    val count = input.readInt()
                    val bones = input.readInt()
                    if (count !in 2..512 || bones !in 1..128) return null
                    val names = List(bones) { input.readUTF() }
                    if (names.toSet().size != bones || "Bip01_Head" !in names) return null
                    var previous = -1f
                    val frames = List(count) {
                        val time = input.readFloat()
                        val origin = Vector3f(input.readFloat(), input.readFloat(), input.readFloat())
                        if (!time.isFinite() || time <= previous || !origin.isFinite) return null
                        previous = time
                        val matrices = names.associateWith {
                            val matrix = Matrix4f().set(FloatArray(16) { input.readFloat() })
                            if (!matrix.isFinite) return null
                            matrix
                        }
                        Frame(time, origin, matrices)
                    }
                    if (frames.first().time != 0f || frames.last().time != END_TIME || input.read() != -1) return null
                    Clip(frames)
                }
            }
        } catch (_: IOException) {
            null
        }
    }
}
