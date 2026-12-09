package net.alexredby.pztoolkitjavapatches

import zombie.network.packets.*

import java.lang.reflect.Field
import java.nio.ByteBuffer
import java.io.InputStream
import net.bytebuddy.jar.asm.ClassWriter
import net.bytebuddy.jar.asm.Opcodes
import net.alexredby.pztoolkitjavapatches.BytecodeSupport
import net.alexredby.pztoolkitjavapatches.ItemStatsDefaults
import sun.misc.Unsafe
import zombie.core.network.ByteBufferReader
import zombie.core.network.ByteBufferWriter
import zombie.inventory.InventoryItem
import zombie.inventory.types.Food
import zombie.inventory.types.DrainableComboItem

/** Exercise omitted native wire values against a reused packet and the real apply path. */
object ItemStatsChecks {
    private data class FloatStat(val field: String, val getter: String, val value: Float)

    private data class IntStat(
        val field: String,
        val getter: String,
        val value: Int,
        val omitted: Int,
    )

    private val floats =
        arrayOf(
            FloatStat("cookingTime", "getCookingTime", 30f),
            FloatStat("minutesToCook", "getMinutesToCook", 31f),
            FloatStat("minutesToBurn", "getMinutesToBurn", 60f),
            FloatStat("hungChange", "getHungChange", -.25f),
            FloatStat("calories", "getCalories", 123.5f),
            FloatStat("proteins", "getProteins", 7.25f),
            FloatStat("lipids", "getLipids", 3.75f),
            FloatStat("carbohydrates", "getCarbohydrates", 22.5f),
            FloatStat("thirstChange", "getThirstChangeUnmodified", -.125f),
            FloatStat("painReduction", "getPainReduction", 1.5f),
            FloatStat("endChange", "getEndChange", -.0625f),
            FloatStat("stressChange", "getStressChangeUnmodified", -.375f),
            FloatStat("fatigueChange", "getFatigueChange", -.1875f),
            FloatStat("unhappyChange", "getUnhappyChangeUnmodified", 4.25f),
            FloatStat("boredomChange", "getBoredomChangeUnmodified", 5.5f),
            FloatStat("baseHunger", "getBaseHunger", -.5f),
        )
    private val integers =
        arrayOf(
            IntStat("fluReduction", "getFluReduction", 3, 0),
            IntStat("foodSicknessChange", "getFoodSicknessChange", 4, 0),
            IntStat("fertilizedTime", "getFertilizedTime", 1234, 0),
            IntStat("poisonDetectionLevel", "getPoisonDetectionLevel", 6, -1),
        )

    private fun require(value: Boolean, message: String) {
        if (!value) throw AssertionError(message)
    }

    private fun field(name: String): Field =
        ItemStatsPacket::class.java.getDeclaredField(name).apply { isAccessible = true }

    private fun floats(packet: ItemStatsPacket, nondefault: Boolean) {
        for (stat in floats) field(stat.field).setFloat(packet, if (nondefault) stat.value else 0f)
        for (stat in integers) field(stat.field)
            .setInt(packet, if (nondefault) stat.value else stat.omitted)
    }

    private fun packet(nondefault: Boolean): ItemStatsPacket =
        ItemStatsPacket().apply {
            // Undefined ContainerID is a native world-free endpoint, not a replacement packet
            // encoder.
            NativeFixtureAccess.set(this, "id", if (nondefault) 101 else 102)
            NativeFixtureAccess.set(this, "condition", 1)
            NativeFixtureAccess.set(this, "uses", 1)
            NativeFixtureAccess.set(this, "heat", 1f)
            NativeFixtureAccess.set(this, "isFood", true)
            NativeFixtureAccess.set(this, "isCooked", nondefault)
            NativeFixtureAccess.set(this, "isFrozen", nondefault)
            NativeFixtureAccess.set(this, "isTainted", nondefault)
            NativeFixtureAccess.set(this, "isBurnt", nondefault)
            NativeFixtureAccess.set(this, "isAlcoholic", nondefault)
            NativeFixtureAccess.set(this, "isFertilized", nondefault)
            NativeFixtureAccess.set(this, "isWet", nondefault)
            NativeFixtureAccess.set(this, "wetCooldown", if (nondefault) 77f else 0f)
            NativeFixtureAccess.set(this, "poisonPower", if (nondefault) 9 else 0)
            NativeFixtureAccess.set(this, "name", "ItemStats native regression")
            NativeFixtureAccess.set(this, "actualWeight", .25f)
            floats(this, nondefault)
        }

    private fun wire(packet: ItemStatsPacket): ByteArray {
        val data = ByteBuffer.allocate(2048)
        packet.write(ByteBufferWriter(data))
        return data.array().copyOf(data.position())
    }

