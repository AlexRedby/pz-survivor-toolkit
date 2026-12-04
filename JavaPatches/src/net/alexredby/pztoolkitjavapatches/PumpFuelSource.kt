package net.alexredby.pztoolkitjavapatches

import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.HexFormat

/** Conserve the stock pump's integer litre balance in the timed and final native transfers. */
internal object PumpFuelSource {
    const val TARGET = "media/lua/shared/TimedActions/ISTakeFuel.lua"
    private const val INPUT = "f22defb3c146a95b5c2598d3ea9868bdb3d4c4bb3d887539a839bf28fbdee8b5"
    private const val OUTPUT = "07871cb2b9fb420f5bc0eadc6f37bad262edbdc6713fe32c059159c1c693b1d0"

    private val timedTransfer = """
        local function transferPumpFuel(action, target)
            local fluid = action.petrolCan:getFluidContainer()
            local current = fluid:getAmount()
            local pump = action.fuelStation
            local stock = pump:getPipedFuelAmount()
            -- Use whole litres because the station's balance is an integer.
            local litres = math.min(math.floor(target - current + 0.001), math.floor(fluid:getFreeCapacity()), stock)
            if litres <= 0 then return false end

            fluid:addFluid(Fluid.Petrol, litres)
            local delivered = math.floor(fluid:getAmount() - current + 0.001)
            -- addFluid can refuse the transfer (e.g. if the can is input-locked).
            if delivered == 0 then return false end
            if not SandboxVars.FuelStationGasInfinite then
                pump:setPipedFuelAmount(stock - delivered)
            end
            return true
        end

        function ISTakeFuel:updateUse(delta)
            local target = self.itemStart + math.floor(self.amount * delta + 0.001)
            if transferPumpFuel(self, target) then
                self.petrolCan:syncItemFields()
                sendItemStats(self.petrolCan)
            end
            self.character:setMetabolicTarget(Metabolics.LightWork)
        end
    """.trimIndent()

    private val completion = """
        function ISTakeFuel:complete()
            if self.petrolCan == nil then return false end
            if transferPumpFuel(self, self.itemTarget) then
                syncItemFields(self.character, self.petrolCan)
            end
            return true
        end
    """.trimIndent()

    private fun sha256(source: String): String = HexFormat.of().formatHex(
        MessageDigest.getInstance("SHA-256").digest(source.toByteArray(StandardCharsets.UTF_8)),
    )

    @JvmStatic
    fun transformSource(source: String): String {
        if (sha256(source) != INPUT) return source
        val stock = source.replace("\r\n", "\n")
        val result = stock.replaceRange(
            stock.indexOf("function ISTakeFuel:updateUse("),
            stock.indexOf("function ISTakeFuel:start("),
            timedTransfer + "\n\n",
        ).let { changed ->
            changed.replaceRange(
                changed.indexOf("function ISTakeFuel:complete("),
                changed.indexOf("function ISTakeFuel:serverStart("),
                completion + "\n\n",
            )
        }.replace(
            "o.amount = math.min(math.min(pumpCurrent, freeCapacity), freeInventoryCapacity);",
            "o.amount = math.floor(math.min(pumpCurrent, freeCapacity, freeInventoryCapacity));",
        ).replace(
            "return pumpCurrent > 0 and not self.character:hasFullInventory()",
            "return pumpCurrent > 0 and self.amount ~= nil and self.amount > 0 and not self.character:hasFullInventory()",
        ).replace("\n", "\r\n")
        return if (sha256(result) == OUTPUT) result else source
    }
}
