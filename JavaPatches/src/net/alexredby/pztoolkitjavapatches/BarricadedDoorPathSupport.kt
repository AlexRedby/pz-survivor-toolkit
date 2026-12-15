package net.alexredby.pztoolkitjavapatches

import java.util.ArrayList
import zombie.iso.IsoGridSquare
import zombie.iso.objects.IsoDoor
import zombie.iso.objects.IsoThumpable
import zombie.iso.objects.IsoBarricade
import zombie.iso.IsoObject
import zombie.iso.IsoWorld
import zombie.iso.IsoCell
import zombie.network.GameServer
import zombie.network.ServerMap
import zombie.characters.IsoPlayer

/** Represent a barricaded door as an edge that requires destruction, not merely opening. */
object BarricadedDoorPathSupport {
    @JvmField
    val SUPPORTED = arrayOf(
        "zombie/pathfind/nativeCode/SquareUpdateTask.class" to "b7df3bfb79f2cb2d800c84565fe21f1e1f7696bcbbdff6a7d10975085105d72c",
        "zombie/pathfind/SquareUpdateTask.class" to "33e9689dfb33c9762f7a77d7cb0f8c17eca9f180e95eb6ff70b4568527f501fa",
        "zombie/iso/objects/IsoDoor.class" to "e6e194c47c8bc30124f1ff710f7162c0f2441ba1be91edcbb0b0ea4ef98813c1",
        "zombie/iso/objects/IsoThumpable.class" to "470b20fc8320c590fba7009328fc9429fe83b5b80d8bf954ea693b34b7815f37",
        "zombie/iso/IsoGridSquare.class" to "18df2aee0b4ddadc394acd6ff2e6ed036210d1c671531312282c1b0154fa2ad7",
        "zombie/iso/IsoObject.class" to "1a2092b2290a4ef8b85506a6d56fe80ebb6625b56ce3966274a924b77c18eb26",
        "zombie/iso/objects/IsoBarricade.class" to "ec42e234375fc3bfa2c8548ff284416c0235304a05bee967a37a5690110ac972",
        "zombie/iso/objects/interfaces/GridSquareEdgeElement.class" to "f49992644f5a85e77ebb391b670bedbd7430ad4b69de72bcdd2f4ccf10820495",
        "zombie/iso/objects/GridSquareEdgeFacingDirection.class" to "e4b51f30b99d9e6edecf9a5e23ca376a0ea933c92d48fb12e490402ee0bfa5d5",
        "zombie/iso/IsoGridSquare\$1.class" to "9683081703fe93a82bad33804efcfd4c43a57131f2dadc46b16653c795184f38",
        "zombie/iso/IsoDirections.class" to "5108ccc19404dcb76320fc019ae8f48831bd72e88f9afc910ae0c79a58cd769f",
        "zombie/iso/IsoWorld.class" to "48ae74ecc050a8013937fb467a2a5ba9681de2b652823c0c029cab7529fa02a5",
        "zombie/iso/IsoCell.class" to "46d715e0ae656a2d5f7f6e36fadf8d3a538a9dc57c2555c534e66b7e17256a0f",
        "zombie/iso/IsoChunkMap.class" to "3e3005b2f68a01603ce750be543b8a03d7f4c5994128041f0dd8b6835b70d818",
        "zombie/iso/IsoChunk.class" to "257abf277d84885a96ed6afba03788fa4743ff7088a984d996bef2eacac76bad",
        "zombie/network/ServerMap.class" to "9512281d73a24169ad517efa2955c1f81fcc5bcabbc8db7145df895ad55726ea",
        "zombie/network/ServerMap\$ServerCell.class" to "533d5187cbb5f08d53956f9788590b1e237b52befb91bfff42963dadef2bf25f",
        "zombie/iso/IsoMetaGrid.class" to "dc5207fa777f9ffe83a125be133eb58c4f83ba503523081128ee38065759f80c",
        "zombie/core/math/PZMath.class" to "1108e80daab0ccb6ca30f4ac16f70daca508a7271604b73af0f88895adab3fb1",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }

    private const val THUMP_W = 32768L
    private const val THUMP_N = 65536L
    private const val MAX_OBJECTS = 256

    @JvmStatic
    @Throws(ClassNotFoundException::class)
    fun prepare() {
        if (!SUPPORTED) return
        Class.forName(
            "zombie.pathfind.nativeCode.SquareUpdateTask",
            false,
            BarricadedDoorPaths::class.java.classLoader,
        )
        Class.forName(
            "zombie.pathfind.SquareUpdateTask",
            false,
            BarricadedDoorPaths::class.java.classLoader,
        )
    }

    @JvmStatic
    fun correct(square: IsoGridSquare?, bits: Long, supported: Boolean): Long {
        if (!supported || square == null) return bits
        return try {
            val objects = safeObjects(square) ?: return bits
            if (!safeBarricades(objects)) return bits
            var corrected = bits
            for (index in objects.indices) {
                val obj = objects[index]
                // Exact native classes precede every virtual getter. Foreign subclasses
                // retain native bits without receiving an extra callback from this hook.
                if (obj?.javaClass == IsoDoor::class.java) {
                    val door = obj as IsoDoor
                    if (door.getSquare() === square && !door.isOpen() &&
                        safeOpposite() && safeBarricades(safeObjects(door.getOppositeSquare())) && door.isBarricaded()) {
                        corrected = corrected or if (door.getNorth()) THUMP_N else THUMP_W
                    }
                } else if (obj?.javaClass == IsoThumpable::class.java) {
                    val door = obj as IsoThumpable
                    if (door.getSquare() === square && door.isDoor() && !door.IsOpen() &&
                        safeOpposite() && safeBarricades(safeObjects(door.getOppositeSquare())) && door.isBarricaded()) {
                        corrected = corrected or if (door.getNorth()) THUMP_N else THUMP_W
                    }
                }
            }
            corrected
        } catch (_: RuntimeException) { bits }
    }

    private fun safeObjects(square: IsoGridSquare?): List<*>? {
        if (square == null) return emptyList<Any>() // Native barricade lookup accepts an absent opposite square.
        if (square.javaClass != IsoGridSquare::class.java) return null
        val values = square.getSpecialObjects() ?: return null
        if (values.javaClass != ArrayList::class.java || values.size > MAX_OBJECTS) return null
        return values
    }

    private fun safeBarricades(values: List<*>?): Boolean = values != null && values.all {
        it == null || it is IsoObject && (it !is IsoBarricade || it.javaClass == IsoBarricade::class.java)
    }

    // The client lookup traverses final native cell/chunk classes. Host/server
    // lookup instead enters extensible ServerMap, whose class must be checked
    // before its first virtual call. Its remaining path reads final metadata,
    // ServerCell/chunk arrays and bounded square coordinates without callbacks.
    private fun safeOpposite(): Boolean = IsoWorld.instance?.javaClass == IsoWorld::class.java &&
        IsoWorld.instance.currentCell?.javaClass == IsoCell::class.java &&
        (if (GameServer.server) ServerMap.instance?.javaClass == ServerMap::class.java
            else IsoPlayer.numPlayers in 1..4)
}
