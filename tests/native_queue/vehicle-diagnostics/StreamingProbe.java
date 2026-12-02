package net.alexredby.vehiclelightsfixture;

import java.nio.file.Files;
import java.nio.file.Path;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.ZomboidFileSystem;
import zombie.characters.IsoPlayer;
import zombie.network.GameServer;
import zombie.network.ServerMap;
import zombie.vehicles.BaseVehicle;
import zombie.vehicles.VehiclesDB2;

/** Use the regular server teleport and observe vehicle chunk persistence in the owned Host world. */
public final class StreamingProbe {
    private static void requireFixture() {
        Path cache = Path.of(ZomboidFileSystem.instance.getCacheDir());
        if (!GameServer.server || !GameServer.coop || !Files.isRegularFile(cache.resolve("vva-driving-test.txt"))) {
            throw new IllegalStateException("Requires the disposable VVA driving Host");
        }
    }

    @LuaMethod(name="vvaDrivingPlace", global=true)
    public static void place(IsoPlayer player, double x, double y) {
        requireFixture();
        if (player == null || player.getVehicle() != null ||
            !("client1".equals(player.getUsername()) || "client2".equals(player.getUsername())) ||
            !Double.isFinite(x) || !Double.isFinite(y)) throw new IllegalArgumentException("Invalid fixture placement");
        GameServer.sendTeleport(player, (float)x, (float)y, 0f);
    }

    @LuaMethod(name="vvaDrivingInVehicleDb", global=true)
    public static boolean loaded(BaseVehicle vehicle) {
        requireFixture();
        return vehicle != null && VehiclesDB2.instance.isVehicleLoaded(vehicle);
    }

    @LuaMethod(name="vvaDrivingChunkPresent", global=true)
    public static boolean chunkPresent(int x, int y) {
        requireFixture();
        return ServerMap.instance.getChunk(Math.floorDiv(x, 8), Math.floorDiv(y, 8)) != null;
    }
}
