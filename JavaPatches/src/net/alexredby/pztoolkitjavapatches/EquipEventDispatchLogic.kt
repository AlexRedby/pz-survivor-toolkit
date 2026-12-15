package net.alexredby.pztoolkitjavapatches

import java.util.ArrayList
import java.util.HashMap
import java.util.IdentityHashMap
import zombie.characters.IsoPlayer
import zombie.characters.IsoGameCharacter
import zombie.characters.AttachedItems.AttachedItems
import zombie.characters.AttachedItems.AttachedItem
import zombie.inventory.InventoryItem
import zombie.inventory.ItemContainer
import zombie.inventory.types.ComboItem
import zombie.inventory.types.HandWeapon
import zombie.entity.GameEntity
import zombie.entity.GameEntityManager
import zombie.entity.Engine
import zombie.entity.EntityBucketManager
import zombie.entity.ComponentContainer
import zombie.entity.Component
import zombie.entity.ComponentType
import zombie.entity.components.script.EntityScriptInfo
import zombie.entity.util.Array as EntityArray
import zombie.scripting.objects.Item
import zombie.scripting.objects.ItemTag
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.stdlib.BaseLib
import se.krka.kahlua.stdlib.TableLib
import se.krka.kahlua.vm.KahluaTable
import se.krka.kahlua.vm.KahluaThread
import zombie.Lua.Event
import zombie.Lua.LuaEventManager
import zombie.Lua.LuaManager

