package net.alexredby.pztoolkitjavapatches

import me.zed_0xff.zombie_buddy.PatchEngine
import sun.misc.Unsafe
import zombie.inventory.InventoryItem
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.scripting.objects.VehicleScript
import zombie.vehicles.BaseVehicle
import zombie.vehicles.VehicleDoor
import zombie.vehicles.VehiclePart
import zombie.vehicles.VehicleParts
import zombie.vehicles.VehicleWindow
import zombie.vehicles.VirtualVehicle

/** Real virtual-to-live handoff and native model visibility, without a renderer or world. */
object VehiclePartAdoptionChecks {
    private val unsafe = NativeFixtureAccess.field(Unsafe::class.java, "theUnsafe").get(null) as Unsafe
    private fun <T> allocate(type: Class<T>): T = type.cast(unsafe.allocateInstance(type))

    private class Fixture(body: String = "VVA_Vehicles_Pickup") {
        val car = NativeChecks.vehicle()
        val script = VehicleScript()
        val old = NativeFixtureAccess.get<VehicleParts>(car, "parts")
        val adopted = VehicleParts()
        val virtual = allocate(VirtualVehicle::class.java)
        private val installed = hashSetOf<String>()

        init {
            NativeFixtureAccess.set(car, "script", script)
            NativeFixtureAccess.set(car, "models", arrayListOf<BaseVehicle.ModelInfo>())
            NativeFixtureAccess.get<ArrayList<VehicleScript.Model>>(script, "models")
                .add(VehicleScript.Model().apply { file = body })
            old.setOwner(car)
            NativeFixtureAccess.set(virtual, "script", script)
            NativeFixtureAccess.set(virtual, "parts", adopted)
            adopted.setOwner(virtual)
        }

        fun part(id: String, present: Boolean = false, nativeVisibility: Boolean = false,
                 physical: String = "", itemTypes: Boolean = true,
                 visible: List<String> = listOf("Default"), models: List<String> = listOf("Default")) {
            val definition = VehicleScript.Part().apply {
                this.id = id
                itemType = if (itemTypes) arrayListOf("Base.FixturePart") else arrayListOf()
                setAllModelsVisible = nativeVisibility
                this.models = ArrayList(models.map { modelId ->
                    VehicleScript.Model().apply { this.id = modelId; file = "VVA_Vehicles_Fixture_$id$modelId" }
                })
            }
            NativeFixtureAccess.get<ArrayList<VehicleScript.Part>>(script, "parts").add(definition)
            fun create(owner: zombie.vehicles.VehiclePartOwner, withItem: Boolean) = VehiclePart(owner).apply {
                setScriptPart(definition)
                if (physical == "door") NativeFixtureAccess.set(this, "door", VehicleDoor(this))
                if (physical == "window") NativeFixtureAccess.set(this, "window", VehicleWindow(this))
                if (withItem) NativeFixtureAccess.set(this, "item", allocate(InventoryItem::class.java))
            }
            val stale = create(car, itemTypes)
            old.add(stale)
            adopted.add(create(virtual, present))
            if (present) installed.add(id)
            for (modelId in visible) {
                val model = definition.getModelById(modelId)
                car.models.add(BaseVehicle.ModelInfo().apply { part = stale; scriptModel = model })
            }
        }

        fun handoff() {
            car.adoptParts(adopted)
            check(car.parts === adopted && adopted.owner === car) { "native handoff was not accepted" }
            for (index in 0 until adopted.size()) check(adopted[index].owner === car)
        }

        fun visible(id: String, model: String = "Default") = car.models.any {
            it.part.id == id && it.scriptModel.id == model
        }

        fun assertInstalledState() {
            for (index in 0 until adopted.size()) {
                val part = adopted[index]
                check((part.getInventoryItem<InventoryItem>() != null) == (part.id in installed)) {
                    "visual reconciliation changed authoritative inventory: ${part.id}"
                }
            }
        }

        fun assertRebound() {
            for (info in car.models) check(info.part === adopted.getPartById(info.part.id)) {
                "visible model retained an obsolete part: ${info.part.id}/${info.scriptModel.id}"
            }
        }
    }

