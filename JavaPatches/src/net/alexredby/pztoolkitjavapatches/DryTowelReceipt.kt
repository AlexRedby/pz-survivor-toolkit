package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import me.zed_0xff.zombie_buddy.Patch
import se.krka.kahlua.integration.annotations.LuaMethod
import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.core.ActionManager
import zombie.inventory.InventoryItem
import zombie.inventory.types.DrainableComboItem
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.packets.ReplaceInventoryItemInContainerPacket

/** Observe the native drainable replacement pair without creating or moving either item. */
object DryTowelReceipt {
    private val supported = BytecodeSupport.supports("zombie/inventory/types/DrainableComboItem.class",
        "d5b4926058d77e6f889339ccffb4c8996fd1a93cdd49aec3786fd631b8ba51ea") &&
        BytecodeSupport.supports("zombie/inventory/InventoryItem.class",
            "b45d4438636509d992aaa7b7505ef8323cd898947efc27bf1f7e762951d6643d") &&
        BytecodeSupport.supports("zombie/network/packets/ReplaceInventoryItemInContainerPacket.class",
            "5a33e8e8328db89d26fc4ae032ea4d6b649436cc610eeea0388c9413da425a12") &&
        BytecodeSupport.supports("zombie/core/ActionManager.class",
            "499b2d6179fc96a49e150f5dcb92ee813973491e4abd50335249430080d7cf25")
    private val walker = StackWalker.getInstance(StackWalker.Option.RETAIN_CLASS_REFERENCE)
    private class Watch(val player: IsoPlayer, val dry: DrainableComboItem, val kind: String) {
        var wet: InventoryItem? = null
        var ambiguous = false
    }

    // Only an owned preparation retains the opaque key. Nothing is registered
    // for unrelated inventory actions, and abandoned watches expire with it.
    private val watches = WeakHashMap<KahluaTable, Watch>()

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitWatchDryTowel", global = true)
    fun watch(player: IsoPlayer?, item: InventoryItem?): KahluaTable? {
        val kind = when (item?.fullType) {
            "Base.BathTowel" -> "Base.BathTowelWet"
            "Base.DishCloth" -> "Base.DishClothWet"
            else -> return null
        }
        return watchReplacement(player, item, kind)
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitWatchFarmSupply", global = true)
    fun watchFarmSupply(player: IsoPlayer?, item: InventoryItem?): KahluaTable? {
        val kind = when (item?.fullType) {
            "Base.CompostBag" -> "Base.EmptySandbag"
            "Base.GardeningSprayMilk", "Base.GardeningSprayCigarettes", "Base.GardeningSprayAphids" ->
                "Base.GardeningSprayEmpty"
            else -> return null
        }
        return watchReplacement(player, item, kind)
    }

    private fun watchReplacement(player: IsoPlayer?, item: InventoryItem?, kind: String): KahluaTable? {
        if (!supported || GameServer.server || player == null || item !is DrainableComboItem ||
            item.container !== player.inventory || player.inventory.getItemWithID(item.id) !== item ||
            item.replaceOnDepleteFullType != kind) return null
        val handle = LuaManager.platform.newTable()
        watches.values.removeIf { it.player === player && it.dry.id == item.id && it.dry.fullType == item.fullType }
        watches[handle] = Watch(player, item, kind)
        return handle
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitDryTowelOutput", global = true)
    fun output(handle: KahluaTable?): InventoryItem? {
        val entry = watches[handle] ?: return null
        val item = entry.wet ?: return null
        val root = entry.player.inventory
        return item.takeIf { !entry.ambiguous && it.container === root &&
            root.getItemWithID(it.id) === it && root.getItemWithID(entry.dry.id) == null }
    }

    @JvmStatic @Synchronized
    @LuaMethod(name = "toolkitFarmSupplyOutput", global = true)
    fun farmSupplyOutput(handle: KahluaTable?): InventoryItem? = output(handle)

    @JvmStatic
    fun copied(dry: InventoryItem?, wet: InventoryItem?) {
        if (!GameClient.client && !GameServer.server && dry is DrainableComboItem && wet != null) {
            record(null, dry, wet)
        }
    }

    @JvmStatic
    fun replaced(player: IsoPlayer?, old: Any?, new: Any?) {
        if (GameClient.client && player != null && old is DrainableComboItem && new is InventoryItem) {
            record(player, old, new)
        }
    }

    @Synchronized
    private fun record(player: IsoPlayer?, dry: DrainableComboItem, wet: InventoryItem) {
        val entry = watches.values.firstOrNull {
            it.dry === dry || (player === it.player && dry.id == it.dry.id && dry.fullType == it.dry.fullType)
        } ?: return
        if (player != null && player !== entry.player || wet.id == dry.id || wet.fullType != entry.kind ||
            wet.container !== entry.player.inventory) return
        val source = if (player == null) InventoryItem::class.java else ActionManager::class.java
        val method = if (player == null) "copyConditionStatesFrom" else "replaceObjectInQueuedActions"
        val direct = walker.walk { frames ->
            frames.dropWhile { it.declaringClass !== source || it.methodName != method }.skip(1)
                .findFirst().map {
                    if (player == null) it.declaringClass === DrainableComboItem::class.java &&
                        it.methodName == "Use" && it.descriptor == "(ZZZ)V"
                    else it.declaringClass === ReplaceInventoryItemInContainerPacket::class.java && it.methodName == "processClient"
                }.orElse(false)
        }
        if (direct) {
            if (entry.wet != null && entry.wet !== wet) entry.ambiguous = true
            entry.wet = wet
        }
    }

    @Patch(className="zombie.inventory.InventoryItem", methodName="copyConditionStatesFrom", warmUp=true, strictMatch=true)
    object NativeCopy {
        @JvmStatic @Patch.OnExit(suppress=Throwable::class)
        fun end(@Patch.This wet: InventoryItem?, @Patch.Argument(0) dry: InventoryItem?) = copied(dry, wet)
    }

    @Patch(className="zombie.core.ActionManager", methodName="replaceObjectInQueuedActions", warmUp=true, strictMatch=true)
    object NativeReplacement {
        @JvmStatic @Patch.OnExit(suppress=Throwable::class)
        fun end(@Patch.Argument(0) player: IsoPlayer?, @Patch.Argument(1) old: Any?, @Patch.Argument(2) new: Any?) =
            replaced(player, old, new)
    }
}
