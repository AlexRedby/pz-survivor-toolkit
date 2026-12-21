package net.alexredby.pztoolkitjavapatches

import java.io.IOException
import java.io.Reader
import java.io.StringReader
import java.nio.file.Files
import java.nio.file.Path
import java.util.Locale
import java.util.concurrent.atomic.AtomicReference
import me.zed_0xff.zombie_buddy.PatchEngine
import se.krka.kahlua.converter.KahluaConverterManager
import se.krka.kahlua.integration.LuaCaller
import se.krka.kahlua.j2se.J2SEPlatform
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.JavaFunction
import se.krka.kahlua.vm.KahluaThread
import zombie.Lua.LuaManager
import zombie.ZomboidFileSystem
import zombie.gameStates.ChooseGameInfo

/** Uses the installed, explicitly selected upstream mod without editing its files. */
object VehicleSalvageSandboxChecks {
    private const val TARGET = VehicleSalvageSandbox.TARGET
    private const val MOD_ID = VehicleSalvageSandbox.MOD_ID
    private const val NAME = "VRO_SalvageSandbox.lua"
    private val key = TARGET.lowercase(Locale.ROOT)

    private fun ensure(value: Boolean, message: String) {
        if (!value) throw AssertionError(message)
    }

    private fun scope() = WorkshopLuaSources.LOADING.current()

    private fun lua(source: String): Any? =
        LuaManager.thread.call(
            LuaCompiler.loadstring(source, "vehicle-salvage-check", LuaManager.env),
            emptyArray<Any>(),
        )

    private fun helpers(original: String, fixed: String) {
        lua(
            "VRO=nil; SandboxVars=nil\n" +
                fixed +
                "\n" +
                """
                assert(VRO.IsFullVehicleSalvagingEnabled()==true); assert(VRO.GetSalvageTime('VRO_SalvageTime_Doors',600)==600)
                SandboxVars={VSO_EnableFullVehicleSalvaging=false,VRO_EnableFullVehicleSalvaging=true,VRO={EnableFullVehicleSalvaging=true}}
                assert(VRO.IsFullVehicleSalvagingEnabled()==false)
                SandboxVars.VSO_EnableFullVehicleSalvaging=true;SandboxVars.VRO_EnableFullVehicleSalvaging=false;assert(VRO.IsFullVehicleSalvagingEnabled()==true)
                SandboxVars.VSO_EnableFullVehicleSalvaging='true';assert(VRO.IsFullVehicleSalvagingEnabled()==false)
                SandboxVars={VSO_SalvageTime_Doors=120.9,VRO_SalvageTime_Doors=777,VRO={SalvageTime_Doors=888}}
                assert(VRO.GetSalvageTime('VRO_SalvageTime_Doors',600)==120)
                assert(SandboxVars.VRO_SalvageTime_Doors==777 and SandboxVars.VRO.SalvageTime_Doors==888)
                for _,invalid in ipairs({false,'broken',0,-1,0.9,{}}) do SandboxVars.VSO_SalvageTime_Doors=invalid;assert(VRO.GetSalvageTime('VRO_SalvageTime_Doors',600)==600) end
                SandboxVars.VSO_SalvageTime_Doors='1.9';assert(VRO.GetSalvageTime('VRO_SalvageTime_Doors',600)==1)
                assert(VRO.GetSalvageTime(nil,'12.7')==12.7);assert(VRO.GetSalvageTime(nil,'broken')==100)
                SandboxVars={VSO_Custom=120,Custom=234,VRO_Custom=345};assert(VRO.GetSalvageTime('Custom',600)==234);assert(VRO.GetSalvageTime('VRO_Custom',600)==345)
                SandboxVars={VSO_SalvageTime_Doors=120};assert(VRO.GetSalvageTime('VRO_SalvageTime_Doors',600)==120);assert(SandboxVars.VRO_SalvageTime_Doors==nil and SandboxVars.VRO==nil)
                """
                    .trimIndent(),
        )
        // Every legacy/default case must preserve native upstream results exactly.
        val legacyOptions =
            listOf(
                "nil",
                "{}",
                "{VRO_EnableFullVehicleSalvaging=false}",
                "{VRO={EnableFullVehicleSalvaging=false}}",
                "{VRO_EnableFullVehicleSalvaging=true,VRO={EnableFullVehicleSalvaging=false}}",
                "{VRO_SalvageTime_Doors='13.8'}",
                "{VRO={SalvageTime_Doors='14.9'}}",
                "{VRO_SalvageTime_Doors=false,VRO={SalvageTime_Doors=99}}",
                "{VRO_SalvageTime_Doors=0}",
                "{VRO_SalvageTime_Doors='bad'}",
            )
        for (vars in legacyOptions) {
            val tail =
                "\nreturn tostring(VRO.IsFullVehicleSalvagingEnabled())..'|'.." +
                    "tostring(VRO.GetSalvageTime('VRO_SalvageTime_Doors',600))"
            val before = lua("VRO=nil;SandboxVars=$vars\n$original$tail")
            val after = lua("VRO=nil;SandboxVars=$vars\n$fixed$tail")
            ensure(before != null && before == after, "legacy/default semantics changed: $vars")
        }
    }

