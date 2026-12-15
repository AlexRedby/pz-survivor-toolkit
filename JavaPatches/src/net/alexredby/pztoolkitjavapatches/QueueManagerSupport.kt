package net.alexredby.pztoolkitjavapatches

/** Audited native queue contracts; the game supplies ownership and completion behavior. */
object QueueManagerSupport {
    private val PLAYER_SUPPORTED = arrayOf(
        "zombie/network/fields/character/ConnectionPlayer.class" to "bf819e9648481bbf87ed9b13cf4de7e335f0fe45119550582364eda02da55765",
        "zombie/network/fields/character/Player.class" to "a8c0d8ef63461ccc3198e8d12fc8b00104094b7b420f8266994df8c3d3ceb75c",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }

    @JvmField
    val ITEM_SUPPORTED = PLAYER_SUPPORTED && arrayOf(
        "zombie/core/TransactionManager.class" to "fafb0528b0fa7e664a8e440a8d10a2fca40cde46c1dfd711ca36caab93cb5508",
        "zombie/core/Transaction.class" to "7d114ae5008c978aea646b2508c9f644d1791b782e8c83747395efffc439a78a",
        "zombie/network/packets/ItemTransactionPacket.class" to "696ef78beba003df4d30bea4dccd680314f978c236462050a5451360aac91493",
        "zombie/core/raknet/UdpConnection.class" to "7ba6e858dae572c91d23b1ce9c2825ff8c155e95115650734782771ae756b097",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }

    @JvmField
    val ACTION_SUPPORTED = PLAYER_SUPPORTED && arrayOf(
        "zombie/core/ActionManager.class" to "499b2d6179fc96a49e150f5dcb92ee813973491e4abd50335249430080d7cf25",
        "zombie/core/Action.class" to "19eac0c47039721228c35bc23204a34899a7bee4ea97a0564e0d1f8254a3ac31",
        "zombie/characters/IsoPlayer.class" to "a0eac6432d3d8a434e27d447f43e4ebf6045e340a0979f379b86d794b6563ac5",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
}
