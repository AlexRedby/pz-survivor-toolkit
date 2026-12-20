package net.alexredby.pztoolkitjavapatches

import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.HexFormat

/** Send the restored flag with the first world-item packet from a Neat Crafting return. */
internal object NeatPlacementSource {
    const val TARGET = "media/lua/shared/TimedActions/ISDropWorldItemAction.lua"
    private const val INPUT = "0ec61d6099040c580307b1ea7429626c8f484af1505739eca7017c606bf43791"
    private const val OUTPUT = "4cbcd9efc479f9b48802889c496eaaa2d3e09c27f9d63a9dbdf70f558a28086c"
    private const val STOCK = "worldItem:getWorldItem():setExtendedPlacement(false)"
    private const val RESTORED = "worldItem:getWorldItem():setExtendedPlacement(" +
        "self.Type == \"NC_ReturnPlacedItemAction\" and self.ncExtendedPlacement == true)"

    @JvmStatic
    fun transformSource(source: String): String {
        if (sha256(source) != INPUT) return source
        val result = source.replace(STOCK, RESTORED)
        return if (sha256(result) == OUTPUT) result else source
    }

    private fun sha256(source: String): String = HexFormat.of().formatHex(
        MessageDigest.getInstance("SHA-256").digest(source.toByteArray(StandardCharsets.UTF_8)),
    )
}
