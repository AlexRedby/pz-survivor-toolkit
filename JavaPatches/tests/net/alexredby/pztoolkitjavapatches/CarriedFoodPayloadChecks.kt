package net.alexredby.pztoolkitjavapatches

import java.nio.ByteBuffer
import kotlin.math.abs
import me.zed_0xff.zombie_buddy.PatchEngine
import net.alexredby.pztoolkitjavapatches.NativeFixtureAccess.bare
import net.alexredby.pztoolkitjavapatches.NativeFixtureAccess.get
import net.alexredby.pztoolkitjavapatches.NativeFixtureAccess.set
import se.krka.kahlua.converter.KahluaConverterManager
import se.krka.kahlua.integration.LuaCaller
import se.krka.kahlua.vm.JavaFunction
import se.krka.kahlua.vm.KahluaTable
import se.krka.kahlua.vm.KahluaThread
import zombie.Lua.LuaManager
import zombie.characters.CharacterStat
import zombie.characters.CharacterTimedActions.LuaTimedActionNew
import zombie.characters.IsoPlayer
import zombie.characters.animals.AnimalDefinitions
import zombie.characters.animals.IsoAnimal
import zombie.characters.animals.datas.AnimalBreed
import zombie.characters.animals.datas.AnimalData
import zombie.core.NetTimedAction
import zombie.core.network.ByteBufferReader
import zombie.core.network.ByteBufferWriter
import zombie.core.raknet.UdpConnection
import zombie.core.raknet.UdpEngine
import zombie.entity.components.fluids.Fluid
import zombie.inventory.InventoryItem
import zombie.inventory.InventoryItemFactory
import zombie.inventory.types.DrainableComboItem
import zombie.inventory.types.Food
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.PacketTypes.PacketType
import zombie.network.fields.character.ConnectionPlayer
import zombie.network.packets.character.AnimalCommandPacket
import zombie.scripting.ScriptBucketCollection
import zombie.scripting.ScriptManager
import zombie.scripting.objects.Item
import zombie.scripting.objects.ScriptModule
import zombie.vehicles.VehicleManager
import zombie.world.ItemInfo
import zombie.world.WorldDictionary

internal object CarriedFoodPayloadChecks {
    private const val CARROT_REGISTRY_ID: Short = 32000
    private const val FEED_REGISTRY_ID: Short = 32001
    private const val FOOD_ID = 904
    private const val START_HUNGER = .54f
    private const val START_THIRST = .2f

    private data class Sent(val item: InventoryItem, val contents: ByteBuffer)

    private class Connection : UdpConnection(null, 0, 0) {
        lateinit var bytes: ByteBuffer
        lateinit var sent: MutableList<Sent>
        lateinit var packet: AnimalCommandPacket

        override fun isFullyConnected(): Boolean = true

        override fun isRelevantTo(x: Float, y: Float): Boolean = true

        override fun getPacket(type: PacketType): AnimalCommandPacket {
            check(type == PacketType.AnimalCommand)
            return AnimalCommandPacket().also { packet = it }
        }

        override fun startPacket(): ByteBufferWriter {
            bytes.clear()
            return ByteBufferWriter(bytes)
        }

        override fun cancelPacket() = error("AnimalCommand was not sent")

        override fun endPacket(priority: Int, reliability: Int, channel: Byte) {
            bytes.flip()
            val contents = ByteBuffer.allocate(bytes.remaining())
            contents.put(bytes).flip()
            sent.add(Sent(checkNotNull(packet.item), contents))
        }
    }

    // Register the meal definitions in the native factory used by InventoryItem.loadItem.
    private fun registerMeals() {
        val dictionary = NativeFixtureAccess.field(WorldDictionary::class.java, "data")
        val data =
            dictionary.type.getDeclaredConstructor().apply { isAccessible = true }.newInstance()
        dictionary.set(null, data)
        val manager = ScriptManager.instance
        val module = ScriptModule().apply { name = "Base" }
        manager.moduleMap[module.name] = module
        manager.moduleList.add(module)
        get<ScriptBucketCollection<*>>(manager, "items").registerModule(module)
        val loadMod = NativeFixtureAccess.field(ScriptManager::class.java, "currentLoadFileMod")
        loadMod.set(null, "pz-vanilla")
        WorldDictionary.StartScriptLoading()
        val registry = get<MutableMap<Short, ItemInfo>>(data, "itemIdToInfoMap")
        fun register(registryId: Short, name: String, properties: String) {
            registry[registryId] =
                ItemInfo().apply {
                    set(this, "fullType", "Base.$name")
                    set(this, "isLoaded", true)
                }
            module.items.getScriptMap()[name] =
                Item().apply {
                    setModule(module)
                    InitLoadPP(name)
                    Load(name, "item $name { $properties }")
                    setDisplayName(name)
                    setRegistry_id(registryId)
                }
        }
        register(
            CARROT_REGISTRY_ID,
            "Carrots",
            "ItemType = base:food, Icon = ToolkitTestCarrots, DaysFresh = 6, DaysTotallyRotten = 8, " +
                "HungerChange = -8.0, ThirstChange = -4.0,",
        )
        register(
            32003,
            "FeedingBottle",
            "ItemType = base:normal, Icon = Animalbottle_Empty, Weight = .1, " +
                "component FluidContainer { ContainerName = FeedingBottle, Capacity = 1.0, }",
        )
        // The native weight update looks up the empty sack after every use.
        register(32002, "EmptySandbag", "ItemType = base:container, Weight = 0.5, Capacity = 15,")
        register(
            FEED_REGISTRY_ID,
            "AnimalFeedBag",
            "ItemType = base:drainable, Icon = ToolkitTestFeed, Weight = 4.0, UseDelta = 0.01, " +
                "UseWhileEquipped = false, ReplaceOnDeplete = Base.EmptySandbag, AnimalFeedType = AnimalFeed,",
        )
    }

