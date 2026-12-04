package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import kotlin.math.abs
import me.zed_0xff.zombie_buddy.Accessor
import se.krka.kahlua.j2se.KahluaTableImpl
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.core.NetTimedAction
import zombie.entity.components.fluids.Fluid
import zombie.entity.components.fluids.FluidContainer
import zombie.inventory.InventoryItem
import zombie.inventory.types.DrainableComboItem
import zombie.iso.IsoGridSquare
import zombie.iso.IsoWorld
import zombie.iso.SpriteDetails.IsoFlagType
import zombie.iso.objects.IsoDeadBody
import zombie.iso.objects.IsoFire
import zombie.network.GameServer
import zombie.network.fields.character.ConnectionPlayer

/** A successful Lua return still permits the engine to reject fire creation. */
internal object CorpseBurnOutcomes {
    internal const val KIND = "ISBurnCorpseAction"
    private const val COMPLETE = "5f5b4c86708e641e0867010df383d6071428873ff7dbdfc6182f1afb474b7c97"

    private val supported by lazy {
        ActionAcknowledgements.SUPPORTED && arrayOf(
            "zombie/characters/IsoGameCharacter.class" to "1ccabc492ba130f51486bf38a8400334545852253bbac9c46fff71242ab672f6",
            "zombie/iso/objects/IsoDeadBody.class" to "fb87341ddc3a07b1b61225444097d2e23ce8a3642f82664142016d4bd7950da6",
            "zombie/iso/objects/IsoFireManager.class" to "d1aa27f2fd97ae4120d7bcc5be31e9e1009b2ae408cffdd1bce56f3b5c9afb72",
            "zombie/iso/objects/IsoFire.class" to "3504dba3407795a91bd3f65938d9d4383d8577969df5a4ac60e6495523f32560",
            "zombie/inventory/InventoryItem.class" to "b45d4438636509d992aaa7b7505ef8323cd898947efc27bf1f7e762951d6643d",
            "zombie/inventory/types/DrainableComboItem.class" to "d5b4926058d77e6f889339ccffb4c8996fd1a93cdd49aec3786fd631b8ba51ea",
            "zombie/entity/components/fluids/FluidContainer.class" to "d974c19ef337dda0c5de0b26c0910247c6ee62619056b64254224940a4b0c871",
        ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
    }
    private val paid = WeakHashMap<NetTimedAction, String>()

    class Completion internal constructor(
        internal val action: NetTimedAction, internal val token: String, internal val table: KahluaTableImpl,
        internal val actor: IsoPlayer, internal val corpse: IsoDeadBody, internal val square: IsoGridSquare,
        internal val can: InventoryItem, internal val starter: DrainableComboItem, internal val uses: Int,
        internal val disappears: Boolean,
        internal val fluid: FluidContainer, internal val before: Float, internal val dose: Double,
    )

    private fun carried(actor: IsoPlayer, item: InventoryItem) =
        item.container === actor.inventory && actor.inventory.getItemById(item.id.toLong()) === item

    private fun selectedCorpse(corpse: IsoDeadBody, square: IsoGridSquare): Boolean =
        corpse.square === square && corpse.staticMovingObjectIndex >= 0 &&
            square.staticMovingObjects.contains(corpse) &&
            IsoWorld.instance.currentCell?.getGridSquare(square.x, square.y, square.z) === square

    private fun nativeBody(table: KahluaTableImpl) =
        !table.delegate.containsKey("complete") && PetrolIgnitionOutcomes.original(table, "complete", COMPLETE)

    @JvmStatic fun enter(action: NetTimedAction): Completion? {
        if (action.type != KIND || !GameServer.server || !supported || action.javaClass != NetTimedAction::class.java ||
            LuaManager.thread?.debugOwnerThread !== Thread.currentThread()) return null
        val token = ActionAcknowledgements.token(action) ?: return null
        val table = PetrolIgnitionOutcomes.direct(action.action) ?: return null
        if (!nativeBody(table)) return null
        val actor = table.delegate["character"] as? IsoPlayer ?: return null
        val corpse = table.delegate["corpse"] as? IsoDeadBody ?: return null
        val starter = table.delegate["lighter"] as? DrainableComboItem ?: return null
        val can = table.delegate["petrol"] as? InventoryItem ?: return null
        if (table.delegate["netAction"] !== action ||
            Accessor.tryGet<ConnectionPlayer>(action, "player", null)?.getPlayer() !== actor ||
            starter.javaClass != DrainableComboItem::class.java ||
            starter.replaceOnDeplete != null || starter.currentUses <= 0 ||
            actor.primaryHandItem !== starter || actor.secondaryHandItem !== can ||
            !carried(actor, starter) || !carried(actor, can)) return null
        val square = corpse.square ?: return null
        if (!selectedCorpse(corpse, square) || square.has(IsoFlagType.burning) ||
            square.objects.any { it is IsoFire && !it.smoke }) return null
        val fluid = can.fluidContainer ?: return null
        val dose = PetrolIgnitionOutcomes.direct(LuaManager.env.rawget("ZomboidGlobals"))
            ?.delegate?.get("BurnCorpsePetrolAmount") as? Double ?: return null
        val before = fluid.amount
        if (fluid.javaClass != FluidContainer::class.java || !before.isFinite() || !dose.isFinite() ||
            dose <= 0.0 || before.toDouble() < dose || !fluid.contains(Fluid.Petrol)) return null
        val disappears = starter.isDisappearOnUse && !starter.isKeepOnDeplete
        return Completion(action, token, table, actor, corpse, square, can, starter, starter.currentUses, disappears, fluid, before, dose)
    }

    private fun exactStarterDebit(s: Completion): Boolean {
        val uses = s.uses - 1
        if (s.starter.currentUses != uses) return false
        if (uses > 0 || !s.disappears) return carried(s.actor, s.starter)
        return s.actor.inventory.getItemById(s.starter.id.toLong()) == null && s.actor.primaryHandItem !== s.starter
    }

    @JvmStatic fun leave(s: Completion?, result: Boolean, failure: Throwable?) {
        if (s == null || failure != null || !result || ActionAcknowledgements.token(s.action) != s.token ||
            s.action.action !== s.table || s.table.delegate["netAction"] !== s.action ||
            s.table.delegate["character"] !== s.actor || s.table.delegate["corpse"] !== s.corpse ||
            s.table.delegate["petrol"] !== s.can || s.table.delegate["lighter"] !== s.starter ||
            !carried(s.actor, s.can) || s.can.fluidContainer !== s.fluid || !nativeBody(s.table) ||
            !selectedCorpse(s.corpse, s.square) || !s.square.has(IsoFlagType.burning) ||
            s.square.objects.none { it is IsoFire && !it.smoke && it.square === s.square }) return
        val after = s.fluid.amount
        val expected = (s.before.toDouble() - s.dose).toFloat().coerceAtLeast(0f)
        val tolerance = maxOf(0.000001f, Math.ulp(expected) * 4f)
        if (!after.isFinite() || after < 0f || after >= s.before || tolerance >= s.dose / 16 ||
            abs(after - expected) > tolerance || !exactStarterDebit(s)) return
        synchronized(paid) { paid[s.action] = s.token }
    }

    @JvmStatic fun take(action: NetTimedAction, token: String, state: String): String? {
        val own = synchronized(paid) { paid.remove(action) }
        return if (state == "completed" && own == token) "completed" else null
    }
}
