package net.alexredby.pztoolkitjavapatches

import java.util.Collections
import java.util.WeakHashMap
import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.LuaManager
import zombie.iso.IsoMetaGrid
import zombie.iso.objects.IsoMannequin.MannequinZone
import zombie.iso.zones.Zone

/** Weak tracking is accessed through MannequinZoneData's synchronized Java entry points. */
object MannequinZoneDataLogic {
    @JvmField
    val SUPPORTED =
        BytecodeSupport.supports(
            "zombie/Lua/LuaManager.class",
            "4c4bbedbee887fc6a0d9d53e99f9933cc4a3eed26f2200f91c0ff2d48b3196d8",
        ) &&
            BytecodeSupport.supports(
                "zombie/Lua/LuaManager\$GlobalObject.class",
                "64c1d8d00c8bd20a1f282d053ef95c5ce2befb2a5984f0aab0948f6282a556f4",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/IsoMetaGrid.class",
                "dc5207fa777f9ffe83a125be133eb58c4f83ba503523081128ee38065759f80c",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/zones/Zone.class",
                "41faa20ceed9764ba0aa32d8fa81f0329d40a1f5da575beb65601e077346e91c",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/objects/IsoMannequin.class",
                "bbe898b59bb235584d69f9113082d9caba1f51bd88b09eabc3ccbf0370699482",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/objects/IsoMannequin\$MannequinZone.class",
                "cabce443fcd91c3db95d5b4c939b33fdb4a8d8051f13744068454f6b1f9a5599",
            )

    private const val FILE = "media/maps/Muldraugh, KY/objects.lua"
    private const val HASH = "5b629dad9d595a5cbb3e2062414e3c64cff687880be96155a7d64f2f30d35687"
    private const val HANDLER = "media/lua/server/metazones/metazoneHandler.lua"
    private const val HANDLER_HASH =
        "c8cbc5c52a32405d2822d2601af4227afb5149937c372cd22916a7faba5ff6ba"
    private val stockSources = listOf(FILE to HASH, HANDLER to HANDLER_HASH)
    private val pending = Collections.newSetFromMap(WeakHashMap<KahluaTable, Boolean>())
    private val repaired = Collections.newSetFromMap(WeakHashMap<MannequinZone, Boolean>())

    @JvmStatic
    fun prepare() {
        if (SUPPORTED) {
            LuaManager::class.java.name
            IsoMetaGrid::class.java.name
        }
    }

    @JvmStatic
    fun previous(file: String?, supported: Boolean): Any? =
        if (supported && FILE == file && LuaManager.env != null) LuaManager.env.rawget("objects")
        else null

    @JvmStatic
    fun loaded(file: String?, previousObjects: Any?, supported: Boolean) {
        if (!supported || FILE != file || LuaManager.env == null) return
        val currentObjects = LuaManager.env.rawget("objects")
        if (currentObjects === previousObjects || currentObjects !is KahluaTable) return
        if (!StockMapSources.matches(stockSources, "Kept native mannequin data")) return
        var found: KahluaTable? = null
        val entries = currentObjects.iterator()
        while (entries.advance()) {
            val row = entries.value
            if (row !is KahluaTable || !exactRow(row)) continue
            if (found != null) return
            found = row
        }
        val row = found ?: return
        val properties = LuaManager.platform.newTable()
        pending.add(properties)
        row.rawset("properties", properties)
    }

    private fun exactRow(row: KahluaTable): Boolean {
        var count = 0
        val fields = row.iterator()
        while (fields.advance()) count++
        return count == 7 &&
            "" == row.rawget("name") &&
            "Mannequin" == row.rawget("type") &&
            java.lang.Double.valueOf(13583.0).equals(row.rawget("x")) &&
            java.lang.Double.valueOf(1299.0).equals(row.rawget("y")) &&
            java.lang.Double.valueOf(0.0).equals(row.rawget("z")) &&
            java.lang.Double.valueOf(1.0).equals(row.rawget("width")) &&
            java.lang.Double.valueOf(1.0).equals(row.rawget("height"))
    }

    @JvmStatic
    fun registered(grid: IsoMetaGrid?, properties: KahluaTable?, result: Zone?) {
        if (
            properties != null &&
                pending.remove(properties) &&
                properties.isEmpty() &&
                result is MannequinZone &&
                result.x == 13583 &&
                result.y == 1299 &&
                result.z == 0 &&
                result.w == 1 &&
                result.h == 1 &&
                noOverrides(result)
        ) {
            repaired.add(result)
            println(
                "[PZToolkitJavaPatches] Registered native mannequin zone without overrides at 13583, 1299, 0",
            )
        }
        if (repaired.isEmpty()) return
        val cell = (grid ?: throw NullPointerException()).getCellData(53, 5) ?: return
        val zones = cell.mannequinZones
        // Native lookup uses the first containing zone; this no-override row must never hide a
        // custom zone.
        for (i in zones.size - 1 downTo 0) {
            val zone = zones[i]
            if (repaired.contains(zone) && noOverrides(zone)) {
                zones.removeAt(i)
                zones.add(zone)
            }
        }
    }

    private fun noOverrides(zone: MannequinZone): Boolean =
        zone.female == -1 &&
            zone.dir == null &&
            zone.mannequinScript == null &&
            zone.outfit == null &&
            zone.skin == null &&
            zone.pose == null
}
