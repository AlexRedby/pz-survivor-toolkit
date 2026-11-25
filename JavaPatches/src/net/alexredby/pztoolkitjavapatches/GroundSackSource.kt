package net.alexredby.pztoolkitjavapatches

import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.HexFormat

/** Exact stock native payment observation. Provider/Reader ownership belongs to NativeIgnitionSource. */
internal object GroundSackSource {
    const val TARGET = "media/lua/shared/BuildingObjects/TimedActions/ISShovelGround.lua"
    private const val INPUT = "51c8678c140a8220d61b491294b416a75e8241454e2f6d9475b34f76001171ac"
    private const val OUTPUT = "069875c5e0418e17bce8f103c4bca25f0a1ca888985b3cc950ca62bd3e92832a"
    private const val CLASS = "ISShovelGround = ISBaseTimedAction:derive(\"ISShovelGround\");"
    private const val SELECTED = "\tlocal type,o = ISShovelGroundCursor.GetDirtGravelSand(sq)"
    private const val SELECTED_PROOF = "; local toolkitGroundSelected=o==self.sandTile and ((type==\"dirt\" and self.newBag==\"Base.Dirtbag\") or (type==\"sand\" and self.newBag==\"Base.Sandbag\") or (type==\"gravel\" and self.newBag==\"Base.Gravelbag\"))"
    private const val PAYMENT = "\t\t\t\tsendEquip(self.character)"
    private const val HOOK = "; if toolkitGroundSelected then pcall(function() local toolkit=PZSurvivorToolkit; local kind=_G.type; if kind(toolkit)==\"table\" then local results=toolkit.GroundSackResults; if kind(results)==\"table\" then local created=results.created; if kind(created)==\"function\" then created(self,item) end end end end) end"

    private fun sha256(source: String): String = HexFormat.of().formatHex(
        MessageDigest.getInstance("SHA-256").digest(source.toByteArray(StandardCharsets.UTF_8)),
    )

    @JvmStatic
    fun transformSource(target: String?, source: String?): String? {
        if (target != TARGET || source == null || sha256(source) != INPUT) return source
        if (source.indexOf(CLASS) < 0 || source.indexOf(CLASS) != source.lastIndexOf(CLASS)
            || source.indexOf(SELECTED) < 0 || source.indexOf(SELECTED) != source.lastIndexOf(SELECTED)
            || source.indexOf(PAYMENT) < 0 || source.indexOf(PAYMENT) != source.lastIndexOf(PAYMENT)) return source
        // Keep insertions inline: all existing native closure line identities stay unchanged.
        // Observe only the actual AddItem local after native uses, hands and packets are committed.
        // Errors in optional Toolkit observation cannot abort the paid native action.
        val result = source.replace(CLASS, CLASS + " ISShovelGround.toolkitGroundResults=true;")
            .replace(SELECTED, SELECTED + SELECTED_PROOF)
            .replace(PAYMENT, PAYMENT + HOOK)
        return if (sha256(result) == OUTPUT) result else source
    }
}
