package net.alexredby.pztoolkitjavapatches

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.StringReader
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.ChunkOrigin
import zombie.Lua.LuaManager

/** Compile through the same Reader entry that LuaManager calls for game files. */
internal object LuaCompilerProbe {
    @JvmStatic
    @Throws(IOException::class)
    fun dump(source: String, name: String): ByteArray {
        // On 42.23 the three-argument overload bypasses the patched entry entirely.
        val closure = LuaCompiler.loadis(StringReader(source), name, LuaManager.env, ChunkOrigin.NONE)
        return ByteArrayOutputStream().apply { closure.prototype.dump(this) }.toByteArray()
    }
}