    private fun parse(receiver: ItemStatsPacket, data: ByteArray) {
        val input = ByteBuffer.wrap(data)
        receiver.parse(ByteBufferReader(input), null)
        require(
            !input.hasRemaining(),
            "native parse did not consume the complete payload: ${input.remaining()}",
        )
    }

    private fun packetStats(packet: ItemStatsPacket, nondefault: Boolean, context: String) {
        for (stat in floats) {
            val expected = if (nondefault) stat.value else 0f
            val actual = field(stat.field).getFloat(packet)
            require(actual == expected, "$context ${stat.field}: $actual != $expected")
        }
        for (stat in integers) {
            val expected = if (nondefault) stat.value else stat.omitted
            val actual = field(stat.field).getInt(packet)
            require(actual == expected, "$context ${stat.field}: $actual != $expected")
        }
    }

    private fun food(unsafe: Unsafe): Food =
        (unsafe.allocateInstance(Food::class.java) as Food).apply {
            // Avoid starting a world or item factory. Application setters and getters remain
            // native.
            conditionMax = 10
        }

    private fun apply(packet: ItemStatsPacket, item: InventoryItem) {
        ItemStatsPacket::class
            .java
            .getDeclaredMethod("applyItemStats", InventoryItem::class.java)
            .apply { isAccessible = true }
            .invoke(packet, item)
    }

    private fun foodStats(food: Food, nondefault: Boolean, context: String) {
        for (stat in floats) {
            val expected = if (nondefault) stat.value else 0f
            val actual = (Food::class.java.getMethod(stat.getter).invoke(food) as Number).toFloat()
            require(actual == expected, "$context applied ${stat.field}: $actual != $expected")
        }
        for (stat in integers) {
            val expected = if (nondefault) stat.value else stat.omitted
            val actual =
                if (stat.field == "foodSicknessChange") {
                    // The public getter adjusts for age/cooked/burnt state; check the raw setter
                    // value.
                    Food::class
                        .java
                        .getDeclaredField("foodSicknessChange")
                        .apply { isAccessible = true }
                        .getInt(food)
                } else {
                    (Food::class.java.getMethod(stat.getter).invoke(food) as Number).toInt()
                }
            require(actual == expected, "$context applied ${stat.field}: $actual != $expected")
        }
    }

    private fun ordinaryState(packet: ItemStatsPacket, nondefault: Boolean) {
        require(
            NativeFixtureAccess.get<Int>(packet, "id") == (if (nondefault) 101 else 102) &&
                NativeFixtureAccess.get<Boolean>(packet, "isFood") &&
                NativeFixtureAccess.get<Float>(packet, "heat") == 1f &&
                NativeFixtureAccess.get<Int>(packet, "condition").toInt() == 1 &&
                NativeFixtureAccess.get<Int>(packet, "uses") == 1 &&
                NativeFixtureAccess.get<Float>(packet, "actualWeight") == .25f,
            "native unconditional packet values changed",
        )
        require(
            NativeFixtureAccess.get<Boolean>(packet, "isCooked") == nondefault &&
                NativeFixtureAccess.get<Boolean>(packet, "isFrozen") == nondefault &&
                NativeFixtureAccess.get<Boolean>(packet, "isTainted") == nondefault &&
                NativeFixtureAccess.get<Boolean>(packet, "isBurnt") == nondefault &&
                NativeFixtureAccess.get<Boolean>(packet, "isAlcoholic") == nondefault &&
                NativeFixtureAccess.get<Boolean>(packet, "isFertilized") == nondefault &&
                NativeFixtureAccess.get<Boolean>(packet, "isWet") == nondefault &&
                NativeFixtureAccess.get<Int>(packet, "poisonPower").toInt() == (if (nondefault) 9 else 0),
            "native present bits changed",
        )
    }

    /** Keep native resource hashes while isolating field layouts to exercise binding failures. */
    private class BindingLoader(
        private val missing: String? = null,
        private val wrongType: String? = null,
        private val hiddenResource: String? = null,
    ) : ClassLoader(ItemStatsChecks::class.java.classLoader) {
        private val packetName = ItemStatsPacket::class.java.name
        private val isolated = arrayOf(
            "BytecodeSupport", "ItemStatsPacketBinding", "ItemStatsChargeLogic", "ItemStatsDefaultLogic",
        ).map { "net.alexredby.pztoolkitjavapatches.$it" }

        override fun getResourceAsStream(name: String): InputStream? =
            if (name == hiddenResource) null else super.getResourceAsStream(name)

        override fun loadClass(name: String, resolve: Boolean): Class<*> {
            if (name != packetName && isolated.none { name == it || name.startsWith("$it$") })
                return super.loadClass(name, resolve)
            val type = findLoadedClass(name) ?: run {
                val bytes = if (name == packetName) packetLayout() else
                    parent.getResourceAsStream(name.replace('.', '/') + ".class")!!.use { it.readAllBytes() }
                defineClass(name, bytes, 0, bytes.size)
            }
            if (resolve) resolveClass(type)
            return type
        }

        private fun packetLayout(): ByteArray {
            val writer = ClassWriter(0)
            writer.visit(Opcodes.V17, Opcodes.ACC_PUBLIC, packetName.replace('.', '/'), null, "java/lang/Object", null)
            val fields = floats.map { it.field to "F" } + integers.map { it.field to "I" } +
                listOf("uses" to "I", "usedDelta" to "F")
            for ((name, descriptor) in fields) {
                if (name == missing) continue
                writer.visitField(
                    Opcodes.ACC_PRIVATE, name, if (name == wrongType) "J" else descriptor, null, null,
                ).visitEnd()
            }
            writer.visitEnd()
            return writer.toByteArray()
        }
    }