    private fun scenario() = Fixture().apply {
        part("DoorFrontLeft", physical = "door", models = listOf("Default", "Independent"),
             visible = listOf("Default", "Independent"))
        part("WindowFrontLeft", physical = "window")
        part("DoorFrontRight", present = true, physical = "door")
        part("WindowFrontRight", present = true, physical = "window")
        part("EngineDoor", nativeVisibility = true, physical = "door")
        part("TrunkDoor", present = true, nativeVisibility = true, physical = "door", visible = emptyList())
        part("CustomItemPart")
        part("CustomHiddenPart", visible = emptyList())
        part("DoorRearRight", present = true, physical = "door", visible = emptyList())
        part("Decoration", itemTypes = false, nativeVisibility = true)
    }

    private fun expected(fixture: Fixture) {
        check(!fixture.visible("DoorFrontLeft")) { "uninstalled VVA left door remained visible after adoption" }
        check(!fixture.visible("WindowFrontLeft")) { "uninstalled VVA left window remained visible after adoption" }
        check(!fixture.visible("EngineDoor")) { "uninstalled native all-models-visible part remained visible" }
        check(fixture.visible("DoorFrontRight") && fixture.visible("WindowFrontRight")) { "installed right panels disappeared" }
        check(fixture.visible("TrunkDoor")) { "installed native model was not restored" }
        check(fixture.visible("DoorFrontLeft", "Independent")) { "independent secondary model was reset" }
        check(fixture.visible("CustomItemPart") && fixture.visible("Decoration")) { "custom/decorative visibility was reset" }
        check(!fixture.visible("CustomHiddenPart") && !fixture.visible("DoorRearRight")) { "independent hidden state was reset" }
        fixture.assertRebound()
        fixture.assertInstalledState()
    }

    @JvmStatic
    fun main(args: Array<String>) {
        zombie.core.random.RandStandard.INSTANCE.init()
        zombie.core.random.RandLua.INSTANCE.init()
        GameClient.client = false
        GameServer.server = false
        val baseline = scenario()
        baseline.handoff()
        check(baseline.visible("DoorFrontLeft") && baseline.visible("WindowFrontLeft")) {
            "stock engine did not reproduce stale removed left panels on the same handoff"
        }
        check(!baseline.visible("TrunkDoor")) { "stock engine unexpectedly repaired missing installed model" }
        baseline.assertInstalledState()

        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches", javaClass.classLoader)
        val patched = scenario()
        patched.handoff()
        expected(patched)
        val retained = patched.car.models.toList()
        patched.adopted.setOwner(patched.virtual) // A subsequent virtual-to-live return of unchanged saved parts.
        patched.handoff()
        expected(patched)
        check(patched.car.models.size == retained.size && patched.car.models.zip(retained).all { it.first === it.second }) {
            "repeated accepted handoff rebuilt or duplicated retained model state"
        }
        patched.handoff() // Already-live owner: native adoption rejects it, advice must be inert too.
        expected(patched)
        check(patched.car.models.size == retained.size && patched.car.models.zip(retained).all { it.first === it.second }) {
            "repeated adoption rebuilt or duplicated retained model state"
        }

        // The VVA-specific Default rule must not leak into unrelated vehicle families.
        for (body in listOf("Vehicles_Pickup", "92jeepYJ")) {
            val foreign = Fixture(body).apply { part("DoorFrontLeft", physical = "door") }
            foreign.handoff()
            check(foreign.visible("DoorFrontLeft")) { "foreign vehicle Default visibility was changed: $body" }
            foreign.assertRebound()
        }
        // A rejected handoff cannot rebind or change model visibility.
        val rejected = scenario()
        NativeFixtureAccess.set(rejected.virtual, "script", VehicleScript())
        val before = rejected.car.models.toList()
        rejected.car.adoptParts(rejected.adopted)
        check(rejected.car.parts === rejected.old && rejected.adopted.owner === rejected.virtual)
        check(rejected.car.models.size == before.size && rejected.car.models.zip(before).all { it.first === it.second })
        check(rejected.car.models.all { it.part.owner === rejected.car })
        println("vehicle-part-adoption checks passed")
    }
}
