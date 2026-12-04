package net.alexredby.pztoolkitjavapatches;

import java.io.StringReader;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Locale;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.KahluaThread;
import zombie.ZomboidFileSystem;

/** Exercise the installed native action before and after the scoped compiler correction. */
public final class PumpFuelSourceChecks {
    private static final String SETUP = """
        require = function() end
        ISBaseTimedAction = {
            derive = function()
                local class = {}
                class.__index = class
                return class
            end,
            new = function(class, actor) return setmetatable({character=actor}, class) end,
            stop = function(self) self.stopped = true end
        }
        SandboxVars = {FuelStationGasInfinite=false}
        Fluid = {Petrol={}}
        Metabolics = {LightWork={}}
        sendItemStats = function(can) can.timedSyncs = can.timedSyncs + 1 end
        syncItemFields = function(actor, can) can.finalSyncs = can.finalSyncs + 1 end

        function station(stock)
            return {stock=stock, writes=0,
                getPipedFuelAmount=function(self) return self.stock end,
                setPipedFuelAmount=function(self, amount)
                    assert(amount >= 0 and math.floor(amount) == amount)
                    self.stock=amount
                    self.writes=self.writes+1
                end,
                getSquare=function() return {} end}
        end

        function action(pump, initial, capacity)
            local actor = {getFreeInventoryCapacity=function() return 100 end,
                hasFullInventory=function() return false end, isTimedActionInstant=function() return false end,
                setMetabolicTarget=function() end, stopOrTriggerSound=function() end}
            local fluid = {amount=initial, capacity=capacity,
                getAmount=function(self) return self.amount end,
                getFreeCapacity=function(self) return self.capacity-self.amount end,
                addFluid=function(self, kind, amount)
                    assert(kind == Fluid.Petrol)
                    if not self.locked then
                        self.amount=math.min(self.capacity,self.amount+amount)
                    end
                end}
            local can = {timedSyncs=0, finalSyncs=0, getFluidContainer=function() return fluid end,
                syncItemFields=function() end, setJobDelta=function() end}
            return ISTakeFuel:new(actor, pump, can), fluid, can
        end
        ZomboidGlobals = {EquippedOrWornEncumbranceMultiplier=1}
        """;

    public static void main(String[] args) throws Exception {
        var platform = new J2SEPlatform();
        var env = platform.newEnvironment();
        var thread = new KahluaThread(platform, env);
        thread.call(LuaCompiler.loadstring(SETUP, "pump-controls", env), new Object[0]);

        String target = PumpFuelSource.TARGET;
        Path nativeFile = Path.of(target).toAbsolutePath();
        String stock = Files.readString(nativeFile);
        var files = ZomboidFileSystem.instance;
        zombie.core.random.RandStandard.INSTANCE.init();
        zombie.core.random.RandLua.INSTANCE.init();
        files.setCacheDir(System.getProperty("pz.test.cache"));
        files.init();
        files.activeFileMap.put(target.toLowerCase(Locale.ROOT), nativeFile.toString());

        thread.call(LuaCompiler.loadstring(stock, "ISTakeFuel.lua", env), new Object[0]);
        thread.call(LuaCompiler.loadstring("""
            local pump=station(16)
            local work, fluid=action(pump,0,10)
            work:updateUse(0.9)
            assert(pump.stock==7 and fluid.amount==9)
            assert(work:complete())
            assert(pump.stock==8 and fluid.amount==10)
            """, "pump-native-control", env), new Object[0]);

        if (!NativeIgnitionSource.SUPPORTED || NativeIgnitionSource.transformSource(target, stock) == stock) {
            throw new AssertionError("Installed pump source/compiler is unsupported");
        }
        String changed = stock + "\n-- different provider revision";
        if (NativeIgnitionSource.transformSource(target, changed) != changed) {
            throw new AssertionError("Unknown pump source changed");
        }
        var previous = NativeIgnitionSource.begin(target, true);
        try {
            var input = NativeIgnitionSource.compilerInput(new StringReader(stock), "ISTakeFuel.lua", true);
            thread.call(LuaCompiler.loadis(input, "ISTakeFuel.lua", env), new Object[0]);
        } finally {
            NativeIgnitionSource.end(previous);
        }
        thread.call(LuaCompiler.loadstring("""
            local pump=station(16)
            local work, fluid, can=action(pump,0,10)
            work:updateUse(0.9)
            assert(pump.stock==7 and fluid.amount==9 and can.timedSyncs==1)
            assert(work:complete())
            assert(pump.stock==6 and fluid.amount==10 and can.finalSyncs==1)
            assert(work:complete())
            assert(pump.stock==6 and pump.writes==2 and can.finalSyncs==1)

            pump=station(16)
            work, fluid=action(pump,1.5,10)
            assert(work.amount==8 and work.itemTarget==9.5)
            work:updateUse(0.5)
            assert(pump.stock==12 and fluid.amount==5.5)
            assert(work:complete())
            assert(pump.stock==8 and fluid.amount==9.5)
            work=action(pump,9.5,10)
            assert(not work:isValid())

            pump=station(10)
            local other=action(pump,0,6)
            work, fluid=action(pump,0,10)
            assert(other:complete())
            work:updateUse(0.9)
            assert(work:complete())
            assert(pump.stock==0 and fluid.amount==4)

            pump=station(16)
            work, fluid, can=action(pump,0,10)
            fluid.locked=true
            work:updateUse(0.5)
            assert(work:complete())
            assert(pump.stock==16 and fluid.amount==0 and can.timedSyncs==0 and can.finalSyncs==0)

            work, fluid=action(pump,0,10)
            work:updateUse(0.2)
            work:stop()
            assert(work.stopped and pump.stock==14 and fluid.amount==2)

            SandboxVars.FuelStationGasInfinite=true
            pump=station(1000)
            work, fluid=action(pump,0,10)
            work:updateUse(0.9)
            assert(work:complete())
            assert(pump.stock==1000 and pump.writes==0 and fluid.amount==10)
            """, "pump-fixed-cases", env), new Object[0]);
        System.out.println("PUMP_FUEL_SOURCE_CHECKS_PASS");
    }
}
