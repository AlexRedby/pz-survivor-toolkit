package net.alexredby.pztoolkitjavapatches;

import java.io.Reader;
import me.zed_0xff.zombie_buddy.Patch;
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Scope;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;

/** Writable compiler arguments and advice locals are bound by ZombieBuddy. */
public final class GridScanHooks {
    private GridScanHooks() {}

    @Patch(className = "zombie.Lua.LuaManager", methodName = "RunLua", warmUp = true, strictMatch = true)
    public static class Loading {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                @Patch.Local("gridScanSource") Scope previous) {
            previous = GridScanSource.begin(file);
        }

        @Patch.OnExit(onThrowable = Throwable.class)
        public static void exit(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                @Patch.Local("gridScanSource") Scope previous) {
            GridScanSource.end(previous);
        }
    }

    @Patch(className = "se.krka.kahlua.luaj.compiler.LuaCompiler", methodName = "loadis", warmUp = true, strictMatch = true)
    public static class Compiling {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(value = 0, readOnly = false) Reader reader,
                @Patch.Argument(1) String name, @Patch.Argument(2) KahluaTable environment,
                @Patch.Argument(3) ChunkOrigin origin) {
            if (environment == LuaManager.env) reader = GridScanSource.input(reader, name);
        }
    }
}
