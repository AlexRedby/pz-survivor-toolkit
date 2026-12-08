package net.alexredby.pztoolkitjavapatches

import java.util.WeakHashMap
import zombie.ZomboidFileSystem
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.inventory.types.InventoryContainer
import zombie.network.GameServer

/** Removes the held bag's extra penalty while Toolkit controls the cart. */
internal object CartSpeedParity {
    private val serverPoses = WeakHashMap<IsoPlayer, CartMotionSync.Remote>()

    @JvmStatic
    fun bagPenalty(character: IsoGameCharacter?, bag: InventoryContainer?, original: Float): Float {
        val player = character as? IsoPlayer ?: return original
        if (!Main.CART_SUPPORTED || bag == null || player.getPrimaryHandItem() !== bag) return original
        if (!GameServer.server) return if (CartSteeringHooks.enabled(player)) 0f else original

        // MP owners consume the server's NetworkPlayerAI walk/run scalars. The
        // server owns equipment and actions, but never runs the local cart animator.
        if (!CartMotionSync.supportsMovement(true) || !CartSteeringHooks.canControlHeldCart(player) ||
            player.isAiming() || player.isSneaking() || player.vehicle != null ||
            // NetworkCharacterAI.stopAction() retains the completed action object.
            player.isPerformingAnAction() || player.characterActions.isNotEmpty() ||
            !Main.CART_INJURY_SUPPORTED && kotlin.math.abs(player.getVariableFloat("WalkInjury", 0f)) >= .15f
        ) return original
        val mods = ZomboidFileSystem.instance.modIDs
        if ("PZSurvivorToolkit" !in mods || "SaucedCarts" !in mods) return original

        // The owner publishes this heartbeat only while its controller is active.
        // Check the item ID and expiry. The server calculates the movement speed.
        val now = System.nanoTime()
        val pose = serverPoses.getOrPut(player) { CartMotionSync.Remote() }
        pose.receive(player.getVariableString(CartMotionSync.KEY), now)
        return if (pose.matches(bag.getID(), now)) 0f else original
    }
}
