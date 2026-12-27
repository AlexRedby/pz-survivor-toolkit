package net.alexredby.pztoolkitjavapatches.performance

import java.lang.classfile.ClassFile
import java.lang.classfile.Instruction
import java.lang.classfile.Label
import java.lang.classfile.MethodModel
import java.lang.classfile.MethodTransform
import java.lang.classfile.instruction.InvokeDynamicInstruction
import java.lang.classfile.instruction.InvokeInstruction
import java.lang.classfile.instruction.LoadInstruction
import java.lang.constant.ClassDesc
import java.lang.constant.MethodTypeDesc
import java.lang.instrument.ClassFileTransformer
import java.lang.instrument.Instrumentation
import java.security.ProtectionDomain
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import net.bytebuddy.jar.asm.ClassReader

/** Keep the native rule loop, polarity, short circuits and all complex Java regex cases. */
object WorldGenRules : ClassFileTransformer {
    private const val UTILS = "zombie/iso/worldgen/WorldGenUtils"
    private const val CHUNK = "zombie/iso/worldgen/WorldGenChunk"
    private const val LIST = "(Ljava/util/List;Ljava/lang/String;)Z"
    private const val CLEAN = "(Lzombie/iso/IsoChunk;Ljava/lang/String;Ljava/lang/String;)V"
    private val loader = WorldGenRules::class.java.classLoader
    private val owner = ClassDesc.of(WorldGenRules::class.java.name)
    private val signature = MethodTypeDesc.ofDescriptor("(Ljava/lang/String;Ljava/lang/String;)I")
    private var installed = false

    private class Site(val name: String, val descriptor: String, val rule: Int, val tile: Int)

    private class Target(val name: String, hash: String, vararg val sites: Site) {
        @Volatile var active = false
        private val expected =
            PinnedCode.original(name, hash)?.let { original ->
                sites.map { PinnedCode.method(original, it.name, it.descriptor) }
            }

        fun accepts(reader: ClassReader): Boolean =
            expected != null &&
                sites.indices.all { i ->
                    val site = sites[i]
                    val code = expected[i]
                    code != null &&
                        code.contentEquals(PinnedCode.method(reader, site.name, site.descriptor))
                }
    }

    private val placement =
        Target(
            UTILS,
            "13c20e3dce76fb178e8f8475784e41e70b78a0fa532de71d09f47ed0928efa46",
            Site("canPlace", LIST, 5, 2),
        )
    private val chunk =
        Target(
            CHUNK,
            "61e673a1ca253540c9b7ac5e4f20af3c3db4733b6806188b2d8f5a52b151ae8b",
            Site("isProtected", LIST, 4, 2),
            Site("cleanChunk", CLEAN, 2, 12),
        )

    private fun target(name: String?) =
        when (name) {
            UTILS -> placement
            CHUNK -> chunk
            else -> null
        }

    private fun word(c: Char) = c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c == '_'

    /** A negative answer runs the original conversion and String.matches, including its errors. */
    @JvmStatic fun simple(rule: String?, tile: String?): Int = compare(rule, tile, 0)

    // canPlace has already recognized '!' and cleared its polarity flag. Avoid substring(1).
    @JvmStatic fun negated(rule: String?, tile: String?): Int = compare(rule, tile, 1)

    private fun compare(rule: String?, tile: String?, offset: Int): Int {
        if (rule == null || rule.length <= offset || rule.length > 128 || tile == null) return -1
        val prefix = rule[rule.length - 1] == '*'
        val end = if (prefix) rule.length - 1 else rule.length
        for (i in offset until end) if (!word(rule[i])) return -1
        val length = end - offset
        if (!prefix && length != tile.length) return 0
        if (!tile.regionMatches(0, rule, offset, length)) return 0
        // Java .* is sensitive to line terminators. Only ordinary tile suffixes use this shortcut.
        for (i in length until tile.length) if (!word(tile[i])) return -1
        return 1
    }

