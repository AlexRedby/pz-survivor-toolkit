package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import java.util.LinkedHashMap
import me.zed_0xff.zombie_buddy.Exposer
import se.krka.kahlua.converter.KahluaConverterManager
import se.krka.kahlua.j2se.J2SEPlatform
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.ChunkOrigin
import se.krka.kahlua.vm.KahluaThread
import se.krka.kahlua.vm.JavaFunction
import se.krka.kahlua.vm.LuaClosure
import se.krka.kahlua.vm.UpValue
import sun.misc.Unsafe
import zombie.Lua.KahluaNumberConverter
import zombie.Lua.LuaEventManager
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer

/** Actual selected bow callbacks, source reset and registry in headless Kahlua. */
object QueueHandEventFactsChecks {
    private fun table() = KahluaTableImpl(LinkedHashMap<Any, Any?>())
    private val noArgs = emptyArray<Any?>()

    @JvmStatic fun main(args: Array<String>) {
        val source = System.getenv("PZ_TEST_ARCHERY_STATE_SOURCE")?.let(Path::of)
            ?: error("Set PZ_TEST_ARCHERY_STATE_SOURCE to the selected R5_AimState.lua")
        check(Files.isRegularFile(source)) { "Selected archery source is missing" }
        check(LuaCaptureFacts.SUPPORTED)
        LuaManager.platform = J2SEPlatform()
        LuaManager.env = LuaManager.platform.newEnvironment()
        val converters = KahluaConverterManager()
        KahluaNumberConverter.install(converters)
        LuaManager.exposer = LuaManager.Exposer(converters, LuaManager.platform, LuaManager.env)
        Exposer.addClassWithGlobalLuaMethod(LuaCaptureFacts::class.java)
        Exposer.addClassWithGlobalLuaMethod(QueueEquipEventRegistry::class.java)
        Exposer.afterExposeAll()
        val thread = KahluaThread(LuaManager.platform, LuaManager.env).apply { debugOwnerThread = Thread.currentThread() }
        LuaManager.thread = thread
        LuaEventManager.Reset()
        LuaEventManager.register(LuaManager.platform, LuaManager.env)
        val primaryEvent = LuaEventManager.AddEvent("OnEquipPrimary")
        val secondaryEvent = LuaEventManager.AddEvent("OnEquipSecondary")
        for (name in listOf("OnGameStart", "OnServerStarted", "OnTick")) LuaEventManager.AddEvent(name)
        fun run(text: String, name: String = "archery-facts-check.lua"): Any? = thread.call(
            LuaCompiler.loadstring(text, name, LuaManager.env, ChunkOrigin(name, name, null)),
            noArgs,
        )
        run("""
            calls=0
            bow={}; actor={getPrimaryHandItem=function() calls=calls+1; return bow end,
                getSecondaryHandItem=function() calls=calls+1; return nil end,
                setVariable=function() calls=calls+1 end}
            WPANC={BowReload={isPrimitiveBow=function(item) calls=calls+1;return item==bow end,
                requestNotchedArrowReturn=function() calls=calls+1 end}}
            local modules={WPANC_BowReload=WPANC.BowReload,
                WPANC_Hooks={removeEventHandler=function() end},
                WPANC_ArrowBallistics={applyCharacterRange=function() calls=calls+1 end},
                WPANC_ProjectRemnantsContract={isNPC=function() error('unexpected NPC call') end},
                WPANC_ArcheryContract={isPlayerCharacter=function() calls=calls+1;return true end}}
            require=function(name) if modules[name] then return modules[name] end;error('absent optional module') end
            isClient=function() calls=calls+1;return false end
        """.trimIndent())
        run(Files.readString(source), "R5_AimState.lua")
        val wp = LuaManager.env.rawget("WPANC") as KahluaTableImpl
        val state = wp.delegate["BowState"] as KahluaTableImpl
        val primary = state.delegate["onEquipPrimary"] as LuaClosure
        val secondary = state.delegate["onEquipSecondary"] as LuaClosure
        val updated = state.delegate["markUpdated"] as LuaClosure
        val handlers = state.delegate["EventHandlers"] as KahluaTableImpl
        check(primaryEvent.callbacks.single() === primary && secondaryEvent.callbacks.single() === secondary)
        val cell = primary.upvalues[3]
        check(cell === secondary.upvalues[3] && cell === updated.upvalues[0])
        val key = LuaManager.env.rawget("actor")
        val bow = LuaManager.env.rawget("bow")
        thread.call(primary, arrayOf(key, bow))
        val old = cell.getValue() as KahluaTableImpl
        check(old.delegate[key] === bow) { "Selected equip callback did not seed tracking" }

        // Prove the same source through the real Lua observer and generic API.
        val unsafe = Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null) as Unsafe
        val actor = unsafe.allocateInstance(IsoPlayer::class.java) as IsoPlayer
        old.delegate[actor] = old.delegate[key]
        val calls = LuaManager.env.rawget("calls")
        LuaManager.exposer.exposeGlobalClassFunction(LuaManager.env, QueueLeafTransferFacts::class.java,
            QueueLeafTransferFacts::class.java.getMethod("luaMetatableMatches", Any::class.java, Any::class.java), "toolkitLuaMetatableMatches")
        LuaManager.exposer.exposeGlobalClassFunction(LuaManager.env, LuaManager.GlobalObject::class.java,
            LuaManager.GlobalObject::class.java.getMethod("getFilenameOfClosure", LuaClosure::class.java), "getFilenameOfClosure")
        var opens = 0
        var closes = 0
        var duringOpen: (() -> Unit)? = null
        LuaManager.env.rawset("getModFileReader", JavaFunction { frame, count ->
            check(count == 3 && frame.get(0) == "WildernessProgressionArcheryNexusCompanion" &&
                frame.get(1) == "media/lua/shared/R5_AimState.lua" && frame.get(2) == false)
            duringOpen?.invoke()
            opens++
            val reader = Files.newBufferedReader(source)
            val value = table()
            value.delegate["readLine"] = JavaFunction { f, _ -> f.push(reader.readLine()); 1 }
            value.delegate["close"] = JavaFunction { _, _ -> reader.close(); closes++; 0 }
            frame.push(value)
            1
        })
        val root = Path.of(System.getProperty("pz.test.project")).resolve("PZSurvivorToolkit/42/media/lua")
        val modules = LinkedHashMap<String, Any?>()
        fun module(name: String, layer: String = "client"): KahluaTableImpl =
            (run(Files.readString(root.resolve("$layer/PZSurvivorToolkit/$name.lua")), "$name.lua") as KahluaTableImpl)
                .also { modules["PZSurvivorToolkit/$name"] = it }
        LuaManager.env.rawset("require", JavaFunction { frame, count ->
            check(count == 1 && modules.containsKey(frame.get(0)))
            frame.push(modules[frame.get(0)])
            1
        })
        run("PZSurvivorToolkit={}")
        module("SourceProof", "shared")
        module("ActionQueueHandEventRecipes")
        val events = module("ActionQueueHandEvents")
        var facts = module("ActionQueueHandEffectFacts")
        fun snapshot() = thread.call(events.delegate["registeredCallbacks"], noArgs) as KahluaTableImpl
        fun observe(player: Any? = actor, value: Any? = snapshot()) =
            thread.call(facts.delegate["observe"], arrayOf(player, value)) as KahluaTableImpl?
        fun expect(observed: KahluaTableImpl?, vararg expected: Boolean?) {
            val result = checkNotNull(observed)
            check(result.delegate["status"] == if (expected.any { it == null }) "partial" else "observed")
            check(result.delegate["effectComplete"] == false)
            val rows = (result.delegate["callbacks"] as KahluaTableImpl).delegate
            check(rows.size == expected.size)
            for ((index, absent) in expected.withIndex()) {
                val row = rows[(index + 1).toDouble()] as KahluaTableImpl
                check(row.delegate["profile"] == "archery")
                val rowFacts = row.delegate["facts"] as KahluaTableImpl?
                check(rowFacts?.delegate?.get("trackingAbsent") == absent)
                check(row.delegate["status"] == if (absent == null) "unhandled" else "observed")
            }
        }
        expect(observe(), false, false)
        thread.call(handlers.delegate["onServerStarted"], noArgs)
        val current = cell.getValue() as KahluaTableImpl
        check(current !== old && old.delegate[actor] === bow) { "Selected reset did not rebind the shared cell" }
        expect(observe(), true, true)
        expect(observe(key), null, null)
        current.delegate[actor] = false
        expect(observe(), false, false)
        current.delegate[actor] = null
        expect(observe(), false, false)
        current.delegate.remove(actor)

