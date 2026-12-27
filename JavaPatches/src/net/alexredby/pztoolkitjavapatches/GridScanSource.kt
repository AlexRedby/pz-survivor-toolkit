package net.alexredby.pztoolkitjavapatches

import java.io.IOException
import java.io.Reader
import java.nio.file.Files
import java.nio.file.Path
import java.security.MessageDigest
import java.security.NoSuchAlgorithmException
import java.util.HexFormat
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Scope
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Source
import net.alexredby.pztoolkitjavapatches.performance.GridScan
import se.krka.kahlua.integration.annotations.LuaMethod
import zombie.Lua.LuaManager
import zombie.ZomboidFileSystem
import zombie.gameStates.ChooseGameInfo
import zombie.iso.IsoGridSquare
import zombie.network.GameServer

/** Preserve each private closure, event position and source line. Workshop files stay untouched. */
internal object GridScanSource {
    private val supported = CompilerLoadScope.SUPPORTED && GridScan.SUPPORTED
    private val load =
        CompilerLoadScope(
            128 * 1024,
            ::revalidate,
            { source, text -> Target.match(source.target())?.transform(text) ?: text },
            { "[PZToolkitJavaPatches] Grid scan filter active" },
        )

    enum class Target(
        val mod: String,
        val path: String,
        private val inputHash: String,
        private val outputHash: String,
    ) {
        PUMP(
            "GasPumpIndicator",
            "media/lua/client/GasPumpIndicator.lua",
            "d1479adf644b288f08bc4c372b37c97521fda560cd958bee92415773a77f7bf4",
            "23c2e84721b83c60ed7ff403d82ac2126388c0fc4fed4f031a65155db142e870",
        ),
        GENERATOR(
            "BetterGeneratorInfo",
            "media/lua/client/BGI/BGI_PowerRange.lua",
            "60cfdb75637e079d6aa1790396fa0c31ea2a7a8069d34860a40995f6f0a5329c",
            "5ae336b44a0a28d9cb51dbddd79c88a55c7318d1d38474bc769fd4b133e4e68a",
        ),
        WATER(
            "PlumbedSinkMainsFix",
            "media/lua/shared/PlumbedSinkMainsFix.lua",
            "a8069d81487a1cae942a420362cd427edae08ed0d6c446d82650464fc62e0f56",
            "6f4daecc3369aec38f00d249a449f04f09619f6815135ba0035bd273a9db24ed",
        );

        private val suffix = "/$path"

        companion object {
            fun match(path: String): Target? {
                for (index in entries.indices) {
                    val target = entries[index]
                    if (path == target.path || path.endsWith(target.suffix)) return target
                }
                return null
            }
        }

        fun transform(text: String?): String? {
            if (text == null || sha256(text) != inputHash) return text
            val result =
                when (this) {
                    PUMP ->
                        text
                            .replace(
                                "local function onLoadGridsquare(square)",
                                "local emptyPump, pumpSquares = toolkitEmptyPumpSquare, toolkitPumpSquares; " +
                                    "local function onLoadGridsquare(square)",
                            )
                            .replace(
                                "    registerSquare(square)\nend",
                                "    if not (emptyPump and emptyPump(square)) then registerSquare(square) end\nend",
                            )
                            .replace(
                                "    for dx = -SCAN_RADIUS, SCAN_RADIUS do",
                                "    local hits = pumpSquares and pumpSquares(cell, px, py, pz); " +
                                    "if hits then for i = 0, hits:size() - 1 do registerSquare(hits:get(i)) end; return end; " +
                                    "for dx = -SCAN_RADIUS, SCAN_RADIUS do",
                            )
                    GENERATOR ->
                        text
                            .replace(
                                "Events.LoadGridsquare.Add(function(sq)",
                                "local emptyGen = toolkitEmptyGeneratorSquare; Events.LoadGridsquare.Add(function(sq)",
                            )
                            .replace(
                                "    local objs = sq:getObjects(); if not objs then return end\r\n    local any = false",
                                "    if emptyGen and emptyGen(sq, instanceof) then return end; " +
                                    "local objs = sq:getObjects(); if not objs then return end\r\n    local any = false",
                            )
                    WATER ->
                        text
                            .replace(
                                "end\n\n-- Diagnostics, off by default.",
                                "end; local stockPlumbed, emptyData = M.isPlumbed, toolkitEmptyModDataSquare\n\n" +
                                    "-- Diagnostics, off by default.",
                            )
                            .replace(
                                "\tlocal objects = square:getObjects()\n\tfor i = 0, objects:size() - 1 do",
                                "\tif emptyData and not M.debug and M.isPlumbed == stockPlumbed and emptyData(square) then return end; " +
                                    "local objects = square:getObjects()\n\tfor i = 0, objects:size() - 1 do",
                            )
                }
            return if (sha256(result) == outputHash) result else text
        }

        private fun trusted(name: String, method: String, vararg args: Class<*>): Boolean =
            LuaFactApi.canonical(
                LuaManager.env.rawget(name),
                GridScanLua::class.java.getMethod(method, *args),
            )

        fun ready(): Boolean =
            when (this) {
                PUMP ->
                    trusted("toolkitEmptyPumpSquare", "emptyPump", Any::class.java) &&
                        trusted(
                            "toolkitPumpSquares",
                            "pumpSquares",
                            Any::class.java,
                            Any::class.java,
                            Any::class.java,
                            Any::class.java,
                        )
                GENERATOR ->
                    trusted(
                        "toolkitEmptyGeneratorSquare",
                        "emptyGenerators",
                        Any::class.java,
                        Any::class.java,
                    )
                WATER -> trusted("toolkitEmptyModDataSquare", "emptyModData", Any::class.java)
            }
    }

