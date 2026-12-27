package net.alexredby.pztoolkitjavapatches.performance

import java.security.MessageDigest
import java.util.HexFormat
import net.bytebuddy.jar.asm.ClassReader
import net.bytebuddy.jar.asm.ClassVisitor
import net.bytebuddy.jar.asm.ClassWriter
import net.bytebuddy.jar.asm.MethodVisitor
import net.bytebuddy.jar.asm.Opcodes.*

/** A matching game resource alone does not attest to the method seen after other transformers. */
internal object PinnedCode {
    fun original(owner: String, sha256: String): ClassReader? =
        try {
            val stream = PinnedCode::class.java.classLoader.getResourceAsStream("$owner.class")
            val bytes = stream?.use { it.readAllBytes() }
            if (
                bytes != null &&
                    HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes)) ==
                        sha256
            )
                ClassReader(bytes)
            else null
        } catch (_: Exception) {
            null
        }

    // Normalize constant-pool indices without dropping instructions, branches or stack frames.
    fun method(
        reader: ClassReader,
        target: String,
        descriptor: String,
        literal: ((String) -> Unit)? = null,
    ): ByteArray? {
        val writer = ClassWriter(0)
        writer.visit(V17, ACC_PUBLIC, reader.className, null, "java/lang/Object", null)
        var found = false
        reader.accept(
            object : ClassVisitor(ASM9) {
                override fun visitMethod(
                    access: Int,
                    name: String,
                    desc: String,
                    sig: String?,
                    errors: Array<out String>?,
                ): MethodVisitor? {
                    if (name != target || desc != descriptor) return null
                    check(!found)
                    found = true
                    val out = writer.visitMethod(access, name, desc, sig, errors)
                    if (literal == null) return out
                    return object : MethodVisitor(ASM9, out) {
                        override fun visitLdcInsn(value: Any) {
                            if (value is String) literal(value)
                            super.visitLdcInsn(value)
                        }
                    }
                }
            },
            ClassReader.SKIP_DEBUG,
        )
        writer.visitEnd()
        return if (found) writer.toByteArray() else null
    }
}
