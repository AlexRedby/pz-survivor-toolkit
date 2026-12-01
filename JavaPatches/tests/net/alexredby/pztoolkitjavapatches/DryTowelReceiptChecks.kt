package net.alexredby.pztoolkitjavapatches

import me.zed_0xff.zombie_buddy.Exposer
import me.zed_0xff.zombie_buddy.PatchEngine
import se.krka.kahlua.converter.KahluaConverterManager
import se.krka.kahlua.j2se.J2SEPlatform
import se.krka.kahlua.vm.KahluaThread
import se.krka.kahlua.vm.KahluaTable
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import java.lang.instrument.Instrumentation
import net.bytebuddy.ByteBuddy
import net.bytebuddy.description.method.MethodDescription
import net.bytebuddy.dynamic.loading.ClassReloadingStrategy
import net.bytebuddy.implementation.MethodCall
import net.bytebuddy.matcher.ElementMatchers
import zombie.scripting.objects.Item
import sun.misc.Unsafe
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.core.ActionManager
import zombie.core.Core
import zombie.inventory.InventoryItem
import zombie.inventory.ItemContainer
import zombie.inventory.types.DrainableComboItem
import zombie.iso.IsoCell
import zombie.iso.IsoWorld
import zombie.network.GameClient
import zombie.network.fields.ContainerID
import zombie.network.fields.PlayerItem
import zombie.network.packets.ReplaceInventoryItemInContainerPacket

object DryTowelReceiptChecks {
    private val allocator = Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible=true }.get(null) as Unsafe
    private fun <T> allocate(type: Class<T>): T = type.cast(allocator.allocateInstance(type))
    private fun field(type: Class<*>, owner: Any, name: String, value: Any) {
        type.getDeclaredField(name).apply { isAccessible=true }.set(owner, value)
    }
    private lateinit var produced: InventoryItem
    @JvmStatic fun create(root: ItemContainer, name: String): InventoryItem {
        check(name == produced.fullType)
        root.items.add(produced)
        produced.container=root
        return produced
    }

    // The native body and both observation sites execute. Stand in only for
    // script-backed construction, which otherwise requires a fully loaded world.
    private fun bindFactory() {
        val instrumentation=checkNotNull(Accessor.tryGet<Instrumentation>(Loader::class.java,"g_instrumentation",null))
        ByteBuddy().redefine(ItemContainer::class.java)
            .method(ElementMatchers.named<MethodDescription>("AddItem").and(ElementMatchers.takesArguments(String::class.java)))
            .intercept(MethodCall.invoke(javaClass.getMethod("create",ItemContainer::class.java,String::class.java))
                .withThis().withArgument(0))
            .make().load(javaClass.classLoader,ClassReloadingStrategy.of(instrumentation))
    }

    private fun item(type: Class<out InventoryItem>, name: String, id: Int): InventoryItem =
        allocate(type).also {
            field(InventoryItem::class.java,it,"fullType","Base."+name)
            field(InventoryItem::class.java,it,"type",name)
            it.setScriptItem(Item())
            it.module="Base"
            it.id=id
        }

    private fun checkConversion(client: Boolean, farm: Boolean = false) {
        GameClient.client=client
        val player=allocate(IsoPlayer::class.java)
        val root=ItemContainer()
        player.inventory=root
        val kind=if (farm) "CompostBag" else if (client) "DishCloth" else "BathTowel"
        val outputKind=if (farm) "EmptySandbag" else kind+"Wet"
        val dry=item(DrainableComboItem::class.java,kind,41) as DrainableComboItem
        dry.replaceOnDeplete="Base.$outputKind"
        field(InventoryItem::class.java,dry,"uses",1)
        val wet=item(InventoryItem::class.java,outputKind,42)
        val decoy=item(InventoryItem::class.java,outputKind,43)
        root.addItem(dry)
        root.addItem(decoy)
        produced=wet
        val watch=LuaManager.env.rawget(if (farm) "toolkitWatchFarmSupply" else "toolkitWatchDryTowel")
        val read=LuaManager.env.rawget(if (farm) "toolkitFarmSupplyOutput" else "toolkitDryTowelOutput")
        for (fn in listOf(watch,read)) check(LuaManager.GlobalObject.getClassSimpleName(fn) in
            setOf("LuaJavaInvoker","MultiLuaJavaInvoker"))
        val ticket=LuaManager.thread.call(watch,arrayOf<Any?>(player,dry)) as KahluaTable
        check(DryTowelReceipt.output(ticket)==null)
        // Same source, destination type and actor; a call outside either native
        // conversion site must not produce authority, even if the dry item departs.
        if (client) ActionManager.getInstance().replaceObjectInQueuedActions(player,dry,decoy)
        else decoy.copyConditionStatesFrom(dry)
        root.Remove(dry)
        check(DryTowelReceipt.output(ticket)==null)
        root.addItem(dry)
        if (client) {
            // Native equip replication can replace the selected Java object.
            // The replacement packet resolves the current instance by ID.
            if (farm) {
                val canonical=item(DrainableComboItem::class.java,kind,dry.id) as DrainableComboItem
                root.Remove(dry)
                root.addItem(canonical)
                canonical.replaceOnDeplete=dry.replaceOnDeplete
            }
            val packet=ReplaceInventoryItemInContainerPacket()
            val container=object : ContainerID() { override fun getContainer(): ItemContainer = root }
            val replacement=object : PlayerItem() { override fun getItem(): InventoryItem = wet }
            field(packet.javaClass,packet,"containerId",container)
            field(packet.javaClass,packet,"oldItemId",dry.id)
            field(packet.javaClass,packet,"item",replacement)
            val cell=allocate(IsoCell::class.java)
            field(IsoCell::class.java,cell,"processItems",ArrayList<InventoryItem>())
            field(IsoCell::class.java,cell,"processItemsRemove",HashSet<InventoryItem>())
            IsoWorld.instance.currentCell=cell
            IsoPlayer.numPlayers=1
            IsoPlayer.players[0]=player
            packet.processClient(null)
        } else dry.Use()
        check(root.getItemWithID(dry.id)==null && root.getItemWithID(wet.id)===wet)
        check(LuaManager.thread.call(read,arrayOf<Any?>(ticket))===wet) { "native drainable replacement missing (client=$client, farm=$farm)" }
        root.Remove(wet)
        check(DryTowelReceipt.output(ticket)==null && root.getItemWithID(decoy.id)===decoy)
    }

    @JvmStatic fun main(args: Array<String>) {
        Core.debug=false
        zombie.core.random.RandStandard.INSTANCE.init()
        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches", javaClass.classLoader)
        LuaManager.platform=J2SEPlatform()
        LuaManager.env=LuaManager.platform.newEnvironment()
        LuaManager.exposer=LuaManager.Exposer(KahluaConverterManager(),LuaManager.platform,LuaManager.env)
        Exposer.afterExposeAll()
        check(LuaManager.env.rawget("toolkitWatchDryTowel")!=null && LuaManager.env.rawget("toolkitDryTowelOutput")!=null)
        LuaManager.env.rawset("ISTimedActionQueue",LuaManager.platform.newTable().apply {
            rawset("queues",LuaManager.platform.newTable())
        })
        LuaManager.thread=KahluaThread(LuaManager.platform,LuaManager.env).also { it.debugOwnerThread=Thread.currentThread() }
        bindFactory()
        checkConversion(false)
        checkConversion(true)
        checkConversion(false, farm = true)
        checkConversion(true, farm = true)
        println("DRY_TOWEL_RECEIPT_PASS")
        kotlin.system.exitProcess(0)
    }
}
