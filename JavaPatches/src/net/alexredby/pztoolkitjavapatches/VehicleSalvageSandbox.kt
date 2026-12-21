package net.alexredby.pztoolkitjavapatches

/** Correct the reviewed VSO sandbox helper. */
object VehicleSalvageSandbox {
    const val MOD_ID = "VehicleSalvageOverhaulB42"
    const val TARGET = "media/lua/shared/VRO_SalvageSandbox.lua"
    const val INPUT_SHA256 = "60ee042c1fc032ac4274a5e4b0d62f171638a9fdfaf76a767ab25129f5b38426"
    const val OUTPUT_SHA256 = "8bb5fc315d5eda1aea224819d59a22614daf43431ed6a63a163f40467baea4f3"

    /** Both source digests are fixed; unknown upstream revisions retain their original behavior. */
    @JvmStatic
    fun transformSource(source: String?): String? {
        if (source == null) return null
        return reviewedWorkshopEdit(source, INPUT_SHA256, OUTPUT_SHA256) {
            var result =
                replaceOnce(
                    source,
                    "    -- normal (top-level) sandbox var",
                    "    if SandboxVars.VSO_EnableFullVehicleSalvaging ~= nil then\r\n" +
                        "        return SandboxVars.VSO_EnableFullVehicleSalvaging == true\r\n" +
                        "    end\r\n\r\n    -- normal (top-level) sandbox var",
                )
            result =
                replaceOnce(
                    result,
                    "    local v = SandboxVars[varName]",
                    "    if type(varName) == \"string\" and varName:match(\"^VSO_SalvageTime_\") then\r\n" +
                        "        varName = varName:gsub(\"^VSO_\", \"VRO_\")\r\n" +
                        "    end\r\n" +
                        "    local v = SandboxVars[varName]",
                )
            result =
                replaceOnce(
                    result,
                    "    local v = SandboxVars[varName]",
                    "    local v\r\n" +
                        "    if type(varName) == \"string\" and varName:match(\"^VRO_SalvageTime_\") then\r\n" +
                        "        local canonicalKey = varName:gsub(\"^VRO_\", \"VSO_\")\r\n" +
                        "        v = SandboxVars[canonicalKey]\r\n" +
                        "    end\r\n" +
                        "    if v == nil then v = SandboxVars[varName] end",
                )
            result
        }
    }

    private fun replaceOnce(source: String?, before: String, after: String): String? {
        if (source == null) return null
        val at = source.indexOf(before)
        if (at < 0 || source.indexOf(before, at + before.length) >= 0) return null
        return source.substring(0, at) + after + source.substring(at + before.length)
    }
}
