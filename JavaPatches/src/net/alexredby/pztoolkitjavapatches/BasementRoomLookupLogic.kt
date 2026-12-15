package net.alexredby.pztoolkitjavapatches

import zombie.iso.BuildingDef
import zombie.iso.BuildingID
import zombie.iso.IsoMetaCell
import zombie.iso.IsoWorld
import zombie.iso.RoomDef

internal object BasementRoomLookupLogic {
    @JvmField
    val SUPPORTED =
        BytecodeSupport.supports(
            "zombie/basements/Basements.class",
            "eec6e1b849e8efd8f1d82e00be74067bdc8dfb8ff49cbf644257a04679636c20",
        ) &&
            BytecodeSupport.supports(
                "zombie/iso/BuildingID.class",
                "cfb8cb7815a84b5b6b4dc9743df585bb8d14959acd7c23850a9ec62a084c3ed1",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/RoomID.class",
                "d3d5bb425c94b2b6b5f03cd1d47fc82c079984563d4a9e6857c64b3809a2d52d",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/BuildingDef.class",
                "9aa0d255c4f0e5bd12587a1aa09d54212b6cf8cb4236cf9b2229eb971edb2590",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/RoomDef.class",
                "119698cfca43d49b034dd0019edc7100d3989ef3c7679fe0dfe22ffc9a81455c",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/IsoMetaCell.class",
                "27304239cf39ecb4d7e70951c6bfbc0f42f7ffd425fc2252ed98632d9e1fb750",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/IsoMetaGrid.class",
                "dc5207fa777f9ffe83a125be133eb58c4f83ba503523081128ee38065759f80c",
            )

    class Snapshot(val buildingID: Long) {
        val rooms = ArrayList<RoomDef>()
    }

    @JvmStatic
    fun beforeMerge(receiving: BuildingDef?, supported: Boolean): Snapshot? {
        if (!supported || receiving == null) return null
        val source =
            IsoWorld.instance.metaGrid.getCellData(
                BuildingID.getCellX(receiving.id),
                BuildingID.getCellY(receiving.id),
            )
        if (source == null || receiving !in source.buildings) return null
        return Snapshot(receiving.id).apply {
            capture(source, receiving.rooms, this)
            capture(source, receiving.emptyoutside, this)
        }
    }

    private fun capture(source: IsoMetaCell, rooms: ArrayList<RoomDef>, snapshot: Snapshot) {
        for (room in rooms) {
            if (
                !room.userDefined &&
                    source.roomByMetaId.get(room.metaId) === room &&
                    source.rooms[room.id] === room &&
                    room in source.roomList
            )
                snapshot.rooms.add(room)
        }
    }

    @JvmStatic
    fun repair(receiving: BuildingDef?, previous: Snapshot?, supported: Boolean): Int {
        if (!supported || receiving == null || previous == null) return 0
        val cellX = BuildingID.getCellX(receiving.id)
        val cellY = BuildingID.getCellY(receiving.id)
        if (BuildingID.isSameCell(previous.buildingID, cellX, cellY)) return 0
        val cell = IsoWorld.instance.metaGrid.getCellData(cellX, cellY)
        if (cell == null || receiving !in cell.buildings) return 0
        var corrected = 0
        for (room in previous.rooms) {
            if (
                room.userDefined ||
                    cell.roomByMetaId.containsKey(room.metaId) ||
                    cell.rooms[room.id] !== room ||
                    room !in cell.roomList ||
                    room.building !== receiving ||
                    (room !in receiving.rooms && room !in receiving.emptyoutside)
            )
                continue
            // A missing index cannot determine the owner of colliding persistent IDs.
            if (cell.roomList.count { it.metaId == room.metaId } != 1) continue
            cell.roomByMetaId.put(room.metaId, room)
            corrected++
        }
        if (corrected > 0)
            println(
                "[PZToolkitJavaPatches] Basement room lookup repaired: cell=$cellX,$cellY, corrected=$corrected",
            )
        return corrected
    }
}
