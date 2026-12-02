package net.alexredby.fieldstopprobe;

import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.integration.LuaCaller;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;
import zombie.characters.CharacterTimedActions.LuaTimedActionNew;

/** Observe the stock VM call made by LuaTimedActionNew.stop on a drying action. */
public final class Main {
    private static final StackWalker WALKER = StackWalker.getInstance(StackWalker.Option.RETAIN_CLASS_REFERENCE);

    public record Call(KahluaTable action, LuaTimedActionNew nativeAction, Object stop, Object observer) {}

    public static Call enter(Object callback, Object argument) {
        if (!(argument instanceof KahluaTable action) || !"ISDryMyself".equals(action.rawget("Type"))
                || callback == null || callback != action.rawget("stop")
                || !(action.rawget("action") instanceof LuaTimedActionNew nativeAction)
                || nativeAction.getTable() != action || LuaManager.env == null) return null;
        Object observer = LuaManager.env.rawget("fieldRestorationNativeStop");
        if (observer == null) return null;
        boolean stock = WALKER.walk(frames -> frames
                .dropWhile(frame -> frame.getDeclaringClass() != LuaCaller.class || !frame.getMethodName().equals("pcall"))
                .skip(1).findFirst().map(frame -> frame.getDeclaringClass() == LuaTimedActionNew.class
                        && frame.getMethodName().equals("stop")).orElse(false));
        if (!stock) return null;
        Call call = new Call(action, nativeAction, callback, observer);
        observe(call, false, false);
        return call;
    }

    public static void observe(Call call, boolean returned, boolean ok) {
        boolean same = call.action().rawget("stop") == call.stop() && call.nativeAction().getTable() == call.action();
        KahluaTable details = new J2SEPlatform().newTable();
        details.rawset("source", "disposable-jvm-stop");
        details.rawset("probeClass", Main.class.getName());
        details.rawset("nativeClass", call.nativeAction().getClass().getName());
        details.rawset("callbackObserved", returned);
        details.rawset("callbackSucceeded", ok);
        details.rawset("callbackUnchanged", same);
        Object[] result = LuaManager.caller.pcall(LuaManager.thread, call.observer(), call.action(), call.nativeAction(),
                returned ? "returned" : "entry", returned && ok && same, details);
        if (result.length == 0 || !Boolean.TRUE.equals(result[0]))
            System.err.println("[QUEUE_TEST] FAIL mod-tool-restoration towel stop observation");
    }

    @Patch(className="se.krka.kahlua.integration.LuaCaller", methodName="pcall", warmUp=true, strictMatch=true)
    public static class StopCall {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(1) Object callback, @Patch.Argument(2) Object argument,
                                 @Patch.Local("fieldDryStop") Call call) {
            try { call = Main.enter(callback, argument); }
            catch (RuntimeException error) { System.err.println("[QUEUE_TEST] FAIL mod-tool-restoration towel stop entry"); }
        }

        @Patch.OnExit(onThrowable=Throwable.class, suppress=Throwable.class)
        public static void exit(@Patch.Local("fieldDryStop") Call call, @Patch.Return Object[] result,
                                @Patch.Thrown Throwable failure) {
            if (call != null) Main.observe(call, true, failure == null && result != null && result.length > 0
                    && Boolean.TRUE.equals(result[0]) && !(result.length > 1 && Boolean.FALSE.equals(result[1])));
        }
    }
}
