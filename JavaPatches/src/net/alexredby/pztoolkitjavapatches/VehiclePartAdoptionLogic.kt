package net.alexredby.pztoolkitjavapatches

import zombie.inventory.InventoryItem
import zombie.network.GameServer
import zombie.scripting.objects.VehicleScript
import zombie.vehicles.BaseVehicle
import zombie.vehicles.VehicleParts
import zombie.vehicles.VirtualVehicle

/** B42.22.2 adopts saved parts after the new vehicle has already built its visible models. */
internal object VehiclePartAdoptionLogic {
    @JvmField
    val SUPPORTED = Main.VEHICLE_OWNERSHIP_SUPPORTED &&
        BytecodeSupport.supports(
            "zombie/vehicles/VehiclePart.class",
            "27febf9f1cbc8c057bf34e400c743f1e19e70638f6553b45f0140d086e329311",
        ) && BytecodeSupport.supports(
            "zombie/vehicles/VehicleParts.class",
            "2f9e7c579a921d922f587afa254e1be01c4381207c775c492429e9790283d9aa",
        ) && BytecodeSupport.supports(
            "zombie/vehicles/VirtualVehicle.class",
            "b4b4788f5d572d12d11bf38fdaab362a008681cf63ea4f482c38ae7d006f5924",
        )

    @JvmStatic
    fun adopting(vehicle: BaseVehicle?, parts: VehicleParts?): Boolean {
        if (!SUPPORTED || GameServer.server || vehicle == null || parts == null) return false
        val owner = parts.getOwner()
        return owner is VirtualVehicle && owner.getScript() === vehicle.getScript()
    }

    @JvmStatic
    fun adopted(vehicle: BaseVehicle, parts: VehicleParts) {
        if (vehicle.getParts() !== parts || parts.getOwner() !== vehicle) return

        // Native visibility setters compare part references. Rebind before using them,
        // whether Animated Vehicle Parts Fix runs before or after this advice.
        for (info in vehicle.models) {
            val id = info.part?.getId() ?: continue
            vehicle.getPartById(id)?.let { info.part = it }
        }

        val vva = vvaModel(vehicle.getScript()?.getModel()?.getFile())
        for (index in 0 until vehicle.getPartCount()) {
            val part = vehicle.getPartByIndex(index) ?: continue
            if (part.getItemType().isNullOrEmpty()) continue
            val installed = part.getInventoryItem<InventoryItem>() != null
            if (part.isSetAllModelsVisible()) {
                // This flag explicitly makes every scripted model follow inventory.
                part.setAllModelsVisible(installed)
            } else if (vva && !installed && (part.getDoor() != null || part.getWindow() != null)) {
                // Older VVA templates use Lua Default visibility instead of the native
                // flag. Do not apply that convention to replacement/secondary models.
                for (model in part.getScriptPart()?.models.orEmpty()) {
                    if (vvaDefault(model)) vehicle.setModelVisible(part, model, false)
                }
            }
        }
    }

    private fun vvaModel(file: String?): Boolean = file?.startsWith("VVA_Vehicles_") == true

    private fun vvaDefault(model: VehicleScript.Model): Boolean =
        model.id == "Default" && vvaModel(model.getFile())
}
