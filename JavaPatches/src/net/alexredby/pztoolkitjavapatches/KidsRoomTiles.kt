package net.alexredby.pztoolkitjavapatches

import java.io.IOException
import java.lang.instrument.ClassFileTransformer
import java.lang.instrument.Instrumentation
import java.security.MessageDigest
import java.security.ProtectionDomain
import java.util.HexFormat
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import net.bytebuddy.jar.asm.ClassReader
import net.bytebuddy.jar.asm.ClassVisitor
import net.bytebuddy.jar.asm.ClassWriter
import net.bytebuddy.jar.asm.MethodVisitor
import net.bytebuddy.jar.asm.Opcodes.*

/**
 * RBTrashed checks a room repeatedly while changing objects in it. Keep every live
 * scan, including the original accessor calls. Only the literal tile list is fixed.
 */
object KidsRoomTiles : ClassFileTransformer {
    private const val ROOM = "zombie/iso/RoomDef"
    private const val HASH = "119698cfca43d49b034dd0019edc7100d3989ef3c7679fe0dfe22ffc9a81455c"
    private const val LIST = "java/util/ArrayList"
    private const val OWNER = "net/alexredby/pztoolkitjavapatches/KidsRoomTiles"
    private val loader = KidsRoomTiles::class.java.classLoader
    private class Baseline(val code: ByteArray, val tiles: Set<String>)

    private val baseline = original()
    @Volatile private var woven = false
    private var installed = false

    @JvmStatic
    fun matches(name: String?): Boolean = name != null && baseline != null && name in baseline.tiles

    private fun original(): Baseline? {
        return try {
            val bytes = loader.getResourceAsStream("$ROOM.class")?.use { it.readAllBytes() } ?: return null
            if (HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes)) != HASH)
                return null
            val names = HashSet<String>()
            val code = method(ClassReader(bytes), names)
            if (names.size == 19) Baseline(code, names) else null
        } catch (_: IOException) {
            null
        } catch (_: RuntimeException) {
            null
        }
    }

    // Other agents may change the live method after the game resource was verified.
    // Normalize constant-pool indices, retaining all instructions, branches and frames.
    private fun method(reader: ClassReader, names: MutableSet<String>? = null): ByteArray {
        val writer = ClassWriter(0)
        writer.visit(V17, ACC_PUBLIC, ROOM, null, "java/lang/Object", null)
        reader.accept(
            object : ClassVisitor(ASM9) {
                override fun visitMethod(
                    access: Int, name: String, desc: String, sig: String?, errors: Array<out String>?,
                ): MethodVisitor? {
                    if (name != "isKidsRoom" || desc != "()Z") return null
                    val out = writer.visitMethod(access, name, desc, sig, errors)
                    if (names == null) return out
                    return object : MethodVisitor(ASM9, out) {
                        override fun visitLdcInsn(value: Any) {
                            if (value is String && value != "kidsbedroom") names.add(value)
                            super.visitLdcInsn(value)
                        }
                    }
                }
            },
            ClassReader.SKIP_DEBUG,
        )
        writer.visitEnd()
        return writer.toByteArray()
    }

    // In this exact method local 1 is the literal ArrayList. Keep its verifier slot,
    // suppress construction and add calls, and let the existing loop read the name.
    private class TileVisitor(out: MethodVisitor) : MethodVisitor(ASM9, out) {
        private var buildingList = false

        override fun visitTypeInsn(opcode: Int, type: String) {
            if (opcode == NEW && type == LIST) {
                buildingList = true
                super.visitInsn(ACONST_NULL)
                super.visitVarInsn(ASTORE, 1)
            } else super.visitTypeInsn(opcode, type)
        }

        override fun visitInsn(opcode: Int) {
            if (!buildingList) super.visitInsn(opcode)
        }

        override fun visitLdcInsn(value: Any) {
            if (!buildingList) super.visitLdcInsn(value)
        }

        override fun visitVarInsn(opcode: Int, slot: Int) {
            // The first read of this.x starts the native traversal.
            if (opcode == ALOAD && slot == 0) buildingList = false
            if (!buildingList && !(opcode == ALOAD && slot == 1)) super.visitVarInsn(opcode, slot)
        }

        override fun visitMethodInsn(opcode: Int, owner: String, name: String, desc: String, itf: Boolean) {
            if (buildingList) return
            if (opcode == INVOKEVIRTUAL && owner == LIST && name == "contains" && desc == "(Ljava/lang/Object;)Z")
                super.visitMethodInsn(INVOKESTATIC, OWNER, "matches", "(Ljava/lang/String;)Z", false)
            else super.visitMethodInsn(opcode, owner, name, desc, itf)
        }
    }

    internal fun weave(bytes: ByteArray?): ByteArray? {
        if (bytes == null || baseline == null) return null
        return try {
            val reader = ClassReader(bytes)
            if (reader.className != ROOM || !baseline.code.contentEquals(method(reader))) return null
            val writer = ClassWriter(reader, 0)
            reader.accept(
                object : ClassVisitor(ASM9, writer) {
                    override fun visitMethod(
                        access: Int, name: String, desc: String, sig: String?, errors: Array<out String>?,
                    ): MethodVisitor {
                        val out = super.visitMethod(access, name, desc, sig, errors)
                        return if (name == "isKidsRoom" && desc == "()Z") TileVisitor(out) else out
                    }
                },
                0,
            )
            writer.toByteArray()
        } catch (_: RuntimeException) {
            null
        }
    }

    override fun transform(
        loader: ClassLoader?, name: String?, type: Class<*>?, domain: ProtectionDomain?, bytes: ByteArray?,
    ): ByteArray? {
        if (name != ROOM || loader !== this.loader) return null
        val result = weave(bytes)
        woven = result != null
        return result
    }

    @JvmStatic
    @Synchronized
    fun install(): Boolean {
        if (installed) return woven
        if (baseline == null) return false
        val inst = Accessor.tryGet<Instrumentation>(Loader::class.java, "g_instrumentation", null) ?: return false
        if (!inst.isRetransformClassesSupported) return false
        try {
            woven = false
            inst.addTransformer(this, true)
            val room = Class.forName(ROOM.replace('/', '.'), false, loader)
            if (!woven && inst.isModifiableClass(room)) inst.retransformClasses(room)
            installed = woven
            return installed
        } catch (error: Exception) {
            System.err.println("[PZToolkitJavaPatches] Room tile lookup disabled: $error")
        } catch (error: LinkageError) {
            System.err.println("[PZToolkitJavaPatches] Room tile lookup disabled: $error")
        } finally {
            if (!installed) inst.removeTransformer(this)
        }
        return false
    }
}
