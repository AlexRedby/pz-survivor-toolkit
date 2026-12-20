package net.alexredby.pztoolkitjavapatches;

import java.lang.reflect.Method;
import java.util.ArrayList;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.Lua.LuaManager;
import zombie.iso.IsoCell;
import zombie.iso.IsoGridSquare;
import zombie.network.GameServer;

/** Negative tests only. A possible hit always goes through its original Lua listener. */
public final class GridScan {
    static final boolean SUPPORTED =
        BytecodeSupport.supports("zombie/iso/IsoCell.class", "46d715e0ae656a2d5f7f6e36fadf8d3a538a9dc57c2555c534e66b7e17256a0f")
        && BytecodeSupport.supports("zombie/iso/IsoChunkMap.class", "3e3005b2f68a01603ce750be543b8a03d7f4c5994128041f0dd8b6835b70d818")
        && BytecodeSupport.supports("zombie/iso/objects/IsoThumpable.class", "470b20fc8320c590fba7009328fc9429fe83b5b80d8bf954ea693b34b7815f37")
        && BytecodeSupport.supports("zombie/iso/IsoGridSquare.class", "18df2aee0b4ddadc394acd6ff2e6ed036210d1c671531312282c1b0154fa2ad7")
        && BytecodeSupport.supports("zombie/iso/IsoObject.class", "1a2092b2290a4ef8b85506a6d56fe80ebb6625b56ce3966274a924b77c18eb26")
        && BytecodeSupport.supports("zombie/iso/sprite/IsoSprite.class", "fcf76db6c4eaa9cbc9bc9f28c4533ee7d72a063aa8750569981a0a19be304a75")
        && BytecodeSupport.supports("zombie/Lua/LuaManager$GlobalObject.class", "64c1d8d00c8bd20a1f282d053ef95c5ce2befb2a5984f0aab0948f6282a556f4");
    private static final Method INSTANCE_OF = instanceOfMethod();

    private GridScan() {}

    private static Method instanceOfMethod() {
        try {
            return LuaManager.GlobalObject.class.getMethod("instof", Object.class, String.class);
        } catch (ReflectiveOperationException | RuntimeException ignored) {
            return null;
        }
    }

    private static boolean noPump(IsoGridSquare square) {
        var objects = square.getObjects();
        for (int i = 0, n = objects.size(); i < n; i++) {
            var object = objects.get(i);
            if (object == null) return false;
            var sprite = object.getSprite();
            if (sprite == null) continue;
            String name = sprite.getName();
            if (name == null) return false;
            switch (name) {
                case "location_shop_fossoil_01_12", "location_shop_fossoil_01_13",
                     "location_shop_fossoil_01_14", "location_shop_fossoil_01_15",
                     "location_shop_gas2go_01_12", "location_shop_gas2go_01_13",
                     "location_shop_gas2go_01_14", "location_shop_gas2go_01_15" -> { return false; }
            }
        }
        return true;
    }

    @LuaMethod(name="toolkitEmptyPumpSquare", global=true)
    public static boolean emptyPump(Object value) {
        if (!SUPPORTED || GameServer.server || !(value instanceof IsoGridSquare square)) return false;
        try {
            return noPump(square);
        } catch (RuntimeException uncertain) {
            return false;
        }
    }

    @LuaMethod(name="toolkitPumpSquares", global=true)
    public static ArrayList<IsoGridSquare> pumpSquares(Object value, Object x, Object y, Object z) {
        if (!SUPPORTED || GameServer.server || !(value instanceof IsoCell cell)
                || !(x instanceof Double px) || !(y instanceof Double py) || !(z instanceof Double pz)
                || !Double.isFinite(px) || !Double.isFinite(py) || !Double.isFinite(pz)
                || px < 16 || py < 16 || pz < 0) return null;
        try {
            // Same fractional center, order and floor as the active client's lookup.
            // No negative result survives this call, including for unloaded squares.
            var hits = new ArrayList<IsoGridSquare>();
            for (int dx = -16; dx <= 16; dx++) {
                for (int dy = -16; dy <= 16; dy++) {
                    var square = cell.getGridSquare(px + dx, py + dy, pz.doubleValue());
                    if (square != null && !noPump(square)) hits.add(square);
                }
            }
            return hits;
        } catch (RuntimeException uncertain) {
            return null;
        }
    }

    @LuaMethod(name="toolkitEmptyGeneratorSquare", global=true)
    public static boolean emptyGenerators(Object value, Object instanceOf) {
        if (!SUPPORTED || GameServer.server || INSTANCE_OF == null || !(value instanceof IsoGridSquare square))
            return false;
        try {
            if (!LuaFactApi.INSTANCE.canonical(instanceOf, INSTANCE_OF)) return false;
            var objects = square.getObjects();
            for (int i = 0, n = objects.size(); i < n; i++) {
                if (LuaManager.GlobalObject.instof(objects.get(i), "IsoGenerator")) return false;
            }
            return true;
        } catch (RuntimeException uncertain) {
            return false;
        }
    }

    @LuaMethod(name="toolkitEmptyModDataSquare", global=true)
    public static boolean emptyModData(Object value) {
        if (!SUPPORTED || GameServer.server || !(value instanceof IsoGridSquare square)) return false;
        try {
            var objects = square.getObjects();
            for (int i = 0, n = objects.size(); i < n; i++) {
                var object = objects.get(i);
                if (object == null || object.hasModData()) return false;
            }
            return true;
        } catch (RuntimeException uncertain) {
            return false;
        }
    }
}
