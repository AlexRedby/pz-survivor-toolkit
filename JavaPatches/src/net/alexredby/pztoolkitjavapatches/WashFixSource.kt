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
                    "ecd02603518fffb881b9b99de57584d6a9d2d69d936062166b97c4b877124759",
                    "bbb1b401723113cc0e7e95a05b9c7635c64524b9351f3c3298da58b2eeae9c23",
                    ::washing,
                )
            BANDAGES ->
                reviewedWorkshopEdit(
                    source,
                    "da386ecf8835c0ca894f561614cc63eca7a75b50f6e3d0c632d8243ccc783417",
                    "e3bba15ae21b226428a4679cb2f8ac36ea55e37f355aa647f75fc5f3a5e05865",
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
                "                -- Snapshot main inventory ids before transfer",
                "                local xfer = ISInventoryTransferAction:new",
                "",
            ) ?: return null
        result =
            result.replace("xfer.wmiBeforeInvIds = beforeIds", "xfer.wmiSelectedId = item:getID()")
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
