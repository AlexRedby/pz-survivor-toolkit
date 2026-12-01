import java.io.DataInputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.KahluaThread;
import se.krka.kahlua.vm.Prototype;

/** Exercise startup with native stdlib and stock byte-reader pin; other guards are stubs. */
public final class VehiclePartsBindingChecks {
    @SuppressWarnings("deprecation")
    private static long vehicleReaderAdler(Path source) throws Exception {
        long value = 1, sum = 0;
        try (var input = new DataInputStream(Files.newInputStream(source))) {
            String line;
            while ((line = input.readLine()) != null) {
                for (int index = 0; index <= line.length(); index++) {
                    int unit = index == line.length() ? 10 : line.charAt(index);
                    value = (value + unit) % 65521;
                    sum = (sum + value) % 65521;
                }
            }
        }
        return sum * 65536 + value;
    }

    public static void main(String[] args) throws Exception {
        var platform = J2SEPlatform.getInstance();
        var environment = platform.newTable();
        environment.rawset("_G", environment);
        se.krka.kahlua.stdlib.BaseLib.register(environment);
        se.krka.kahlua.j2se.MathLib.register(platform, environment);
        se.krka.kahlua.stdlib.StringLib.register(platform, environment);
        se.krka.kahlua.stdlib.TableLib.register(platform, environment);
        se.krka.kahlua.stdlib.CoroutineLib.register(platform, environment);
        se.krka.kahlua.stdlib.OsLib.register(platform, environment);
        se.krka.kahlua.stdlib.RandomLib.register(platform, environment);
        LuaCompiler.register(environment);
        var thread = new KahluaThread(System.out, platform, environment);
        thread.debugOwnerThread = Thread.currentThread();
        try (var stream = Files.newInputStream(Path.of(args[0]))) {
            thread.call(Prototype.loadByteCode(stream, environment), new Object[0]);
        }
        Path game = Path.of(args[0]).getParent();
        long vehiclePin = vehicleReaderAdler(game.resolve("media/lua/server/Vehicles/Vehicles.lua"));
        if (vehiclePin != 1453260668L) throw new AssertionError("Unexpected B42 stock vehicle byte-reader pin: " + vehiclePin);
        environment.rawset("VehicleReaderAdler", (double) vehiclePin);
        var setup = """
            local noop=function()end
            Proof={own=function(owner,key)return owner[key]end,
                closure=function(fn)return type(fn)=='function'end,
                matches=function(path,pin)
                    if path=='media/lua/server/Vehicles/Vehicles.lua' then return pin==VehicleReaderAdler end
                    return true
                end,
                captureBindings=function()return function()return true end end}
            require=function()return Proof end
            PZSurvivorToolkit={ActionQueueRestoration={prepareOwnHandIntent=function()return true end}}
            Events={OnGameStart={Add=noop}}
            getActivatedMods=function()return {contains=function()return false end}end
            originalInstall,originalUninstall=function()end,function()end
            ISVehiclePartMenu={onInstallPart=originalInstall,onUninstallPart=originalUninstall,
                transferRequiredItems=noop,equipRequiredItems=noop,toPlayerInventory=noop}
            ISWorldObjectContextMenu={equip=noop,transferIfNeeded=noop}
            VehicleUtils={getItemScripts=noop}
            ISInstallVehiclePart={};ISUninstallVehiclePart={}
            for _,class in ipairs({ISInstallVehiclePart,ISUninstallVehiclePart})do
                for _,name in ipairs({'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration'})do
                    class[name]=noop
                end
            end
            """;
        thread.call(LuaCompiler.loadstring(setup, "setup", environment), new Object[0]);
        try (var reader = Files.newBufferedReader(Path.of(args[1]), StandardCharsets.UTF_8)) {
            thread.call(LuaCompiler.loadis(reader, args[1], environment), new Object[0]);
        }
        var assertions = """
            assert(PZSurvivorToolkit.ActionQueueVehicleParts.install())
            assert(ISVehiclePartMenu.onInstallPart~=originalInstall,'missing native install binding')
            assert(ISVehiclePartMenu.onUninstallPart~=originalUninstall,'missing native uninstall binding')
            print('Native Kahlua stock install and uninstall producer binding passed')
            print('Stock DataInputStream vehicle source pin passed')
            """;
        thread.call(LuaCompiler.loadstring(assertions, "assertions", environment), new Object[0]);
    }
}