    private fun bindingCase(
        unsafe: Unsafe,
        loader: BindingLoader,
        chargeSupported: Boolean,
        defaultsSupported: Boolean,
        context: String,
    ) {
        val packetType = loader.loadClass(ItemStatsPacket::class.java.name)
        val packet = unsafe.allocateInstance(packetType)
        val fields = packetType.declaredFields.onEach { it.isAccessible = true }
        for (field in fields) {
            when (field.type) {
                Integer.TYPE -> field.setInt(packet, if (field.name == "uses") 53 else 7)
                java.lang.Float.TYPE -> field.setFloat(packet, if (field.name == "usedDelta") 53 * .007f else 7f)
                java.lang.Long.TYPE -> field.setLong(packet, 7L)
            }
        }
        val before = fields.associate { it.name to it.get(packet) }
        fun logic(name: String, supported: Boolean): Class<*> =
            loader.loadClass("net.alexredby.pztoolkitjavapatches.$name").also {
                require(it.getField("supported").getBoolean(null) == supported, "$context $name support")
            }
        val defaults = logic("ItemStatsDefaultLogic", defaultsSupported)
        // Even a true caller flag must not revive unavailable bindings.
        defaults.getMethod("reset", packetType, java.lang.Boolean.TYPE).invoke(null, packet, true)
        for (field in fields) {
            val expected = when {
                !defaultsSupported || field.name in arrayOf("uses", "usedDelta") -> before[field.name]
                field.name == "poisonDetectionLevel" -> -1
                field.type == java.lang.Float.TYPE -> 0f
                else -> 0
            }
            require(field.get(packet) == expected, "$context reset changed ${field.name} incorrectly")
        }
        val charge = logic("ItemStatsChargeLogic", chargeSupported)
        val item = (unsafe.allocateInstance(DrainableComboItem::class.java) as DrainableComboItem).apply {
            module = "Base"
            type = "ItemStatsBindingRegression"
            name = "ItemStats binding regression"
            useDelta = .007f
            currentUses = 52
        }
        charge.getMethod("restore", packetType, InventoryItem::class.java, java.lang.Boolean.TYPE)
            .invoke(null, packet, item, true)
        require(item.currentUses == if (chargeSupported) 53 else 52, "$context charge fallback changed")
    }

    private fun bindingGuards(unsafe: Unsafe) {
        bindingCase(unsafe, BindingLoader(), true, true, "supported layout")
        for (field in arrayOf("uses", "usedDelta")) {
            bindingCase(unsafe, BindingLoader(missing = field), false, true, "missing $field")
            bindingCase(unsafe, BindingLoader(wrongType = field), false, true, "wrong $field type")
        }
        for (field in floats.map { it.field } + integers.map { it.field }) {
            bindingCase(unsafe, BindingLoader(missing = field), true, false, "missing $field")
            bindingCase(unsafe, BindingLoader(wrongType = field), true, false, "wrong $field type")
        }
        bindingCase(
            unsafe, BindingLoader(hiddenResource = "zombie/network/packets/ItemStatsPacket.class"),
            false, false, "unsupported packet",
        )
        bindingCase(
            unsafe, BindingLoader(hiddenResource = "zombie/inventory/types/DrainableComboItem.class"),
            false, true, "unsupported drainable",
        )
    }

    @JvmStatic
    fun main(args: Array<String>) {
        zombie.core.random.RandStandard.INSTANCE.init()
        zombie.core.random.RandLua.INSTANCE.init()
        require(ItemStatsDefaults.SUPPORTED, "unsupported ItemStats defaults baseline")
        require(
            BytecodeSupport.supports(
                "zombie/network/packets/ItemStatsPacket.class",
                "a553efea09930272533fb4c8155ccc464069f7c6577996b1bbde35531925c3a7",
            ),
            "unsupported native ItemStats packet",
        )
        require(
            !BytecodeSupport.supports("zombie/network/packets/ItemStatsPacket.class", "unknown"),
            "unknown ItemStats bytecode accepted",
        )
        val unsafe =
            Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null)
                as Unsafe
        bindingGuards(unsafe)
        val nondefault = wire(packet(true))
        val defaults = wire(packet(false))
        require(
            nondefault.size - defaults.size ==
                16 * java.lang.Float.BYTES + 3 * Integer.BYTES + 1 + java.lang.Float.BYTES,
            "native writer did not omit the twenty defaults and guarded dry cooldown",
        )

