package net.alexredby.pztoolkitjavapatches

import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.HexFormat

/** Send the restored flag with the first world-item packet from a Neat Crafting return. */
internal object NeatPlacementSource {
    const val TARGET = "media/lua/shared/TimedActions/ISDropWorldItemAction.lua"
    private const val INPUT = "1a1db7308a9cee66889ed197320d8ceb9a8373fcdf557d8e14d27b10ef644db3"
    private const val OUTPUT = "bae78923bf9a30eadc4577b23708c30c788a9335087bf489543c98b89969138e"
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
