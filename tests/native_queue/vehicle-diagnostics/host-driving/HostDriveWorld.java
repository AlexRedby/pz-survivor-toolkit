package net.alexredby.hostdrivefixture;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.vehicles.BaseVehicle;

/** Read-only fingerprint before ignition; pose and persistent ownership are checked separately. */
public final class HostDriveWorld {
    @LuaMethod(name="hostDriveVehicleState", global=true)
    public static String state(BaseVehicle car) throws Exception {
        if (car == null || car.isEngineRunning()) throw new IllegalStateException("Stopped seed car required");
        var out = new StringBuilder();
        out.append(car.getScriptName()).append('|').append(car.getSkinIndex()).append('|')
            .append(car.getColorHue()).append('|').append(car.getColorSaturation()).append('|')
            .append(car.getColorValue()).append('|').append(car.getEngineQuality()).append('|')
            .append(car.getEnginePower()).append('|').append(car.getEngineLoudness()).append('|')
            .append(car.isHotwired()).append('|').append(car.isAlarmed()).append('|').append(car.getHeadlightsOn());
        var parts = car.getParts();
        for (int i=0; i<parts.size(); i++) {
            var p=parts.get(i);
            out.append('|').append(p.getId()).append(':').append(p.getCondition()).append(':')
                .append(p.getContainerCapacity()).append(':').append(p.getContainerContentAmount());
            var item=p.getInventoryItem();
            if (item != null) out.append(':').append(item.getID()).append(':').append(item.getFullType())
                .append(':').append(item.getCondition()).append(':').append(item.getCurrentUses());
            var pool=p.getItemContainer();
            if (pool != null && !pool.getItems().isEmpty()) throw new IllegalStateException("Seed car cargo changed");
            var door=p.getDoor();
            if (door != null) out.append(':').append(door.isOpen()).append(':').append(door.isLocked()).append(':').append(door.isLockBroken());
            var window=p.getWindow();
            if (window != null) out.append(':').append(window.isOpen()).append(':').append(window.isDestroyed());
        }
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(out.toString().getBytes(StandardCharsets.UTF_8)));
    }
}
