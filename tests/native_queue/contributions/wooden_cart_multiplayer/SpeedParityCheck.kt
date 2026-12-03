package net.alexredby.cartlab

object SpeedParityCheck {
    private class AvailableControl { fun canControlHeldCart(player: zombie.characters.IsoPlayer) = player.isLocalPlayer() }
    @JvmStatic fun main(args: Array<String>) {
        val a = Any(); val b = Any(); val ac = Any(); val bc = Any(); val cart = Any()
        val f = SpeedParity.Fence()
        check(!f.accepts(a, ac, cart, 0))
        f.bind(a,b,ac,bc,cart); f.next(cart,1)
        check(f.accepts(a,ac,cart,1) && f.accepts(b,bc,cart,1))
        for (tuple in listOf(arrayOf(a,bc,cart,1),arrayOf(b,ac,cart,1),arrayOf(Any(),ac,cart,1),
            arrayOf(a,Any(),cart,1),arrayOf(a,ac,Any(),1),arrayOf(a,ac,cart,0),arrayOf(a,ac,cart,2))) {
            check(!f.accepts(tuple[0],tuple[1],tuple[2],tuple[3] as Int))
        }
        fun refused(block: () -> Unit) { var rejected=false; try { block() } catch (_: IllegalStateException) { rejected=true }; check(rejected) { "Unsafe speed fence admitted" } }
        refused { f.bind(a,b,Any(),bc,cart) }; refused { f.bind(Any(),b,ac,bc,cart) }
        refused { f.next(cart,1) }; refused { f.next(Any(),2) }; refused { f.next(cart,3) }
        f.next(cart,2);check(!f.accepts(a,ac,cart,1) && f.accepts(a,ac,cart,2))
        val replacement=Any();f.bind(a,b,ac,bc,replacement);f.next(replacement,3)
        check(!f.accepts(a,ac,cart,3) && f.accepts(a,ac,replacement,3))
        check(SpeedParity.controlMethod(Any::class.java) == null)
        check(SpeedParity.controlMethod(AvailableControl::class.java) != null)
        check(!SpeedParity.host())
        refused { SpeedParity.publish(null,0,1) }
        println("SPEED_PARITY_NATIVE_FENCE_PASS")
    }
}