        // Reproduce before weaving: cached parse retains every preceding omitted scalar.
        val stale = ItemStatsPacket()
        parse(stale, nondefault)
        packetStats(stale, true, "original nondefault")
        parse(stale, defaults)
        packetStats(stale, true, "original reused omitted")
        require(
            NativeFixtureAccess.get<Float>(stale, "cookingTime") == 30f && !NativeFixtureAccess.get<Boolean>(stale, "isCooked"),
            "original stale cookingTime=30 not reproduced",
        )
        val staleFood = food(unsafe)
        apply(stale, staleFood)
        foodStats(staleFood, true, "original reused omitted")
        val fresh = ItemStatsPacket()
        require(NativeFixtureAccess.get<Int>(fresh, "poisonDetectionLevel") == 0, "original Java constructor poison default changed")
        parse(fresh, defaults)
        require(
            NativeFixtureAccess.get<Int>(fresh, "poisonDetectionLevel") == 0,
            "original omitted poison sentinel mismatch not reproduced",
        )
        val freshFood = food(unsafe)
        apply(fresh, freshFood)
        require(freshFood.poisonDetectionLevel == 0, "original fresh poison mismatch not applied")
        println(
            "ITEM_STATS_ORIGINAL_STALE cookingTime=30 poisonDetectionLevel=6; fresh omitted poison=0, wire default=-1",
        )

        val unsupported = packet(true)
        ItemStatsDefaults.reset(unsupported, false)
        packetStats(unsupported, true, "unsupported reset")
        ItemStatsDefaults.reset(null, false)
        ItemStatsDefaults.reset(null, true)

        me.zed_0xff.zombie_buddy.PatchEngine.applyPatches(
            "net.alexredby.pztoolkitjavapatches",
            ItemStatsChecks::class.java.classLoader,
        )
        require(
            nondefault.contentEquals(wire(packet(true))) &&
                defaults.contentEquals(wire(packet(false))),
            "woven patch changed native writer bytes",
        )
        val reused = ItemStatsPacket()
        val target = food(unsafe)
        repeat(3) {
            parse(reused, nondefault)
            packetStats(reused, true, "woven nondefault")
            ordinaryState(reused, true)
            apply(reused, target)
            foodStats(target, true, "woven nondefault")
            require(
                target.isWet && target.wetCooldown == 77f,
                "native wet cooldown application changed",
            )
            parse(reused, defaults)
            packetStats(reused, false, "woven reused omitted")
            ordinaryState(reused, false)
            apply(reused, target)
            foodStats(target, false, "woven reused omitted")
            require(
                !target.isWet && target.wetCooldown == 77f,
                "dry packet applied omitted cooldown despite the native wet guard",
            )
        }
        val clean = ItemStatsPacket()
        parse(clean, defaults)
        packetStats(clean, false, "woven fresh omitted")
        apply(clean, target)
        foodStats(target, false, "woven fresh omitted")

        // Native nonfood packets retain their short wire and never enter Food application.
        val nonfood = packet(false)
        NativeFixtureAccess.set(nonfood, "isFood", false)
        NativeFixtureAccess.set(nonfood, "isWet", true)
        NativeFixtureAccess.set(nonfood, "wetCooldown", 12.5f)
        parse(reused, wire(nonfood))
        require(
            !NativeFixtureAccess.get<Boolean>( reused, "isFood") && NativeFixtureAccess.get<Boolean>( reused, "isWet") && NativeFixtureAccess.get<Float>( reused, "wetCooldown") == 12.5f,
            "nonfood parse changed",
        )
        val plain = unsafe.allocateInstance(InventoryItem::class.java) as InventoryItem
        plain.conditionMax = 10
        apply(reused, plain)
        require(
            plain.condition == 1 &&
                plain.itemHeat == 1f &&
                plain.isWet &&
                plain.wetCooldown == 12.5f,
            "native nonfood application changed",
        )
        NativeFixtureAccess.set(nonfood, "isWet", false)
        parse(reused, wire(nonfood))
        apply(reused, plain)
        require(
            !plain.isWet && plain.wetCooldown == 12.5f,
            "native nonfood dry cooldown guard changed",
        )
        println(
            "ITEM_STATS_CHECKS_PASS (original stale30 and poison sentinel reproduced; native writer/parse reuse, all20 reset/applied, nondefaults, wet/dry, nonfood and unsupported guards)",
        )
    }
}
