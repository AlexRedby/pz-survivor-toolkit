package net.alexredby.cartlab

import se.krka.kahlua.integration.annotations.LuaMethod
import zombie.characters.IsoPlayer
import zombie.inventory.InventoryItem
import zombie.network.GameClient
import zombie.network.GameServer

/** Test-only exact source/request fence. Wire IDs never create authority. */
object SpeedParity {
    internal class Fence {
        var owner: Any? = null
        var observer: Any? = null
        var ownerConnection: Any? = null
        var observerConnection: Any? = null
        var cart: Any? = null
        var serial = 0
        fun bind(a: Any, b: Any, ac: Any, bc: Any, item: Any) {
            check(a !== b && ac !== bc) { "Distinct native owner/observer sources required" }
            check(owner == null || owner === a && observer === b && ownerConnection === ac && observerConnection === bc) {
                "Speed actor or native connection changed"
            }
            owner = a; observer = b; ownerConnection = ac; observerConnection = bc; cart = item
        }
        fun next(item: Any, request: Int) {
            check(cart === item && request == serial + 1 && request > 0) { "Stale or foreign speed request" }
            serial = request
        }
        fun accepts(actor: Any?, connection: Any?, item: Any?, request: Int): Boolean =
            actor != null && connection != null && cart != null && item === cart && request == serial && request > 0 &&
                (actor === owner && connection === ownerConnection || actor === observer && connection === observerConnection)
    }
    private val fence = Fence()
    private var item: InventoryItem? = null

    private var publishingOwner: IsoPlayer? = null
    private var publishingConnection: Any? = null
    private var publishingRequest = 0

    internal fun controlMethod(type: Class<*>): java.lang.reflect.Method? = type.declaredMethods.singleOrNull {
        it.name.startsWith("canControlHeldCart") && it.parameterTypes.contentEquals(arrayOf(IsoPlayer::class.java))
    }

    private var diagnosticRequest = 0
    private var diagnosticRead = false
    private var diagnosticInvoke = false

    @JvmStatic @LuaMethod(name = "cartMPSpeedDiagnostics", global = true)
    fun diagnostics(p: IsoPlayer, cartId: Int, requestId: Int, invokePenalty: Boolean): se.krka.kahlua.vm.KahluaTable {
        check(request(p,cartId,requestId) && p === fence.owner) { "Exact bound native speed owner required" }
        if (diagnosticRequest != requestId) {
            diagnosticRequest = requestId; diagnosticRead = false; diagnosticInvoke = false
        }
        check(if (invokePenalty) !diagnosticInvoke else !diagnosticRead) { "Bounded speed diagnostic already captured" }
        if (invokePenalty) diagnosticInvoke = true else diagnosticRead = true
        val cart = checkNotNull(item) as zombie.inventory.types.InventoryContainer
        val result = se.krka.kahlua.j2se.KahluaTableImpl(linkedMapOf<Any,Any>())
        fun put(key: String, value: Any?) = result.rawset(key,if (value is Number) value.toDouble() else value ?: "none")
        val main = Class.forName("net.alexredby.pztoolkitjavapatches.Main")
        for (flag in listOf("CART_SUPPORTED","CART_SYNC_SUPPORTED","CART_INJURY_SUPPORTED")) put(flag,main.getField(flag).getBoolean(null))
        try {
            val steering = Class.forName("net.alexredby.pztoolkitjavapatches.CartSteeringHooks")
            val control = controlMethod(steering)
            if (control == null) put("canControlHeldCart","unavailable") else {
                control.isAccessible = true
                put("canControlHeldCart",control.invoke(steering.getField("INSTANCE").get(null),p))
            }
        } catch (missing: ReflectiveOperationException) {
            put("canControlHeldCart","unavailable")
            put("controlDiagnosticError",missing.javaClass.simpleName)
        }
        val mods = zombie.ZomboidFileSystem.instance.modIDs
        put("gameServer",GameServer.server);put("toolkitActive","PZSurvivorToolkit" in mods);put("saucedCartsActive","SaucedCarts" in mods)
        put("javaCartID",cart.getID());put("primaryID",p.getPrimaryHandItem()?.getID());put("secondaryID",p.getSecondaryHandItem()?.getID())
        val primary = p.getPrimaryHandItem() === cart; val secondary = p.getSecondaryHandItem() === cart
        val container = cart.getContainer() === p.getInventory(); val world = cart.getWorldItem() != null
        put("primaryExact",primary);put("secondaryExact",secondary);put("containerExact",container);put("worldItemPresent",world)
        put("isLocalPlayer",p.isLocalPlayer());put("motion",p.getVariableBoolean("ToolkitCartMotion"));put("pose",p.getVariableString("ToolkitCartPose"))
        put("isNpc",p.isNpc());put("isDead",p.isDead());put("hasHitReaction",p.hasHitReaction());put("isKnockedDown",p.isKnockedDown())
        put("isGettingUp",p.isGettingUp());put("isGrappling",p.isGrappling());put("isBeingGrappled",p.isBeingGrappled())
        put("isRagdollSimulationActive",p.isRagdollSimulationActive());put("collideWithWall",p.isCurrentState(zombie.ai.states.CollideWithWallState.instance()))
        put("hasPath",p.hasPath());put("movingUsingPathFind",p.getPathFindBehavior2()?.isMovingUsingPathFind())
        put("aiming",p.isAiming());put("sneaking",p.isSneaking());put("vehicle",p.getVehicle()!=null)
        put("performingAction",p.isPerformingAnAction());put("characterActionCount",p.getCharacterActions().size)
        put("networkAction",p.getNetworkCharacterAI()?.getAction()?.javaClass?.name)
        put("walkInjury",p.getVariableFloat("WalkInjury",0f));put("scriptRunSpeedModifier",cart.getScriptItem().runSpeedModifier)
        put("nativePenaltyInvoked",invokePenalty)
        if (invokePenalty) {
            check(primary && secondary && container && !world && p.getCharacterActions().isEmpty()) { "Native penalty diagnostic requires actual held idle cart" }
            val penalty = zombie.characters.IsoGameCharacter::class.java.getDeclaredMethod("calcRunSpeedModByBag",zombie.inventory.types.InventoryContainer::class.java)
            penalty.isAccessible = true
            put("nativeBagPenalty",penalty.invoke(p,cart))
        }
        return result
    }

