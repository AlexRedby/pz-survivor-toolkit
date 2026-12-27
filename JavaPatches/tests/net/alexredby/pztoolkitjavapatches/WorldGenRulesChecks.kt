package net.alexredby.pztoolkitjavapatches

import java.lang.classfile.ClassFile
import java.lang.classfile.ClassModel
import java.lang.classfile.ClassTransform
import java.lang.classfile.Opcode
import java.lang.classfile.constantpool.StringEntry
import java.lang.classfile.instruction.ConstantInstruction.LoadConstantInstruction
import java.lang.classfile.instruction.InvokeInstruction
import java.lang.instrument.ClassFileTransformer
import java.lang.instrument.Instrumentation
import java.security.ProtectionDomain
import java.util.regex.PatternSyntaxException
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import net.alexredby.pztoolkitjavapatches.performance.WorldGenRules
import zombie.core.TilePropertyAliasMap
import zombie.iso.IsoChunk
import zombie.iso.IsoGridSquare
import zombie.iso.IsoObject
import zombie.iso.SpriteDetails.IsoFlagType
import zombie.iso.sprite.IsoSprite
import zombie.iso.worldgen.WorldGenChunk
import zombie.iso.worldgen.WorldGenUtils

object WorldGenRulesChecks {
    private const val HOOK = "net/alexredby/pztoolkitjavapatches/performance/WorldGenRules"
    private const val HOOK_TYPE = "(Ljava/lang/String;Ljava/lang/String;)I"
    private val classFile = ClassFile.of()

    private fun ClassModel.hooks(method: String) =
        methods()
            .single {
                it.methodName().equalsString(method)
            }
            .code()
            .orElseThrow()
            .filterIsInstance<InvokeInstruction>()
            .filter {
                it.owner().asInternalName() == HOOK
            }

    private fun assertHooks(model: ClassModel, methods: List<String>) {
        for (method in methods) {
            val hooks = model.hooks(method)
            val names = if (method == "canPlace") listOf("negated", "simple") else listOf("simple")
            check(
                hooks.map { it.name().stringValue() } == names &&
                    hooks.all {
                        it.opcode() == Opcode.INVOKESTATIC && it.type().equalsString(HOOK_TYPE)
                    },
            ) {
                "Missing rule hook in $method"
            }
        }
    }

    private fun checkedClass(type: Class<*>, changed: String, from: String, methods: List<String>) {
        val original =
            checkNotNull(type.getResourceAsStream(type.simpleName + ".class")).use {
                it.readAllBytes()
            }
        val model = classFile.parse(original)
        check(methods.all { model.hooks(it).isEmpty() }) { "Expected original game class: $type" }
        val woven =
            checkNotNull(WorldGenRules.weave(original)) { "Reviewed class did not weave: $type" }
        assertHooks(classFile.parse(woven), methods)
        check(WorldGenRules.weave(woven) == null) { "Already woven class was accepted: $type" }

        var replacements = 0
        val altered =
            classFile.transformClass(
                model,
                ClassTransform.transformingMethodBodies(
                    {
                        it.methodName().equalsString(changed)
                    },
                ) { builder, element ->
                    val literal =
                        (element as? LoadConstantInstruction)?.constantEntry() as? StringEntry
                    if (literal?.stringValue() == from) {
                        builder.ldc(builder.constantPool().stringEntry("changed_rule_operator"))
                        replacements++
                    } else {
                        builder.with(element)
                    }
                },
            )
        check(replacements == 1 && WorldGenRules.weave(altered) == null) {
            "Changed method was accepted: $changed"
        }
    }

    private fun assertLiveHooks(targets: Map<Class<*>, List<String>>) {
        val instrumentation =
            checkNotNull(
                Accessor.tryGet<Instrumentation>(Loader::class.java, "g_instrumentation", null),
            )
        val captured = mutableMapOf<Class<*>, ByteArray>()
        val observer =
            object : ClassFileTransformer {
                override fun transform(
                    loader: ClassLoader?,
                    name: String?,
                    type: Class<*>?,
                    domain: ProtectionDomain?,
                    bytes: ByteArray?,
                ): ByteArray? {
                    if (type != null && type in targets && bytes != null)
                        captured[type] = bytes.copyOf()
                    return null
                }
            }
        instrumentation.addTransformer(observer, true)
        try {
            instrumentation.retransformClasses(*targets.keys.toTypedArray())
        } finally {
            instrumentation.removeTransformer(observer)
        }
        for ((type, methods) in targets) {
            val bytes = checkNotNull(captured[type]) { "Missing retransformation for $type" }
            assertHooks(classFile.parse(bytes), methods)
        }
    }

    private fun <T> outcome(action: () -> T): Any? =
        try {
            action()
        } catch (error: PatternSyntaxException) {
            listOf(error.description, error.pattern, error.index)
        } catch (_: NullPointerException) {
            NullPointerException::class.java
        }

