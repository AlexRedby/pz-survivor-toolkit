package net.alexredby.pztoolkitjavapatches

import java.lang.classfile.ClassFile
import java.lang.classfile.ClassModel
import java.lang.classfile.ClassTransform
import java.lang.classfile.Opcode
import java.lang.classfile.constantpool.StringEntry
import java.lang.classfile.instruction.ConstantInstruction.LoadConstantInstruction
import java.lang.classfile.instruction.InvokeInstruction
import java.lang.classfile.instruction.ReturnInstruction
import java.lang.instrument.ClassFileTransformer
import java.lang.instrument.Instrumentation
import java.security.ProtectionDomain
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import net.alexredby.pztoolkitjavapatches.performance.KidsRoomTiles
import zombie.characters.IsoPlayer
import zombie.iso.BuildingDef
import zombie.iso.IsoCell
import zombie.iso.IsoChunk
import zombie.iso.IsoChunkLevel
import zombie.iso.IsoChunkMap
import zombie.iso.IsoGridSquare
import zombie.iso.IsoObject
import zombie.iso.IsoWorld
import zombie.iso.RoomDef
import zombie.iso.sprite.IsoSprite
import zombie.network.GameClient
import zombie.network.GameServer

/** Exercise the real room scan with a disposable in-memory cell. */
object KidsRoomTilesChecks {
    private const val ROOM = "zombie/iso/RoomDef"
    private const val KIDS_ROOM = "kidsbedroom"
    private const val FOREIGN_NAME = "name-from-other-transformer"

    private val classFile = ClassFile.of()

    private fun kidsRoomCode(model: ClassModel) =
        model
            .methods()
            .single {
                it.methodName().equalsString("isKidsRoom") && it.methodType().equalsString("()Z")
            }
            .code()
            .orElseThrow()

    private fun LoadConstantInstruction.literal() = (constantEntry() as? StringEntry)?.stringValue()

    private fun checkedTiles(): List<String> {
        val source =
            checkNotNull(RoomDef::class.java.getResourceAsStream("RoomDef.class")).use {
                it.readAllBytes()
            }
        val model = classFile.parse(source)
        val tiles =
            kidsRoomCode(model)
                .filterIsInstance<LoadConstantInstruction>()
                .mapNotNull { it.literal() }
                .filter { it != KIDS_ROOM }
        check(tiles.size == 19 && tiles.toSet().size == tiles.size) {
            "Unexpected native tile list"
        }

        val woven = checkNotNull(KidsRoomTiles.weave(source)) { "Reviewed method did not weave" }
        check(KidsRoomTiles.weave(woven) == null) { "Already woven method was accepted" }
        check(KidsRoomTiles.weave(null) == null && KidsRoomTiles.weave(ByteArray(4)) == null) {
            "Malformed input was accepted"
        }

        val altered =
            classFile.transformClass(
                model,
                ClassTransform.transformingMethodBodies(
                    {
                        it.methodName().equalsString("isKidsRoom") &&
                            it.methodType().equalsString("()Z")
                    },
                ) { builder, element ->
                    if (element is LoadConstantInstruction && element.literal() == tiles.first()) {
                        builder.ldc(builder.constantPool().stringEntry("changed_sprite"))
                    } else {
                        builder.with(element)
                    }
                },
            )
        check(KidsRoomTiles.weave(altered) == null) { "Changed furniture literal was accepted" }
        return tiles
    }

    private fun roomTransformer(transformRoom: (ByteArray) -> ByteArray?): ClassFileTransformer =
        object : ClassFileTransformer {
            override fun transform(
                loader: ClassLoader?,
                name: String?,
                type: Class<*>?,
                domain: ProtectionDomain?,
                bytes: ByteArray?,
            ): ByteArray? = if (name == ROOM) bytes?.let(transformRoom) else null
        }