    private fun sha256(text: String): String =
        try {
            HexFormat.of()
                .formatHex(MessageDigest.getInstance("SHA-256").digest(text.toByteArray()))
        } catch (impossible: NoSuchAlgorithmException) {
            throw AssertionError(impossible)
        }

    fun ownsSource(file: String?): Boolean = candidate(file) != null

    private fun candidate(file: String?): Source? {
        if (!supported || file == null || !file.endsWith(".lua") || GameServer.server) return null
        val normalized = file.replace('\\', '/')
        val target = Target.match(normalized) ?: return null
        try {
            val files = ZomboidFileSystem.instance
            if (
                files.ignoreActiveFileMap.get() == true ||
                    target.mod !in files.getModIDs() ||
                    "PZToolkitJavaPatches" !in files.getModIDs()
            )
                return null
            val versionDir =
                ChooseGameInfo.getModDetails(target.mod)?.getVersionDir() ?: return null
            val provider = Path.of(versionDir).resolve(target.path).toRealPath()
            val resolved = files.getString(normalized)
            if (
                Files.isRegularFile(provider) &&
                    Files.isSameFile(provider, Path.of(files.getString(target.path))) &&
                    Files.isSameFile(provider, Path.of(resolved)) &&
                    target.ready()
            )
                return Source(target.path, resolved, provider)
        } catch (_: ReflectiveOperationException) {
            // Missing, shadowed or unverified inputs keep their original compiler reader.
        } catch (_: IOException) {} catch (_: RuntimeException) {}
        return null
    }

    private fun revalidate(source: Source): Boolean {
        val current = candidate(source.resolved()) ?: return false
        return current.target() == source.target() && current.provider() == source.provider()
    }

    @JvmStatic fun begin(file: String?): Scope? = load.begin(candidate(file))

    @JvmStatic fun end(previous: Scope?) = load.end(previous)

    @JvmStatic
    fun input(reader: Reader?, name: String?): Reader? = load.compilerInput(reader, name, supported)
}

// ZombieBuddy exposes global Lua methods from the mod's declared package only.
internal object GridScanLua {
    @JvmStatic
    @LuaMethod(name = "toolkitEmptyPumpSquare", global = true)
    fun emptyPump(value: Any?): Boolean = GridScan.emptyPump(value)

    @JvmStatic
    @LuaMethod(name = "toolkitPumpSquares", global = true)
    fun pumpSquares(value: Any?, x: Any?, y: Any?, z: Any?): ArrayList<IsoGridSquare>? =
        GridScan.pumpSquares(value, x, y, z)

    @JvmStatic
    @LuaMethod(name = "toolkitEmptyGeneratorSquare", global = true)
    fun emptyGenerators(value: Any?, instanceOf: Any?): Boolean =
        GridScan.emptyGenerators(value, instanceOf)

    @JvmStatic
    @LuaMethod(name = "toolkitEmptyModDataSquare", global = true)
    fun emptyModData(value: Any?): Boolean = GridScan.emptyModData(value)
}
