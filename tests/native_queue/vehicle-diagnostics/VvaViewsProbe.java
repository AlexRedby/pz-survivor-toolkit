package net.alexredby.vehiclelightsfixture;

import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.vehicles.BaseVehicle;
import zombie.core.skinnedmodel.model.ModelInstance;

/** Read-only observers of the exact vehicle, including an unseated remote client. */
public final class VvaViewsProbe {
    private static void disposable(BaseVehicle vehicle) {
        if (!Main.ownedCache() || vehicle == null || !"Base.PickUpTruck".equals(vehicle.getScript().getFullName()))
            throw new IllegalStateException("Owned disposable VVA pickup required");
    }

    @LuaMethod(name="vvaFixturePartPose", global=true)
    public static String pose(BaseVehicle vehicle, String id, boolean requestedOpen) {
        disposable(vehicle);
        var part = vehicle.getPartById(id);
        if (part == null || part.getDoor() == null) return "visible=false settled=false";
        boolean open = part.getDoor().isOpen();
        var expected = part.getAnimById(open ? "Opened" : "Closed");
        var transition = part.getAnimById(requestedOpen ? "Open" : "Close");
        for (var info : vehicle.models) {
            if (info.part != part || info.track == null || info.track.getClip() == null) continue;
            var player = info.modelInstance == null ? null : info.modelInstance.animPlayer;
            boolean ready = player != null && player.isReady() && !player.isBoneTransformsNeedFirstFrame()
                && player.getMultiTrack().getIndexOfTrack(info.track) >= 0;
            float time = info.track.getCurrentAnimationTime(), duration = info.track.getDuration();
            boolean endpoint = expected != null && Math.abs(time - (expected.reverse ? duration : 0f)) < 0.00001f;
            boolean settled = ready && expected != null && !expected.animate && !info.track.isPlaying
                && info.track.getClip().name.equals(expected.anim) && info.track.reverse == expected.reverse && endpoint;
            boolean matching = transition != null && transition.animate
                && info.track.getClip().name.equals(transition.anim) && info.track.reverse == transition.reverse;
            return "visible=true installed=" + (part.getInventoryItem() != null) + " open=" + open
                + " clip=" + info.track.getClip().name + " time=" + time + " duration=" + duration
                + " playing=" + info.track.isPlaying + " reverse=" + info.track.reverse + " transition=" + matching
                + " ready=" + ready + " settled=" + settled;
        }
        return "visible=false installed=" + (part.getInventoryItem() != null) + " open=" + open + " settled=false";
    }

    private static String geometry(String key, ModelInstance instance) {
        if (instance == null || instance.model == null || instance.model.mesh == null) return key + ":missing";
        var mesh = instance.model.mesh;
        var size = new org.joml.Vector3f(mesh.maxXyz).sub(mesh.minXyz);
        boolean valid = instance.model.isReady() && mesh.isReady() && mesh.vb != null
            && Float.isFinite(instance.scale) && instance.scale > 0;
        String bounds = size.isFinite() && size.lengthSquared() > 0.000001f
            ? size.x + "," + size.y + "," + size.z : "unavailable";
        return key + ":" + valid + ":" + instance.scale + ":" + bounds;
    }

    @LuaMethod(name="vvaFixtureGeometry", global=true)
    public static String geometry(BaseVehicle vehicle) {
        disposable(vehicle);
        var slot = vehicle.getSprite() == null ? null : vehicle.getSprite().modelSlot;
        StringBuilder out = new StringBuilder(geometry("body", slot == null ? null : slot.model));
        int wheels = 0, windows = 0, panels = 0;
        for (var info : vehicle.models) {
            String id = info.part == null ? "" : info.part.getId();
            if (id.equals("EngineDoor") || id.startsWith("DoorFront") || id.startsWith("WindowFront")) panels++;
            if (id.startsWith("Tire")) {
                out.append(';').append(geometry(id, info.modelInstance)); wheels++;
            } else if (id.equals("Windshield") || id.equals("WindshieldRear")) {
                out.append(';').append(geometry(id, info.modelInstance)); windows++;
            }
        }
        return out.append(";wheels=").append(wheels).append(";windows=").append(windows).append(";panels=").append(panels).toString();
    }
}