    private fun events(helper: String, handler: String, server: Boolean) {
        // Exercise every current upstream option with distinct values, detecting key mixups too.
        val assignments = StringBuilder()
        val assertions = StringBuilder()
        val options =
            Regex("""recipe\s*=\s*"([^"]+)"\s*,\s*var\s*=\s*"(?:VRO|VSO)_(SalvageTime_[^"]+)"""")
                .findAll(handler)
        var value = 120
        for (option in options) {
            assignments
                .append("SandboxVars.VSO_")
                .append(option.groupValues[2])
                .append('=')
                .append(value)
                .append(';')
            assertions
                .append("assert(times['")
                .append(option.groupValues[1])
                .append("']==")
                .append(value++)
                .append(");")
        }
        ensure(value > 120, "upstream handler has no recognized salvage option declarations")
        // Real upstream registration and callbacks; only game services are narrow Lua doubles.
        lua(
            "VRO=nil;SandboxVars={};local server=$server\n$helper\n" +
                """
                local callbacks={}
                local function event(name) return {Add=function(callback) callbacks[name]=callback end} end
                Events={OnInitWorld=event('init'),OnGameBoot=event('boot'),OnGameStart=event('client'),OnServerStarted=event('server')}
                isServer=function() return server end
                require=function(name) if name=='VRO/Core' then return VRO end return {} end
                local times={}
                ScriptManager={instance={getCraftRecipe=function(self,name)
                    return {Load=function(self,actual,source)
                        assert(actual==name)
                        local time=source:match('time = (%d+)')
                        if time then times[name]=tonumber(time) end
                    end}
                end}}
                """
                    .trimIndent() +
                "\n$handler\n" +
                """
                assert(type(callbacks.client)=='function')
                assert((callbacks.server~=nil)==server)
                -- Values are deliberately assigned after registration: callbacks must read helpers dynamically.
                SandboxVars={VSO_SalvageTime_Doors=120.9,VRO_SalvageTime_Doors=999}
                callbacks.client();assert(times['SalvageVehicleDoors']==120)
                assert(times['SalvageVehicleTires']==600)
                SandboxVars.VSO_SalvageTime_Doors='bad';callbacks.client();assert(times['SalvageVehicleDoors']==600)
                SandboxVars.VSO_SalvageTime_Doors=nil;callbacks.client();assert(times['SalvageVehicleDoors']==999)
                if server then
                    SandboxVars.VSO_SalvageTime_Doors=121;callbacks.server();assert(times['SalvageVehicleDoors']==121)
                    SandboxVars.VSO_SalvageTime_Doors=false;callbacks.server();assert(times['SalvageVehicleDoors']==600)
                end
                """
                    .trimIndent() +
                "\nSandboxVars={}\n$assignments" +
                "callbacks.client();$assertions" +
                if (server) "SandboxVars={}\n$assignments" + "callbacks.server();$assertions"
                else "",
        )
    }

    private val bomb =
        object : Reader() {
            override fun read(buffer: CharArray, offset: Int, length: Int): Int =
                throw AssertionError("foreign input consumed")

            override fun close(): Unit = throw AssertionError("borrowed Reader closed")
        }

    private fun unchangedScope(request: String) {
        val previous = WorkshopLuaSources.begin(request, true)
        try {
            ensure(
                WorkshopLuaSources.compilerInput(bomb, NAME, true) === bomb,
                "foreign ownership accepted: $request",
            )
        } finally {
            WorkshopLuaSources.end(previous)
        }
    }

    private fun readerChecks() {
        val large = "x".repeat(128 * 1024 + 17)
        var capturedChars = 0
        val oversized =
            object : StringReader(large) {
                override fun read(buffer: CharArray, offset: Int, length: Int): Int {
                    val count = super.read(buffer, offset, length)
                    if (count > 0) capturedChars += count
                    return count
                }

                override fun close(): Unit =
                    throw AssertionError("borrowed oversized Reader closed")
            }
        var previous = WorkshopLuaSources.begin(TARGET, true)
        try {
            val replay = WorkshopLuaSources.compilerInput(oversized, NAME, true)
            ensure(capturedChars == 128 * 1024 + 1, "capture exceeded its read-ahead bound")
            ensure(replay.readText() == large, "bounded replay lost prefix/tail")
            replay.close()
        } finally {
            WorkshopLuaSources.end(previous)
        }

        val failure = IOException("fixture IO")
        val broken =
            object : Reader() {
                private var didRead = false

                override fun read(buffer: CharArray, offset: Int, length: Int): Int {
                    if (didRead) throw failure
                    didRead = true
                    buffer[offset] = 'x'
                    return 1
                }

                override fun close(): Unit = throw AssertionError("borrowed failure reader closed")
            }
        previous = WorkshopLuaSources.begin(TARGET, true)
        try {
            val replay = WorkshopLuaSources.compilerInput(broken, NAME, true)
            ensure(
                replay.read(CharArray(0), 0, 0) == 0 && replay.read() == 'x'.code,
                "failure replay order changed",
            )
            try {
                replay.read()
                throw AssertionError("IO failure swallowed")
            } catch (observed: IOException) {
                ensure(observed === failure, "IO failure identity changed")
            }
            replay.close()
        } finally {
            WorkshopLuaSources.end(previous)
        }

        var closes = 0
        val owned =
            object : StringReader("return 1") {
                override fun close() {
                    closes++
                    super.close()
                }
            }
        previous = WorkshopLuaSources.begin(TARGET, true)
        try {
            WorkshopLuaSources.compilerInput(owned, NAME, true).close()
            ensure(closes == 0, "capture closed original")
        } finally {
            WorkshopLuaSources.end(previous)
            owned.close()
        }
        ensure(closes == 1, "native owner's close count changed")
    }

    @JvmStatic
    fun main(args: Array<String>) {
        val external =
            System.getenv("PZ_VSO_SOURCE")?.takeUnless { it.isBlank() }
                ?: throw AssertionError(
                    "set PZ_VSO_SOURCE to the upstream VSO mod root containing 42/media",
                )
        val externalVersion = Path.of(external).resolve("42")
        val externalSource = externalVersion.resolve(TARGET)
        val sourceBytes = Files.readAllBytes(externalSource)
        val original = Files.readString(externalSource)
        val fixed = VehicleSalvageSandbox.transformSource(original)
        if (fixed == null || fixed === original) {
            throw AssertionError("selected upstream source differs from reviewed digest")
        }
        ensure(VehicleSalvageSandbox.transformSource(null) == null, "null source changed")
        ensure(
            VehicleSalvageSandbox.transformSource(fixed) === fixed,
            "already corrected source changed",
        )
        val changed = "$original\n"
        ensure(
            VehicleSalvageSandbox.transformSource(changed) === changed,
            "unknown input digest accepted",
        )

        val files = ZomboidFileSystem.instance
        val cache = System.getProperty("pz.test.cache")
        files.setCacheDir(cache)
        files.init()
        val root = Path.of(cache, "mods/VSO")
        val version = root.resolve("42")
        val pane = version.resolve(TARGET)
        Files.createDirectories(pane.parent)
        Files.createDirectories(root.resolve("common"))
        Files.writeString(root.resolve("common/mod.info"), "id=$MOD_ID\n")
        Files.writeString(version.resolve("mod.info"), "id=$MOD_ID\nmodversion=fixture\n")
        Files.writeString(pane, original)
        files.setModIdToDir(MOD_ID, root.toString())
        ensure(
            Path.of(ChooseGameInfo.getModDetails(MOD_ID).getVersionDir()) == version,
            "native versionDir selection changed",
        )
        files.getModIDs().add(MOD_ID)
        files.activeFileMap[key] = pane.toString()
        ensure(WorkshopLuaSources.SUPPORTED, "unsupported installed engine bytes")
        LuaManager.platform = J2SEPlatform()
        LuaManager.env = LuaManager.platform.newEnvironment()
        LuaManager.thread = KahluaThread(LuaManager.platform, LuaManager.env)
        LuaManager.thread.debugOwnerThread = Thread.currentThread()
        LuaManager.caller = LuaCaller(KahluaConverterManager())
        helpers(original, fixed)
        val handler =
            Files.readString(
                externalVersion.resolve("media/lua/shared/PartSalvageRecipeHandler.lua"),
            )
        events(fixed, handler, false)
        events(fixed, handler, true)

        ensure(
            WorkshopLuaSources.compilerInput(bomb, NAME, true) === bomb,
            "unscoped input consumed",
        )
        var previous = WorkshopLuaSources.begin(TARGET, false)
        try {
            ensure(
                WorkshopLuaSources.compilerInput(bomb, NAME, true) === bomb,
                "unsupported loader consumed",
            )
        } finally {
            WorkshopLuaSources.end(previous)
        }
        files.getModIDs().remove(MOD_ID)
        unchangedScope(TARGET)
        files.getModIDs().add(MOD_ID)
        val foreign = root.resolve("foreign").resolve(TARGET)
        Files.createDirectories(foreign.parent)
        Files.writeString(foreign, original)
        files.activeFileMap[key] = foreign.toString()
        unchangedScope(TARGET)
        unchangedScope(pane.toString())
        unchangedScope(foreign.toString())
        files.activeFileMap[key] = pane.toString()
        unchangedScope(foreign.toString())
        previous = WorkshopLuaSources.begin(TARGET, true)
        try {
            files.activeFileMap[key] = foreign.toString()
            ensure(
                WorkshopLuaSources.compilerInput(bomb, NAME, true) === bomb,
                "stale active provider accepted",
            )
            files.activeFileMap[key] = pane.toString()
            ensure(
                WorkshopLuaSources.compilerInput(bomb, NAME, true) === bomb,
                "rejected scope reused",
            )
        } finally {
            files.activeFileMap[key] = pane.toString()
            WorkshopLuaSources.end(previous)
        }
        val ignore = files.ignoreActiveFileMap.get()
        files.ignoreActiveFileMap.set(true)
        unchangedScope(TARGET)
        files.ignoreActiveFileMap.set(ignore)
        previous = WorkshopLuaSources.begin(TARGET, true)
        try {
            files.ignoreActiveFileMap.set(true)
            ensure(
                WorkshopLuaSources.compilerInput(bomb, NAME, true) === bomb,
                "changed ignore mode accepted",
            )
        } finally {
            files.ignoreActiveFileMap.set(ignore)
            WorkshopLuaSources.end(previous)
        }
        previous = WorkshopLuaSources.begin(TARGET, true)
        try {
            for (name in
                listOf("Other.lua", "/foreign/$NAME", "C:\\foreign\\$NAME", "C:/foreign\\$NAME")) {
                ensure(
                    WorkshopLuaSources.compilerInput(bomb, name, true) === bomb,
                    "foreign compiler label accepted",
                )
            }
            ensure(
                WorkshopLuaSources.compilerInput(bomb, NAME, false) === bomb,
                "unsupported compiler consumed",
            )
            ensure(
                WorkshopLuaSources.compilerInput(StringReader(changed), NAME, true).readText() ==
                    changed,
                "unknown source replay changed",
            )
            ensure(
                WorkshopLuaSources.compilerInput(bomb, NAME, true) === bomb,
                "claimed scope reused",
            )
        } finally {
            WorkshopLuaSources.end(previous)
        }
        readerChecks()

        val expected = LuaCompilerProbe.dump(fixed, NAME)
        val ordinary = LuaCompilerProbe.dump(original, NAME)
        ensure(!expected.contentEquals(ordinary), "prototype unchanged")
        PatchEngine.applyPatches(
            "net.alexredby.pztoolkitjavapatches",
            VehicleSalvageSandboxChecks::class.java.classLoader,
        )
        previous = WorkshopLuaSources.begin(TARGET, true)
        try {
            ensure(
                LuaCompilerProbe.dump(original, NAME).contentEquals(expected),
                "woven compiler did not replace Reader",
            )
        } finally {
            WorkshopLuaSources.end(previous)
        }
        ensure(
            LuaCompilerProbe.dump(original, NAME).contentEquals(ordinary),
            "unscoped prototype changed",
        )
        LuaManager.loaded.remove(TARGET)
        lua("VRO=nil;SandboxVars={VSO_EnableFullVehicleSalvaging=false,VSO_SalvageTime_Doors=120}")
        LuaManager.RunLua(TARGET, false)
        ensure(
            lua(
                "return VRO.IsFullVehicleSalvagingEnabled()==false and " +
                    "VRO.GetSalvageTime('VRO_SalvageTime_Doors',600)==120",
            ) == true,
            "real RunLua did not load corrected helper",
        )
        ensure(scope() == null, "real load leaked scope")
        LuaManager.RunLua(TARGET, false)
        ensure(scope() == null, "cached load leaked scope")

        val inner = root.resolve("inner.lua")
        Files.writeString(inner, "return salvageInnerProbe()\n")
        files.activeFileMap["salvage-inner.lua"] = inner.toString()
        val failure = AtomicReference<Throwable>()
        LuaManager.env.rawset(
            "salvageInnerProbe",
            JavaFunction { frame, _ ->
                try {
                    val active = scope()
                    ensure(
                        active != null && active.source == null,
                        "nested load inherited ownership",
                    )
                    frame.push(19.0)
                    1
                } catch (error: Throwable) {
                    failure.set(error)
                    throw RuntimeException(error)
                }
            },
        )
        LuaManager.env.rawset(
            "salvageScopeProbe",
            JavaFunction { frame, _ ->
                try {
                    val active = scope()
                    ensure(active != null && active.claimed, "woven load scope unclaimed")
                    val cleanUI = CleanUIFoodAge.LOADING.current()
                    ensure(
                        cleanUI != null && cleanUI.source == null,
                        "salvage load inherited CleanUI ownership",
                    )
                    ensure(
                        LuaManager.RunLua("salvage-inner.lua", false) == 19.0,
                        "nested RunLua failed",
                    )
                    ensure(scope() === active, "nested scope not restored")
                    try {
                        LuaManager.RunLua(null, false)
                    } catch (_: NullPointerException) {}
                    ensure(scope() === active, "throwing nested scope not restored")
                    frame.push(71.0)
                    1
                } catch (error: Throwable) {
                    failure.set(error)
                    throw RuntimeException(error)
                }
            },
        )
        Files.writeString(pane, "return salvageScopeProbe()\n")
        LuaManager.loaded.remove(TARGET)
        ensure(
            LuaManager.RunLua(TARGET, false) == 71.0,
            "woven unknown-source probe failed: " + failure.get(),
        )
        ensure(
            failure.get() == null && scope() == null,
            "woven nested/error scope failed: " + failure.get(),
        )
        ensure(
            sourceBytes.contentEquals(Files.readAllBytes(externalSource)),
            "upstream Workshop bytes changed",
        )
        println(
            "VEHICLE_SALVAGE_SANDBOX_CHECKS_PASS (reviewed source, native Kahlua options and real " +
                "handler events, woven RunLua/loadis, provider and replay guards)",
        )
    }
}
