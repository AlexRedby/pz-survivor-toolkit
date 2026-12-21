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
            "zombie/characters/IsoGameCharacter.class" to "5d10d108bb5980fe625a5e46e1618c8a662c503800ea887e47d17de0227d29d6",
            "zombie/iso/objects/IsoDeadBody.class" to "3520f2b2bdb2471ba575b1616f0212adf5dfc12e25940c52dcda7a42a5c7f2c3",
            "zombie/iso/objects/IsoFireManager.class" to "f72ff93a42e22a63b82f8473137381f11e91d7de7b7a5fdcfb9272999a4d91a0",
            "zombie/iso/objects/IsoFire.class" to "11ae96d9f95a62c3fa077f0a17eadbd6910dd9921da7d0e884f4770a922d75ca",
            "zombie/inventory/InventoryItem.class" to "c587bc6692e34bbdcd41fdd7b08fa392da84b685e66557602b007f0e41397de5",
            "zombie/inventory/types/DrainableComboItem.class" to "7d4826b6f7c1a5c797ad5e45db7d3cc52a860ab52b58f37e0fce146c0755155d",
            "zombie/entity/components/fluids/FluidContainer.class" to "8d733cd3646556fdaf7e01615498bc50882578cb75996d2afbc9667fa26c9280",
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
