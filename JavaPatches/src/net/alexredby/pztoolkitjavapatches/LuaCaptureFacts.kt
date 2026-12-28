package net.alexredby.pztoolkitjavapatches

import java.util.IdentityHashMap
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.vm.UpValue
import se.krka.kahlua.vm.LuaClosure
import se.krka.kahlua.j2se.KahluaTableImpl
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer

/** Read-only, fresh facts about supplied-source closures. This grants no registry/edit authority. */
object LuaCaptureFacts {
    @JvmField internal val SUPPORTED = LuaFactApi.SUPPORTED && arrayOf(
        "se/krka/kahlua/vm/UpValue.class" to "505d77406e1d50884bec438e37afd1ec0a37f4431b649744a96add479a897745",
        "se/krka/kahlua/vm/Prototype.class" to "39f1ccecc16a616978e64ecc349592c21f313ad4008a24de3748eb0a82ba402d",
        "zombie/characters/IsoPlayer.class" to "a0eac6432d3d8a434e27d447f43e4ebf6045e340a0979f379b86d794b6563ac5",
        "zombie/characters/IsoGameCharacter.class" to "5d10d108bb5980fe625a5e46e1618c8a662c503800ea887e47d17de0227d29d6",
        "zombie/iso/IsoMovingObject.class" to "5c48b89651bb18af44c0ffb227776240a88f4652ac6dafdbd6c4d092c959bf9a",
        "zombie/iso/IsoObject.class" to "1a2092b2290a4ef8b85506a6d56fe80ebb6625b56ce3966274a924b77c18eb26",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }

    private val readMethod = LuaCaptureFacts::class.java.getMethod("match", Any::class.java, Any::class.java)
    private val checkMethod = LuaCaptureFacts::class.java.getMethod("apiMatches", Any::class.java)
    // Only immutable class metadata is retained, never a key or captured value.
    private val identityKeyTypes = if (!SUPPORTED) emptySet() else
        listOf(KahluaTableImpl::class.java, LuaClosure::class.java, IsoPlayer::class.java).filterTo(HashSet()) { type ->
            try {
                // Check the complete inheritance chain without invoking its methods.
                type.getMethod("hashCode").declaringClass == Any::class.java &&
                    type.getMethod("equals", Any::class.java).declaringClass == Any::class.java
            } catch (_: Exception) { false } catch (_: LinkageError) { false }
        }

    @JvmStatic @LuaMethod(name = "toolkitLuaCaptureFactsApiMatches", global = true)
    fun apiMatches(helper: Any?): Boolean = try {
        SUPPORTED && LuaFactApi.entry("toolkitLuaCaptureFactsApiMatches", checkMethod, arrayOf(helper)) &&
            LuaFactApi.canonical(helper, readMethod) &&
            LuaFactApi.plain(LuaManager.env)?.delegate?.get("toolkitLuaCaptureFactsMatch") === helper
    } catch (_: Exception) { false } catch (_: AssertionError) { false }

    @JvmStatic @LuaMethod(name = "toolkitLuaCaptureFactsMatch", global = true)
    fun match(callback: Any?, recipe: Any?): Boolean? = try {
        if (!SUPPORTED || !LuaFactApi.entry("toolkitLuaCaptureFactsMatch", readMethod, arrayOf(callback, recipe))) null
        else {
            // Parse every nested schema before observing any capture. A false predicate
            // must never hide a malformed/unsupported sibling or nested recipe.
            val parser = Parser()
            val roots = LuaFactApi.plain(recipe)?.takeIf { it.delegate.containsKey("roots") }
            if (roots != null) matchRoots(callback, roots, parser)
            else parser.recipe(recipe, 0)?.let { observe(callback, it, Observation(), 0) }
        }
    } catch (_: Exception) { null } catch (_: AssertionError) { null }

    private fun matchRoots(callbacks: Any?, group: KahluaTableImpl, parser: Parser): Boolean? {
        if (group.delegate.size != 1) return null
        val roots = parser.sequence(ownStringValue(group, "roots"), MAX_ROOTS) ?: return null
        val inputs = parser.sequence(callbacks, MAX_ROOTS) ?: return null
        if (roots.size != inputs.size || roots.size < 2) return null
        val recipes = roots.map { parser.recipe(it, 0) ?: return null }
        val context = Observation()
        var result = true
        for (index in inputs.indices) {
            val fact = observe(inputs[index], recipes[index], context, 0) ?: return null
            result = result && fact
        }
        // A grouped observation describes predicates on shared storage. If
        // its relationship fails, a false state predicate is not established.
        return if (context.cellMismatch) null else result
    }

