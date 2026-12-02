package net.alexredby.pztoolkitjavapatches;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.vehicles.BaseVehicle;
import zombie.vehicles.VehicleParts;

/** Restore presentation only after the native virtual-vehicle part handoff succeeds. */
public final class VehiclePartAdoption {
    private VehiclePartAdoption() { }

    @Patch(className="zombie.vehicles.BaseVehicle", methodName="adoptParts", warmUp=true, strictMatch=true)
    public static class Adopt {
        @Patch.OnEnter
        public static void enter(@Patch.This BaseVehicle vehicle,
                                 @Patch.Argument(0) VehicleParts parts,
                                 @Patch.Local("toolkitAdoptingParts") boolean adopting) {
            adopting = VehiclePartAdoptionLogic.adopting(vehicle, parts);
        }

        @Patch.OnExit(suppress=Throwable.class)
        public static void exit(@Patch.This BaseVehicle vehicle,
                                @Patch.Argument(0) VehicleParts parts,
                                @Patch.Local("toolkitAdoptingParts") boolean adopting) {
            if (adopting) VehiclePartAdoptionLogic.adopted(vehicle, parts);
        }
    }
}
