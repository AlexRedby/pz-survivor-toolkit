package net.alexredby.pztoolkitjavapatches;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.characters.IsoPlayer;
import zombie.characters.animals.IsoAnimal;
import zombie.core.NetTimedAction;
import zombie.core.raknet.UdpConnection;
import zombie.inventory.InventoryItem;
import zombie.network.packets.character.AnimalCommandPacket;
import se.krka.kahlua.vm.KahluaTable;

/** Only the last argument to the server notification can change. Observe client replay in place. */
public final class CarriedFoodHooks {
    private CarriedFoodHooks() { }

    @Patch(className="zombie.core.NetTimedAction", methodName="perform", warmUp=true, strictMatch=true)
    public static class Complete {
        @Patch.OnEnter
        public static void enter(@Patch.This NetTimedAction action,
                @Patch.Local("toolkitMeal") CarriedFoodPayload.Scope scope) {
            try { scope = CarriedFoodPayload.enter(action); }
            catch (Throwable ignored) { scope = null; }
        }

        @Patch.OnExit(onThrowable=Throwable.class, suppress=Throwable.class)
        public static void exit(@Patch.Local("toolkitMeal") CarriedFoodPayload.Scope scope) {
            if (scope != null) CarriedFoodPayload.leave(scope);
        }
    }

    @Patch(className="zombie.Lua.LuaManager$GlobalObject", methodName="sendFeedAnimalFromHand", warmUp=true, strictMatch=true)
    public static class Notify {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(0) IsoAnimal animal, @Patch.Argument(1) IsoPlayer owner,
                @Patch.Argument(value=2, readOnly=false) InventoryItem food) {
            try { food = CarriedFoodPayload.forPacket(animal, owner, food); }
            catch (Throwable ignored) { /* Preserve the native notification. */ }
        }
    }

    @Patch(className="zombie.network.packets.character.AnimalCommandPacket", methodName="processClient", warmUp=true, strictMatch=true)
    public static class Playback {
        @Patch.OnEnter
        public static void enter(@Patch.This AnimalCommandPacket packet, @Patch.Argument(0) UdpConnection connection,
                @Patch.Local("toolkitMilk") KahluaTable observed) {
            try { observed = CarriedMilkPlayback.before(packet); }
            catch (Throwable ignored) { observed = null; }
        }

        @Patch.OnExit(suppress=Throwable.class)
        public static void exit(@Patch.Local("toolkitMilk") KahluaTable observed) {
            if (observed != null) CarriedMilkPlayback.after(observed);
        }
    }
}