    private class Recipe(val hash: String, val parameters: Int, val upvalues: Int, val vararg: Boolean, val rules: List<Rule>)
    private class Rule(val slot: Int, val predicate: Predicate, val binding: String?, val cell: String?)
    private class Observation {
        val active = IdentityHashMap<LuaClosure, Boolean>()
        val values = HashMap<String, Any>()
        val cells = HashMap<String, UpValue>()
        var cellMismatch = false
            private set
        fun bind(name: String?, value: Any?): Boolean? {
            if (name == null) return true
            if (value == null || value is String || value is Number || value is Boolean || value is Char) return null
            val previous = values[name]
            if (previous != null) return previous === value
            values[name] = value
            return true
        }
        fun cell(name: String?, value: UpValue): Boolean {
            if (name == null) return true
            val previous = cells[name]
            if (previous != null) {
                if (previous === value) return true
                cellMismatch = true
                return false
            }
            cells[name] = value
            return true
        }
    }
    private sealed class Predicate {
        object Cell : Predicate()
        object Empty : Predicate()
        class Absent(val key: Any) : Predicate()
        class Identity(val value: Any) : Predicate()
        class Closure(val recipe: Recipe) : Predicate()
        class Field(val key: String, val predicate: Predicate) : Predicate()
    }

    // These are format guards for untrusted plain data, not runtime eligibility limits.
    private const val MAX_DEPTH = 16
    private const val MAX_NODES = 1024
    private const val MAX_CAPTURES = 256
    private const val MAX_ROOTS = 32
    private fun ownStringValue(table: KahluaTableImpl, key: String): Any? {
        // Map.get can reorder an access-order LinkedHashMap. String equality
        // against a String entry key also avoids arbitrary foreign key methods.
        for (entry in table.delegate.entries) if (entry.key is String && key == entry.key) return entry.value
        return null
    }
    private class Parser {
        private val active = IdentityHashMap<KahluaTableImpl, Boolean>()
        private var nodes = 0
        private fun enter(value: Any?, depth: Int): KahluaTableImpl? {
            if (depth > MAX_DEPTH || ++nodes > MAX_NODES) return null
            val table = LuaFactApi.plain(value) ?: return null
            return if (active.put(table, true) == null) table else null
        }
        private fun keys(table: KahluaTableImpl, expected: Set<String>): Boolean =
            table.delegate.size == expected.size && table.delegate.keys.all { it is String && it in expected }
        private fun integer(value: Any?, maximum: Int): Int? {
            if (value !is Double || !value.isFinite() || value < 0 || value > maximum || value != value.toInt().toDouble()) return null
            return value.toInt()
        }
        fun sequence(value: Any?, maximum: Int): Array<Any?>? {
            val table = LuaFactApi.plain(value) ?: return null
            val size = table.delegate.size
            if (size > maximum) return null
            val ordered = arrayOfNulls<Any>(size)
            for ((key, entry) in table.delegate) {
                val index = integer(key, size) ?: return null
                if (index == 0) return null
                ordered[index - 1] = entry
            }
            return ordered
        }
        fun recipe(value: Any?, depth: Int): Recipe? {
            val table = enter(value, depth) ?: return null
            try {
                val fields = setOf("fingerprint", "parameters", "upvalues", "captures")
                val hasVararg = table.delegate.containsKey("vararg")
                if (!keys(table, fields + if (hasVararg) setOf("vararg") else emptySet())) return null
                val vararg = if (hasVararg) ownStringValue(table, "vararg") as? Boolean ?: return null else false
                val hash = ownStringValue(table, "fingerprint") as? String ?: return null
                if (hash.length != 64 || hash.any { it !in '0'..'9' && it !in 'a'..'f' }) return null
                val parameters = integer(ownStringValue(table, "parameters"), 255) ?: return null
                val upvalues = integer(ownStringValue(table, "upvalues"), MAX_CAPTURES) ?: return null
                val captures = enter(ownStringValue(table, "captures"), depth + 1) ?: return null
                try {
                    val count = captures.delegate.size
                    if (count > MAX_CAPTURES || captures.delegate.keys.any {
                        val index = integer(it, count)
                        index == null || index == 0
                    }) return null
                    val rules = ArrayList<Rule>()
                    for (entry in captures.delegate.entries) {
                        val rule = enter(entry.value, depth + 2) ?: return null
                        try {
                            if (rule.delegate.size !in 2..6) return null
                            val slot = integer(ownStringValue(rule, "slot"), MAX_CAPTURES - 1) ?: return null
                            if (slot >= upvalues) return null
                            fun label(key: String): String? {
                                val value = ownStringValue(rule, key) as? String ?: return null
                                return value.takeIf { it.length in 1..64 && it.all { c -> c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c == '_' || c == '-' } }
                            }
                            val binding = if (rule.delegate.containsKey("bind")) label("bind") ?: return null else null
                            val cell = if (rule.delegate.containsKey("cell")) label("cell") ?: return null else null
                            val test = predicate(rule, depth + 2, true) ?: return null
                            if (test === Predicate.Cell && (cell == null || binding != null)) return null
                            rules.add(Rule(slot, test, binding, cell))
                        } finally { active.remove(rule) }
                    }
                    return Recipe(hash, parameters, upvalues, vararg, rules)
                } finally { active.remove(captures) }
            } finally { active.remove(table) }
        }
        private fun predicate(table: KahluaTableImpl, depth: Int, slot: Boolean): Predicate? {
            if (table.delegate.size !in (if (slot) 2..6 else 1..3)) return null
            val test = ownStringValue(table, "test") as? String ?: return null
            val base = (if (slot) setOf("slot", "test") else setOf("test")) +
                (if (slot && table.delegate.containsKey("bind")) setOf("bind") else emptySet()) +
                (if (slot && table.delegate.containsKey("cell")) setOf("cell") else emptySet())
            return when (test) {
                "cell" -> if (slot && keys(table, base)) Predicate.Cell else null
                "empty-table" -> if (keys(table, base)) Predicate.Empty else null
                "absent-entry" -> {
                    val key = ownStringValue(table, "key")
                    val fields = base + "key"
                    if (!safeKey(key)) null
                    else if (keys(table, fields)) Predicate.Absent(key!!)
                    else if (keys(table, fields + "keyKind") && "player" == ownStringValue(table, "keyKind") &&
                        key?.javaClass == IsoPlayer::class.java) Predicate.Absent(key)
                    else null
                }
                "identity" -> {
                    val value = ownStringValue(table, "value")
                    // This predicate proves an opaque alias. Scalar equality has
                    // different semantics and is deliberately outside this format.
                    if (keys(table, base + "value") && value != null && value !is String &&
                        value !is Number && value !is Boolean && value !is Char) Predicate.Identity(value) else null
                }
                "closure" -> if (keys(table, base + "recipe")) {
                    recipe(ownStringValue(table, "recipe"), depth + 1)?.let { Predicate.Closure(it) }
                } else null
                "field" -> {
                    val key = ownStringValue(table, "key") as? String
                    if (!keys(table, base + setOf("key", "predicate")) || key == null || key.length > 16384) null
                    else {
                        val nested = enter(ownStringValue(table, "predicate"), depth + 1) ?: return null
                        try { predicate(nested, depth + 1, false)?.let { Predicate.Field(key, it) } }
                        finally { active.remove(nested) }
                    }
                }
                else -> null
            }
        }
    }

