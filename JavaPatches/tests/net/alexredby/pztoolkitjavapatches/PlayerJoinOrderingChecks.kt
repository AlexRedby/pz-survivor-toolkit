package net.alexredby.pztoolkitjavapatches

import java.nio.ByteBuffer
import me.zed_0xff.zombie_buddy.PatchEngine
import sun.misc.Unsafe
import zombie.characters.IsoPlayer
import zombie.characters.NetworkPlayerAI
import zombie.core.network.ByteBufferReader
import zombie.core.network.ByteBufferWriter
import zombie.core.raknet.UdpConnection
import zombie.core.skinnedmodel.advancedanimation.IAnimationVariableSlot
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.PacketTypes.PacketType
import zombie.network.packets.INetworkPacket
import zombie.network.packets.character.PlayerInjuriesPacket
import zombie.network.server.EventManager

/** Native player packet writer and client dispatcher, with a recording transport and no live world. */
object PlayerJoinOrderingChecks {
    private class Actor : IsoPlayer(null) {
        lateinit var ai: NetworkPlayerAI
        var injury = 0f
        override fun getNetworkCharacterAI() = ai
        override fun getVariableFloat(name: String?, fallback: Float) =
            if (name == "WalkInjury") injury else fallback
        override fun setVariable(name: String?, value: Float): IAnimationVariableSlot? {
            if (name == "WalkInjury") injury = value
            return null
        }
    }

    private class Frame(val data: ByteArray, val priority: Int, val reliability: Int, val channel: Byte)
    private class Connection : UdpConnection(null, 0, 0) {
        lateinit var buffer: ByteBuffer
        lateinit var frames: MutableList<Frame>
        override fun startPacket(): ByteBufferWriter {
            buffer = ByteBuffer.allocate(128)
            return ByteBufferWriter(buffer)
        }
        override fun endPacket(priority: Int, reliability: Int, channel: Byte) {
            frames.add(Frame(buffer.array().copyOf(buffer.position()), priority, reliability, channel))
        }
        override fun cancelPacket() = error("native send failed")
    }

    @JvmStatic
    fun main(args: Array<String>) {
        zombie.ZomboidFileSystem.instance.setCacheDir(System.getProperty("pz.test.cache"))
        Main.main(emptyArray())
        check(PlayerJoinOrdering.SUPPORTED)
        val unsafe = NativeFixtureAccess.field(Unsafe::class.java, "theUnsafe").get(null) as Unsafe
        fun <T> bare(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))
        val injury = PacketType.PlayerInjuries
        val connected = PacketType.ConnectedPlayer
        fun connection() = bare(Connection::class.java).also {
            it.frames = mutableListOf()
            NativeFixtureAccess.set(it, "packets", hashMapOf(injury to PlayerInjuriesPacket()))
            NativeFixtureAccess.set(it, "hashes", HashMap<Any, Any>())
        }
        fun actor(id: Short) = bare(Actor::class.java).also {
            it.onlineId = id
            it.ai = bare(NetworkPlayerAI::class.java)
        }
        val host = actor(32).apply {
            this.injury = 0.375f
            ai.walkSpeed = 0.75f
            ai.runSpeed = 1.25f
        }
        val guest = connection()
        val other = connection()
        fun send(target: Connection, player: Actor = host): Frame {
            val before = target.frames.size
            INetworkPacket.send(target, injury, player)
            check(target.frames.size == before + 1)
            return target.frames.last()
        }
        GameServer.server = true
        GameClient.client = false
        val stock = send(guest)
        check(stock.channel == injury.orderingChannel && stock.channel != connected.orderingChannel)
        check(stock.reliability == 3 && stock.reliability == connected.packetReliability)
        check(ByteBuffer.wrap(stock.data).getShort(1) == injury.getId())
        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches", javaClass.classLoader)

        fun replay(reply: Boolean = false) {
            check(PlayerJoinOrdering.route(guest, connected, arrayOf(host, reply)) === guest)
        }
        val previous = PlayerJoinOrdering.begin(guest)
        val ordered: Frame
        try {
            check(send(guest).channel == stock.channel)
            replay(true)
            check(send(guest).channel == stock.channel)
            replay()
            check(send(other).channel == stock.channel)
            check(send(guest, actor(33)).channel == stock.channel)
            val nested = PlayerJoinOrdering.begin(other)
            try {
                check(send(guest).channel == stock.channel)
            } finally {
                PlayerJoinOrdering.end(nested)
            }
            ordered = send(guest)
            check(ordered.data.contentEquals(stock.data) && ordered.priority == stock.priority)
            check(ordered.channel == connected.orderingChannel && ordered.reliability == stock.reliability)
            check(send(guest).channel == stock.channel)
            replay()
        } finally {
            PlayerJoinOrdering.end(previous)
        }
        check(send(guest).channel == stock.channel)

        GameServer.server = false
        GameClient.client = true
        GameClient.connection = connection()
        val rejected = mutableListOf<String>()
        EventManager.instance().registerCallback { rejected.add(it) }
        fun deliver(frame: Frame): String {
            val payload = ByteBuffer.wrap(frame.data)
            payload.position(3) // The dispatcher already consumed the packet prefix and ID.
            val diagnostics = java.io.ByteArrayOutputStream()
            val logger = zombie.debug.DebugLog.getInstance()
            zombie.debug.DebugType.Multiplayer.setLogSeverity(zombie.debug.LogSeverity.Error)
            logger.setStdOut(diagnostics)
            logger.setStdErr(diagnostics)
            try {
                injury.onClientPacket(ByteBufferReader(payload))
            } finally {
                logger.setStdOut(System.out)
                logger.setStdErr(System.err)
            }
            return diagnostics.toString()
        }
        // Without registration the game itself rejects the exact same bytes.
        check(!GameClient.IDToPlayerMap.containsKey(host.onlineId))
        val early = deliver(stock)
        check("player is not found" in early && "PlayerInjuries" in rejected.single()) { early }
        val remote = actor(host.onlineId)
        GameClient.IDToPlayerMap[remote.onlineId] = remote
        val registered = deliver(ordered)
        check("player is not found" !in registered) { registered }
        check(rejected.size == 1 && remote.injury == host.injury)
        check(remote.ai.walkSpeed == host.ai.walkSpeed && remote.ai.runSpeed == host.ai.runSpeed)
        println("PLAYER_JOIN_ORDERING_CHECKS_PASS")
    }
}
