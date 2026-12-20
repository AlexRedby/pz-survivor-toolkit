package net.alexredby.hostdrivefixture;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.characters.IsoGameCharacter;
import zombie.core.physics.CarController;
import zombie.iso.IsoMovingObject;
import zombie.iso.Vector2;
import zombie.iso.objects.IsoDeadBody;
import zombie.vehicles.BaseVehicle;

/** Passive observations between client ticks. Repeated callbacks do not imply distinct impacts. */
public final class HostDriveMotion {
    // Keep in sync with host_motion.SIGNALS. Only the owner thread reads or writes pending.
    private static final int CONTROLLER = 1, GAS = 2, BRAKE = 4, BRAKING_FORCE = 8;
    private static final int AHEAD_CHECK = 16, INVALID_AHEAD = 32;
    private static final int CHARACTER = 64, CORPSE = 128, PRONE = 256;
    private static int pending;

    static int take() {
        int value = pending;
        pending = 0;
        return value;
    }

    public static void control(CarController controller) {
        if (!Main.observing(controller.vehicleObject)) return;
        pending |= CONTROLLER | (controller.isGasPedalPressed() ? GAS : 0)
                | (controller.isBrakePedalPressed() ? BRAKE : 0)
                | (controller.brakingForce > 0 ? BRAKING_FORCE : 0);
    }

    public static void signal(BaseVehicle vehicle, int bits) {
        if (Main.observing(vehicle)) pending |= bits;
    }

    @Patch(className="zombie.core.physics.CarController", methodName="update", strictMatch=true)
    public static class Control {
        @Patch.OnExit public static void after(@Patch.This CarController controller) {
            control(controller);
        }
    }

    @Patch(className="zombie.vehicles.BaseVehicle", methodName="isInvalidChunkAhead", strictMatch=true)
    public static class Ahead {
        @Patch.OnExit public static void after(@Patch.This BaseVehicle car, @Patch.Return boolean invalid) {
            signal(car, AHEAD_CHECK | (invalid ? INVALID_AHEAD : 0));
        }
    }

    @Patch(className="zombie.vehicles.BaseVehicle", methodName="onHitCharacterAddContact", strictMatch=true)
    public static class CharacterContact {
        @Patch.OnExit public static void after(@Patch.This BaseVehicle car, @Patch.Argument(0) IsoGameCharacter target) {
            signal(car, CHARACTER);
        }
    }

    // Only the shared overload returns the wheel test before the wrappers return the same value.
    @Patch(className="zombie.vehicles.BaseVehicle", methodName="testCollisionWithProneCharacter", strictMatch=true)
    public static class WheelContact {
        @Patch.OnExit public static void after(@Patch.This BaseVehicle car, @Patch.Argument(0) IsoMovingObject target,
                @Patch.Argument(1) float x, @Patch.Argument(2) float y, @Patch.Argument(3) boolean sound,
                @Patch.Argument(4) Vector2 position, @Patch.Return int wheels) {
            if (wheels > 0) signal(car, target instanceof IsoDeadBody ? CORPSE : PRONE);
        }
    }
}
