package net.alexredby.pztoolkitjavapatches

import java.lang.reflect.Method
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.vm.LuaClosure
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer

/** A fresh negative fact about the selected WPANC capture, never an event/edit certificate. */
object QueueHandEventFacts {
    @JvmField internal val SUPPORTED = LuaFactApi.SUPPORTED && arrayOf(
        "zombie/characters/IsoPlayer.class" to "a0eac6432d3d8a434e27d447f43e4ebf6045e340a0979f379b86d794b6563ac5",
        "zombie/characters/IsoGameCharacter.class" to "5d10d108bb5980fe625a5e46e1618c8a662c503800ea887e47d17de0227d29d6",
        "zombie/iso/IsoMovingObject.class" to "5c48b89651bb18af44c0ffb227776240a88f4652ac6dafdbd6c4d092c959bf9a",
        "zombie/iso/IsoObject.class" to "1a2092b2290a4ef8b85506a6d56fe80ebb6625b56ce3966274a924b77c18eb26",
        "se/krka/kahlua/vm/UpValue.class" to "505d77406e1d50884bec438e37afd1ec0a37f4431b649744a96add479a897745",
        "se/krka/kahlua/vm/Prototype.class" to "39f1ccecc16a616978e64ecc349592c21f313ad4008a24de3748eb0a82ba402d",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }

    // Native compiler output from the selected R5_AimState.lua. The source creation
    // sites bind primary/secondary slot 3 and markUpdated slot 0 to root register 9.
    internal const val PRIMARY = "120f5a9ca69ede731c33fab5f38d2a46f5c6d9aa2c92b198eeb2a9346e83698a"
    internal const val SECONDARY = "1790ecf60c6036ad702cfc9f0c4a08f5cf510d97128d26b3a804f7d5520465c8"
    internal const val UPDATED = "e61143b702c849ba70423e19d4397d280381b9efaca325c735e11b5a995b5922"
    private val readMethod = QueueHandEventFacts::class.java.getMethod("trackingAbsent", Any::class.java, Any::class.java, Any::class.java, Any::class.java)
    private val checkMethod = QueueHandEventFacts::class.java.getMethod("apiMatches", Any::class.java)
    private fun plain(value: Any?): KahluaTableImpl? = LuaFactApi.plain(value)
    private fun canonical(function: Any?, method: Method): Boolean = SUPPORTED && LuaFactApi.canonical(function, method)
    private fun entry(name: String, method: Method, args: Array<Any?>): Boolean =
        SUPPORTED && LuaFactApi.entry(name, method, args)
    @JvmStatic @LuaMethod(name = "toolkitArcheryTrackingApiMatches", global = true)
    fun apiMatches(function: Any?): Boolean = try {
        entry("toolkitArcheryTrackingApiMatches", checkMethod, arrayOf(function))
            && canonical(function, readMethod)
            && plain(LuaManager.env)?.delegate?.get("toolkitArcheryTrackingAbsent") === function
    } catch (_: Exception) { false } catch (_: AssertionError) { false }

    @JvmStatic @LuaMethod(name = "toolkitArcheryTrackingAbsent", global = true)
    fun trackingAbsent(actor: Any?, primary: Any?, secondary: Any?, updated: Any?): Boolean? = try {
        if (actor?.javaClass != IsoPlayer::class.java || (primary as? LuaClosure)?.env !== LuaManager.env ||
            !entry("toolkitArcheryTrackingAbsent", readMethod, arrayOf(actor, primary, secondary, updated))) null
        else read(actor, primary, secondary, updated, SUPPORTED, true)
    } catch (_: Exception) { null } catch (_: AssertionError) { null }

    private fun closure(value: Any?, hash: String, upvalues: Int): LuaClosure? {
        val closure = value as? LuaClosure ?: return null
        val p = closure.prototype
        // Bound before hashing; do not cache proof of publicly mutable prototype arrays.
        if (p.numParams != 2 || p.isVararg || p.numUpvalues != upvalues || closure.upvalues.size != upvalues
            || p.prototypes.isNotEmpty() || p.code.size !in 1..512 || p.constants.size > 64
            || p.constants.any { it is String && it.length > 256 }
            || LuaPrototypeFingerprint.leaf(p) != hash) return null
        return closure
    }
    /** Test-only plain key seam; this cannot admit a table through the production Lua API. */
    internal fun readTestKey(key: KahluaTableImpl, primary: Any?, secondary: Any?, updated: Any?, supported: Boolean, owner: Boolean): Boolean? =
        if (plain(key) == null) null else read(key, primary, secondary, updated, supported, owner)

    private fun read(key: Any?, primary: Any?, secondary: Any?, updated: Any?, supported: Boolean, owner: Boolean): Boolean? = try {
        if (!supported || !owner || key == null) null else {
            val p = closure(primary, PRIMARY, 8)
            val s = closure(secondary, SECONDARY, 6)
            val u = closure(updated, UPDATED, 2)
            if (p == null || s == null || u == null || p.env !== s.env || p.env !== u.env) null else {
                val capture = p.upvalues[3]
                if (capture == null || capture !== s.upvalues[3] || capture !== u.upvalues[0]) null else {
                    // clearTracking replaces the table in this cell. Always read the live cell;
                    // never retain its table, actor value, or a previous negative observation.
                    val tracking = plain(capture.getValue())
                    if (tracking == null) null else !tracking.delegate.containsKey(key)
                }
            }
        }
    } catch (_: Exception) { null } catch (_: AssertionError) { null }
}
