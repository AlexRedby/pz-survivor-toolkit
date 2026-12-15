package net.alexredby.pztoolkitjavapatches

import java.lang.classfile.ClassFile
import java.lang.classfile.ClassTransform
import java.lang.classfile.Instruction
import java.lang.classfile.MethodModel
import java.lang.classfile.Opcode
import java.lang.classfile.instruction.ConstantInstruction
import java.lang.classfile.instruction.FieldInstruction
import java.lang.instrument.ClassFileTransformer
import java.lang.instrument.Instrumentation
import java.security.ProtectionDomain
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import me.zed_0xff.zombie_buddy.Patch
import zombie.characters.IsoPlayer

/** B42.23 always renders via FBORenderCell. Keep Peek a View 3.0's FBO stair hooks intact. */
object PeekAViewRender {
    private const val PLAYER = "zombie/characters/IsoPlayer"
    private const val PEEK = "pzmod/peekaview/"
    private const val RENDER =
        "(FFFLzombie/core/textures/ColorInfo;ZZLzombie/core/opengl/Shader;)V"
    private var installed = false

    internal fun supportedEngine() =
        BytecodeSupport.supports(
            "$PLAYER.class",
            "a0eac6432d3d8a434e27d447f43e4ebf6045e340a0979f379b86d794b6563ac5",
        ) &&
            BytecodeSupport.supports(
                "zombie/iso/IsoCell.class",
                "46d715e0ae656a2d5f7f6e36fadf8d3a538a9dc57c2555c534e66b7e17256a0f",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/fboRenderChunk/FBORenderCell.class",
                "b119aee7b0850a2d9d711c65e778b64fdf1be036aa4d3d153ebee05de32c2a33",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/PerformanceSettings.class",
                "1c98ea6009874d272473092ff9c0780af06f392e5cfa9e42a3443048bdf57408",
            )

    private fun supportedMod() =
        BytecodeSupport.supports(
            "${PEEK}Patch_IsoPlayer\$Patch_render.class",
            "b37623ad4cda538c8090575e14a96b3e6b4275f8d42fe1a9600e9ddb4a05aa9f",
        ) &&
            BytecodeSupport.supports(
                "${PEEK}Patch_FBORenderCell\$Patch_renderInternal.class",
                "81e850a0835b51a5312c6ac2fe1faf796282b6a9f5eb18b44b8e29bd493a7db4",
            ) &&
            BytecodeSupport.supports(
                "${PEEK}Patch_FBORenderCell\$Patch_renderPlayers.class",
                "d4a4f1cbd41f979e98b474fc22321b1e8ff0f00c27d8a903b2fc8bba9e7d9c7b",
            )

    private fun render(method: MethodModel) =
        method.methodName().equalsString("render") && method.methodType().equalsString(RENDER)

    private fun flag(element: Any) =
        element is FieldInstruction &&
            element.opcode() == Opcode.GETSTATIC &&
            element.owner().asInternalName() == "zombie/core/PerformanceSettings" &&
            element.name().equalsString("fboRenderChunk") &&
            element.type().equalsString("Z")

    internal fun weave(bytes: ByteArray): ByteArray? {
        val cf = ClassFile.of()
        val model = cf.parse(bytes)
        if (model.thisClass().asInternalName() != PLAYER) return null
        val code = model.methods().singleOrNull(::render)?.code()?.orElse(null) ?: return null
        val ops = code.filterIsInstance<Instruction>()
        val i = ops.indices.singleOrNull { flag(ops[it]) } ?: return null
        // Byte Buddy inlines "if (fboRenderChunk) return" as IFEQ / GOTO before the
        // legacy camera swap. The separate renderPlayers hook handles the FBO player.
        val fake = ops.getOrNull(i + 3) as? FieldInstruction ?: return null
        if (
            ops[i + 1].opcode() != Opcode.IFEQ ||
                ops[i + 2].opcode() != Opcode.GOTO ||
                fake.opcode() != Opcode.GETSTATIC ||
                fake.owner().asInternalName() != "${PEEK}FakeWindow" ||
                !fake.name().equalsString("renderingFake") ||
                !fake.type().equalsString("Ljava/lang/ThreadLocal;") ||
                ops.none {
                    it is ConstantInstruction &&
                        "stair: IsoPlayer.render enter failed".equals(it.constantValue())
                }
        ) return null
        return cf.transformClass(
            model,
            ClassTransform.transformingMethodBodies(::render) { builder, element ->
                // Keep offsets and stack shape unchanged, including the original catch ranges.
                if (flag(element)) builder.iconst_1().nop().nop() else builder.with(element)
            },
        )
    }

    private class RenderTransformer : ClassFileTransformer {
        var applied = false

        override fun transform(
            loader: ClassLoader?,
            name: String?,
            type: Class<*>?,
            domain: ProtectionDomain?,
            bytes: ByteArray?,
        ): ByteArray? {
            if (name != PLAYER || type !== IsoPlayer::class.java || bytes == null) return null
            return weave(bytes).also { applied = it != null }
        }
    }

    // The Toolkit loads before Peek a View. Wait until ZombieBuddy has registered its
    // renderer, then follow that transformer on this and subsequent retransforms.
    @JvmStatic
    @Synchronized
    fun install() {
        if (installed || !supportedMod() || !supportedEngine()) return
        val instrumentation =
            Accessor.tryGet<Instrumentation>(Loader::class.java, "g_instrumentation", null)
                ?: return
        if (!instrumentation.isRetransformClassesSupported) return
        val transformer = RenderTransformer()
        instrumentation.addTransformer(transformer, true)
        try {
            instrumentation.retransformClasses(IsoPlayer::class.java)
            installed = transformer.applied
        } finally {
            if (!installed) instrumentation.removeTransformer(transformer)
            println("[PZToolkitJavaPatches] Peek a View FBO render correction applied=$installed")
        }
    }

    @Patch(className = "zombie.Lua.LuaManager", methodName = "RunLua", strictMatch = true)
    object Options {
        @JvmStatic
        @Patch.OnExit(suppress = Throwable::class)
        fun exit(@Patch.Argument(0) file: String?, @Patch.Argument(1) rewrite: Boolean) {
            if (file != null && file.endsWith("PeekAView_Options.lua", ignoreCase = true)) {
                PeekAViewRender.install()
            }
        }
    }
}
