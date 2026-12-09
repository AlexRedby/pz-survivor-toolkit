package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import java.security.MessageDigest
import java.util.HexFormat
import zombie.Lua.LuaManager
import zombie.ZomboidFileSystem

/** Recheck the active map and resolved files before applying a stock-map correction. */
internal object StockMapSources {
    fun matches(sources: List<Pair<String, String>>, diagnostic: String): Boolean {
        val maps = LuaManager.GlobalObject.getLotDirectories()
        if (maps.size != 1 || maps[0] != "Muldraugh, KY") return false
        return try {
            sources.all { (file, expected) ->
                val resolved = ZomboidFileSystem.instance.getString(file)
                val bytes = Files.readAllBytes(Path.of(resolved))
                val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
                HexFormat.of().formatHex(digest) == expected
            }
        } catch (error: Exception) {
            System.err.println("[PZToolkitJavaPatches] $diagnostic: $error")
            false
        }
    }
}
