package net.alexredby.pztoolkitjavapatches;

import java.io.IOException;
import java.io.Reader;
import me.zed_0xff.zombie_buddy.Patch;
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Scope;

/** ZombieBuddy writes the previous scope and the compiler Reader back through these parameters. */
public final class WorkshopLuaPatches {
    private WorkshopLuaPatches() { }

    @Patch(className="zombie.Lua.LuaManager", methodName="RunLua", warmUp=true, strictMatch=true)
    public static class LoadingSource {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                                 @Patch.Local("toolkitWorkshopLua") Scope previous) {
            previous = WorkshopLuaSources.begin(file, WorkshopLuaSources.SUPPORTED);
        }
        @Patch.OnExit(onThrowable=Throwable.class)
        public static void exit(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                                @Patch.Local("toolkitWorkshopLua") Scope previous) {
            WorkshopLuaSources.end(previous);
        }
    }

    @Patch(className="se.krka.kahlua.luaj.compiler.LuaCompiler", methodName="loadis", warmUp=true, strictMatch=true)
    public static class CompilingSource {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(value=0, readOnly=false) Reader reader,
                                 @Patch.Argument(1) String name,
                                 @Patch.Argument(2) se.krka.kahlua.vm.KahluaTable environment,
                                 @Patch.Argument(3) se.krka.kahlua.vm.ChunkOrigin origin) throws IOException {
            reader = WorkshopLuaSources.compilerInput(reader, name, WorkshopLuaSources.SUPPORTED);
        }
    }
}
