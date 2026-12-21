package net.alexredby.pztoolkitjavapatches

import zombie.characters.*

import java.util.ArrayList
import net.alexredby.pztoolkitjavapatches.Main
import sun.misc.Unsafe
import zombie.characters.animals.IsoAnimal
import zombie.inventory.ItemContainer
import zombie.inventory.types.AnimalInventoryItem
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.packets.character.AnimalPacket
import zombie.popman.animal.AnimalInstanceManager
import zombie.vehicles.BaseVehicle

object AnimalChecks {
    @JvmField var unsafe: Unsafe? = null

    class Animal : IsoAnimal(null) {
        override fun getAnimalTrailerSize(): Float = 3f

        // Exercise the real network packet and consumption without requiring a world for XP,
        // stress or friendship. Those effects run in the full Host scenario.
        override fun feedFromHand(player: IsoPlayer, food: zombie.inventory.InventoryItem) {
            check(GameClient.client && !GameServer.server)
            data.eatItem(food, false)
        }
    }

    private class Carrier : IsoPlayer(null) {
        var localActor = false
        override fun isLocalPlayer(): Boolean = localActor
    }

    private fun carriedAnimalJoin() {
        val allocator = checkNotNull(unsafe)
        val registry = AnimalInstanceManager.getInstance()
        val inventory = ItemContainer()
        val player = allocator.allocateInstance(Carrier::class.java) as Carrier
        player.localActor = true
        player.setHealth(100f)
        player.setInventory(inventory)
        val carried = animal().apply {
            setHealth(100f)
            onlineId = 42
            animalId = 123
        }
        fun newHolder(): AnimalInventoryItem {
            val item = allocator.allocateInstance(AnimalInventoryItem::class.java) as AnimalInventoryItem
            item.id = 456
            item.container = inventory
            // Avoid initializing the animal's script data and firing equipment callbacks.
            set(AnimalInventoryItem::class.java, item, "animal", carried)
            return item
        }
        val holder = newHolder()
        val replacement = newHolder()
        inventory.getItems().add(holder)
        set(IsoGameCharacter::class.java, player, "primaryHandItem", holder)
        set(IsoGameCharacter::class.java, player, "secondaryHandItem", holder)

        fun rejected(reason: String, previous: Double = 42.0, online: Double = 73.0) {
            val id = carried.getOnlineID()
            val original = registry.get(id)
            val target = online.toInt().toShort()
            val occupant = registry.get(target)
            val count = registry.getAnimals().size()
            require(!CarriedAnimalJoin.restore(player, holder, carried, previous, online), reason)
            require(
                carried.getOnlineID() == id && registry.get(id) === original &&
                    registry.get(target) === occupant && registry.getAnimals().size() == count,
                "rejected join changed animal registration: $reason",
            )
        }

        GameClient.client = false
        rejected("single-player")
        GameClient.client = true
        GameServer.server = true
        rejected("server")
        GameServer.server = false
        player.localActor = false
        rejected("remote player")
        player.localActor = true
        carried.heldBy = allocator.allocateInstance(IsoPlayer::class.java) as IsoPlayer
        rejected("another player's animal")
        carried.heldBy = player
        for (hand in listOf("primaryHandItem", "secondaryHandItem")) {
            set(IsoGameCharacter::class.java, player, hand, replacement)
            rejected("replaced $hand")
            set(IsoGameCharacter::class.java, player, hand, holder)
        }
        inventory.getItems()[0] = replacement
        rejected("same-ID inventory replacement")
        inventory.getItems()[0] = holder
        holder.container = ItemContainer()
        rejected("holder outside root inventory")
        holder.container = inventory
        set(AnimalInventoryItem::class.java, holder, "animal", animal())
        rejected("animal replaced inside holder")
        set(AnimalInventoryItem::class.java, holder, "animal", carried)
        rejected("stale previous ID", previous = 41.0)
        for (invalid in listOf(-1.0, 73.5, 32768.0, -32769.0, Double.NaN)) {
            rejected("invalid route $invalid", online = invalid)
        }
        val other = animal()
        registry.add(other, 73)
        rejected("occupied route")
        registry.remove(other)

        require(CarriedAnimalJoin.restore(player, holder, carried, 42.0, 73.0), "missing route")
        require(
            registry.get(73) === carried && registry.get(42) == null &&
                carried.getOnlineID().toInt() == 73 && carried.animalId == 123 &&
                carried.heldBy === player && holder.getAnimal() === carried &&
                player.getPrimaryHandItem() === holder && player.getSecondaryHandItem() === holder &&
                inventory.getItemWithID(456) === holder && holder.container === inventory,
            "join failed to preserve the carried animal and grip",
        )
        rejected("duplicate reply")
        rejected("already registered animal", previous = 73.0, online = 74.0)
        registry.remove(carried)
        carried.heldBy = null
        require(
            CarriedAnimalJoin.restore(player, holder, carried, 73.0, 73.0) &&
                registry.get(73) === carried && carried.heldBy == null,
            "matching ID with missing registry entry",
        )
        rejected("duplicate matching-ID reply", previous = 73.0)
        CarriedMealChecks.checkFeed(player, carried)
        registry.remove(carried)
    }

