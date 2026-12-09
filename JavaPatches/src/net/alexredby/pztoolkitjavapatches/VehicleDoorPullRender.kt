package net.alexredby.pztoolkitjavapatches

import java.util.Collections
import java.util.WeakHashMap
import org.joml.Matrix4f
import org.joml.Vector3f
import org.lwjgl.util.vector.Matrix4f as NativeMatrix
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.core.math.PZMath
import zombie.core.rendering.ShaderParameter
import zombie.core.skinnedmodel.ModelCamera
import zombie.core.skinnedmodel.ModelManager
import zombie.core.skinnedmodel.animation.AnimationPlayer
import zombie.core.skinnedmodel.model.ModelInstance
import zombie.core.skinnedmodel.model.ModelInstanceRenderData
import zombie.core.skinnedmodel.model.ModelSlotRenderData
import zombie.iso.IsoCamera
import zombie.iso.IsoDepthHelper
import zombie.vehicles.BaseVehicle

/** Applies the exterior pose to one native body, clothing, attachment and camera snapshot. */
object VehicleDoorPullRender {
    private const val HEAD = "Bip01_Head"
    @JvmField
    val SUPPORTED = VehicleTransitionRender.SUPPORTED &&
        BytecodeSupport.supports("zombie/core/skinnedmodel/ModelCamera.class",
            "d88a8149e6ba579ed4f677e2d6e5ea4eece7bf54706acc1fe20e48bcc36a3217") &&
        BytecodeSupport.supports("zombie/core/skinnedmodel/model/ModelInstanceRenderData.class",
            "67702b5ea23d20fb9af7bf44534dd4c48d607be5adf7c14ed3a5628b27f75a5f")
    private val supportedShadow = SUPPORTED && BytecodeSupport.supports("zombie/characters/IsoGameCharacter.class",
        "1ccabc492ba130f51486bf38a8400334545852253bbac9c46fff71242ab672f6")

    private data class Draw(
        val actor: IsoGameCharacter,
        val sample: VehicleDoorPullMotion.Sample,
        val vehiclePosition: Vector3f,
        val angles: Vector3f,
        val centerOfMass: Float,
        val cameraX: Int,
        val cameraY: Int,
    )

    private val pending = Collections.synchronizedMap(WeakHashMap<ModelSlotRenderData, Draw>())
    private val applied = Collections.synchronizedMap(WeakHashMap<ModelSlotRenderData, ModelManager.ModelSlot>())

    @JvmStatic
    fun bind(slot: ModelSlotRenderData, source: ModelManager.ModelSlot) {
        if (!SUPPORTED) return
        val actor = source.character as? IsoPlayer ?: return
        release(slot)
        if (source.model?.`object` !== actor || actor.getVehicle() != null) return
        val sample = VehicleDoorPullMotion.sample(actor) ?: VehicleDoorPullObserver.sample(actor) ?: return
        val vehicle = sample.vehicle
        val frame = IsoCamera.frameState
        val vehiclePosition = Vector3f(vehicle.getX(), vehicle.getY(), vehicle.getZ())
        val angles = vehicle.vehicleTransform.getEulerAnglesZYX(Vector3f()).mul((180.0 / Math.PI).toFloat())
        val mass = vehicle.jniTransform.origin.y - BaseVehicle.centerOfMassMagic
        if (!vehiclePosition.isFinite || !angles.isFinite || !mass.isFinite() ||
            !frame.camCharacterX.isFinite() || !frame.camCharacterY.isFinite()) return
        pending[slot] = Draw(actor, sample, vehiclePosition, angles, mass,
            PZMath.fastfloor(frame.camCharacterX), PZMath.fastfloor(frame.camCharacterY))
    }

    private fun attachments(
        slot: ModelSlotRenderData,
        owner: ModelInstance,
        animation: AnimationPlayer,
        head: Matrix4f,
    ): List<Pair<ModelInstanceRenderData, Matrix4f>>? {
        val index = animation.getSkinningBoneIndex(HEAD, -1)
        if (index !in 0 until animation.getModelTransformsCount()) return null
        val native = Matrix4f()
        ModelInstanceRenderData.makeBoneTransform(animation, HEAD, native)
        val determinant = native.determinant()
        if (!native.isFinite || !determinant.isFinite() || kotlin.math.abs(determinant) < .000001f) return null
        val rebase = Matrix4f(head).mul(native.invert())
        val writes = ArrayList<Pair<ModelInstanceRenderData, Matrix4f>>()
        for (data in slot.modelData) {
            val instance = data.modelInstance ?: continue
            if (instance.model?.isStatic != true || data.parent?.modelInstance !== owner) continue
            val attachment = owner.getAttachmentById(instance.attachmentNameParent)
                ?: instance.parentBoneName?.let(owner::getAttachmentById)
            if ((attachment?.getBone() ?: instance.parentBoneName) != HEAD) continue
            val properties = data.properties ?: return null
            val transform = properties.GetParameter("transform")
            if (transform?.GetType() == ShaderParameter.ParameterTypes.Matrix4 && transform.GetValue() !is NativeMatrix)
                return null
            // Preserve each item's native mesh and attachment offsets in the new head frame.
            val replacement = Matrix4f(rebase).mul(Matrix4f(data.xfrm).transpose()).transpose()
            if (!replacement.isFinite) return null
            writes.add(data to replacement)
        }
        return writes
    }

