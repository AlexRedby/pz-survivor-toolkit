package net.alexredby.pztoolkitjavapatches

import java.lang.reflect.Field
import java.util.LinkedHashMap
import java.util.concurrent.ConcurrentLinkedQueue
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.j2se.KahluaTableImpl
import zombie.Lua.LuaManager
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.core.ActionManager
import zombie.core.NetTimedAction
import zombie.core.Transaction.TransactionState
import zombie.inventory.InventoryItem
import zombie.inventory.ItemContainer
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.fields.character.ConnectionPlayer
import zombie.network.fields.character.Player

/** Server point observation only. It is neither a packet receipt nor an edit capability. */
object QueueNativeHandState {
    @JvmField internal val SUPPORTED = LuaFactApi.SUPPORTED && arrayOf(
        "zombie/core/ActionManager.class" to "499b2d6179fc96a49e150f5dcb92ee813973491e4abd50335249430080d7cf25",
        "zombie/core/Action.class" to "19eac0c47039721228c35bc23204a34899a7bee4ea97a0564e0d1f8254a3ac31",
        "zombie/core/NetTimedAction.class" to "40dda71986dfdac9ac5332ca471d25ec8fadf65ed622b3f19512e38309e206f7",
        "zombie/characters/IsoPlayer.class" to "a0eac6432d3d8a434e27d447f43e4ebf6045e340a0979f379b86d794b6563ac5",
        "zombie/characters/IsoGameCharacter.class" to "5d10d108bb5980fe625a5e46e1618c8a662c503800ea887e47d17de0227d29d6",
        "zombie/inventory/InventoryItem.class" to "c587bc6692e34bbdcd41fdd7b08fa392da84b685e66557602b007f0e41397de5",
        "zombie/inventory/ItemContainer.class" to "b96555d28d018fbe576e53fd3908f9ebaf674ad6534fb607980339840908d409",
        "zombie/network/fields/character/ConnectionPlayer.class" to "bf819e9648481bbf87ed9b13cf4de7e335f0fe45119550582364eda02da55765",
        "zombie/network/fields/character/Player.class" to "a8c0d8ef63461ccc3198e8d12fc8b00104094b7b420f8266994df8c3d3ceb75c",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
    private fun field(type: Class<*>, name: String): Field? = if (!SUPPORTED) null else try {
        type.getDeclaredField(name).apply { isAccessible = true }
    } catch (_: Exception) { null }
    private val actionClass = NetTimedAction::class.java.superclass
    private val actions = field(ActionManager::class.java,"actions")
    private val ownerField = field(actionClass,"player")
    private val stateField = field(actionClass,"state")
    private val idField = field(actionClass,"id")
    private val ownerPlayer = field(Player::class.java,"player")
    private val inventory = field(IsoGameCharacter::class.java,"inventory")
    private val primary = field(IsoGameCharacter::class.java,"primaryHandItem")
    private val secondary = field(IsoGameCharacter::class.java,"secondaryHandItem")
    private val itemId = field(InventoryItem::class.java,"id")
    private val itemType = field(InventoryItem::class.java,"fullType")
    private val itemContainer = field(InventoryItem::class.java,"container")
    private val READY = listOf(actions,ownerField,stateField,idField,ownerPlayer,inventory,primary,secondary,
        itemId,itemType,itemContainer).all { it != null }
    private val readMethod = QueueNativeHandState::class.java.getMethod("read",Any::class.java,Any::class.java,Any::class.java)
    private val checkMethod = QueueNativeHandState::class.java.getMethod("apiMatches",Any::class.java)

    private fun active(actor: IsoPlayer): NetTimedAction? {
        val values = actions?.get(null)
        if (values?.javaClass != ConcurrentLinkedQueue::class.java) return null
        var found: NetTimedAction? = null
        for (candidate in values as ConcurrentLinkedQueue<*>) {
            if (candidate == null || !actionClass.isInstance(candidate)) return null
            val owner = ownerField?.get(candidate)
            if (owner?.javaClass != ConnectionPlayer::class.java) return null
            owner as ConnectionPlayer
            val player = ownerPlayer?.get(owner)
            if (player !== actor) {
                // ActionManager.isActionOf compares the live player's online ID.
                // A stale ConnectionPlayer ID cannot rule out a replacement actor.
                if (owner.getId() == actor.onlineId) return null
                if (player != null && (player.javaClass != IsoPlayer::class.java ||
                        (player as IsoPlayer).onlineId == actor.onlineId)) return null
                continue
            }
            if (owner.getId() != actor.onlineId) return null
            when (stateField?.get(candidate)) {
                TransactionState.Done, TransactionState.Reject -> continue
                TransactionState.Accept -> {
                    if (found != null || candidate.javaClass != NetTimedAction::class.java) return null
                    found = candidate as NetTimedAction
                }
                else -> return null
            }
        }
        return found
    }
    private data class Item(val reference: InventoryItem?, val id: Int?, val type: String?, val inRoot: Boolean)
    private fun item(value: Any?, root: ItemContainer): Item? {
        if (value == null) return Item(null,null,null,false)
        if (value !is InventoryItem) return null
        // Raw metadata only: virtual item getters may create state or belong to
        // another mod. Container equality does not prove root-list membership.
        val id = itemId?.getInt(value) ?: return null
        val type = itemType?.get(value) as? String ?: return null
        return Item(value,id,type,itemContainer?.get(value) === root)
    }
    private fun unchanged(value: Item, root: ItemContainer): Boolean = value.reference?.let {
        itemId?.getInt(it) == value.id && itemType?.get(it) == value.type
            && (itemContainer?.get(it) === root) == value.inRoot
    } ?: true

    @JvmStatic @LuaMethod(name="toolkitNativeHandStateApiMatches",global=true)
    fun apiMatches(function: Any?): Boolean = try {
        READY && LuaFactApi.entry("toolkitNativeHandStateApiMatches",checkMethod,arrayOf(function))
            && LuaFactApi.canonical(function,readMethod)
            && LuaFactApi.plain(LuaManager.env)?.delegate?.get("toolkitNativeHandState") === function
    } catch (_: Exception) { false } catch (_: AssertionError) { false }

    @JvmStatic @LuaMethod(name="toolkitNativeHandState",global=true)
    fun read(actor: Any?, transaction: Any?, token: Any?): KahluaTableImpl? = try {
        if (!READY || !ActionAcknowledgements.SUPPORTED || !GameServer.server || GameClient.client
            || !LuaFactApi.entry("toolkitNativeHandState",readMethod,arrayOf(actor,transaction,token))
            || actor?.javaClass != IsoPlayer::class.java || transaction?.javaClass != Double::class.javaObjectType
            || token !is String || token.length != 36) null
        else {
            actor as IsoPlayer
            val number = transaction as Double
            if (!number.isFinite() || number != number.toInt().toDouble() || number !in -128.0..127.0
                || number == 0.0 || actor.onlineId < 0) null
            else {
                val action = active(actor)
                val root = inventory?.get(actor)
                if (action == null || root?.javaClass != ItemContainer::class.java
                    || idField?.getByte(action)?.toDouble() != number || ActionAcknowledgements.token(action) != token
                    || (root as ItemContainer).parent !== actor || root.containingItem != null
                    || action.type == null || action.type.isEmpty() || action.action == null) null
                else {
                    val kind = action.type
                    val table = action.action
                    val p = item(primary?.get(actor),root)
                    val s = item(secondary?.get(actor),root)
                    if (p == null || s == null || active(actor) !== action || inventory.get(actor) !== root
                        || root.parent !== actor || root.containingItem != null
                        || primary?.get(actor) !== p.reference || secondary?.get(actor) !== s.reference
                        || !unchanged(p,root) || !unchanged(s,root) || action.type != kind || action.action !== table
                        || idField.getByte(action).toDouble() != number || ActionAcknowledgements.token(action) != token) null
                    else KahluaTableImpl(LinkedHashMap<Any,Any?>()).apply {
                        delegate["schema"]=1.0;delegate["scope"]="server-native-active-action-point"
                        delegate["player"]=actor.onlineId.toDouble();delegate["transaction"]=number
                        delegate["token"]=token;delegate["kind"]=kind;delegate["state"]="accepted"
                        delegate["primaryPresent"]=p.reference!=null;delegate["secondaryPresent"]=s.reference!=null
                        delegate["primaryId"]=p.id?.toDouble() ?: false;delegate["secondaryId"]=s.id?.toDouble() ?: false
                        delegate["primaryType"]=p.type ?: false;delegate["secondaryType"]=s.type ?: false
                        delegate["primaryContainerIsRoot"]=p.inRoot;delegate["secondaryContainerIsRoot"]=s.inRoot
                        delegate["sameItem"]=p.reference!=null && p.reference===s.reference
                        delegate["rootMembershipVerified"]=false;delegate["packetCorrelated"]=false
                        delegate["effectsVerified"]=false;delegate["editAuthority"]=false
                    }
                }
            }
        }
    } catch (_: Exception) { null } catch (_: AssertionError) { null }
}
