package net.alexredby.pztoolkitjavapatches.performance

import zombie.network.GameServer

/**
 * Engine patches installed during the existing ZombieBuddy startup. Room checks and world
 * generation run on both sides. A Host child has no renderer. The animal and grid hooks are
 * ordinary ZombieBuddy advice and check their client context at the point of use.
 */
internal object PerformancePatches {
    class Activation(
        val kidsRoomTiles: Boolean,
        val worldGenRules: Boolean,
        val cutawaySouthEdge: Boolean,
    )

    fun install(): Activation {
        val rooms = install("kidsRoomTiles") { KidsRoomTiles.install() }
        val rules = install("worldGenRules") { WorldGenRules.install() }
        val cutaways =
            !GameServer.server && install("cutawaySouthEdge") { CutawaySouthEdge.install() }
        return Activation(rooms, rules, cutaways)
    }

    // An unavailable transformer must not prevent unrelated Toolkit fixes from loading.
    private inline fun install(name: String, patch: () -> Boolean): Boolean =
        try {
            patch()
        } catch (error: Exception) {
            System.err.println("[PZToolkitJavaPatches] $name disabled: $error")
            false
        } catch (error: LinkageError) {
            System.err.println("[PZToolkitJavaPatches] $name disabled: $error")
            false
        }
}
