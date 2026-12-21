package net.alexredby.pztoolkitjavapatches

import net.alexredby.pztoolkitjavapatches.NativeFixtureAccess.bare
import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.core.NetTimedAction
import zombie.core.Transaction.TransactionState
import zombie.core.properties.PropertyContainer
import zombie.inventory.InventoryItem
import zombie.inventory.types.DrainableComboItem
import zombie.iso.IsoGridSquare
import zombie.iso.IsoMovingObject
import zombie.iso.SpriteDetails.IsoFlagType
import zombie.iso.objects.IsoDeadBody
import zombie.iso.objects.IsoFire
import zombie.network.fields.character.ConnectionPlayer
import zombie.scripting.objects.Item

/**
 * Check the stock Kahlua callback identity and the outgoing server receipt.
 * The fixture simulates world and inventory changes between the two hooks.
 */
internal object CorpseBurnOutcomeChecks {
    fun run(player: IsoPlayer, can: InventoryItem, square: IsoGridSquare,
            done: (NetTimedAction, TransactionState) -> Any?) {
        val root = player.inventory
        val fluid = can.fluidContainer
        val previousPrimary = player.primaryHandItem
        val previousSecondary = player.secondaryHandItem
        val source = LuaManager.env.rawget(CorpseBurnOutcomes.KIND) as KahluaTable
        NativeFixtureAccess.set(square, "properties", PropertyContainer())
        NativeFixtureAccess.set(square, "staticMovingObjects", ArrayList<IsoMovingObject>())
        val corpse = bare(IsoDeadBody::class.java).apply { this.square = square }
        val fire = bare(IsoFire::class.java).apply { this.square = square }
        val starter = bare(DrainableComboItem::class.java).apply {
            id = 7421
            module = "Base"; type = "Matches"; name = "Matches"
            scriptItem = bare(Item::class.java).apply { disappearOnUse = true }
            useDelta = .1f
        }
        fun fresh(uses: Int = 3): NetTimedAction {
            square.objects.remove(fire)
            square.properties.unset(IsoFlagType.burning)
            square.staticMovingObjects.clear()
            square.staticMovingObjects.add(corpse)
            fluid.adjustAmount(1f)
            if (!root.items.contains(starter)) root.items.add(starter)
            starter.container = root
            starter.currentUses = uses
            NativeFixtureAccess.set(player, "primaryHandItem", starter)
            NativeFixtureAccess.set(player, "secondaryHandItem", can)
            return NetTimedAction().apply {
                type = CorpseBurnOutcomes.KIND
                NativeFixtureAccess.set(this, "id", 45.toByte())
                NativeFixtureAccess.set(this, "state", TransactionState.Accept)
                NativeFixtureAccess.get<ConnectionPlayer>(this, "player").set(player)
                action = LuaManager.platform.newTable().also {
                    it.metatable = source
                    it.rawset("netAction", this)
                    it.rawset("character", player)
                    it.rawset("corpse", corpse)
                    it.rawset("petrol", can)
                    it.rawset("lighter", starter)
                }
                ActionAcknowledgements.started(this)
            }
        }
        fun light() {
            square.properties.set(IsoFlagType.burning)
            square.objects.add(fire)
        }
        fun settle(uses: Int = 3, state: TransactionState = TransactionState.Done,
                   after: () -> Unit = {}): Any? {
            val action = fresh(uses)
            val completion = checkNotNull(CorpseBurnOutcomes.enter(action)) { "Stock corpse burn rejected at entry" }
            light()
            fluid.adjustAmount(.9f)
            starter.currentUses = uses - 1
            if (uses == 1) {
                root.items.remove(starter)
                starter.container = null
                NativeFixtureAccess.set(player, "primaryHandItem", null)
            }
            after()
            CorpseBurnOutcomes.leave(completion, true, null)
            val result = done(action, state)
            check(CorpseBurnOutcomes.take(action, completion.token, "completed") == null)
            return result
        }
        try {
            check(settle() == "completed")
            check(settle(uses = 1) == "completed")
            check(settle { square.objects.remove(fire) } == null)
            check(settle { square.staticMovingObjects.clear() } == null)
            check(settle { fluid.adjustAmount(.8f) } == null)
            check(settle { starter.currentUses = 3 } == null)
            check(settle(uses = 1) { root.items.add(starter) } == null)
            check(settle(state = TransactionState.Reject) == null)
            val lit = fresh()
            light()
            check(CorpseBurnOutcomes.enter(lit) == null)
            check(done(lit, TransactionState.Done) == null)
            val replaced = fresh()
            replaced.action.rawset("complete", source.rawget("complete"))
            check(CorpseBurnOutcomes.enter(replaced) == null)
            check(done(replaced, TransactionState.Done) == null)
        } finally {
            root.items.remove(starter)
            NativeFixtureAccess.set(player, "primaryHandItem", previousPrimary)
            NativeFixtureAccess.set(player, "secondaryHandItem", previousSecondary)
        }
        println("CORPSE_BURN_OUTCOME_CHECKS_PASS (selected target, new fire, exact fuel and starter debits)")
    }
}
