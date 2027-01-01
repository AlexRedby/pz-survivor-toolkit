package net.alexredby.bookcontrolsprobe;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.KahluaThread;
import zombie.ui.UIElement;
import zombie.ui.UIManager;

/** Real Kahlua and ZGC in a disposable JVM without game startup. */
public final class DecisionLifetimeChecks {
    public static void main(String[] args) throws Exception {
        var platform = new J2SEPlatform();
        var env = platform.newEnvironment();
        env.rawset("bookControlsWatch", new DecisionLifetime());
        env.rawset("bookControlsDecisionCosts", new ThreadCosts());
        env.rawset("holdInUI", (JavaFunction) (frame, count) -> {
            UIManager.getUI().add(new UIElement((KahluaTable) frame.get(0)));
            return 0;
        });
        env.rawset("holdInInactiveSlot", (JavaFunction) (frame, count) -> {
            var stack = frame.coroutine.objectStack;
            int slot = stack.length - 1;
            if (slot < frame.coroutine.getTop() || stack[slot] != null) {
                throw new AssertionError("Expected an unused Kahlua backing slot");
            }
            stack[slot] = frame.get(0);
            return 0;
        });
        var thread = new KahluaThread(platform, env);
        thread.debugOwnerThread = Thread.currentThread();
        var module = LuaCompiler.loadstring(Files.readString(Path.of(args[0])), "priority-lifetime-fixture", env);
        env.rawset("probe", thread.call(module, new Object[0]));
        var checks = LuaCompiler.loadstring("""
            local watch = bookControlsWatch
            assert(not pcall(watch, 'collect'))
            local function observe()
                local detachedGroup, rootedGroup = {}, {}
                local detachedAction = {group=detachedGroup}
                rootedAction = {group=rootedGroup}
                watch(detachedAction, detachedGroup)
                watch(rootedAction, rootedGroup)
                rootedAction.returned = {}
                watch('returned', rootedAction.returned)
                assert(not pcall(watch, 'returned', {}))
                assert(not pcall(watch, 'equip', rootedAction))
                local equip = {}
                watch('equip', equip)
                local uiPanel, inactivePanel = {}, {}
                watch(uiPanel); holdInUI(uiPanel)
                watch(inactivePanel); holdInInactiveSlot(inactivePanel)
                local early, late = {}, {}
                early.self, late.self = early, late
                watch('control', early); watch('control', late)
                local attached = watch()
                assert(attached.actions==2 and attached.groups==2 and attached.panels==2 and attached.controls==2)
                assert(attached.returned==1 and attached.equip==1 and not attached.resumed)
                assert(early.self==early and late.self==late and detachedAction.group==detachedGroup)
            end
            observe()
            local player = {hasTimedActions=function()return false end,
                getCharacterActions=function()return {isEmpty=function()return true end}end}
            local function finish()
                local active = rootedAction
                local alias = active
                rootedAction = nil
                local result = probe.finish({}, {queue={},character=player})
                assert(active==alias and active.group)
                return result
            end
            local result = finish()
            local collected = result.afterCollection
            assert(result.afterDrain.actions>=1 and result.afterDrain.groups>=1 and result.afterDrain.panels==2)
            assert(collected.majorCollections>collected.majorBeforeRequest and collected.freshControlCleared)
            assert(collected.actions==1 and collected.groups==1 and collected.panels==2 and collected.controls==0)
            assert(collected.returned==1 and collected.equip==0)
            assert(collected.activeStack.actions==1 and collected.activeStack.groups==0)
            assert(collected.inactiveStack.actions==0 and collected.inactiveStack.panels==1 and collected.uiPanels==1)
            assert(not pcall(watch, 'collect'))
            """, "priority-lifetime-checks", env);
        var outcome = thread.pcall(checks, new Object[0]);
        if (outcome[0] != Boolean.TRUE) throw new AssertionError(Arrays.toString(outcome));
        System.out.println("BOOK_CONTROLS_LIFETIME_PASS");
    }
}
