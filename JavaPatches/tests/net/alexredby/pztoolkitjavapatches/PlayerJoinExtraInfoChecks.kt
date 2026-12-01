package net.alexredby.pztoolkitjavapatches

import java.nio.ByteBuffer
import sun.misc.Unsafe
import zombie.characters.Capability
import zombie.characters.IsoPlayer
import zombie.characters.PlayerCheats
import zombie.characters.Role
import zombie.core.network.ByteBufferWriter
import zombie.core.raknet.UdpConnection
import zombie.core.raknet.UdpEngine
import zombie.network.GameServer
import zombie.network.PacketTypes.PacketType
import zombie.network.packets.ExtraInfoPacket

/** Exercise native packet serialization and both ordinary broadcast entry points without opening sockets. */
object PlayerJoinExtraInfoChecks {
    class Frame(val bytes: ByteArray, val priority: Int, val reliability: Int, val channel: Byte)

    class Connection : UdpConnection(null, 0, 0) {
        lateinit var frames: MutableList<Frame>
        lateinit var buffer: ByteBuffer
        var joined = false
        override fun isFullyConnected() = joined
        override fun startPacket(): ByteBufferWriter {
            buffer = ByteBuffer.allocate(4096)
            return ByteBufferWriter(buffer)
        }
        override fun endPacket(priority: Int, reliability: Int, channel: Byte) {
            frames.add(Frame(buffer.array().copyOf(buffer.position()), priority, reliability, channel))
        }
        override fun cancelPacket() = error("native ExtraInfo did not finish writing")
    }

    @JvmStatic
    fun main(args: Array<String>) {
        zombie.core.random.RandStandard.INSTANCE.init()
        zombie.core.random.RandLua.INSTANCE.init()
        val unsafe = NativeFixtureAccess.field(Unsafe::class.java, "theUnsafe").get(null) as Unsafe
        fun <T> allocate(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))
        fun connection(ready: Boolean) = allocate(Connection::class.java).also {
            it.joined = ready
            it.frames = mutableListOf()
            NativeFixtureAccess.set(it, "packets", hashMapOf(PacketType.ExtraInfo to ExtraInfoPacket()))
            NativeFixtureAccess.set(it, "hashes", HashMap<Any, Any>())
        }
        val owner = connection(true)
        val peer = connection(true)
        val loading = connection(false)
        GameServer.udpEngine = allocate(UdpEngine::class.java).also {
            NativeFixtureAccess.set(it, "connections", listOf(owner, peer, loading))
        }
        GameServer.server = true
        val player = allocate(IsoPlayer::class.java).also {
            it.onlineId = 23
            NativeFixtureAccess.set(it, "cheats", PlayerCheats())
            NativeFixtureAccess.set(it, "role", Role("runner").apply { addCapability(Capability.ToggleUnlimitedEndurance) })
            it.setUnlimitedEndurance(true)
            check(it.isUnlimitedEndurance())
        }
        val native = PacketType.ExtraInfo
        val ordered = PacketType.ConnectedPlayer
        check(native.packetReliability != ordered.packetReliability)
        GameServer.sendPlayerExtraInfo(player, owner, true)
        val baseline = owner.frames.single()
        check(baseline.bytes.contentEquals(peer.frames.single().bytes) && loading.frames.isEmpty())
        check(ByteBuffer.wrap(baseline.bytes).getShort(1) == native.id)

        val original = GameServer::class.java.getResourceAsStream("GameServer.class")!!.use { it.readAllBytes() }
        val woven = checkNotNull(PlayerJoinExtraInfoLogic.weave(original))
        check(PlayerJoinExtraInfoLogic.weave(woven) == null)
        check(PlayerJoinExtraInfo.install())
        PlayerJoinExtraInfoLogic.sendSnapshot(player, peer)
        PlayerJoinExtraInfoLogic.sendSnapshot(player, loading)
        val snapshot = peer.frames.last()
        check(peer.frames.size == 2 && owner.frames.size == 1 && loading.frames.isEmpty())
        check(snapshot.bytes.contentEquals(baseline.bytes) && snapshot.priority == baseline.priority)
        check(snapshot.reliability == ordered.packetReliability && snapshot.channel == ordered.orderingChannel)

        player.setUnlimitedEndurance(false)
        for (forced in listOf(false, true)) {
            if (forced) GameServer.sendPlayerExtraInfo(player, owner, true)
            else GameServer.sendPlayerExtraInfo(player, owner)
            val update = owner.frames.last()
            check(update.bytes.contentEquals(peer.frames.last().bytes) && !update.bytes.contentEquals(baseline.bytes))
            check(update.reliability == native.packetReliability && update.channel == native.orderingChannel)
        }
        check(owner.frames.size == 3 && peer.frames.size == 4 && loading.frames.isEmpty())
        println("PLAYER_JOIN_EXTRA_INFO_PASS")
    }
}