    private fun guard(method: MethodModel, site: Site): MethodTransform {
        val instructions = method.code().orElseThrow().filterIsInstance<Instruction>()
        val match = instructions.indexOfFirst {
            it is InvokeInstruction &&
                it.owner().asInternalName() == "java/lang/String" &&
                it.name().equalsString("matches") &&
                it.type().equalsString("(Ljava/lang/String;)Z")
        }
        // cleanChunk prepares the regex once. Enter only after the floor material null guard.
        // List rules are converted inside the loop, after canPlace strips a leading '!'.
        val clean = site.descriptor == CLEAN
        val start =
            if (clean) match - 2
            else instructions.indexOfFirst { it is InvokeDynamicInstruction } - 1
        require(start in 0 until match)
        val first = instructions[start] as LoadInstruction
        require(first.slot() == if (clean) site.tile else site.rule)
        val negative =
            if (site.name == "canPlace") {
                val strip = instructions.indexOfFirst {
                    it is InvokeInstruction && it.name().equalsString("substring")
                }
                require(
                    strip in 2 until start &&
                        (instructions[strip - 2] as LoadInstruction).slot() == site.rule,
                )
                strip - 2
            } else -1
        var index = 0
        var done: Label? = null
        var convert: Label? = null
        return MethodTransform.transformingCode { out, element ->
            if (element is Instruction && (index == start || index == negative)) {
                val slow = out.newLabel()
                val resume = done ?: out.newLabel().also { done = it }
                val helper = if (index == negative) "negated" else "simple"
                out.aload(site.rule)
                    .aload(site.tile)
                    .invokestatic(owner, helper, signature)
                    .dup()
                    .iflt(slow)
                    .goto_(resume)
                    .labelBinding(slow)
                    .pop()
                if (index == negative) convert = out.newLabel()
                else convert?.let { out.labelBinding(it) }
            }
            out.with(element)
            if (element is Instruction) {
                // A complex negative already failed the fast test. After substring(1)
                // continue at the native conversion, past the positive-rule test.
                if (index == start - 1) convert?.let { out.goto_(it) }
                if (index == match) out.labelBinding(checkNotNull(done))
                index++
            }
        }
    }

    internal fun weave(bytes: ByteArray?): ByteArray? {
        if (bytes == null) return null
        return try {
            val reader = ClassReader(bytes)
            val target = target(reader.className) ?: return null
            if (!target.accepts(reader)) return null
            val cf = ClassFile.of()
            cf.transformClass(cf.parse(bytes)) { out, element ->
                val site =
                    if (element is MethodModel)
                        target.sites.find {
                            element.methodName().equalsString(it.name) &&
                                element.methodType().equalsString(it.descriptor)
                        }
                    else null
                if (site == null) out.with(element)
                else out.transformMethod(element as MethodModel, guard(element, site))
            }
        } catch (_: RuntimeException) {
            null
        }
    }

    override fun transform(
        loader: ClassLoader?,
        name: String?,
        type: Class<*>?,
        domain: ProtectionDomain?,
        bytes: ByteArray?,
    ): ByteArray? {
        if (loader !== this.loader) return null
        val target = target(name) ?: return null
        val result = weave(bytes)
        target.active = result != null
        return result
    }

    @JvmStatic
    @Synchronized
    fun install(): Boolean {
        if (installed) return placement.active && chunk.active
        val inst =
            Accessor.tryGet<Instrumentation>(Loader::class.java, "g_instrumentation", null)
                ?: return false
        if (!inst.isRetransformClassesSupported) return false
        inst.addTransformer(this, true)
        for (target in listOf(placement, chunk)) {
            try {
                val type = Class.forName(target.name.replace('/', '.'), false, loader)
                if (!target.active && inst.isModifiableClass(type)) inst.retransformClasses(type)
            } catch (error: Exception) {
                target.active = false
                System.err.println(
                    "[PZToolkitJavaPatches] World rules disabled for ${target.name}: $error",
                )
            } catch (error: LinkageError) {
                target.active = false
                System.err.println(
                    "[PZToolkitJavaPatches] World rules disabled for ${target.name}: $error",
                )
            }
        }
        installed = placement.active || chunk.active
        if (!installed) inst.removeTransformer(this)
        if (!placement.active || !chunk.active)
            println(
                "[PZToolkitJavaPatches] World rules placement=${placement.active} chunk=${chunk.active}",
            )
        return placement.active && chunk.active
    }
}