    @JvmStatic
    fun set(owner: Class<*>, target: Any?, name: String?, value: Any?) {
        val field = owner.getDeclaredField(name)
        field.setAccessible(true)
        field.set(target, value)
    }

    @JvmStatic
    fun require(condition: Boolean, message: String) {
        if (!condition) throw AssertionError(message)
    }

    @JvmStatic
    fun animal(): Animal =
        (unsafe ?: throw NullPointerException()).allocateInstance(Animal::class.java) as Animal

    @JvmStatic
    fun trailer(animal: Animal, other: Animal): BaseVehicle {
        val vehicle =
            (unsafe ?: throw NullPointerException()).allocateInstance(BaseVehicle::class.java)
                as BaseVehicle
        set(
            BaseVehicle::class.java,
            vehicle,
            "animals",
            ArrayList(java.util.List.of(animal, other)),
        )
        vehicle.setCurrentTotalAnimalSize(6f)
        animal.setVehicle(vehicle)
        other.setVehicle(vehicle)
        return vehicle
    }

    @JvmStatic
    fun ai(animal: IsoGameCharacter?): NetworkPlayerAI {
        val ai =
            (unsafe ?: throw NullPointerException()).allocateInstance(NetworkPlayerAI::class.java)
                as NetworkPlayerAI
        set(NetworkCharacterAI::class.java, ai, "character", animal)
        return ai
    }

    @JvmStatic
    fun main(args: Array<String>) {
        val field = Unsafe::class.java.getDeclaredField("theUnsafe")
        field.setAccessible(true)
        unsafe = field.get(null) as Unsafe
        GameClient.client = true
        require(Main.ANIMAL_SUPPORTED, "unsupported animal decoder baseline")
        for (location in byteArrayOf(0, 1, 3)) {
            val animal = animal()
            val other = animal()
            animal.onlineId = 42
            animal.animalId = 123
            val vehicle = trailer(animal, other)
            val ai = ai(animal)
            vehicle.getAnimals().add(animal)
            vehicle.setCurrentTotalAnimalSize(9f)
            val packet = AnimalPacket()
            packet.location = location
            Main.AnimalTrailerLocation.enter(ai, packet)
            require(
                animal.getVehicle() == null && !vehicle.getAnimals().contains(animal),
                "stale trailer membership retained",
            )
            require(
                vehicle.getAnimals().size == 1 &&
                    vehicle.getAnimals()[0] === other &&
                    other.getVehicle() === vehicle,
                "unrelated animal changed",
            )
            require(vehicle.getCurrentTotalAnimalSize() == 3f, "capacity not recomputed")
            require(
                animal.onlineId.toInt() == 42 && animal.animalId == 123,
                "animal identity changed",
            )
            Main.AnimalTrailerLocation.enter(ai, packet)
            require(
                vehicle.getAnimals().size == 1 && vehicle.getCurrentTotalAnimalSize() == 3f,
                "repeat snapshot changed capacity",
            )
        }
        for (location in byteArrayOf(2, -1, 4)) {
            val animal = animal()
            val other = animal()
            val vehicle = trailer(animal, other)
            val packet = AnimalPacket()
            packet.location = location
            Main.AnimalTrailerLocation.enter(ai(animal), packet)
            require(
                animal.getVehicle() === vehicle &&
                    vehicle.getAnimals().size == 2 &&
                    vehicle.getCurrentTotalAnimalSize() == 6f,
                "trailer or unknown location mutated",
            )
        }
        val animal = animal()
        val other = animal()
        val vehicle = trailer(animal, other)
        val packet = AnimalPacket()
        packet.location = 3
        GameClient.client = false
        Main.AnimalTrailerLocation.enter(ai(animal), packet)
        require(
            animal.getVehicle() === vehicle && vehicle.getAnimals().size == 2,
            "server behavior changed",
        )
        GameClient.client = true
        Main.AnimalTrailerLocation.enter(
            ai(
                (unsafe ?: throw NullPointerException()).allocateInstance(IsoPlayer::class.java)
                    as IsoPlayer,
            ),
            packet,
        )
        Main.AnimalTrailerLocation.enter(ai(animal), null)
        require(!Main.AnimalTrailerLocation.disabled, "valid snapshots disabled reconciliation")
        carriedAnimalJoin()
        println(
            "ANIMAL_CHECKS_PASS (world/hutch/item, identity, duplicate membership, capacity, repeat, trailer/unknown, server/player guards, carried animal join)",
        )
    }
}
