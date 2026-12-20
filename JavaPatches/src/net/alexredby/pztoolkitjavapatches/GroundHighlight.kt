package net.alexredby.pztoolkitjavapatches

import se.krka.kahlua.integration.annotations.LuaMethod
import zombie.iso.IsoCell
import zombie.iso.objects.IsoWorldInventoryObject

/** Aggregate native reads for the Lua highlighter; discovery and highlight writes remain in Lua. */
object GroundHighlight {
    @JvmField
    internal val SUPPORTED =
        BytecodeSupport.supports(
            "zombie/iso/IsoObject.class",
            "1a2092b2290a4ef8b85506a6d56fe80ebb6625b56ce3966274a924b77c18eb26",
        ) &&
            BytecodeSupport.supports(
                "zombie/iso/objects/IsoWorldInventoryObject.class",
                "12edc00703293816a009ca8fc049d4ff01f6238da5624274686f5127e884d31c",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/IsoGridSquare.class",
                "18df2aee0b4ddadc394acd6ff2e6ed036210d1c671531312282c1b0154fa2ad7",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/IsoCell.class",
                "46d715e0ae656a2d5f7f6e36fadf8d3a538a9dc57c2555c534e66b7e17256a0f",
            ) &&
            BytecodeSupport.supports(
                "zombie/inventory/InventoryItem.class",
                "c587bc6692e34bbdcd41fdd7b08fa392da84b685e66557602b007f0e41397de5",
            ) &&
            BytecodeSupport.supports(
                "zombie/scripting/objects/Item.class",
                "f56f498a13621da78e7ab7f0430373acb9520c1d78f3a729b39ed0b72a0a4eb3",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/textures/ColorInfo.class",
                "ed39ba090c8577ee1b2c83a85b7b52445cdfca6b75b657abb3af7181a7b807ce",
            )

    @JvmStatic
    @LuaMethod(name = "toolkitGroundHighlightDistance", global = true)
    fun distance(
        objectOnGround: IsoWorldInventoryObject?,
        cell: IsoCell?,
        playerNum: Int,
        z: Double,
        x: Double,
        y: Double,
        maxRadius: Double,
    ): Double? = readDistance(objectOnGround, cell, playerNum, z, x, y, maxRadius, SUPPORTED)

    /** Nil means unavailable; a negative distance means that the current object is ineligible. */
    internal fun readDistance(
        objectOnGround: IsoWorldInventoryObject?,
        cell: IsoCell?,
        playerNum: Int,
        z: Double,
        x: Double,
        y: Double,
        maxRadius: Double,
        supported: Boolean,
    ): Double? {
        if (!supported) return null
        val current = objectOnGround ?: return -1.0
        val square = current.getSquare()
        val item = current.getItem()
        if (square == null || item == null || item.getWorldItem() !== current) return -1.0
        if (square.getZ().toDouble() != z) return -1.0
        if (
            cell == null ||
                cell.getGridSquare(square.getX(), square.getY(), square.getZ()) !== square
        )
            return -1.0
        if (!square.isCanSee(playerNum)) return -1.0
        if (!current.getDoRender() || current.getTargetAlpha(playerNum) <= 0f) return -1.0
        // Preserve the Lua getter dispatch and its missing-script error instead of hiding it.
        if (item.getScriptItem().isWorldRender() != true) return -1.0
        // Native positions are floats, but Lua promotes each one before subtraction/arithmetic.
        val dx = current.getWorldPosX().toDouble() - x
        val dy = current.getWorldPosY().toDouble() - y
        val distance = dx * dx + dy * dy
        return if (distance <= maxRadius * maxRadius) distance else -1.0
    }

    @JvmStatic
    @LuaMethod(name = "toolkitGroundHighlightMatches", global = true)
    fun matches(
        objectOnGround: IsoWorldInventoryObject?,
        playerNum: Int,
        packedOutline: Int,
        attached: Boolean,
        r: Double,
        g: Double,
        b: Double,
        a: Double,
    ): Boolean? =
        readMatches(objectOnGround, playerNum, packedOutline, attached, r, g, b, a, SUPPORTED)

    internal fun readMatches(
        objectOnGround: IsoWorldInventoryObject?,
        playerNum: Int,
        packedOutline: Int,
        attached: Boolean,
        r: Double,
        g: Double,
        b: Double,
        a: Double,
        supported: Boolean,
    ): Boolean? {
        if (!supported) return null
        val current = objectOnGround ?: return false
        val colour = current.getHighlightColor(playerNum)
        return current.isHighlighted(playerNum) &&
            current.isOutlineHighlight(playerNum) &&
            current.isOutlineHlAttached(playerNum) == attached &&
            current.getOutlineHighlightCol(playerNum) == packedOutline &&
            colour.getR().toDouble() == r &&
            colour.getG().toDouble() == g &&
            colour.getB().toDouble() == b &&
            colour.getA().toDouble() == a
    }
}