    private fun parityCases(worldGen: WorldGenChunk): Map<String, () -> Any?> {
        val masks =
            listOf(
                "tile_1",
                "tile_*",
                "*",
                "*_1",
                "tile**",
                "tile_?",
                "a.b",
                "a[bc]",
                "a+b",
                "x{2}",
                "(?:tile_1|tile_2)",
                "\\d+",
                "\\",
                "[",
                "(",
                "foo|bar",
                "café*",
                "🌲?",
                "",
                "!",
                "!tile_*",
                "!!tile_1",
                null,
            )
        val tiles =
            listOf(
                "tile_1",
                "tile_10",
                "tile_",
                "Tile_1",
                "prefix_tile_1",
                "!tile_1",
                "!!tile_1",
                "a.b",
                "axb",
                "ab",
                "aab",
                "xx",
                "12",
                "foo",
                "bar",
                "café_1",
                "🌲a",
                "tile_\n",
                "tile_\r\n",
                "tile_\u0085",
                "tile_\u2028",
                "tile_\u2029",
                "",
                "null",
                null,
            )
        val utils = WorldGenUtils.INSTANCE
        return buildMap {
            for (mask in masks) {
                val rules = listOf(mask)
                for (tile in tiles) {
                    val input = "mask=" + inputName(mask) + " tile=" + inputName(tile)
                    put("canPlace $input") { utils.canPlace(rules, tile) }
                    put("isProtected $input") { worldGen.isProtected(rules, tile) }
                }
            }
            put("canPlace empty list with null tile") { utils.canPlace(emptyList(), null) }
            put("isProtected empty list with null tile") { worldGen.isProtected(emptyList(), null) }
            put("canPlace null list") { utils.canPlace(null, "tile_1") }
            put("isProtected null list") { worldGen.isProtected(null, "tile_1") }
            put("canPlace invalid rule after match") {
                utils.canPlace(listOf("tile_1", "["), "tile_1")
            }
            put("isProtected invalid rule before match") {
                worldGen.isProtected(listOf("[", "tile_1"), "tile_1")
            }
        }
    }

    private fun inputName(value: String?) = value?.let { "\"$it\"" } ?: "null"

    private class Rules(private val rules: List<String>) : AbstractList<String>() {
        val calls = mutableListOf<String>()
        override val size: Int
            get() = error("Native rule loop must use the iterator")

        override fun get(index: Int): String = error("Native rule loop must use the iterator")

        override fun iterator(): Iterator<String> {
            calls.add("iterator")
            val source = rules.iterator()
            return object : Iterator<String> {
                override fun hasNext(): Boolean {
                    calls.add("hasNext")
                    return source.hasNext()
                }

                override fun next(): String = source.next().also { calls.add(it) }
            }
        }
    }

    private fun checkOrderAndMutation(worldGen: WorldGenChunk) {
        val utils = WorldGenUtils.INSTANCE
        val placement = Rules(listOf("tile_*", "!tile_1"))
        check(!utils.canPlace(placement, "tile_1"))
        check(
            placement.calls ==
                listOf("iterator", "hasNext", "tile_*", "hasNext", "!tile_1", "hasNext"),
        )
        check(utils.canPlace(listOf("!tile_1", "tile_*"), "tile_1"))
        check(!utils.canPlace(listOf("*", "!!tile_1"), "!tile_1"))
        check(utils.canPlace(listOf("*", "!!tile_1"), "tile_1"))

        val protection = Rules(listOf("ordinary", "tile_*", "["))
        check(worldGen.isProtected(protection, "tile_1"))
        check(protection.calls == listOf("iterator", "hasNext", "ordinary", "hasNext", "tile_*"))
        check(worldGen.isProtected(listOf("!tile_1"), "!tile_1"))

        val mutable = arrayListOf("tile_*")
        check(utils.canPlace(mutable, "tile_1") && worldGen.isProtected(mutable, "tile_1"))
        mutable[0] = "!tile_1"
        check(!utils.canPlace(mutable, "tile_1") && !worldGen.isProtected(mutable, "tile_1"))
        mutable.add("tile_1")
        check(utils.canPlace(mutable, "tile_1") && worldGen.isProtected(mutable, "tile_1"))
        mutable.clear()
        check(!utils.canPlace(mutable, "tile_1") && !worldGen.isProtected(mutable, "tile_1"))
    }

    private fun nativeTile(spriteName: String, solid: Boolean = false): IsoObject {
        val sprite =
            IsoSprite().apply {
                name = spriteName
                if (solid) getProperties().set(IsoFlagType.solidfloor)
            }
        return NativeFixtureAccess.bare(IsoObject::class.java).apply {
            NativeFixtureAccess.set(this, "sprite", sprite)
            // DeleteTileObject removes it from the real square without returning it to the global
            // pool.
            setName("Worldgen fixture")
        }
    }