    private fun carrot(): Food =
        (InventoryItemFactory.CreateItem(CARROT_REGISTRY_ID) as Food).apply {
            id = FOOD_ID
            near(hungerChange, -.08f, "whole carrot hunger")
            near(thirstChange, -.04f, "whole carrot thirst")
        }

    private fun near(actual: Float, expected: Float, label: String) {
        check(abs(actual - expected) < .00001f) { "$label was $actual, expected $expected" }
    }

    fun run(player: IsoPlayer, animal: IsoAnimal) {
        // AnimalChecks is a dedicated JVM and calls this after its carried-animal join assertions.
        registerMeals()
        LuaManager.env = LuaManager.platform.newTable()
        LuaManager.thread = KahluaThread(LuaManager.platform, LuaManager.env)
        LuaManager.thread.debugOwnerThread = Thread.currentThread()
        LuaManager.caller = LuaCaller(KahluaConverterManager())
        val connection =
            socketFreeConnection(Connection::class.java).apply {
                bytes = ByteBuffer.allocate(8192)
                sent = mutableListOf()
            }
        val previousEngine = GameServer.udpEngine
        GameServer.udpEngine =
            bare(UdpEngine::class.java).apply {
                set(this, "connections", listOf(connection))
            }
        // AnimalCommand.parse also reads the empty vehicle field on a hand feed.
        val vehicles = VehicleManager.instance
        VehicleManager.instance = VehicleManager()
        val previousId = player.onlineId
        player.onlineId = 19
        animal.adef =
            bare(AnimalDefinitions::class.java).apply {
                hungerBoost = 9f
                thirstBoost = 1f
            }
        val data =
            bare(AnimalData::class.java).apply {
                parent = animal
                breed = bare(AnimalBreed::class.java).also { set(it, "milkType", "AnimalMilk") }
            }
        set(animal, "data", data)
        val stats = animal.stats
        val root = player.inventory
        val perform =
            NetTimedAction::class.java.getDeclaredMethod("perform").apply { isAccessible = true }
        val feedKind = CarriedMealReceipt.KIND
        val otherKind = "ToolkitUnrelatedAction"
        for (kind in listOf(feedKind, otherKind)) {
            LuaManager.env.rawset(kind, LuaManager.platform.newTable())
        }

        fun resetStats(hunger: Float = START_HUNGER) {
            stats.set(CharacterStat.HUNGER, hunger)
            stats.set(CharacterStat.THIRST, START_THIRST)
        }

        fun send(food: InventoryItem) =
            LuaManager.GlobalObject.sendFeedAnimalFromHand(animal, player, food)

        fun <T : InventoryItem> complete(
            food: T,
            kind: String = feedKind,
            start: Boolean = true,
            hunger: Float = START_HUNGER,
            body: (T) -> Unit,
        ): List<Sent> {
            resetStats(hunger)
            connection.sent.clear()
            food.container = root
            root.items.add(food)
            val action = NetTimedAction()
            action.apply {
                type = kind
                get<ConnectionPlayer>(this, "player").set(player)
                this.action =
                    LuaManager.platform.newTable().apply {
                        metatable = LuaManager.env.rawget(kind) as KahluaTable
                        rawset("character", player)
                        rawset("animal", animal)
                        rawset("food", food)
                        rawset("netAction", action)
                        rawset(
                            "complete",
                            JavaFunction { frame, _ ->
                                body(food)
                                frame.push(true)
                            },
                        )
                    }
            }
            try {
                if (start) {
                    ActionAcknowledgements.started(action)
                    checkNotNull(ActionAcknowledgements.token(action)) {
                        "native action token missing"
                    }
                }
                check(perform.invoke(action) == true) { "$kind did not complete" }
                return connection.sent.toList()
            } finally {
                ActionAcknowledgements.settled(arrayListOf<Any>(action), true)
                root.items.remove(food)
                food.container = null
            }
        }

        fun decode(sent: Sent, play: ((AnimalCommandPacket) -> Unit)? = null): InventoryItem {
            val reader = ByteBufferReader(sent.contents)
            reader.getByte()
            check(reader.getShort() == PacketType.AnimalCommand.id)
            GameServer.server = false
            GameClient.client = true
            val previousPlayer = GameClient.IDToPlayerMap.put(player.onlineId, player)
            try {
                val packet = AnimalCommandPacket()
                packet.parse(reader, connection)
                check(packet.type == AnimalCommandPacket.Type.FeedAnimalFromHand)
                check(!sent.contents.hasRemaining()) { "AnimalCommand was not fully decoded" }
                play?.invoke(packet)
                return checkNotNull(packet.item)
            } finally {
                if (previousPlayer == null) GameClient.IDToPlayerMap.remove(player.onlineId)
                else GameClient.IDToPlayerMap[player.onlineId] = previousPlayer
                GameClient.client = false
                GameServer.server = true
            }
        }

        fun bite(food: Food) {
            data.eatItem(food, false)
            near(food.hungerChange, -.02f, "live carrot remainder")
            near(stats.get(CharacterStat.HUNGER), 0f, "server hunger after one bite")
            near(stats.get(CharacterStat.THIRST), .16f, "server thirst after one bite")
            check(root.getItemWithID(food.id) === food && food.container === root)
        }

        try {
            val baseline =
                complete(carrot(), start = false) { food ->
                        bite(food)
                        send(food)
                    }
                    .single()
            val remainder = decode(baseline) as Food
            near(remainder.hungerChange, -.02f, "stock packet carrot remainder")
            resetStats()
            data.eatItem(remainder, false)
            near(stats.get(CharacterStat.HUNGER), .36f, "stock replay hunger")

            PatchEngine.applyPatches(
                "net.alexredby.pztoolkitjavapatches",
                CarriedFoodPayloadChecks::class.java.classLoader,
            )
            lateinit var live: Food
            val sent =
                complete(carrot()) { food ->
                    live = food
                    bite(food)
                    send(food)
                    send(food)
                    near(food.hungerChange, -.02f, "live carrot after both sends")
                    check(root.getItemWithID(food.id) === food)
                }
            check(sent.size == 2 && sent[0].item !== live && sent[1].item === live) {
                "the preserved food must be detached and used by the first send only"
            }
            val wireFood = decode(sent[0]) as Food
            check(wireFood.id == live.id && wireFood.fullType == live.fullType)
            check(wireFood.container == null && wireFood.worldItem == null)
            near(wireFood.hungerChange, -.08f, "woven packet whole carrot hunger")
            near(wireFood.thirstChange, -.04f, "woven packet whole carrot thirst")
            resetStats()
            data.eatItem(wireFood, false)
            near(stats.get(CharacterStat.HUNGER), 0f, "woven replay hunger")
            near(stats.get(CharacterStat.THIRST), .16f, "woven replay thirst")
            near((decode(sent[1]) as Food).hungerChange, -.02f, "repeat packet carrot remainder")

            val impostor = carrot().apply { setHungChange(-.03f) }
            val swap =
                complete(carrot()) { food ->
                    live = food
                    bite(food)
                    send(impostor)
                    send(food)
                }
            check(swap.size == 2 && swap[0].item === impostor && swap[1].item !== live)
            near((decode(swap[0]) as Food).hungerChange, -.03f, "same-ID replacement packet")
            near(
                (decode(swap[1]) as Food).hungerChange,
                -.08f,
                "real meal after same-ID replacement",
            )

            for ((kind, start) in listOf(otherKind to true, feedKind to false)) {
                val unrelated =
                    complete(carrot(), kind, start) { food ->
                            live = food
                            bite(food)
                            send(food)
                        }
                        .single()
                check(unrelated.item === live) {
                    "$kind without a valid meal scope changed the packet"
                }
            }

            val feedHunger = .56f
            val bag =
                (InventoryItemFactory.CreateItem(FEED_REGISTRY_ID) as DrainableComboItem).apply {
                    id = FOOD_ID
                    currentUses = 7
                }
            check(bag.fullType == "Base.AnimalFeedBag" && bag.isAnimalFeed)
            val feed =
                complete(bag, hunger = feedHunger) {
                    data.eatItem(it, false)
                    near(stats.get(CharacterStat.HUNGER), 0f, "server hunger after grain")
                    check(it.currentUses == 1 && root.getItemWithID(it.id) === it)
                    send(it)
                    send(it)
                    check(it.currentUses == 1 && root.getItemWithID(it.id) === it) {
                        "sending the meal changed the live grain balance"
                    }
                }
            check(feed.size == 2 && feed[0].item !== bag && feed[1].item === bag)
            val wireBag = decode(feed[0]) as DrainableComboItem
            check(wireBag.fullType == bag.fullType && wireBag.id == bag.id && wireBag.isAnimalFeed)
            check(wireBag.container == null && wireBag.currentUses == 7)
            val liveRemainder = decode(feed[1]) as DrainableComboItem
            check(liveRemainder.currentUses == 1)
            resetStats(feedHunger)
            data.eatItem(liveRemainder, false)
            near(stats.get(CharacterStat.HUNGER), .36f, "stock grain remainder replay")
            resetStats(feedHunger)
            data.eatItem(wireBag, false)
            near(stats.get(CharacterStat.HUNGER), 0f, "woven grain replay")
            check(wireBag.currentUses == 1 && bag.currentUses == 1)
            val supply =
                checkNotNull(InventoryItemFactory.CreateItem(32003.toShort())).apply {
                    id = FOOD_ID
                }
            val bottle = checkNotNull(supply.fluidContainer)
            bottle.addFluid(Fluid.AnimalMilk, .17f)
            val sentBottle =
                complete(supply, hunger = 0f) {
                        val command = NetTimedAction()
                        command.type = feedKind
                        command.action =
                            LuaManager.platform.newTable().apply {
                                rawset("character", player)
                                rawset("food", supply)
                                rawset("animal", animal)
                                rawset("netAction", command)
                            }
                        fun sample(state: String) =
                            checkNotNull(CarriedMealReceipt.snapshot(command, player, state))
                        stats.set(CharacterStat.THIRST, .56f)
                        val before = sample("started")
                        data.eatItem(it, false)
                        val paid = sample("completed")
                        check(
                            before.rawget("milk") == .17f.toDouble() &&
                                paid.rawget("milk") == bottle.amount.toDouble(),
                        )
                        check(
                            bottle.amount > 0f &&
                                bottle.amount < .17f &&
                                paid.rawget("thirst") == 0.0,
                        )
                        // Force a deterministic short remainder for the separate packet check.
                        // With a .01 litre copy even the smallest possible sip empties it.
                        bottle.Empty()
                        bottle.addFluid(Fluid.AnimalMilk, .01f)
                        send(it)
                    }
                    .single()
            check(sentBottle.item === supply)
            supply.container = root
            root.items.add(supply)
            try {
                resetStats(0f)
                stats.set(CharacterStat.THIRST, .56f)
                decode(sentBottle) { packet ->
                    val action = bare(LuaTimedActionNew::class.java)
                    val table =
                        LuaManager.platform.newTable().apply {
                            rawset("Type", feedKind)
                            rawset("food", supply)
                        }
                    set(action, "table", table)
                    set(action, "transactionId", 1.toByte())
                    ActionAcknowledgementLogic.bind(action)
                    val observation =
                        checkNotNull(table.rawget("toolkitMilkPlayback") as? KahluaTable)
                    check(observation.isEmpty)
                    check(packet.item !== supply && packet.item.id == supply.id)
                    check(packet.isConsistent(connection)) { "incomplete hand feed packet" }
                    check(get<ConnectionPlayer>(packet, "player").getPlayer() === player) {
                        "wrong feed owner"
                    }
                    check(
                        get<zombie.network.fields.character.AnimalID>(packet, "animalId")
                            .getAnimal() === animal,
                    ) {
                        "wrong feed target"
                    }
                    packet.processClient(connection)
                    check(!observation.isEmpty) { "native playback was not observed" }
                    check(
                        observation.rawget("actor") === player &&
                            observation.rawget("holder") === player.primaryHandItem &&
                            observation.rawget("animal") === animal,
                    )
                    check(observation.rawget("milk") == .01f.toDouble())
                    check(
                        observation.rawget("beforeHunger") == 0.0 &&
                            observation.rawget("beforeThirst") == .56f.toDouble(),
                    )
                    near(
                        stats.get(CharacterStat.THIRST),
                        .36f,
                        "a small remainder gives only one sip",
                    )
                    check(
                        observation.rawget("hunger") == 0.0 &&
                            observation.rawget("thirst") ==
                                stats.get(CharacterStat.THIRST).toDouble(),
                    )
                    check(packet.item.fluidContainer.isEmpty && bottle.amount == .01f)
                    check(CarriedMilkPlayback.before(packet) == null)
                }
            } finally {
                root.items.remove(supply)
                supply.container = null
            }
        } finally {
            VehicleManager.instance = vehicles
            player.onlineId = previousId
            GameServer.udpEngine = previousEngine
        }
    }
}