    private fun retransform(room: RoomDef) {
        val instrumentation =
            checkNotNull(
                Accessor.tryGet<Instrumentation>(Loader::class.java, "g_instrumentation", null),
            )
        val foreign = roomTransformer {
            classFile.transformClass(
                classFile.parse(it),
                ClassTransform.transformingMethodBodies(
                    { method ->
                        method.methodName().equalsString("getName") &&
                            method.methodType().equalsString("()Ljava/lang/String;")
                    },
                ) { builder, element ->
                    if (element is ReturnInstruction && element.opcode() == Opcode.ARETURN) {
                        builder.pop().ldc(builder.constantPool().stringEntry(FOREIGN_NAME))
                    }
                    builder.with(element)
                },
            )
        }
        instrumentation.addTransformer(foreign, true)
        try {
            check(KidsRoomTiles.install() && KidsRoomTiles.install()) {
                "Native weaving or idempotent install failed"
            }
            // The patched predicate has the same outputs as stock. Inspect the new JVM bytes.
            var captured: ByteArray? = null
            val capture = roomTransformer {
                captured = it.copyOf()
                null
            }
            instrumentation.addTransformer(capture, true)
            try {
                instrumentation.retransformClasses(RoomDef::class.java)
            } finally {
                instrumentation.removeTransformer(capture)
            }

            val model =
                classFile.parse(checkNotNull(captured) { "RoomDef retransform was not observed" })
            val hooks =
                kidsRoomCode(model).filterIsInstance<InvokeInstruction>().filter {
                    it.owner().asInternalName() ==
                        "net/alexredby/pztoolkitjavapatches/performance/KidsRoomTiles" &&
                        it.name().equalsString("matches")
                }
            val hook = hooks.singleOrNull()
            check(
                hook != null &&
                    hook.opcode() == Opcode.INVOKESTATIC &&
                    hook.type().equalsString("(Ljava/lang/String;)Z"),
            ) {
                "Fresh retransform lost the tile lookup"
            }
            check(room.getName() == FOREIGN_NAME) {
                "Weaving discarded the unrelated method change"
            }
        } finally {
            instrumentation.removeTransformer(foreign)
            instrumentation.retransformClasses(RoomDef::class.java)
        }
        check(room.getName() == KIDS_ROOM) { "Unrelated test transformer was not removed" }
    }

    private fun square(): IsoGridSquare {
        val cell = NativeFixtureAccess.bare(IsoCell::class.java)
        val map = NativeFixtureAccess.bare(IsoChunkMap::class.java)
        val chunk = NativeFixtureAccess.bare(IsoChunk::class.java)
        val width = IsoChunkMap.chunkGridWidth
        map.worldX = width / 2
        map.worldY = width / 2
        val chunks = arrayOfNulls<IsoChunk>(width * width).apply { this[0] = chunk }
        NativeFixtureAccess.set(map, "chunksSwapA", chunks)
        NativeFixtureAccess.set(map, "chunksSwapB", chunks)
        NativeFixtureAccess.set(cell, "chunkMap", arrayOf(map))
        IsoWorld.instance.currentCell = cell
        IsoPlayer.numPlayers = 1

        chunk.loaded = true
        chunk.loadedBits = 2
        chunk.minLevel = 0
        chunk.maxLevel = 0
        val level = IsoChunkLevel()
        level.chunk = chunk
        NativeFixtureAccess.set(chunk, "levels", arrayOf(level))
        chunk.squares = arrayOf(level.squares)
        val square = IsoGridSquare(null, null, 1, 1, 0)
        level.squares[9] = square
        square.chunk = chunk
        check(cell.getGridSquare(1, 1, 0) === square) { "Cell did not supply the native square" }
        return square
    }

    private class ChangingSprite : IsoObject() {
        var calls = 0
            private set

        private val ordinary = IsoSprite().apply { name = "ordinary" }
        val last = IsoSprite()

        override fun getSprite(): IsoSprite = if (++calls % 3 == 0) last else ordinary
    }

    private fun liveScan(room: RoomDef, tiles: List<String>) {
        check(room.isKidsRoom()) { "Named room did not short-circuit before reading its building" }
        room.name = "bedroom"
        room.building = BuildingDef()
        room.x = 1
        room.y = 1
        room.x2 = 2
        room.y2 = 2
        val objects = square().getObjects()
        check(!room.isKidsRoom()) { "Empty room matched" }

        val changing = ChangingSprite()
        objects.add(changing)
        for (tile in tiles) {
            changing.last.name = String(tile.toCharArray())
            check(room.isKidsRoom()) { "Added marker did not match: $tile" }
            changing.last.name = tile + "0"
            check(!room.isKidsRoom()) { "Changed marker still matched: $tile" }
        }
        changing.last.name = null
        check(!room.isKidsRoom()) { "Missing name at the last sprite read matched" }
        check(changing.calls == 3 * (2 * tiles.size + 1)) { "Native sprite getter order changed" }
        changing.last.name = tiles.first()
        check(room.isKidsRoom()) { "Restored marker did not match" }
        objects.clear()
        check(!room.isKidsRoom()) { "Room result was reused after object removal" }
    }

    @JvmStatic
    fun main(args: Array<String>) {
        val tiles = checkedTiles()
        val room = RoomDef(1, KIDS_ROOM)
        retransform(room)
        val previousServer = GameServer.server
        val previousClient = GameClient.client
        val previousCell = IsoWorld.instance.currentCell
        val previousPlayerCount = IsoPlayer.numPlayers
        try {
            GameServer.server = false
            GameClient.client = false
            liveScan(room, tiles)
        } finally {
            IsoWorld.instance.currentCell = previousCell
            IsoPlayer.numPlayers = previousPlayerCount
            GameServer.server = previousServer
            GameClient.client = previousClient
        }
        println("KIDS_ROOM_TILES_PASS")
    }
}