    internal fun applyPose(slot: ModelSlotRenderData, pose: Map<String, Matrix4f>): Boolean {
        val owner = slot.modelSlot?.model ?: return false
        val animation = slot.animPlayer ?: return false
        val head = pose[HEAD]?.takeIf { it.isFinite } ?: return false
        val writes = VehiclePaletteWrites.prepare(slot, owner, animation) { skin, target ->
            skin.boneIndices.all { (bone, index) -> target.stage(index, pose[bone]) }
        } ?: return false
        val attached = attachments(slot, owner, animation, head) ?: return false
        writes.commit()
        for ((data, matrix) in attached) {
            data.xfrm.set(matrix)
            data.properties.SetMatrix4("transform", data.xfrm)
        }
        return true
    }

    @JvmStatic
    fun capture(slot: ModelSlotRenderData, source: ModelManager.ModelSlot): Boolean {
        if (source.character !is IsoPlayer) return false
        val draw = pending.remove(slot) ?: return false
        if (slot.character !== draw.actor || slot.`object` !== draw.actor || slot.modelSlot !== source ||
            slot.inVehicle || source.model?.animPlayer !== slot.animPlayer) return false
        val pose = VehicleDoorPullPoses.clip(draw.sample.vehicle)?.pose(draw.sample.time) ?: return false
        if (!applyPose(slot, pose)) return false
        slot.inVehicle = true
        slot.animPlayerAngle = 0f
        slot.x = draw.vehiclePosition.x
        slot.y = draw.vehiclePosition.y
        slot.z = draw.vehiclePosition.z
        slot.centerOfMassY = draw.centerOfMass
        val origin = draw.sample.origin
        slot.inVehicleX = origin.x
        slot.inVehicleY = origin.y
        slot.inVehicleZ = origin.z
        slot.vehicleAngleX = draw.angles.x
        slot.vehicleAngleY = draw.angles.y
        slot.vehicleAngleZ = draw.angles.z
        val depth = VehicleTransitionRender.depthPosition(slot, origin, Vector3f())
        slot.squareDepth = IsoDepthHelper.getSquareDepthData(draw.cameraX, draw.cameraY, depth.x, depth.y, depth.z).depthStart
        applied[slot] = source
        return true
    }

    class CameraScope(private val camera: ModelCamera) {
        private val angle = camera.useAngle
        private val world = camera.useWorldIso
        private val vehicle = camera.inVehicle
        private val origin = Vector3f(camera.x, camera.y, camera.z)

        fun close() {
            camera.useAngle = angle
            camera.useWorldIso = world
            camera.inVehicle = vehicle
            camera.x = origin.x
            camera.y = origin.y
            camera.z = origin.z
        }
    }

    @JvmStatic
    fun beginCamera(slot: ModelSlotRenderData): CameraScope? {
        if (slot.character !is IsoPlayer) return null
        val source = applied[slot] ?: return null
        if (source !== slot.modelSlot) return null
        val camera = ModelCamera.instance ?: return null
        val previous = CameraScope(camera)
        camera.useAngle = 0f
        camera.useWorldIso = true
        camera.inVehicle = true
        camera.x = slot.x
        camera.y = slot.y
        camera.z = slot.z
        return previous
    }

    @JvmStatic
    fun release(slot: ModelSlotRenderData) {
        pending.remove(slot)
        applied.remove(slot)
    }

    @JvmStatic
    fun observerShadow(actor: IsoGameCharacter): Vector3f? {
        if (!supportedShadow || actor !is IsoPlayer || actor.isLocalPlayer) return null
        // The driver already moves with the footwork; compensate observer interpolation only.
        val sample = VehicleDoorPullObserver.sample(actor) ?: return null
        return sample.vehicle.getWorldPos(sample.origin, Vector3f()).takeIf { it.isFinite }
    }
}
