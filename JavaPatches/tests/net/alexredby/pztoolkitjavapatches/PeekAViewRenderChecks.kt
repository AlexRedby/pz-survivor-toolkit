package net.alexredby.pztoolkitjavapatches

import java.lang.classfile.ClassFile
import java.lang.classfile.Instruction
import java.lang.classfile.Opcode
import java.lang.constant.ClassDesc
import java.lang.constant.ConstantDescs
import java.lang.constant.MethodTypeDesc

/** Exercise the inlined branch without needing a Workshop JAR on the test classpath. */
object PeekAViewRenderChecks {
    private val cf = ClassFile.of()

    private fun fixture(owner: String, copies: Int = 1): ByteArray =
        cf.build(ClassDesc.of("zombie.characters.IsoPlayer")) { cls ->
            val signature =
                MethodTypeDesc.ofDescriptor(
                    "(FFFLzombie/core/textures/ColorInfo;ZZLzombie/core/opengl/Shader;)V"
                )
            cls.withMethodBody("render", signature, ClassFile.ACC_PUBLIC) { body ->
                repeat(copies) {
                    val legacy = body.newLabel()
                    val done = body.newLabel()
                    body.getstatic(
                        ClassDesc.of("zombie.core.PerformanceSettings"),
                        "fboRenderChunk",
                        ConstantDescs.CD_boolean,
                    )
                    body.ifeq(legacy).goto_(done).labelBinding(legacy)
                    body.getstatic(
                        ClassDesc.of(owner),
                        "renderingFake",
                        ClassDesc.of("java.lang.ThreadLocal"),
                    )
                    val marker = body.constantPool().stringEntry("stair: IsoPlayer.render enter failed")
                    body.pop().ldc(marker).pop()
                    body.labelBinding(done)
                }
                body.return_()
            }
        }

    @JvmStatic
    fun main(args: Array<String>) {
        check(PeekAViewRender.supportedEngine())
        val owner = "pzmod.peekaview.FakeWindow"
        check(PeekAViewRender.weave(fixture("other.FakeWindow")) == null)
        check(PeekAViewRender.weave(fixture(owner, 2)) == null)
        val result = checkNotNull(PeekAViewRender.weave(fixture(owner)))
        check(PeekAViewRender.weave(result) == null)
        val code = cf.parse(result).methods().single().code().get()
        val ops = code.filterIsInstance<Instruction>().map { it.opcode() }
        check(
            ops.filterNot { it == Opcode.NOP } ==
                listOf(
                    Opcode.ICONST_1,
                    Opcode.IFEQ,
                    Opcode.GOTO,
                    Opcode.GETSTATIC,
                    Opcode.POP,
                    Opcode.LDC,
                    Opcode.POP,
                    Opcode.RETURN,
                )
        )
        println("PEEK_A_VIEW_RENDER_CHECKS_PASS")
    }
}
