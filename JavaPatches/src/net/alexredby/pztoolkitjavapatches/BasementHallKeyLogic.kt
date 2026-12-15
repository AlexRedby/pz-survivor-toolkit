package net.alexredby.pztoolkitjavapatches

import java.util.Collections
import java.util.WeakHashMap
import zombie.iso.BuildingDef
import zombie.iso.BuildingID
import zombie.iso.IsoWorld
import zombie.iso.RoomDef
import zombie.iso.RoomID

internal object BasementHallKeyLogic {
    @JvmField
    val SUPPORTED =
        BasementRoomLookup.SUPPORTED &&
            BytecodeSupport.supports(
                "zombie/buildingRooms/BREBuilding.class",
                "01b33c6144a3fbb3b5c1b9f388048109181eb3713c74ca2e654ed391a20423a6",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/areas/isoregion/metagrid/WorldRegionToMetaGrid.class",
                "3191cc5f6500b859b59dd854c921d1fbe0c67c87436edfb5bfb1e8bb8e360ccf",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/LightingJNI.class",
                "6a839218bc04838a6f7d91ae589b52b000c9215d84720049badd8777b258cb43",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/fboRenderChunk/FBORenderCell.class",
                "b119aee7b0850a2d9d711c65e778b64fdf1be036aa4d3d153ebee05de32c2a33",
            )

    private const val HEADER = "media/maps/Muldraugh, KY/41_37.lotheader"
    private const val HEADER_HASH =
        "350f33742572c42cadcc0d015ce5eae6b4987d9b5d50ca56da477290279edef7"
    private const val ACCESS = "media/basement_access/ba_exterior_north_westside_13.pzby"
    private const val ACCESS_HASH =
        "706ac77ce0c3d5daa653f1932b8674313340606324f9bffd75fbd194573d5ae3"
    private val stockSources = listOf(HEADER to HEADER_HASH, ACCESS to ACCESS_HASH)
    private val separated =
        Collections.synchronizedSet(Collections.newSetFromMap(WeakHashMap<RoomDef, Boolean>()))

    @JvmStatic
    fun beforeMerge(incoming: BuildingDef?, receiving: BuildingDef?, supported: Boolean): Boolean {
        if (
            !supported ||
                incoming == null ||
                receiving == null ||
                incoming === receiving ||
                incoming.isUserDefined() ||
                receiving.isUserDefined() ||
                receiving.id != BuildingID.makeID(41, 37, 16) ||
                incoming.rooms.size != 1 ||
                incoming.emptyoutside.isNotEmpty()
        )
            return false
        val access = incoming.rooms[0]
        if (access.id != 0L || access.building !== incoming || !hall(access)) return false
        val cell = IsoWorld.instance.metaGrid.getCellData(41, 37)
        if (
            cell == null ||
                cell.info == null ||
                receiving !in cell.buildings ||
                cell.roomList.size <= 106 ||
                cell.roomByMetaId.containsKey(BasementHallKey.HALL_KEY)
        )
            return false
        val original = cell.roomList[106]
        if (
            original === access ||
                !hall(original) ||
                original.building !== receiving ||
                original.id != RoomID.makeID(41, 37, 106) ||
                original.metaId != BasementHallKey.ORIGINAL_KEY ||
                original !in receiving.rooms ||
                cell.rooms[original.id] !== original ||
                cell.roomByMetaId.get(BasementHallKey.ORIGINAL_KEY) !== original
        )
            return false
        var originals = 0
        for (room in cell.roomList) {
            if (room.metaId == BasementHallKey.HALL_KEY) return false
            if (room.metaId == BasementHallKey.ORIGINAL_KEY) originals++
        }
        if (originals != 1) return false
        if (!StockMapSources.matches(stockSources, "Kept native basement hall key")) return false
        // Keep legacy records routed to the access hall, exactly as the native loader did.
        cell.roomByMetaId.remove(BasementHallKey.ORIGINAL_KEY)
        original.metaId = BasementHallKey.HALL_KEY
        cell.roomByMetaId.put(BasementHallKey.HALL_KEY, original)
        separated.add(original)
        println(
            "[PZToolkitJavaPatches] Basement hall key separated: original=106, key=${BasementHallKey.HALL_KEY}, accessKey=${BasementHallKey.ORIGINAL_KEY}",
        )
        return true
    }

    @JvmStatic
    fun calculated(
        room: RoomDef?,
        cellX: Int,
        cellY: Int,
        nativeKey: Long,
        supported: Boolean,
    ): Long {
        if (!supported || room == null || room !in separated) return nativeKey
        val cell =
            IsoWorld.instance.metaGrid.getCellData(cellX, cellY)
                ?: throw IllegalStateException(
                    "Cannot resolve the separated basement hall's destination cell",
                )
        val occupied = cell.roomByMetaId.get(BasementHallKey.HALL_KEY)
        if (cell.roomByMetaId.containsKey(BasementHallKey.HALL_KEY) && occupied !== room) {
            throw IllegalStateException("Refusing to overwrite an occupied basement hall key")
        }
        for (other in cell.roomList) {
            if (other !== room && other.metaId == BasementHallKey.HALL_KEY) {
                throw IllegalStateException("Refusing a duplicate separated basement hall key")
            }
        }
        // Admission is source-guarded; later edits must not silently replace the saved identity.
        return BasementHallKey.HALL_KEY
    }

    private fun hall(room: RoomDef?): Boolean {
        if (
            room == null ||
                room.userDefined ||
                room.name != "hall" ||
                room.level != 0 ||
                room.rects.size != 1 ||
                room.x != 10707 ||
                room.y != 9484 ||
                room.x2 != 10708 ||
                room.y2 != 9488 ||
                room.area != 4
        )
            return false
        val rect = room.rects[0]
        return rect.x == 10707 && rect.y == 9484 && rect.getW() == 1 && rect.getH() == 4
    }
}
