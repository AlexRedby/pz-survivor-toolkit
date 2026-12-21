package net.alexredby.pztoolkitjavapatches

import java.lang.ref.WeakReference
import java.util.WeakHashMap
import me.zed_0xff.zombie_buddy.Accessor
import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.LuaManager
import zombie.characters.CharacterStat
import zombie.characters.animals.IsoAnimal
import zombie.inventory.InventoryItem
import zombie.inventory.types.AnimalInventoryItem
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.fields.character.AnimalID
import zombie.network.fields.character.ConnectionPlayer
import zombie.network.packets.character.AnimalCommandPacket

/**
 * The native client drinks from a detached copy of the remaining milk with its own random sip
 * sizes. Record only what that one packet actually changed. The ordered action receipt compares the
 * pair before accepting the server's result.
 */
object CarriedMilkPlayback {
    private val supported by lazy {
        CarriedMealReceipt.supported &&
            BytecodeSupport.supports(
                "zombie/network/fields/character/AnimalID.class",
                "23e6a28a074cb2f7310188864cd0d7cbe87dd828c8edf4401775dcfb51234141",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/fields/character/ConnectionPlayer.class",
                "bf819e9648481bbf87ed9b13cf4de7e335f0fe45119550582364eda02da55765",
            )
    }

    // The local action owns the observation. Neither a missing packet nor a canceled action
    // should keep an inventory item or a previous session alive.
    private val pending = WeakHashMap<InventoryItem, WeakReference<KahluaTable>>()

    internal fun bind(action: KahluaTable) {
        val food = action.rawget("food") as? InventoryItem ?: return
        if (food.fullType != "Base.FeedingBottle" || !supported) return
        val observation = LuaManager.platform.newTable()
        action.rawset("toolkitMilkPlayback", observation)
        pending[food] = WeakReference(observation)
    }

    @JvmStatic
    fun before(packet: AnimalCommandPacket): KahluaTable? {
        if (
            packet.type != AnimalCommandPacket.Type.FeedAnimalFromHand ||
                !GameClient.client ||
                GameServer.server ||
                pending.isEmpty() ||
                !supported
        )
            return null
        val item = packet.item ?: return null
        if (item.fullType != "Base.FeedingBottle" || item.container != null) return null
        val actor =
            Accessor.tryGet<ConnectionPlayer>(packet, "player", null)?.getPlayer() ?: return null
        if (!actor.isLocalPlayer) return null
        val root = actor.inventory ?: return null
        val bottle = root.getItemWithID(item.id) ?: return null
        if (bottle === item || bottle.fullType != item.fullType || bottle.container !== root)
            return null
        val observation = pending.remove(bottle)?.get() ?: return null
        val animal = Accessor.tryGet<AnimalID>(packet, "animalId", null)?.getAnimal() ?: return null
        val holder = actor.primaryHandItem as? AnimalInventoryItem ?: return null
        if (!CarriedAnimals.matches(actor, holder, animal)) return null
        val milk = item.fluidContainer ?: return null
        if (milk.isEmpty || !CarriedMealReceipt.pureMilk(animal, milk)) return null
        val stats = animal.stats ?: return null
        observation.rawset("actor", actor)
        observation.rawset("holder", holder)
        observation.rawset("animal", animal)
        observation.rawset("milk", milk.amount.toDouble())
        observation.rawset("beforeHunger", stats.get(CharacterStat.HUNGER).toDouble())
        observation.rawset("beforeThirst", stats.get(CharacterStat.THIRST).toDouble())
        return observation
    }

    @JvmStatic
    fun after(observation: KahluaTable) {
        val animal = observation.rawget("animal") as? IsoAnimal ?: return
        val stats = animal.stats ?: return
        observation.rawset("hunger", stats.get(CharacterStat.HUNGER).toDouble())
        observation.rawset("thirst", stats.get(CharacterStat.THIRST).toDouble())
    }
}