        val saved = secondary.upvalues[3]
        secondary.upvalues[3] = UpValue(null, 0).apply { setValue(current) }
        expect(observe(), null, null) // Even the same exact table is insufficient.
        current.delegate[actor] = bow
        expect(observe(), null, null) // Mismatched cells must never report "tracked".
        current.delegate.remove(actor)
        secondary.upvalues[3] = saved
        val savedUpdated = updated.upvalues[0]
        updated.upvalues[0] = UpValue(null, 0).apply { setValue(current) }
        expect(observe(), null, null)
        updated.upvalues[0] = savedUpdated
        val code = updated.prototype.code[0]
        updated.prototype.code[0] = code xor 64
        expect(observe(), null, null)
        updated.prototype.code[0] = code
        val env = updated.env
        updated.env = table()
        expect(observe(), null, null)
        updated.env = env
        current.metatable = table().apply { delegate["__metatable"] = false }
        expect(observe(), null, null)
        current.metatable = null
        current.setRewriteTable(table())
        expect(observe(), null, null)
        current.setRewriteTable(null)
        cell.setValue(KahluaTableImpl(HashMap<Any, Any?>()))
        expect(observe(), null, null)
        cell.setValue(current)

        val savedSnapshot = snapshot()
        secondaryEvent.callbacks[0] = primary
        check(observe(value = savedSnapshot) == null)
        expect(observe(), true, null)
        secondaryEvent.callbacks[0] = secondary
        state.delegate["markUpdated"] = primary
        expect(observe(), null, null)
        state.delegate["markUpdated"] = updated
        expect(observe(), true, true)
        check(opens == 1 && closes == 1) { "Source pin reopened or leaked its reader" }
        facts = module("ActionQueueHandEffectFacts")
        duringOpen = { state.delegate["EventHandlers"] = table() }
        check(observe() == null) { "Source reader reentry hid a changed public callback owner" }
        check(opens == closes)
        check(LuaManager.env.rawget("calls") == calls) { "Diagnostic observation executed a gameplay callback" }
        println("QUEUE_HAND_EVENT_FACTS_CHECKS_PASS selected_source=true shared_cells=true fresh_rebind=true callback_free=true edit_authority=false")
    }
}