    /** Exact identity-hash classes and final scalars only; no foreign hashCode/equals. */
    private fun safeKey(value: Any?): Boolean {
        val type = value?.javaClass ?: return false
        return when (type) {
            String::class.java, Boolean::class.javaObjectType -> true
            Double::class.javaObjectType -> (value as Double).isFinite()
            else -> type in identityKeyTypes
        }
    }

    private fun observe(value: Any?, recipe: Recipe, context: Observation, depth: Int): Boolean? {
        if (depth > MAX_DEPTH || value?.javaClass != LuaClosure::class.java) return null
        val closure = value as LuaClosure
        if (closure.env !== LuaManager.env || context.active.put(closure, true) != null) return null
        try {
            val p = closure.prototype
            if (p.numParams != recipe.parameters || p.isVararg != recipe.vararg || p.numUpvalues != recipe.upvalues ||
                closure.upvalues.size != recipe.upvalues || closure.upvalues.any { it == null } ||
                p.maxStacksize !in 1..255 || p.code.size !in 1..65536 || p.constants.size > 4096 ||
                p.prototypes.size > 256) return null
            var textSize = 0
            for (constant in p.constants) when (constant) {
                null, is Boolean, is Double -> Unit
                is String -> {
                    if (constant.length > 16384) return null
                    textSize += constant.length
                    if (textSize > 1048576) return null
                }
                else -> return null
            }
            if (LuaPrototypeFingerprint.tree(p) != recipe.hash) return null
            var result = true
            var unknown = false
            for (rule in recipe.rules) {
                val cell = closure.upvalues[rule.slot]
                if (!context.cell(rule.cell, cell)) result = false
                if (rule.predicate === Predicate.Cell) continue
                val value = cell.getValue()
                val bound = context.bind(rule.binding, value)
                val fact = predicate(value, rule.predicate, context, depth)
                if (bound == null || fact == null) unknown = true
                if (bound == false || fact == false) result = false
            }
            return if (unknown) null else result
        } finally { context.active.remove(closure) }
    }

    private fun predicate(value: Any?, predicate: Predicate, context: Observation, depth: Int): Boolean? = when (predicate) {
        Predicate.Cell -> null // A cell-only rule is consumed before reading its value.
        Predicate.Empty -> LuaFactApi.plain(value)?.delegate?.isEmpty()
        is Predicate.Absent -> LuaFactApi.plain(value)?.let { !it.delegate.containsKey(predicate.key) }
        is Predicate.Identity -> value === predicate.value
        is Predicate.Closure -> observe(value, predicate.recipe, context, depth + 1)
        is Predicate.Field -> {
            val table = LuaFactApi.plain(value)
            if (table == null || depth >= MAX_DEPTH) null
            else {
                val field = ownStringValue(table, predicate.key)
                if (field == null) null else predicate(field, predicate.predicate, context, depth + 1)
            }
        }
    }
}
