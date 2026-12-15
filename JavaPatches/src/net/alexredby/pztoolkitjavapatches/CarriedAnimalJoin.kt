package net.alexredby.pztoolkitjavapatches

import se.krka.kahlua.integration.annotations.LuaMethod
import zombie.characters.IsoPlayer
import zombie.characters.animals.IsoAnimal
import zombie.inventory.types.AnimalInventoryItem
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.popman.animal.AnimalInstanceManager

/** The local player loads the saved animal without the server's new online ID. */
object CarriedAnimalJoin {
    private val supported = arrayOf(
        "characters/animals/IsoAnimal" to "939135bc5c4a44b42d41ee1d7ea84707bd9cb47ea10904b32a6441478bcdebc8",
        "inventory/types/AnimalInventoryItem" to "93db171a2330f84cd12e65e1f9e6d54b7ed6b15ad83dc220d55d5aa13d3e8d9b",
        "characters/IsoPlayer" to "a0eac6432d3d8a434e27d447f43e4ebf6045e340a0979f379b86d794b6563ac5",
        "inventory/ItemContainer" to "b96555d28d018fbe576e53fd3908f9ebaf674ad6534fb607980339840908d409",
        "popman/animal/AnimalInstanceManager" to "edaf2d3ce605b2e27a407eac8197523c4a9597fb2a0b8fc743e474c244d4ef95",
        "network/IsoObjectID" to "07bda0283a8d09bf08f10711c1809cb6d74dc933daea33e2c21c692c6a708145",
        "characters/IsoGameCharacter" to "5d10d108bb5980fe625a5e46e1618c8a662c503800ea887e47d17de0227d29d6",
    ).all { (name, hash) -> BytecodeSupport.supports("zombie/$name.class", hash) }

    @JvmStatic
    @LuaMethod(name = "toolkitRestoreCarriedAnimal", global = true)
    fun restore(
        player: IsoPlayer?,
        holder: AnimalInventoryItem?,
        animal: IsoAnimal?,
        previous: Double,
        online: Double,
    ): Boolean {
        if (!supported || !GameClient.client || GameServer.server || player == null ||
            !player.isLocalPlayer || player.isDead || holder == null || animal == null) return false
        val root = player.inventory ?: return false
        if (player.primaryHandItem !== holder || player.secondaryHandItem !== holder ||
            holder.container !== root || root.getItemWithID(holder.getID()) !== holder ||
            holder.animal !== animal || animal.isDead || animal.isExistInTheWorld ||
            animal.vehicle != null || (animal.heldBy != null && animal.heldBy !== player)) return false

        val old = animal.getOnlineID()
        val id = online.toInt().toShort()
        if (old.toDouble() != previous || id.toDouble() != online || id.toInt() == -1) return false
        val registry = AnimalInstanceManager.getInstance()
        // add removes by object and overwrites the destination. Never evict
        // another animal or move a live registration after a delayed reply.
        if (registry.get(old) === animal || registry.get(id) != null) return false
        registry.add(animal, id)
        return true
    }
}
