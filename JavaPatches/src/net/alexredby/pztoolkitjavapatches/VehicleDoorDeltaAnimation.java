package net.alexredby.pztoolkitjavapatches;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.network.fields.vehicle.VehiclePartDoor;
import zombie.vehicles.BaseVehicle;

/** Writable advice slots keep the native delta's before-state without a snapshot allocation. */
public final class VehicleDoorDeltaAnimation {
    private VehicleDoorDeltaAnimation() { }

    @Patch(className="zombie.network.fields.vehicle.VehiclePartDoor", methodName="parse", warmUp=true)
    public static class Receive {
        @Patch.OnEnter
        public static void enter(@Patch.This VehiclePartDoor field,
                                 @Patch.Local("toolkitDoorVehicle") BaseVehicle vehicle,
                                 @Patch.Local("toolkitDoorOpen0") long open0,
                                 @Patch.Local("toolkitDoorOpen1") long open1,
                                 @Patch.Local("toolkitDoorOpen2") long open2,
                                 @Patch.Local("toolkitDoorOpen3") long open3) {
            vehicle = VehicleDoorDeltaAnimationLogic.receiving(field);
            if (vehicle == null) return;
            open0 = VehicleDoorDeltaAnimationLogic.openBits(vehicle, 0);
            open1 = VehicleDoorDeltaAnimationLogic.openBits(vehicle, 64);
            open2 = VehicleDoorDeltaAnimationLogic.openBits(vehicle, 128);
            open3 = VehicleDoorDeltaAnimationLogic.openBits(vehicle, 192);
        }

        @Patch.OnExit(suppress=Throwable.class)
        public static void exit(@Patch.Local("toolkitDoorVehicle") BaseVehicle vehicle,
                                @Patch.Local("toolkitDoorOpen0") long open0,
                                @Patch.Local("toolkitDoorOpen1") long open1,
                                @Patch.Local("toolkitDoorOpen2") long open2,
                                @Patch.Local("toolkitDoorOpen3") long open3) {
            if (vehicle == null) return;
            VehicleDoorDeltaAnimationLogic.received(vehicle, 0, open0);
            VehicleDoorDeltaAnimationLogic.received(vehicle, 64, open1);
            VehicleDoorDeltaAnimationLogic.received(vehicle, 128, open2);
            VehicleDoorDeltaAnimationLogic.received(vehicle, 192, open3);
        }
    }
}