    @JvmStatic @LuaMethod(name = "cartMPSpeedFastForward", global = true)
    fun fastForward() = if (GameServer.server) GameServer.fastForward else GameClient.fastForward

    @JvmStatic @LuaMethod(name = "cartMPSpeedPublish", global = true)
    fun publish(p: IsoPlayer?, actorId: Int, request: Int): Boolean {
        check(System.getenv("PZ_CART_SPEED_PARITY") == "true" && GameClient.client && !GameServer.server &&
            p != null && p === IsoPlayer.getInstance() && p.isLocalPlayer() && p.getUsername() in setOf("client1", "client2") &&
            p.getOnlineID().toInt() == actorId && actorId >= 0 && !p.isDead() &&
            GameClient.connection != null && request > 0 && request >= publishingRequest) {
            "Current exact local speed actor and monotonic request required"
        }
        check(publishingOwner == null || publishingOwner === p && publishingConnection === GameClient.connection) {
            "Native speed publisher actor/connection changed"
        }
        publishingOwner = p; publishingConnection = GameClient.connection; publishingRequest = request
        // A setup teleport can precede native moving-object membership by one tick.
        // Waiting for residency never grants a different source or request authority.
        if (!p!!.isExistInTheWorld() || p.getCurrentSquare() == null) return false
        // The ordinary native sender serializes the actual actor on its next update.
        // Never construct a movement packet or write an observer replica's pose.
        GameClient.instance.sendPlayer(p)
        return true
    }

    @JvmStatic @LuaMethod(name = "cartMPSpeedHost", global = true)
    fun host(): Boolean {
        if (System.getenv("PZ_CART_SPEED_PARITY") != "true" || !GameServer.server || GameClient.client ||
            zombie.network.CoopSlave.instance == null || GameServer.serverName != "queue-smoke") return false
        return try {
            !GameServer::class.java.getDeclaredField("worldExistedAtStartup").apply { isAccessible = true }.getBoolean(null)
        } catch (_: ReflectiveOperationException) { false }
    }
    private fun connection(p: IsoPlayer): Any {
        check(host() && p.getUsername() in setOf("client1", "client2") && p.getOnlineID() >= 0 &&
            !p.isDead() && p.isExistInTheWorld() && p.getCurrentSquare() != null) { "Live owned fresh Host actor required" }
        return checkNotNull(GameServer.getConnectionFromPlayer(p)) { "Exact native speed connection missing" }
    }
    @JvmStatic @LuaMethod(name = "cartMPSpeedBind", global = true)
    fun bind(owner: IsoPlayer, observer: IsoPlayer, cart: InventoryItem) {
        check(owner.getUsername() == "client1" && observer.getUsername() == "client2" &&
            cart.getContainer() === owner.getInventory() && cart.getWorldItem() == null &&
            cart.getFullType() in setOf("SaucedWheelbarrow.WheelbarrowWood", "SaucedWheelbarrow.WheelbarrowMetal", "SaucedCarts.ShoppingCart")) {
            "Exact speed owner, observer and inventory cart required"
        }
        fence.bind(owner, observer, connection(owner), connection(observer), cart)
        item = cart
    }
    @JvmStatic @LuaMethod(name = "cartMPSpeedNext", global = true)
    fun next(cartId: Int, request: Int) {
        check(host()) { "Fresh speed Host required" }
        val cart = checkNotNull(item)
        check(cart.getID() == cartId) { "Exact native speed cart changed" }
        fence.next(cart, request)
    }
    @JvmStatic @LuaMethod(name = "cartMPSpeedRequest", global = true)
    fun request(p: IsoPlayer, cartId: Int, request: Int): Boolean {
        val cart = item ?: return false
        return cart.getID() == cartId && fence.accepts(p, connection(p), cart, request)
    }
    @JvmStatic @LuaMethod(name = "cartMPSpeedSprinting", global = true)
    fun sprinting(p: IsoPlayer): Int {
        connection(p)
        check(p === fence.owner) { "Bound native speed owner required" }
        val perk = zombie.characters.skills.PerkFactory.Perks.Sprinting
        p.setPerkLevelDebug(perk, 10); p.getXp().setXPToLevel(perk, 10)
        p.getNetworkCharacterAI().updateXpChecker()
        zombie.network.packets.INetworkPacket.send(p, zombie.network.PacketTypes.PacketType.PlayerXp, p)
        return p.getPerkLevel(perk)
    }
}
