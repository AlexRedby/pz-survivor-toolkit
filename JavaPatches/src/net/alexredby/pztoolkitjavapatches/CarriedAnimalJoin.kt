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
    @JvmStatic
    @LuaMethod(name = "toolkitRestoreCarriedAnimal", global = true)
    fun restore(
        player: IsoPlayer?,
        holder: AnimalInventoryItem?,
        animal: IsoAnimal?,
        previous: Double,
        online: Double,
    ): Boolean {
        if (!GameClient.client || GameServer.server || player == null || holder == null || animal == null ||
            !player.isLocalPlayer || !CarriedAnimals.matches(player, holder, animal)) return false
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
