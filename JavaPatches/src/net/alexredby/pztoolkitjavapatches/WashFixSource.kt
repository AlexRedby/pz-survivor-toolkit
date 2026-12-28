package net.alexredby.pztoolkitjavapatches

/** Carried transfers keep the input ID. Only a later clean result may get a new ID. */
object WashFixSource {
    const val MOD_ID = "WashFix"
    const val WASHING = "media/lua/client/ISUI/WMI_WashingSubmenus.lua"
    const val BANDAGES = "media/lua/client/ISUI/WMI_CleanBandagesContext.lua"

    fun transformSource(target: String, source: String): String =
        when (target) {
            WASHING ->
                reviewedWorkshopEdit(
                    source,
                    "f163e05746b24b446504931a1a8b6cd2db044ac7c1de9d3b866efcbb16c2173b",
                    "36860795d7eb4d20b259d6e7d9512de8720828997af40819f9c41711628a146f",
                    ::washing,
                )
            BANDAGES ->
                reviewedWorkshopEdit(
                    source,
                    "965a9e30aa079c51e79e528733afe8b529fcf37fea9d30a88efa0e52e3ad83a8",
                    "c5a16b6eef74f23b947a24b66a59d621f2c0a839a77521018cd7421be024624f",
                    ::bandages,
                )
            else -> source
        }

    /** Keep WashFix's bounded inventory retry when the selected item has not arrived yet. */
    private fun washing(text: String): String? {
        var result = text
        result =
            result.replaceSection(
                "\t\t-- Find the actual instance now present",
                "\t\t-- If the client hasn",
                "\t\tlocal expectedFullType = transferAction.wmiExpectedFullType\n" +
                    "\t\tlocal itemToWash = playerInv:getItemWithID(transferAction.wmiSelectedId)\n" +
                    "\n",
            ) ?: return null
        result =
            result.replace(
                "if not playerInv:contains(itemToWash) then",
                "if not itemToWash or itemToWash:getFullType() ~= expectedFullType then",
            )
        result =
            result.replaceSection(
                "                -- Capture IDs immediately before this transfer",
                "                xfer:setOnComplete",
                "                xfer.wmiSelectedId = item:getID()\n\n",
            ) ?: return null
        return result
    }

    /** The bandage callback can run before container replication on the client. */
    private fun bandages(text: String): String? {
        var result = text
        result =
            result.replaceSection(
                "    -- Snapshot item IDs in the player",
                "    local function afterTransfer(",
                "",
            ) ?: return null
        result =
            result.replaceSection(
                "        local movedItem = transferAction.item",
                "        local bloodAmount, dirtAmount = _computeWashAmounts(movedItem)",
                "        local id = transferAction.wmiSelectedId\n" +
                    "        local movedItem = playerInv:getItemWithID(id)\n" +
                    "        if not movedItem and isClient() and transferAction.item:getID() == id then\n" +
                    "            movedItem = transferAction.item\n" +
                    "        end\n" +
                    "        if not movedItem or movedItem:getFullType() ~= transferAction.wmiFullType then return end\n" +
                    "\n",
            ) ?: return null
        result =
            result.replaceSection(
                "                -- Record a snapshot when the transfer STARTS",
                "                if xfer.setAllowMissingItems",
                "                xfer.wmiFullType = item:getFullType()\n" +
                    "                xfer.wmiSelectedId = item:getID()\n",
            ) ?: return null
        return result
    }

    private fun String.replaceSection(from: String, until: String, replacement: String): String? {
        val start = indexOf(from)
        if (start < 0) return null
        val end = indexOf(until, start)
        if (end < 0) return null
        return replaceRange(start, end, replacement)
    }
}
