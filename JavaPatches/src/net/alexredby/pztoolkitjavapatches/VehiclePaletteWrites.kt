package net.alexredby.pztoolkitjavapatches

import java.nio.FloatBuffer
import org.joml.Matrix4f
import org.lwjgl.util.vector.Matrix4f as NativeMatrix
import zombie.core.math.PZMath
import zombie.core.skinnedmodel.animation.AnimationPlayer
import zombie.core.skinnedmodel.model.ModelInstance
import zombie.core.skinnedmodel.model.ModelSlotRenderData
import zombie.core.skinnedmodel.model.SkinningData

/** Stage skinned body and clothing writes before publishing either palette. */
internal class VehiclePaletteWrites private constructor() {
    private data class Write(
        val buffer: FloatBuffer,
        val shader: Array<NativeMatrix?>,
        val index: Int,
        val matrix: NativeMatrix,
    )

    private val writes = ArrayList<Write>()

    inner class Target internal constructor(
        private val buffer: FloatBuffer,
        private val shader: Array<NativeMatrix?>,
        private val skin: SkinningData,
    ) {
        fun stage(index: Int, pose: Matrix4f?): Boolean {
            if (index !in shader.indices || index >= buffer.limit() / 16 || pose == null || !pose.isFinite)
                return false
            val offset = skin.boneOffset?.getOrNull(index) ?: return false
            val matrix = PZMath.convertMatrix(Matrix4f(pose).transpose(), NativeMatrix())
            NativeMatrix.mul(offset, matrix, matrix)
            if (!PZMath.convertMatrix(matrix, Matrix4f()).isFinite) return false
            writes.add(Write(buffer, shader, index, matrix))
            return true
        }
    }

    fun commit() {
        for ((buffer, shader, index, matrix) in writes) {
            matrix.store(buffer.position(index * 16))
            shader[index] = matrix
        }
    }

    companion object {
        fun prepare(
            slot: ModelSlotRenderData,
            owner: ModelInstance,
            animation: AnimationPlayer?,
            stageBones: (SkinningData, Target) -> Boolean,
        ): VehiclePaletteWrites? {
            val pending = VehiclePaletteWrites()
            var body = false
            for (data in slot.modelData) {
                val instance = data.modelInstance ?: continue
                val model = instance.model ?: continue
                if (model.isStatic || instance.animPlayer !== animation) continue
                val skin = model.tag as? SkinningData ?: return null
                val buffer = data.matrixPalette?.takeUnless { it.isReadOnly } ?: return null
                val value = data.properties?.GetParameter("MatrixPalette")?.GetValue() ?: return null
                if (!Array<NativeMatrix>::class.java.isInstance(value)) return null
                @Suppress("UNCHECKED_CAST")
                val shader = value as Array<NativeMatrix?>
                if (!stageBones(skin, pending.Target(buffer.duplicate(), shader, skin))) return null
                if (instance === owner) body = true
            }
            return pending.takeIf { body && it.writes.isNotEmpty() }
        }
    }
}
