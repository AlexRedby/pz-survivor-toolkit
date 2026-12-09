package net.alexredby.pztoolkitjavapatches

import java.lang.reflect.Field
import zombie.network.packets.ItemStatsPacket

/** Shared packet compatibility; each correction binds only the fields it needs. */
internal object ItemStatsPacketBinding {
    val supported =
        BytecodeSupport.supports(
            "zombie/network/packets/ItemStatsPacket.class",
            "a553efea09930272533fb4c8155ccc464069f7c6577996b1bbde35531925c3a7",
        )

    fun field(name: String, type: Class<*>): Field =
        ItemStatsPacket::class.java.getDeclaredField(name).apply {
            if (this.type != type) throw NoSuchFieldException("$name type")
            isAccessible = true
        }

    fun fields(type: Class<*>, vararg names: String): Array<Field> =
        Array(names.size) { index -> field(names[index], type) }
}