    private fun cleaningCases(worldGen: WorldGenChunk): Map<String, Any?> {
        val ground = arrayOfNulls<IsoGridSquare>(8 * 8)
        val chunk =
            NativeFixtureAccess.bare(IsoChunk::class.java).apply { squares = arrayOf(ground) }
        worldGen.cleanChunk(chunk, "[", null)
        ground[0] = IsoGridSquare(null, null, 0, 0, 0)
        worldGen.cleanChunk(chunk, "[", null)

        val square = IsoGridSquare(null, null, 1, 0, 0).also { ground[1] = it }
        val floor = nativeTile("floor_1", solid = true)
        val removed = nativeTile("plants_1")
        val kept = nativeTile("other_plants_1")
        val objects = square.getObjects()
        objects.addAll(listOf(floor, removed, kept))
        check(chunk.getGridSquare(1, 0, 0) === square && square.getFloor() === floor)
        worldGen.cleanChunk(chunk, "[", null)
        check(objects == listOf(floor, removed, kept)) { "Cleaned floor with no material" }

        fun clean(rule: String?, prefix: String? = "plants_"): Any? {
            objects.clear()
            objects.addAll(listOf(floor, removed, kept))
            return outcome { worldGen.cleanChunk(chunk, rule, prefix) }
                .let { result -> result to objects.map { it.getSprite().name } }
        }

        val properties = floor.getSprite().getProperties()
        properties.set("FloorMaterial", "Grass")
        check(properties.get("FloorMaterial") == "Grass")
        return linkedMapOf(
            "clean literal match" to clean("Grass").also { check(objects == listOf(floor, kept)) },
            "clean literal miss" to
                clean("Rock").also { check(objects == listOf(floor, removed, kept)) },
            "clean prefix match" to clean("Gra*").also { check(objects == listOf(floor, kept)) },
            "clean regex match" to clean("Gr[ae]ss").also { check(objects == listOf(floor, kept)) },
            "clean malformed material rule" to clean("["),
            "clean null material rule" to clean(null),
            "clean null removal prefix" to clean("Grass", null),
        )
    }

    private fun checkClassifier() {
        check(WorldGenRules.simple("tile_1", "tile_1") == 1)
        check(WorldGenRules.simple("tile_1", "tile_10") == 0)
        check(WorldGenRules.simple("tile_*", "tile_") == 1)
        check(WorldGenRules.simple("tile_*", "tile_10") == 1)
        check(WorldGenRules.simple("tile_*", "Tile_10") == 0)
        for (rule in listOf("tile_?", "*_1", "tile**", "a.b", "a[bc]", "é", "!", "", null)) {
            check(WorldGenRules.simple(rule, "tile_1") < 0) {
                "Complex rule bypassed stock matching: $rule"
            }
        }
        check(WorldGenRules.simple("tile_*", null) < 0)
        check(WorldGenRules.negated("!tile_1", "tile_1") == 1)
        check(WorldGenRules.negated("!tile_*", "tile_1") == 1)
        check(WorldGenRules.negated("!!tile_1", "tile_1") < 0)
    }

    @JvmStatic
    fun main(args: Array<String>) {
        val utils = WorldGenUtils::class.java
        val chunk = WorldGenChunk::class.java
        val targets: Map<Class<*>, List<String>> =
            mapOf(
                utils to listOf("canPlace"),
                chunk to listOf("isProtected", "cleanChunk"),
            )
        checkedClass(utils, "canPlace", "!", targets.getValue(utils))
        checkedClass(chunk, "isProtected", "?", targets.getValue(chunk))
        check(WorldGenRules.weave(null) == null && WorldGenRules.weave(ByteArray(4)) == null)
        checkClassifier()

        TilePropertyAliasMap.instance.Generate(hashMapOf("FloorMaterial" to arrayListOf("Grass")))
        val worldGen = NativeFixtureAccess.bare(chunk)
        val cases = parityCases(worldGen)
        val stock = cases.mapValues { (_, action) -> outcome(action) } + cleaningCases(worldGen)
        checkOrderAndMutation(worldGen)

        check(WorldGenRules.install() && WorldGenRules.install()) {
            "World generation rule hooks did not install"
        }
        assertLiveHooks(targets)
        val active = cases.mapValues { (_, action) -> outcome(action) } + cleaningCases(worldGen)
        for ((label, expected) in stock) {
            check(active.getValue(label) == expected) {
                "$label: stock=$expected woven=" + active.getValue(label)
            }
        }
        checkOrderAndMutation(worldGen)
        println("WORLD_GEN_RULES_PASS")
    }
}
