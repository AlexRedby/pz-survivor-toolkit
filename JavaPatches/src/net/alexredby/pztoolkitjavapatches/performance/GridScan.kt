package net.alexredby.pztoolkitjavapatches.performance

import java.lang.reflect.Method
import java.util.ArrayList
import net.alexredby.pztoolkitjavapatches.BytecodeSupport
import net.alexredby.pztoolkitjavapatches.LuaFactApi
import zombie.Lua.LuaManager
import zombie.iso.IsoCell
import zombie.iso.IsoGridSquare
import zombie.network.GameServer

/** Negative tests only. A possible hit always goes through its original Lua listener. */
object GridScan {
    internal val SUPPORTED =
        BytecodeSupport.supports(
            "zombie/iso/IsoCell.class",
            "46d715e0ae656a2d5f7f6e36fadf8d3a538a9dc57c2555c534e66b7e17256a0f",
        ) &&
            BytecodeSupport.supports(
                "zombie/iso/IsoChunkMap.class",
                "3e3005b2f68a01603ce750be543b8a03d7f4c5994128041f0dd8b6835b70d818",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/objects/IsoThumpable.class",
                "470b20fc8320c590fba7009328fc9429fe83b5b80d8bf954ea693b34b7815f37",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/IsoGridSquare.class",
                "18df2aee0b4ddadc394acd6ff2e6ed036210d1c671531312282c1b0154fa2ad7",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/IsoObject.class",
                "1a2092b2290a4ef8b85506a6d56fe80ebb6625b56ce3966274a924b77c18eb26",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/sprite/IsoSprite.class",
                "fcf76db6c4eaa9cbc9bc9f28c4533ee7d72a063aa8750569981a0a19be304a75",
            ) &&
            BytecodeSupport.supports(
                "zombie/Lua/LuaManager\$GlobalObject.class",
                "64c1d8d00c8bd20a1f282d053ef95c5ce2befb2a5984f0aab0948f6282a556f4",
            )

    private val instanceOfMethod: Method? =
        try {
            LuaManager.GlobalObject::class
                .java
                .getMethod(
                    "instof",
                    Any::class.java,
                    String::class.java,
                )
        } catch (_: ReflectiveOperationException) {
            null
        } catch (_: RuntimeException) {
            null
        }

    private fun noPump(square: IsoGridSquare): Boolean {
        val objects = square.getObjects()
        val count = objects.size
        for (index in 0 until count) {
            val obj = objects[index] ?: return false
            val sprite = obj.getSprite() ?: continue
            val name = sprite.getName() ?: return false
            when (name) {
                "location_shop_fossoil_01_12",
                "location_shop_fossoil_01_13",
                "location_shop_fossoil_01_14",
                "location_shop_fossoil_01_15",
                "location_shop_gas2go_01_12",
                "location_shop_gas2go_01_13",
                "location_shop_gas2go_01_14",
                "location_shop_gas2go_01_15" -> return false
            }
        }
        return true
    }

    @JvmStatic
    fun emptyPump(value: Any?): Boolean {
        if (!SUPPORTED || GameServer.server || value !is IsoGridSquare) return false
        return try {
            noPump(value)
        } catch (_: RuntimeException) {
            false
        }
    }

    @JvmStatic
    fun pumpSquares(value: Any?, x: Any?, y: Any?, z: Any?): ArrayList<IsoGridSquare>? {
        if (
            !SUPPORTED ||
                GameServer.server ||
                value !is IsoCell ||
                x !is Double ||
                y !is Double ||
                z !is Double ||
                !x.isFinite() ||
                !y.isFinite() ||
                !z.isFinite() ||
                x < 16 ||
                y < 16 ||
                z < 0
        )
            return null
        return try {
            // Same fractional center, order and floor as the active client's lookup.
            // No negative result survives this call, including for unloaded squares.
            val hits = ArrayList<IsoGridSquare>()
            for (dx in -16..16) {
                for (dy in -16..16) {
                    val square = value.getGridSquare(x + dx, y + dy, z)
                    if (square != null && !noPump(square)) hits.add(square)
                }
            }
            hits
        } catch (_: RuntimeException) {
            null
        }
    }

    @JvmStatic
    fun emptyGenerators(value: Any?, instanceOf: Any?): Boolean {
        if (!SUPPORTED || GameServer.server || instanceOfMethod == null || value !is IsoGridSquare)
            return false
        try {
            if (!LuaFactApi.canonical(instanceOf, instanceOfMethod)) return false
            val objects = value.getObjects()
            val count = objects.size
            for (index in 0 until count) {
                if (LuaManager.GlobalObject.instof(objects[index], "IsoGenerator")) return false
            }
            return true
        } catch (_: RuntimeException) {
            return false
        }
    }

    @JvmStatic
    fun emptyModData(value: Any?): Boolean {
        if (!SUPPORTED || GameServer.server || value !is IsoGridSquare) return false
        try {
            val objects = value.getObjects()
            val count = objects.size
            for (index in 0 until count) {
                val obj = objects[index] ?: return false
                if (obj.hasModData()) return false
            }
            return true
        } catch (_: RuntimeException) {
            return false
        }
    }
}
