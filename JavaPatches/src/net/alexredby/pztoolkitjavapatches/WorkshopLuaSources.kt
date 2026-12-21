package net.alexredby.pztoolkitjavapatches

import java.io.IOException
import java.io.Reader
import java.nio.file.Files
import java.nio.file.Path
import java.security.MessageDigest
import java.util.HexFormat
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Scope
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Source
import zombie.ZomboidFileSystem
import zombie.gameStates.ChooseGameInfo

/** Only the active version directory can supply one of the reviewed Workshop scripts. */
object WorkshopLuaSources {
    @JvmField val SUPPORTED = CompilerLoadScope.SUPPORTED
    @JvmField
    val LOADING =
        CompilerLoadScope(128 * 1024, ::revalidate, ::transform) { source ->
            val label =
                when (source.target()) {
                    VehicleSalvageSandbox.TARGET -> "VRO salvage sandbox"
                    else -> "WashFix " + source.target().substringAfterLast('/')
                }
            "[PZToolkitJavaPatches] $label compiler input corrected"
        }

    @JvmStatic
    fun begin(file: String?, supported: Boolean): Scope? =
        LOADING.begin(if (supported && file != null) candidate(file) else null)

    @JvmStatic fun end(previous: Scope?) = LOADING.end(previous)

    @JvmStatic
    fun compilerInput(reader: Reader, name: String?, supported: Boolean): Reader =
        LOADING.compilerInput(reader, name, supported)

    private fun candidate(file: String): Source? {
        val path = file.replace('\\', '/')
        val target =
            when {
                path == VehicleSalvageSandbox.TARGET ||
                    path.endsWith("/" + VehicleSalvageSandbox.TARGET) ->
                    VehicleSalvageSandbox.TARGET
                path == WashFixSource.WASHING || path.endsWith("/" + WashFixSource.WASHING) ->
                    WashFixSource.WASHING
                path == WashFixSource.BANDAGES || path.endsWith("/" + WashFixSource.BANDAGES) ->
                    WashFixSource.BANDAGES
                else -> return null
            }
        val modId =
            if (target == VehicleSalvageSandbox.TARGET) VehicleSalvageSandbox.MOD_ID
            else WashFixSource.MOD_ID
        return try {
            val files = ZomboidFileSystem.instance
            if (files.ignoreActiveFileMap.get() == true || !files.modIDs.contains(modId))
                return null
            val version = ChooseGameInfo.getModDetails(modId)?.versionDir ?: return null
            val provider = Path.of(version).resolve(target).toRealPath()
            val resolved = files.getString(path)
            if (
                Files.isRegularFile(provider) &&
                    Files.isSameFile(provider, Path.of(files.getString(target))) &&
                    Files.isSameFile(provider, Path.of(resolved))
            )
                Source(target, resolved, provider)
            else null
        } catch (_: IOException) {
            null
        } catch (_: RuntimeException) {
            null
        }
    }

    private fun revalidate(source: Source): Boolean {
        val current = candidate(source.resolved()) ?: return false
        if (current.target() != source.target() || current.provider() != source.provider())
            return false
        return try {
            Files.isSameFile(source.provider(), Path.of(source.resolved()))
        } catch (_: IOException) {
            false
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun transform(source: Source, text: String): String =
        when (val target = source.target()) {
            VehicleSalvageSandbox.TARGET -> VehicleSalvageSandbox.transformSource(text) ?: text
            else -> WashFixSource.transformSource(target, text)
        }
}

/** Preserve the original instance on a miss so the loader replays the original Reader. */
internal fun reviewedWorkshopEdit(
    text: String,
    input: String,
    output: String,
    edit: (String) -> String?,
): String {
    fun digest(source: String) =
        HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(source.toByteArray()))
    if (digest(text) != input) return text
    val changed = edit(text) ?: return text
    return if (digest(changed) == output) changed else text
}
