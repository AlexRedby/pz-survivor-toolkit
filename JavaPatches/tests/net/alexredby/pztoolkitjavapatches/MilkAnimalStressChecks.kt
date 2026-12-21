package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import java.util.Locale
import se.krka.kahlua.luaj.compiler.LuaCompiler
import zombie.Lua.LuaManager
import zombie.ZomboidFileSystem

/** Exercise the real stress and milk callbacks through the woven stock Lua loader. */
internal object MilkAnimalStressChecks {
    @JvmStatic
    fun check() {
        val target = NativeIgnitionSource.MILK_ANIMAL
        val files = ZomboidFileSystem.instance
        val nativeFile = files.getMediaRootFile().toPath().resolve(target.removePrefix("media/")).toRealPath()
        val stock = Files.readString(nativeFile)
        val fixed = NativeIgnitionSource.transformSource(target, stock)
        check(fixed !== stock) { "unreviewed stock milk source" }
        check(NativeIgnitionSource.transformSource(target, fixed) === fixed) { "milk patch reapplied" }
        val unknown = stock + "\n"
        check(NativeIgnitionSource.transformSource(target, unknown) === unknown) { "unknown milk input accepted" }
        check(NativeIgnitionSource.transformSource("foreign/ISMilkAnimal.lua", stock) === stock)

        val foreign = Path.of(System.getProperty("pz.test.cache"), "mods/MilkOverride").resolve(target)
        Files.createDirectories(foreign.parent)
        Files.writeString(foreign, stock)
        val key = target.lowercase(Locale.ROOT)
        val prior = files.activeFileMap.put(key, nativeFile.toString())
        try {
            lua(SETUP)
            for ((provider, patched) in listOf(nativeFile to true, foreign to false)) {
                files.activeFileMap[key] = provider.toString()
                LuaManager.loaded.remove(target)
                LuaManager.env.rawset("ISMilkAnimal", null)
                LuaManager.RunLua(target, false)
                lua(CASES, patched)
            }
        } finally {
            if (prior == null) files.activeFileMap.remove(key) else files.activeFileMap[key] = prior
            LuaManager.loaded.remove(target)
        }
        check(Files.readString(nativeFile) == stock) { "physical milk source was rewritten" }
        println("MILK_ANIMAL_STRESS_CHECKS_PASS")
    }

    private fun lua(source: String, vararg arguments: Any): Any? =
        LuaManager.thread.call(LuaCompiler.loadstring(source, "milk-stress-check", LuaManager.env), arguments)

    private const val SETUP = """
        require = function() end
        ISBaseTimedAction = { derive = function()
            local class = {}
            class.__index = class
            return class
        end }
    """

    private const val CASES = """
        local patched = ...
        Perks = { Husbandry = "Husbandry" }
        local function expect(all, container, level, skill, inZone, server, expected)
            local events = {}
            local function record(event) events[#events + 1] = event end
            local bucket = {
                getFluidContainer = function() return { removeFluid = function() record("spill") end } end,
            }
            sendRemoveItemFromContainer = function(_, item) assert(item == bucket); record("send-remove") end
            local square = {
                getX = function() return 20 end, getY = function() return 30 end, getZ = function() return 1 end,
                AddWorldInventoryItem = function(_, item, x, y, z)
                    assert(item == bucket and x == 0 and y == 0 and z == 0)
                    record("drop")
                end,
            }
            getSquare = function(x, y, z)
                assert(x == 15 and y == 25 and z == 1)
                return "nearby"
            end
            ZombRand = function(first, second) return second and first or 0 end
            local action = setmetatable({
                all = all,
                bucket = container == true and bucket or container,
                character = {
                    getPerkLevel = function(_, perk) assert(perk == Perks.Husbandry); return skill end,
                    getInventory = function() return {
                        Remove = function(_, item) assert(item == bucket); record("remove") end,
                        setDrawDirty = function(_, dirty) assert(dirty == true); record("dirty") end,
                    } end,
                    setVariable = function(_, name, value) assert(name == "milkanimalout" and value) end,
                },
                animal = {
                    getStress = function() return level end,
                    getAcceptanceLevel = function() return 0 end,
                    changeStress = function(_, amount) assert(amount == 3 / 5); record("stress") end,
                    getDZone = function() return inZone end,
                    getRandomSquareInZone = function() return "zone" end,
                    getSquare = function() return square end,
                    fleeTo = function(_, destination) record("flee:" .. destination) end,
                    playStressedSound = function() record("sound") end,
                    getBehavior = function() return {
                        setBlockMovement = function(_, blocked) assert(blocked == false) end,
                    } end,
                },
                action = { forceStop = function() record("force-stop") end },
                netAction = { forceComplete = function() record("force-complete") end },
            }, ISMilkAnimal)
            isServer = function() return server end
            local ok, result = pcall(function()
                if server ~= nil then return action:milk() end
                return action:stress()
            end)
            local actual = (ok and tostring(result) or "error") .. "|" .. table.concat(events, ",")
            assert(actual == expected, actual .. " ~= " .. expected .. (ok and "" or " (" .. tostring(result) .. ")"))
        end

        local dropped = "true|stress,flee:zone,spill,remove,send-remove,drop,dirty,sound"
        expect(true, true, 41, 7, true, nil, dropped)
        expect(false, true, 41, 7, true, nil, dropped)
        expect(true, nil, 40, 7, true, nil, "false|")
        expect(true, nil, 41, 8, true, nil, "false|")
        expect(false, nil, 41, 7, true, nil, "error|stress,flee:zone")
        expect(1, nil, 41, 7, true, nil, "error|stress,flee:zone")
        expect(true, false, 41, 7, true, nil, "error|stress,flee:zone")

        expect(true, nil, 41, 7, true, nil, patched and "true|stress,flee:zone,sound" or "error|stress,flee:zone")
        expect(true, nil, 41, 7, false, false,
            patched and "nil|stress,flee:nearby,sound,force-stop" or "error|stress,flee:nearby")
        expect(true, nil, 41, 7, true, true,
            patched and "nil|stress,flee:zone,sound,force-complete" or "error|stress,flee:zone")
    """
}
