package net.alexredby.pztoolkitjavapatches

import zombie.characters.IsoPlayer
import zombie.characters.animals.IsoAnimal
import zombie.inventory.types.AnimalInventoryItem

/** The held animal is the live item in both hands and in the owner's direct inventory. */
internal object CarriedAnimals {
    private val supported =
        arrayOf(
                "characters/animals/IsoAnimal" to
                    "939135bc5c4a44b42d41ee1d7ea84707bd9cb47ea10904b32a6441478bcdebc8",
                "inventory/types/AnimalInventoryItem" to
                    "93db171a2330f84cd12e65e1f9e6d54b7ed6b15ad83dc220d55d5aa13d3e8d9b",
                "characters/IsoPlayer" to
                    "a0eac6432d3d8a434e27d447f43e4ebf6045e340a0979f379b86d794b6563ac5",
                "inventory/ItemContainer" to
                    "b96555d28d018fbe576e53fd3908f9ebaf674ad6534fb607980339840908d409",
                "popman/animal/AnimalInstanceManager" to
                    "edaf2d3ce605b2e27a407eac8197523c4a9597fb2a0b8fc743e474c244d4ef95",
                "network/IsoObjectID" to
                    "07bda0283a8d09bf08f10711c1809cb6d74dc933daea33e2c21c692c6a708145",
                "characters/IsoGameCharacter" to
                    "5d10d108bb5980fe625a5e46e1618c8a662c503800ea887e47d17de0227d29d6",
            )
            .all { (name, hash) -> BytecodeSupport.supports("zombie/$name.class", hash) }

    fun matches(player: IsoPlayer, holder: AnimalInventoryItem, animal: IsoAnimal): Boolean {
        if (!supported || player.isDead) return false
        val root = player.inventory ?: return false
        return player.primaryHandItem === holder &&
            player.secondaryHandItem === holder &&
            holder.container === root &&
            root.getItemWithID(holder.getID()) === holder &&
            holder.animal === animal &&
            !animal.isDead &&
            !animal.isExistInTheWorld &&
            animal.vehicle == null &&
            (animal.heldBy == null || animal.heldBy === player)
    }
}
