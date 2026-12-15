package net.alexredby.pztoolkitjavapatches

import zombie.characters.IsoPlayer
import zombie.core.raknet.UdpConnection
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.IConnection
import zombie.network.PacketTypes.PacketType

/** A joining peer must register each existing player before applying that player's movement state. */
object PlayerJoinOrdering {
    @JvmField
    val SUPPORTED =
        arrayOf(
            "network/GameServer" to
                "d984675913b7b4e65734f6ff44cbbee9733ec1aa2f8855dc0fdc39eeb8fc9f9c",
            "network/packets/connection/ConnectedPacket" to
                "9117dd60bb425532edc00bbe401b12dc53c09fe27bd629648c6ae1ed673a712e",
            "network/packets/character/PlayerInjuriesPacket" to
                "8258a4a51a01840b50d55defee03c1affb34cd3a31f3796e28e9fa91b6b606f7",
            "network/fields/character/ConnectionPlayer" to
                "bf819e9648481bbf87ed9b13cf4de7e335f0fe45119550582364eda02da55765",
            "network/packets/INetworkPacket" to
                "af36db0879cbb5baefa20e83e9588ea37ce22398f1da601da565621902935fee",
            "network/PacketTypes\$PacketType" to
                "c1de02024a0266cc138d88bf09af11adc441f7f02140200505328272c988551a",
            "network/IConnection" to
                "dbb3bf66fd3c64aa74ba57ec774606bb8101645f9ebdd0adae791d86c97acdd9",
            "core/raknet/UdpConnection" to
                "7ba6e858dae572c91d23b1ce9c2825ff8c155e95115650734782771ae756b097",
        ).all { (name, hash) -> BytecodeSupport.supports("zombie/$name.class", hash) }

    // Only the matching replay uses this view. The native sender owns serialization, packet
    // caching, priority, reliability and cancellation. Never change the shared PacketType.
    class Join internal constructor(val recipient: UdpConnection) : IConnection by recipient {
        internal var pending: IsoPlayer? = null

        override fun endPacket(priority: Int, reliability: Int, channel: Byte) {
            recipient.endPacket(priority, reliability, PacketType.ConnectedPlayer.orderingChannel)
        }
    }

    private val current = ThreadLocal<Join>()

    @JvmStatic
    fun begin(recipient: IConnection?): Join? {
        val previous = current.get()
        if (SUPPORTED && GameServer.server && !GameClient.client && recipient is UdpConnection)
            current.set(Join(recipient))
        else current.remove()
        return previous
    }

    @JvmStatic
    fun end(previous: Join?) {
        if (previous == null) current.remove() else current.set(previous)
    }

    @JvmStatic
    fun route(recipient: IConnection?, type: PacketType?, values: Array<Any?>?): IConnection? {
        if (type != PacketType.ConnectedPlayer && type != PacketType.PlayerInjuries) return recipient
        val join = current.get() ?: return recipient
        if (recipient !== join.recipient) return recipient
        if (type == PacketType.ConnectedPlayer) {
            // A reply registers the joining peer itself. Only a remote actor has a paired replay.
            join.pending =
                if (values?.size == 2 && values[1] == false) values[0] as? IsoPlayer else null
            return recipient
        }
        val actor = join.pending ?: return recipient
        if (values?.singleOrNull() !== actor) return recipient
        join.pending = null
        return join
    }
}
