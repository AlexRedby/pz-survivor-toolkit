package net.alexredby.pztoolkitjavapatches

import net.alexredby.pztoolkitjavapatches.NativeFixtureAccess.bare
import se.krka.kahlua.j2se.J2SEPlatform
import zombie.Lua.LuaManager
import zombie.characters.CharacterStat
import zombie.characters.IsoPlayer
import zombie.characters.Stats
import zombie.characters.animals.IsoAnimal
import zombie.core.NetTimedAction
import zombie.inventory.types.DrainableComboItem
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.scripting.objects.Item

/** Use the already registered carried animal and exact owner from the join check. */
internal object CarriedMealChecks {
    fun checkFeed(player: IsoPlayer, animal: IsoAnimal) {
        val platform = LuaManager.platform
        val client = GameClient.client
        val server = GameServer.server
        try {
            LuaManager.platform = J2SEPlatform()
            GameClient.client = false
            GameServer.server = true
            val stats = Stats()
            NativeFixtureAccess.set(animal, "stats", stats)
            stats.set(CharacterStat.HUNGER, .56f)
            stats.set(CharacterStat.THIRST, .56f)
            val root = player.inventory
            val bag =
                bare(DrainableComboItem::class.java).apply {
                    module = "Base"
                    type = "AnimalFeedBag"
                    id = 778
                    scriptItem = bare(Item::class.java).apply { animalFeedType = "grain" }
                    useDelta = .1f
                    currentUses = 1
                    container = root
                }
            root.items.add(bag)
            val action =
                NetTimedAction().apply {
                    type = CarriedMealReceipt.KIND
                    action =
                        LuaManager.platform.newTable().apply {
                            rawset("character", player)
                            rawset("food", bag)
                            rawset("animal", animal)
                        }
                }
            fun snapshot(state: String) = CarriedMealReceipt.snapshot(action, player, state)
            check(snapshot("started") == null)
            action.action.rawset("netAction", action)
            val start = checkNotNull(snapshot("started"))
            check(start.rawget("carrier") == player.primaryHandItem.id.toDouble())
            check(start.rawget("animal") == animal.getAnimalID().toDouble())
            check(start.rawget("online") == animal.getOnlineID().toDouble())
            check(start.rawget("tool") == bag.id.toDouble())
            check(start.rawget("kind") == "Base.AnimalFeedBag")
            check(start.rawget("hunger") == .56f.toDouble())
            check(snapshot("completed") == null)
            bag.currentUses = 0
            check(snapshot("completed") == null)
            root.items.remove(bag)
            bag.container = null
            stats.set(CharacterStat.HUNGER, .36f)
            check(snapshot("started") == null && snapshot("canceled") == null)
            val end = checkNotNull(snapshot("completed"))
            check(
                end.rawget("hunger") == .36f.toDouble() && end.rawget("thirst") == .56f.toDouble(),
            )
            check(start.rawget("hunger") == .56f.toDouble())
            action.action.rawset("animal", null)
            check(snapshot("completed") == null)
            CarriedFoodPayloadChecks.run(player, animal)
        } finally {
            GameServer.server = server
            GameClient.client = client
            LuaManager.platform = platform
        }
    }
}
