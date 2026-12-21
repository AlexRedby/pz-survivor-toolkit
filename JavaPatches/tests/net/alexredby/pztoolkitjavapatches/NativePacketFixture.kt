package net.alexredby.pztoolkitjavapatches

import java.util.Deque
import sun.misc.Unsafe
import zombie.core.raknet.UdpConnection
import zombie.network.PacketTypes.PacketType
import zombie.network.PacketsCache
import zombie.network.packets.INetworkPacket

/** Avoid opening RakNet. The native send path still needs its per-connection rate history. */
internal fun <T : UdpConnection> socketFreeConnection(
    unsafe: Unsafe,
    type: Class<T>,
    vararg handlers: Pair<PacketType, INetworkPacket>,
): T {
    val connection = type.cast(unsafe.allocateInstance(type))
    // Some recording connections have their own "packets" field. Only seed the game's cache.
    fun cache(name: String, value: Any) =
        NativeFixtureAccess.field(PacketsCache::class.java, name).set(connection, value)

    cache("limits", HashMap<PacketType, Deque<Long>>())
    if (handlers.isNotEmpty()) {
        cache("packets", hashMapOf(*handlers))
        cache("hashes", HashMap<PacketType, Int>())
    }
    return connection
}
