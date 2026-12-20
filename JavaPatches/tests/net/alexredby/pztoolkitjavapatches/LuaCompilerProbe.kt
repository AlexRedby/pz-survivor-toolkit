package net.alexredby.pztoolkitjavapatches

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.StringReader
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.ChunkOrigin
import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.LuaManager

/** Compile through the same Reader entry that LuaManager calls for game files. */
internal object LuaCompilerProbe {
    @JvmStatic
    @Throws(IOException::class)
    fun compile(source: String, name: String, env: KahluaTable) =
        // On 42.23 the three-argument overload bypasses the patched entry entirely.
        LuaCompiler.loadis(StringReader(source), name, env, ChunkOrigin.NONE)

    @JvmStatic
    @Throws(IOException::class)
    fun dump(source: String, name: String): ByteArray {
        val closure = compile(source, name, LuaManager.env)
        return ByteArrayOutputStream().apply { closure.prototype.dump(this) }.toByteArray()
    }
}
