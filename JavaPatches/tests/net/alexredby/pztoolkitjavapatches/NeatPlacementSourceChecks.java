package net.alexredby.pztoolkitjavapatches;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Locale;
import me.zed_0xff.zombie_buddy.PatchEngine;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.KahluaThread;
import zombie.ZomboidFileSystem;
import zombie.iso.IsoGridSquare;
import zombie.iso.objects.IsoWorldInventoryObject;

/** Exercise native Lua drop completion and the native square's render-offset correction. */
public final class NeatPlacementSourceChecks {
    private static final String SETUP = """
        require = function() end
        ISBaseTimedAction = {derive = function(self, name) return {Type=name} end}
        instanceof = function() return false end

        function drop(actionType, flag, expected, missing)
            local added, transmitted, removed, notified = 0, 0, 0, 0
            local world = {
                setIgnoreRemoveSandbox = function(self, value) self.persistent=value end,
                setExtendedPlacement = function(self, value) self.extended=value end,
                transmitCompleteItemToClients = function(self)
                    assert(self.extended==expected and self.persistent and removed==0)
                    transmitted=transmitted+1
                end
            }
            local item = {getType=function() return 'Hammer' end,
                getWorldItem=function() return world end,
                setWorldZRotation=function(self, angle) assert(angle==37) end}
            local inventory = {
                contains=function(self, value)
                    assert(value==item)
                    return not missing
                end,
                Remove=function(self, value)
                    assert(value==item and transmitted==1)
                    removed=removed+1
                end
            }
            sendRemoveItemFromContainer=function(container, value)
                assert(container==inventory and value==item and removed==1)
                notified=notified+1
            end
            local square = {AddWorldInventoryItem=function(self, value, x, y, z, transmit)
                assert(value==item and x==.23 and y==.34 and z==.12 and transmit==false)
                added=added+1
                return value
            end}
            local action = {Type=actionType, ncExtendedPlacement=flag, item=item,
                character={getInventory=function() return inventory end}, sq=square,
                xoffset=.23, yoffset=.34, zoffset=.12, rotation=37}
            local result = ISDropWorldItemAction.complete(action)
            if missing then
                assert(result==false and added==0 and world.extended==nil and world.persistent==nil)
                assert(transmitted==0 and removed==0 and notified==0)
            else
                assert(result and added==1 and transmitted==1 and removed==1 and notified==1)
            end
        end
        """;

    private static float afterRecalculation(boolean extended) {
        var square = new IsoGridSquare(null, null, 0, 0, 0);
        var item = new IsoWorldInventoryObject(null);
        item.setExtendedPlacement(extended);
        item.setOffZ(.12f);
        square.getObjects().add(item);
        square.fixPlacedItemRenderOffsets();
        return item.getOffZ();
    }

    public static void main(String[] args) throws Exception {
        var files = ZomboidFileSystem.instance;
        files.setCacheDir(System.getProperty("pz.test.cache"));
        files.init();

        String target = NeatPlacementSource.TARGET;
        Path nativeFile = Path.of(target).toAbsolutePath();
        String stock = Files.readString(nativeFile);
        if (!NativeIgnitionSource.SUPPORTED || NativeIgnitionSource.transformSource(target, stock) == stock) {
            throw new AssertionError("Installed world drop source or compiler is unsupported");
        }
        String changed = stock + "\n-- different provider revision";
        if (NativeIgnitionSource.transformSource(target, changed) != changed) {
            throw new AssertionError("Unknown world drop source changed");
        }
        files.activeFileMap.put(target.toLowerCase(Locale.ROOT), nativeFile.toString());

        var platform = new J2SEPlatform();
        var env = platform.newEnvironment();
        var thread = new KahluaThread(platform, env);
        thread.call(LuaCompiler.loadstring(SETUP + stock, "stock-world-drop", env), new Object[0]);
        thread.call(LuaCompiler.loadstring("drop('NC_ReturnPlacedItemAction',true,false)", "stock-return", env), new Object[0]);

        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches", NeatPlacementSourceChecks.class.getClassLoader());
        var previous = NativeIgnitionSource.begin(target, NativeIgnitionSource.SUPPORTED);
        try {
            thread.call(LuaCompilerProbe.compile(stock, "ISDropWorldItemAction.lua", env), new Object[0]);
        } finally {
            NativeIgnitionSource.end(previous);
        }
        thread.call(LuaCompiler.loadstring("""
            drop('NC_ReturnPlacedItemAction',true,true)
            drop('NC_ReturnPlacedItemAction',true,true,true)
            drop('NC_ReturnPlacedItemAction',false,false)
            drop('NC_ReturnPlacedItemAction',nil,false)
            drop('NC_ReturnPlacedItemAction','true',false)
            drop('ISDropWorldItemAction',true,false)
            drop('OtherDropAction',true,false)
            """, "fixed-return", env), new Object[0]);

        if (afterRecalculation(false) != 0f || afterRecalculation(true) != .12f) {
            throw new AssertionError("Installed square correction no longer matches the placement differential");
        }
        System.out.println("NEAT_PLACEMENT_SOURCE_CHECKS_PASS");
    }
}