/** Synchronous owner-thread observation, never a future event or Host guarantee. */
object EquipEventDispatchLogic {
    @JvmField internal val SUPPORTED = LuaFactApi.SUPPORTED && arrayOf(
        "zombie/Lua/LuaEventManager.class" to "086405e9384b84542afc432f52cf6e470bff8f7ad629f5d8fa738c0670484583",
        "zombie/Lua/Event.class" to "09f43a09cd5b1c430057ed833cf19fcab1efe19e1432d38733e0f1dcf9e3b286",
        "zombie/Lua/LuaEventManager\$QueuedEvent.class" to "6ada9cc02c9adbfc6862b2d64d04f39743e401c1fe9d02aca96c694ef0329096",
        "se/krka/kahlua/stdlib/BaseLib.class" to "03816f584acbe2ef78e167f3e7ef4773865adc5a68c7ee9732cfa7ba81f4a927",
        "se/krka/kahlua/stdlib/TableLib.class" to "80cca0fe8a961c818735e2aa34639a15fbaf1e086f76f339df3bb8b1c89b1de0",
        "zombie/Lua/LuaManager\$GlobalObject.class" to "64c1d8d00c8bd20a1f282d053ef95c5ce2befb2a5984f0aab0948f6282a556f4",
        "zombie/characters/IsoPlayer.class" to "a0eac6432d3d8a434e27d447f43e4ebf6045e340a0979f379b86d794b6563ac5",
        "zombie/characters/IsoGameCharacter.class" to "5d10d108bb5980fe625a5e46e1618c8a662c503800ea887e47d17de0227d29d6",
        "zombie/inventory/InventoryItem.class" to "c587bc6692e34bbdcd41fdd7b08fa392da84b685e66557602b007f0e41397de5",
        "zombie/inventory/ItemContainer.class" to "b96555d28d018fbe576e53fd3908f9ebaf674ad6534fb607980339840908d409",
        "zombie/inventory/types/ComboItem.class" to "161277cc8fab2aa4c4bbf634a237f28cdb5a583565df36612159ef3bd4e129d1",
        "zombie/inventory/types/HandWeapon.class" to "b8c4d1b4e4b8936dd25a311f2db4db0d2d644ce34abc5e1f20807d821dad0889",
        "zombie/entity/GameEntity.class" to "48ae3968d3bbfaabae9611f83c261ecf05e8fe6eccfcde2e998ef765b71c68fd",
        "zombie/entity/Engine.class" to "1d4db2e37e6927e319ec31e918b5f52de4d2789a496d3bf0c8c677d0288a4b72",
        "zombie/entity/EngineEntityManager.class" to "ddd74e2189cfec094af9570fe5e8bc1e2070d1d3b0e56dd886ea6324ceb95783",
        "zombie/entity/EntityBucketManager.class" to "77d0c50c8670a1fb1e3bbe58e34f7007f89c6764d8c02bda9357e73db5e59b6d",
        "zombie/entity/Engine\$EngineDelayedInformer.class" to "85de0a7c24cb8ef305f2d4e28de1379fd2bdb4c8d9ba279426fd0943f976366a",
        "zombie/entity/EntityBucketManager\$BucketsUpdatingInformer.class" to "7df82af994a9ef461d23da92b362605099fc9fb2b7e034b944c35b4fd6ce0aef",
        "zombie/entity/GameEntityManager.class" to "0ec91abcd0a14eebb17e1016213c450c9ccc416e94cf739d22bea26f0b68e6eb",
        "zombie/entity/ComponentContainer.class" to "c97a0dbb9b90afccb9705d353e412bdeac45e0ed2ff595d6fd901f53f920164b",
        "zombie/entity/Component.class" to "8702b1a682853b883c2aaa30c71112b31238f9b4968d91bf61617fc99b2c9159",
        "zombie/entity/ComponentType.class" to "28f3d346c47a0b1804c7258659587c0f415eef3d510d6cd67c50d2ff291ebcda",
        "zombie/entity/components/script/EntityScriptInfo.class" to "0382406cfa5db6277ec800d73ac0cfb972c8b77a03aa98f94aa233d4f7d6602f",
        "zombie/scripting/objects/Item.class" to "f56f498a13621da78e7ab7f0430373acb9520c1d78f3a729b39ed0b72a0a4eb3",
        "zombie/scripting/objects/ItemTag.class" to "16ec98846e63b4172353ce41e2f83e539fed0e262c0a9b63795ecfc5b5c27659",
        "zombie/entity/util/Array.class" to "dd0eb48298dcc0c01fd6729fb489fe8c0353b4ccd1005ca489211d0c4e28e67a",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
    // This additional SP observation must not change native/Host admission.
    private val HAND_OWNERSHIP_SUPPORTED = SUPPORTED && arrayOf(
        "zombie/characters/AttachedItems/AttachedItems.class" to "7e977f7bae8d6641871013b97776da6b428a74eb5f33d045155cf9828ce03b39",
        "zombie/characters/AttachedItems/AttachedItem.class" to "9b2fb404576628ac98417c81077d6b00604deba5969d9f5c62644662ef96d3c1",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
    private fun field(type: Class<*>, name: String) = if (!SUPPORTED) null else try {
        type.getDeclaredField(name).apply { isAccessible = true }
    } catch (_: Exception) { null }
    private val eventMap = field(LuaEventManager::class.java, "EventMap")
    private val queued = field(LuaEventManager::class.java, "QueuedEvents")
    private val idleMethod = EquipEventDispatchLogic::class.java.getMethod("idle")
    private val globalsMethod = EquipEventDispatchLogic::class.java.getMethod("globalsTrusted")
    private val quietMethod = EquipEventDispatchLogic::class.java.getMethod("nativeQuiet", Any::class.java, Any::class.java)
    private val preparedQuietMethod = EquipEventDispatchLogic::class.java.getMethod("nativePreparedQuiet", Any::class.java, Any::class.java, Any::class.java)
    private val handOwnershipMethod = EquipEventDispatchLogic::class.java.getMethod("handOwnershipQuiet", Any::class.java)
    private val checkMethod = EquipEventDispatchLogic::class.java.getMethod("apiMatches", Any::class.java)
    private class State(var thread: KahluaThread? = null, var env: KahluaTableImpl? = null,
                        var depth: Int = 0, var broken: Boolean = false, var level: Int = 0) {
        val slots = arrayOfNulls<Scope>(64)
    }
    class Scope internal constructor(internal val stateIdentity: Any, internal val slot: Int) {
        internal var depth = 0
        internal var counted = false
        internal var owner: Thread? = null
        internal var event: Event? = null
        internal var name: String? = null
        internal var active = false
        internal fun clear() { event=null; name=null; owner=null; active=false }
    }
    private val states = ThreadLocal.withInitial { State() }

    /** Only the woven Event.trigger entry calls this; no callbacks are invoked here.
     * Native Event.trigger ignores its environment parameter and calls through
     * LuaManager.thread, so that actual owner/environment determines the scope. */
    @JvmStatic fun enter(event: Event, @Suppress("UNUSED_PARAMETER") environment: KahluaTable?): Scope? = try {
        val thread = LuaManager.thread
        val env = LuaFactApi.plain(LuaManager.env)
        if (!SUPPORTED || thread == null || env == null || thread.environment !== env
            || thread.debugOwnerThread !== Thread.currentThread() || event.javaClass != Event::class.java) null
        else {
            val state = states.get()
            if (state.thread !== thread || state.env !== env) {
                if (state.level != 0) state.broken = true
                else { state.thread = thread; state.env = env; state.broken = false }
            }
            if (state.level >= state.slots.size) { state.broken=true;null }
            else {
                val slot=state.level
                // One allocation per reached nesting depth; warmed dispatches
                // reuse these fixed slots without retaining retired events.
                val scope=state.slots[slot] ?: Scope(state,slot).also { state.slots[slot]=it }
                scope.depth=state.depth
                scope.counted=event.name == "OnEquipPrimary" || event.name == "OnEquipSecondary"
                scope.owner=Thread.currentThread()
                scope.event=event
                scope.name=event.name
                scope.active=true
                state.level++
                if (scope.counted) state.depth++
                scope
            }
        }
    } catch (_: Exception) { null } catch (_: AssertionError) { null }

    @JvmStatic fun exit(scope: Scope?) {
        if (scope == null) return
        val state = states.get()
        if (scope.owner !== Thread.currentThread() || scope.stateIdentity !== state || !scope.active
            || state.level != scope.slot+1 || state.slots[scope.slot] !== scope
            || state.depth != scope.depth + if (scope.counted) 1 else 0) {
            state.broken = true
            scope.clear()
            return
        }
        state.depth = scope.depth
        state.level = scope.slot
        scope.clear()
    }
    private fun owner(): State? {
        if (!SUPPORTED) return null
        val thread = LuaManager.thread ?: return null
        val env = LuaFactApi.plain(LuaManager.env) ?: return null
        if (thread.debugOwnerThread !== Thread.currentThread() || thread.environment !== env) return null
        return states.get().takeIf { !it.broken && it.thread === thread && it.env === env }
    }
    private fun queuedEmpty(list: Any): Boolean = synchronized(list) { (list as ArrayList<*>).isEmpty() }
    @JvmStatic @LuaMethod(name="toolkitEquipEventDispatchIdle", global=true)
    fun idle(): Boolean? = try {
        if (!SUPPORTED || !LuaFactApi.entry("toolkitEquipEventDispatchIdle", idleMethod, emptyArray())) null
        else owner()?.let { state ->
            val list = queued?.get(null)
            if (list?.javaClass != ArrayList::class.java) null
            else if (state.depth != 0 || Thread.holdsLock(list) || !queuedEmpty(list)) false
            else {
                val map = eventMap?.get(null)
                if (map?.javaClass != HashMap::class.java) null
                else synchronized(map) {
                    val registry = map as HashMap<*, *>
                    // Event.name is mutable but the native registry key selects
                    // dispatch. Validate active identities, not just that label.
                    // No EventMap monitor is taken while QueuedEvents is held:
                    // native queued dispatch keeps that list nonempty until exit.
                    var safe = state.level in 0..state.slots.size
                    var index=0
                    while (index < state.level && safe) {
                        val active=state.slots[index]
                        val event=active?.event
                        if (active == null || !active.active || event == null || active.name == null || event.name != active.name
                            || registry[active.name] !== event
                            || registry["OnEquipPrimary"] === event
                            || registry["OnEquipSecondary"] === event) safe = false
                        index++
                    }
                    safe && queuedEmpty(list)
                }
            }
        }
    } catch (_: Exception) { null } catch (_: AssertionError) { null }

    private class Standard(val type: Class<*>, val name: String, val index: Int, val constant: String) {
        private val slot = field(type, "index")
        private val names = field(type, "names")
        private val functions = field(type, "functions")
        private val number = field(type, constant)
        fun matches(value: Any?): Boolean {
            if (value?.javaClass != type || slot?.getInt(value) != index || number?.getInt(null) != index) return false
            val labels = names?.get(null) as? Array<*> ?: return false
            val values = functions?.get(null) as? Array<*> ?: return false
            return index in labels.indices && index in values.indices && labels[index] == name && values[index] === value
        }
    }
    private val standards = arrayOf(
        Standard(BaseLib::class.java,"pcall",0,"PCALL"), Standard(BaseLib::class.java,"select",2,"SELECT"),
        Standard(BaseLib::class.java,"type",3,"TYPE"), Standard(BaseLib::class.java,"tostring",4,"TOSTRING"),
        Standard(TableLib::class.java,"pairs",4,"PAIRS"), Standard(TableLib::class.java,"ipairs",7,"IPAIRS"),
    )
    private val nativeMethods = arrayOf(
        "instanceof" to LuaManager.GlobalObject::class.java.getMethod("instof",Any::class.java,String::class.java),
        "getPlayer" to LuaManager.GlobalObject::class.java.getMethod("getPlayer"),
        "getSpecificPlayer" to LuaManager.GlobalObject::class.java.getMethod("getSpecificPlayer",Int::class.javaPrimitiveType),
        "isMultiplayer" to LuaManager.GlobalObject::class.java.getMethod("isMultiplayer"),
        "isClient" to LuaManager.GlobalObject::class.java.getMethod("isClient"),
        "isServer" to LuaManager.GlobalObject::class.java.getMethod("isServer"),
        "getClassSimpleName" to LuaManager.GlobalObject::class.java.getMethod("getClassSimpleName",Any::class.java),
    )
    /** Read exact dispatcher metadata only; never invoke any supplied/global function. */
    @JvmStatic @LuaMethod(name="toolkitEquipGlobalsTrusted", global=true)
    fun globalsTrusted(): Boolean = try {
        if (!SUPPORTED || !LuaFactApi.entry("toolkitEquipGlobalsTrusted",globalsMethod,emptyArray())) false
        else {
            val env = LuaFactApi.plain(LuaManager.env)
            env != null && LuaFactApi.plain(env.delegate["ItemTag"])?.delegate?.get("FISHING_ROD") === ItemTag.FISHING_ROD
                && standards.all { it.matches(env.delegate[it.name]) }
                && nativeMethods.all { (name,method) -> LuaFactApi.canonical(env.delegate[name],method) }
        }
    } catch (_: Exception) { false } catch (_: AssertionError) { false }

    private val animalList = field(IsoPlayer::class.java,"attachedAnimals")
    private val inventory = field(IsoGameCharacter::class.java,"inventory")
    private val container = field(InventoryItem::class.java,"container")
    private val worldItem = field(InventoryItem::class.java,"worldItem")
    private val primaryHand = field(IsoGameCharacter::class.java,"primaryHandItem")
    private val secondaryHand = field(IsoGameCharacter::class.java,"secondaryHandItem")
    private val attachedItems = field(IsoGameCharacter::class.java,"attachedItems")
    private val attachedEntries = field(AttachedItems::class.java,"items")
    private val attachedItem = field(AttachedItem::class.java,"item")
    private val scriptItem = field(InventoryItem::class.java,"scriptItem")
    private val itemTags = field(Item::class.java,"itemTags")
    private val managed = field(GameEntity::class.java,"addedToEntityManager")
    private val engine = field(GameEntityManager::class.java,"engine")
    private val processing = field(Engine::class.java,"processing")
    private val bucketManager = field(Engine::class.java,"bucketManager")
    private val bucketsUpdating = field(EntityBucketManager::class.java,"updating")
    private val entityBusy = arrayOf("addedToEngine", "removingFromEngine", "scheduledDelayedAddToEngine",
        "scheduledForEngineRemoval", "scheduledForBucketUpdate").map { field(GameEntity::class.java,it) }
    private fun quietEngine(): Boolean? {
        // UnregisterEntity enters Engine.removeEntity even for unmanaged items.
        // Observe its two deferred-removal branches without calling informer methods.
        val value = engine?.get(null) ?: return null
        if (value.javaClass != Engine::class.java) return null
        val buckets = bucketManager?.get(value) ?: return null
        if (buckets.javaClass != EntityBucketManager::class.java) return null
        val active = processing?.getBoolean(value) ?: return null
        val updating = bucketsUpdating?.getBoolean(buckets) ?: return null
        return !active && !updating
    }
    private val components = field(GameEntity::class.java,"components")
    private val componentList = field(ComponentContainer::class.java,"componentList")
    private val componentArray = field(ComponentContainer::class.java,"componentArray")
    private val componentOwner = field(Component::class.java,"owner")
    private val componentType = field(Component::class.java,"componentType")
    private val typeId = field(ComponentType::class.java,"id")
    private fun quietEntity(item: InventoryItem): Boolean {
        if (managed?.getBoolean(item) != false || entityBusy.any { it?.getBoolean(item) != false }) return false
        val contents = components?.get(item) ?: return components != null
        if (contents.javaClass != ComponentContainer::class.java) return false
        val list = componentList?.get(contents)
        if (list?.javaClass != EntityArray::class.java) return false
        val nativeList = list as EntityArray<*>
        if (nativeList.size == 0) return true
        if (nativeList.size != 1) return false
        val values = componentArray?.get(contents) as? Array<*> ?: return false
        val script = nativeList.items.getOrNull(0) ?: return false
        if (script.javaClass != EntityScriptInfo::class.java || componentOwner?.get(script) !== item) return false
        val type = componentType?.get(script)
        if (type !== ComponentType.Script) return false
        val id = typeId?.getShort(ComponentType.Script)?.toInt() ?: return false
        return id in values.indices && values[id] === script
    }
    /** Immediate ownership and quiet native branches only. The Lua owner
     * separately proves canonical lookup and carried-container ancestry.
     * This observes raw fields without invoking gameplay getters. */
    private fun quietItems(actor: Any?, items: Any?, source: ItemContainer?): Boolean? {
        if (actor?.javaClass != IsoPlayer::class.java) return null
        return run {
            val engineQuiet = quietEngine()
            val rows = LuaFactApi.plain(items)
            val animals = animalList?.get(actor)
            val root = inventory?.get(actor)
            if (engineQuiet == null || rows == null || rows.delegate.size !in 1..3 || animals?.javaClass != ArrayList::class.java
                || root?.javaClass != ItemContainer::class.java) null
            else if (!engineQuiet || !(animals as ArrayList<*>).isEmpty()) false
            else {
                root as ItemContainer
                val location = source ?: root
                if (root.parent !== actor || root.containingItem != null
                    || location.javaClass != ItemContainer::class.java
                    || (source != null && (source.parent != null || source.containingItem == null))) null
                else {
                    val identities = IdentityHashMap<Any,Boolean>()
                    val ids = HashSet<Int>()
                    var safe: Boolean? = true
                    for ((key,item) in rows.delegate) {
                        if (key?.javaClass != Double::class.javaObjectType) { safe=null;break }
                        val index=key as Double
                        if (!index.isFinite() || index < 1 || index > rows.delegate.size || index != index.toInt().toDouble()) { safe=null;break }
                        if (item?.javaClass != ComboItem::class.java && item?.javaClass != HandWeapon::class.java) { safe=null;break }
                        item as InventoryItem
                        if (identities.put(item,true) != null || !ids.add(item.id) || item.id == -1 || container?.get(item) !== location) { safe=null;break }
                        val script=scriptItem?.get(item)
                        val tags=if (script?.javaClass == Item::class.java) itemTags?.get(script) else null
                        if (tags?.javaClass != HashSet::class.java) { safe=null;break }
                        if ((tags as HashSet<*>).contains(ItemTag.FISHING_ROD) || !quietEntity(item)) { safe=false;break }
                    }
                    safe
                }
            }
        }

    }
    @JvmStatic @LuaMethod(name="toolkitEquipNativeQuiet",global=true)
    fun nativeQuiet(actor: Any?, items: Any?): Boolean? = try {
        if (!SUPPORTED || !LuaFactApi.entry("toolkitEquipNativeQuiet",quietMethod,arrayOf(actor,items))) null
        else quietItems(actor,items,null)
    } catch (_: Exception) { null } catch (_: AssertionError) { null }

    @JvmStatic @LuaMethod(name="toolkitEquipNativePreparedQuiet",global=true)
    fun nativePreparedQuiet(actor: Any?, items: Any?, source: Any?): Boolean? = try {
        if (!SUPPORTED || !LuaFactApi.entry("toolkitEquipNativePreparedQuiet",preparedQuietMethod,arrayOf(actor,items,source))
            || source?.javaClass != ItemContainer::class.java) null
        else quietItems(actor,items,source as ItemContainer)
    } catch (_: Exception) { null } catch (_: AssertionError) { null }

    /** Prove only the native ownership reads used before a hand callback's
     * private-state branch. Nested isInCharacterInventory calls contains,
     * whose findItem may remove malformed null inventory entries. Observe raw
     * fields and allow only branches that return before that traversal.
     * No actor, item, container or attachment method is invoked or retained. */
    @JvmStatic @LuaMethod(name="toolkitEquipHandOwnershipQuiet",global=true)
    fun handOwnershipQuiet(actor: Any?): Boolean? = try {
        if (!HAND_OWNERSHIP_SUPPORTED || !LuaFactApi.entry("toolkitEquipHandOwnershipQuiet",handOwnershipMethod,arrayOf(actor))
            || actor?.javaClass != IsoPlayer::class.java || inventory == null || container == null || worldItem == null
            || primaryHand == null || secondaryHand == null || attachedItems == null || attachedEntries == null || attachedItem == null) null
        else {
            val root=inventory.get(actor)
            if (root?.javaClass != ItemContainer::class.java || (root as ItemContainer).parent !== actor || root.containingItem != null) null
            else {
                fun safe(item: Any?): Boolean? {
                    if (item == null) return true
                    if (item.javaClass != ComboItem::class.java && item.javaClass != HandWeapon::class.java) return null
                    if (worldItem.get(item) != null) return true
                    val location=container.get(item)
                    return location == null || location === root
                }
                val primary=safe(primaryHand.get(actor))
                val secondary=safe(secondaryHand.get(actor))
                val attached=attachedItems.get(actor)
                var result: Boolean? = if (primary == null || secondary == null) null else primary && secondary
                if (attached != null) {
                    if (attached.javaClass != AttachedItems::class.java) result=null
                    else {
                        val entries=attachedEntries.get(attached)
                        if (entries?.javaClass != ArrayList::class.java) result=null
                        else for (entry in entries as ArrayList<*>) {
                            val value=if (entry?.javaClass == AttachedItem::class.java) safe(attachedItem.get(entry)) else null
                            if (value == null) result=null
                            else if (!value && result != null) result=false
                        }
                    }
                }
                result
            }
        }
    } catch (_: Exception) { null } catch (_: AssertionError) { null }

    @JvmStatic @LuaMethod(name="toolkitEquipEventDispatchApiMatches", global=true)
    fun apiMatches(function: Any?): Boolean = try {
        SUPPORTED && LuaFactApi.entry("toolkitEquipEventDispatchApiMatches",checkMethod,arrayOf(function))
            && ((LuaFactApi.canonical(function,idleMethod) && LuaFactApi.plain(LuaManager.env)?.delegate?.get("toolkitEquipEventDispatchIdle") === function)
            || (LuaFactApi.canonical(function,globalsMethod) && LuaFactApi.plain(LuaManager.env)?.delegate?.get("toolkitEquipGlobalsTrusted") === function)
            || (LuaFactApi.canonical(function,quietMethod) && LuaFactApi.plain(LuaManager.env)?.delegate?.get("toolkitEquipNativeQuiet") === function)
            || (LuaFactApi.canonical(function,handOwnershipMethod) && LuaFactApi.plain(LuaManager.env)?.delegate?.get("toolkitEquipHandOwnershipQuiet") === function)
            || (LuaFactApi.canonical(function,preparedQuietMethod) && LuaFactApi.plain(LuaManager.env)?.delegate?.get("toolkitEquipNativePreparedQuiet") === function))
    } catch (_: Exception) { false } catch (_: AssertionError) { false }
}
