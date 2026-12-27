package net.alexredby.pztoolkitjavapatches

import jassimp.AiPostProcessSteps
import jassimp.Jassimp
import java.nio.file.Path
import java.util.EnumSet
import net.alexredby.pztoolkitjavapatches.performance.CartShoppingLayout
import zombie.core.skinnedmodel.model.VertexBufferObject
import zombie.core.skinnedmodel.model.jassimp.ImportedStaticMesh

/** Opt-in check against the selected Workshop files, without an OpenGL context. */
object CartShoppingLayoutChecks {
    private fun verify(file: Path) {
        // Match FileTask_LoadMesh.loadFBX and let PZ build the actual vertex and index arrays.
        val scene =
            Jassimp.importFile(
                file.toString(),
                EnumSet.of(
                    AiPostProcessSteps.FIND_INSTANCES,
                    AiPostProcessSteps.MAKE_LEFT_HANDED,
                    AiPostProcessSteps.LIMIT_BONE_WEIGHTS,
                    AiPostProcessSteps.TRIANGULATE,
                    AiPostProcessSteps.OPTIMIZE_MESHES,
                    AiPostProcessSteps.REMOVE_REDUNDANT_MATERIALS,
                    AiPostProcessSteps.JOIN_IDENTICAL_VERTICES,
                ),
            )
        val mesh = ImportedStaticMesh(scene.meshes.single())
        fun field(name: String): Any =
            mesh.javaClass.getDeclaredField(name).apply { isAccessible = true }.get(mesh)
        val vertices = field("verticesUnskinned") as VertexBufferObject.VertexArray
        val indices = field("elements") as IntArray
        val format = vertices.format
        val pos = format.indexOf(VertexBufferObject.VertexType.VertexArray)
        check(format.stride == 32 && pos >= 0 && format.getElement(pos).byteOffset == 0)
        val xyz =
            FloatArray(vertices.numVertices * 3) { i ->
                vertices.buffer.getFloat((i / 3) * format.stride + (i % 3) * Float.SIZE_BYTES)
            }
        val original = indices.clone()
        val positions = xyz.clone()
        val reference = checkNotNull(CartShoppingWheels.partition(xyz, indices))
        val exact =
            checkNotNull(CartShoppingLayout.match(xyz, indices)) {
                "New layout in ${file.fileName}"
            }
        check(exact.contentDeepEquals(reference))
        check(reference.contentDeepEquals(CartShoppingWheels.verifiedRanges(xyz, indices)))
        check(xyz.contentEquals(positions) && indices.contentEquals(original))

        // Same positions and triangles, different EBO order. A set of points cannot detect this.
        val wheel = reference.first { it[2] == 1 }[0]
        val changed = indices.clone()
        indices.copyInto(changed, wheel, 0, 3)
        indices.copyInto(changed, 0, wheel, wheel + 3)
        check(CartShoppingLayout.match(xyz, changed) == null)
        val reordered = checkNotNull(CartShoppingWheels.partition(xyz, changed))
        check(!reordered.contentDeepEquals(reference))
        check(reordered.contentDeepEquals(CartShoppingWheels.verifiedRanges(xyz, changed)))

        changed[0] = vertices.numVertices
        check(CartShoppingWheels.verifiedRanges(xyz, changed) == null)
        positions[0] = Math.nextUp(positions[0])
        check(CartShoppingLayout.match(positions, indices) == null)
        check(CartShoppingWheels.verifiedRanges(positions, indices) == null)
    }

    @JvmStatic
    fun main(args: Array<String>) {
        val root = System.getenv("PZ_TEST_WORKSHOP")
        require(!root.isNullOrBlank()) { "Set PZ_TEST_WORKSHOP to the Workshop content root" }
        val folder = Path.of(root, "3651954650/mods/SaucedCarts/42/media/models_x/weapons/2handed")
        for (size in listOf("", "HalfFull", "Full")) {
            for (type in listOf("PZ", "HandTorch")) {
                verify(folder.resolve("ShoppingCart${size}_${type}.fbx"))
            }
        }
        println("CART_SHOPPING_LAYOUT_PASS")
    }
}
