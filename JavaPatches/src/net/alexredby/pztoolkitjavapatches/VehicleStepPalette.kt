package net.alexredby.pztoolkitjavapatches

import org.joml.Matrix4f
import zombie.core.skinnedmodel.model.ModelInstance
import zombie.core.skinnedmodel.model.ModelSlotRenderData
import zombie.core.skinnedmodel.model.SkinningData

/** Apply every leg descendant to the actual body and matching clothing, atomically per draw. */
internal object VehicleStepPalette {
    @JvmStatic
    fun extract(
        slot: ModelSlotRenderData,
        owner: ModelInstance,
        actor: SkinningData,
    ): Array<Matrix4f?>? {
        val body = slot.modelData.firstOrNull { it.modelInstance === owner } ?: return null
        val skin = owner.model?.tag as? SkinningData ?: return null
        if (CartGrip.livePoses(actor, skin, body.matrixPalette, Matrix4f(), true, 0f) == null)
            return null
        return CartGrip.capture(actor, null)
    }

    private fun leg(actor: SkinningData, index: Int): Boolean {
        var bone = actor.getBoneAt(index)
        while (bone != null) {
            if (bone.name == "Bip01_L_Thigh" || bone.name == "Bip01_R_Thigh") return true
            bone = bone.parent
        }
        return false
    }

    @JvmStatic
    fun apply(
        slot: ModelSlotRenderData,
        owner: ModelInstance,
        actor: SkinningData,
        poses: Array<Matrix4f?>,
    ): Boolean {
        val writes = VehiclePaletteWrites.prepare(slot, owner, owner.animPlayer) { skin, target ->
            skin.boneIndices.all { (name, index) ->
                val bone = actor.getBone(name)
                bone == null || !leg(actor, bone.index) || target.stage(index, poses.getOrNull(bone.index))
            }
        } ?: return false
        writes.commit()
        return true
    }
}
