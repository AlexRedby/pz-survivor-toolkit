import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;

import me.zed_0xff.zombie_buddy.Exposer;
import net.alexredby.pztoolkitjavapatches.LuaCaptureFacts;
import se.krka.kahlua.converter.KahluaConverterManager;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.KahluaThread;
import se.krka.kahlua.vm.LuaClosure;
import zombie.Lua.KahluaNumberConverter;
import zombie.Lua.LuaManager;

class HandcraftConstructorChecks {
    private static final String HANDCRAFT = "media/lua/shared/Entity/TimedActions/ISHandcraftAction.lua";
    private static final String SHORTCUT = "TS_ISHandcraftActionFix_B42_14.lua";
    private static final Object[] NO_ARGS = {};

    public static void main(String[] args) throws Exception {
        var fixture = new HandcraftConstructorChecks(Path.of(args[0]), Path.of(args[1]), Path.of(args[2]));
        fixture.checkRecovery();
        System.out.println("HANDCRAFT_CONSTRUCTOR_CHECKS_PASS");
    }

    private final Path game;
    private final Path shortcut;
    private final Path toolkit;
    private final KahluaTable env;

    private HandcraftConstructorChecks(Path game, Path shortcut, Path project) throws Exception {
        this.game = game;
        this.shortcut = shortcut;
        toolkit = project.resolve("PZSurvivorToolkit/42/media/lua");

        LuaManager.platform = new J2SEPlatform();
        LuaManager.env = LuaManager.platform.newEnvironment();
        env = LuaManager.env;
        var converters = new KahluaConverterManager();
        KahluaNumberConverter.install(converters);
        LuaManager.exposer = new LuaManager.Exposer(converters, LuaManager.platform, env);
        Exposer.addClassWithGlobalLuaMethod(LuaCaptureFacts.class);
        Exposer.afterExposeAll();
        LuaManager.thread = new KahluaThread(LuaManager.platform, env);
        LuaManager.thread.debugOwnerThread = Thread.currentThread();
        for (String name : new String[]{"getFilenameOfClosure", "getFirstLineOfClosure"}) {
            LuaManager.exposer.exposeGlobalClassFunction(env, LuaManager.GlobalObject.class,
                LuaManager.GlobalObject.class.getMethod(name, LuaClosure.class), name);
        }

        env.rawset("getGameFilesInput", (JavaFunction) (frame, count) -> {
            frame.push(count == 1 && HANDCRAFT.equals(frame.get(0)) ? fileReader(game.resolve(HANDCRAFT)) : null);
            return 1;
        });
        env.rawset("getModFileReader", (JavaFunction) (frame, count) -> {
            frame.push(count == 3 && "TheShortcut".equals(frame.get(0))
                && ("media/lua/shared/" + SHORTCUT).equals(frame.get(1)) && Boolean.FALSE.equals(frame.get(2))
                ? fileReader(shortcut) : null);
            return 1;
        });
        env.rawset("Proof", load(toolkit.resolve("shared/PZSurvivorToolkit/SourceProof.lua")));
        verify("fixture setup", """
            local noop = function() end
            PZSurvivorToolkit = {}
            ISCraftAction, ISFixAction, ISFixVehiclePartAction = {perform = noop}, {}, {}
            HandcraftLogic, Actions = {new = noop}, {addOrDropItem = noop}
            DebugType, log = {}, noop
            Events = {OnGameStart = {Add = noop}}
            local active = {contains = function(_, id) return id == 'TheShortcut' end}
            function getActivatedMods() return active end
            function convertToPZNetTable(value)
                assert(type(value) == 'table')
                return value
            end
            function require(name)
                if name == 'PZSurvivorToolkit/SourceProof' then return Proof end
            end
            local character = {hasAwkwardHands = noop, isTimedActionInstant = function() return true end}
            local recipe = {getTimedActionScript = noop, getTags = noop}
            function makeAction(inputs)
                return ISHandcraftAction:new(character, recipe, nil, nil, nil, inputs)
            end
            return true
            """);
        load(game.resolve("media/lua/shared/ISBaseObject.lua"));
        load(game.resolve("media/lua/shared/TimedActions/ISBaseTimedAction.lua"));
    }

    private void checkRecovery() throws Exception {
        load(game.resolve(HANDCRAFT));
        loadCraft();
        verify("native control", "return Craft.recoveryBinding(makeAction({})) == true");

        load(game.resolve(HANDCRAFT));
        var nativeNew = handcraftNew();
        load(shortcut, SHORTCUT);
        var shortcutNew = handcraftNew();
        loadCraft();
        verify("selected Workshop constructor", """
            action = makeAction(false)
            return action.manualInputs == nil and Craft.recoveryBinding(action) == true
            """);

        var delegate = shortcutNew.upvalues[0];
        if (delegate.getValue() != nativeNew) throw new AssertionError("Workshop constructor did not capture native new");
        var foreignNew = run("""
            return function(a, b, c, d, e, f, g, h, i, j, k)
                error('substituted delegate executed')
            end
            """, "ISHandcraftAction.lua");
        delegate.setValue(foreignNew);
        try {
            verify("substituted delegate", "return Craft.recoveryBinding(action) == false");
        } finally {
            delegate.setValue(nativeNew);
        }
        verify("restored delegate", "return Craft.recoveryBinding(action) == true");

        load(game.resolve(HANDCRAFT));
        run("""
            local delegate = ISHandcraftAction.new
            ISHandcraftAction._TS_CraftingFixPatched = true
            """ + "\n".repeat(17) + """
            ISHandcraftAction.new = function(a, b, c, d, e, f, g, ...)
                return delegate(a, b, c, d, e, f, g, ...)
            end
            """, SHORTCUT);
        verify("stub source metadata", """
            return getFirstLineOfClosure(ISHandcraftAction.new) == 21
                and Proof.closure(ISHandcraftAction.new, 'TS_ISHandcraftActionFix_B42_14.lua')
            """);
        loadCraft();
        verify("same-name stub", "return Craft.recoveryBinding(makeAction({})) == false");
    }

    private void loadCraft() throws IOException {
        env.rawset("Craft", load(toolkit.resolve("client/PZSurvivorToolkit/ActionQueueCraft.lua")));
    }

    private LuaClosure handcraftNew() {
        return (LuaClosure) ((KahluaTable) env.rawget("ISHandcraftAction")).rawget("new");
    }

    private KahluaTable fileReader(Path path) {
        try {
            var lines = Files.readAllLines(path).iterator();
            KahluaTable reader = LuaManager.platform.newTable();
            reader.rawset("readLine", (JavaFunction) (frame, count) -> {
                frame.push(lines.hasNext() ? lines.next() : null);
                return 1;
            });
            reader.rawset("close", (JavaFunction) (frame, count) -> 0);
            return reader;
        } catch (IOException error) {
            throw new IllegalStateException(error);
        }
    }

    private LuaClosure compile(String source, String name) throws IOException {
        return LuaCompiler.loadstring(source, name, env, new ChunkOrigin(name, name, null));
    }

    private Object run(String source, String name) throws IOException {
        return LuaManager.thread.call(compile(source, name), NO_ARGS);
    }

    private Object load(Path source, String name) throws IOException {
        return run(Files.readString(source), name);
    }

    private Object load(Path source) throws IOException {
        return load(source, source.getFileName().toString());
    }

    private void verify(String name, String assertion) throws IOException {
        if (!Boolean.TRUE.equals(run(assertion, name))) throw new AssertionError(name);
    }
}
