import java.lang.reflect.Method;
import java.util.Arrays;
import me.zed_0xff.zombie_buddy.Patch;
import org.pzsurvivortoolkit.milkfixture.MilkPeerActions;
import org.pzsurvivortoolkit.recoveryfixture.DrinkProgress;
import org.pzsurvivortoolkit.washingfixture.ReplicaGate;
import org.pzsurvivortoolkit.worlddevicefixture.WorldDeviceSlot;
import zombie.characters.animals.behavior.BaseAnimalBehavior;
import zombie.core.NetTimedAction;
import zombie.network.GameServer;
import zombie.network.IConnection;
import zombie.network.PacketTypes;
import zombie.network.packets.INetworkPacket;

/** A static Lua export still needs a no-arg constructor. Strict matching needs every receiver argument. */
public final class QueueFixtureBindingChecks {
    public static void main(String[] args) throws ReflectiveOperationException {
        for (Class<?> export : java.util.List.of(WorldDeviceSlot.class, DrinkProgress.class, MilkPeerActions.class, ReplicaGate.class)) {
            var constructor = export.getDeclaredConstructor();
            constructor.setAccessible(true);
            constructor.newInstance();
        }
        check(WorldDeviceSlot.Receiver.class, GameServer.class, "receiveRadioDeviceDataState", true);
        check(DrinkProgress.Event.class, NetTimedAction.class, "animEvent", true);
        check(DrinkProgress.Progress.class, NetTimedAction.class, "getProgress", false);
        check(MilkPeerActions.Start.class, NetTimedAction.class, "start", false);
        check(MilkPeerActions.Update.class, NetTimedAction.class, "animEvent", true);
        check(MilkPeerActions.Stop.class, NetTimedAction.class, "stop", true);
        check(MilkPeerActions.Perform.class, NetTimedAction.class, "perform", true);
        check(MilkPeerActions.Movement.class, BaseAnimalBehavior.class, "setBlockMovement", true);
        check(MilkPeerActions.IdleTimeout.class, BaseAnimalBehavior.class, "wanderIdle", true);
        // The transfer goes directly to the player send overload, which
        // delegates to the connection overload used by the inventory hooks.
        var send = INetworkPacket.class.getDeclaredMethod("send", IConnection.class, PacketTypes.PacketType.class, Object[].class);
        var gate = ReplicaGate.NativeSend.class;
        var patch = gate.getAnnotation(Patch.class);
        if (!patch.strictMatch() || !send.getDeclaringClass().getName().equals(patch.className())
                || !send.getName().equals(patch.methodName()) || !send.isVarArgs())
            throw new AssertionError("Replica delay missed the inventory transfer sender");
        var advice = gate.getDeclaredMethod("enter", send.getParameterTypes());
        if (!advice.getAnnotation(Patch.OnEnter.class).skipOn()) throw new AssertionError("Delay must stop only the selected send");
        for (int i = 0; i < send.getParameterCount(); i++) {
            var argument = advice.getParameters()[i].getAnnotation(Patch.Argument.class);
            if (!argument.readOnly() || argument.value() != i) throw new AssertionError("Wrong inventory argument " + i);
        }
    }

    private static void check(Class<?> fixture, Class<?> owner, String name, boolean entry) {
        var patch = fixture.getAnnotation(Patch.class);
        if (!patch.strictMatch() || !owner.getName().equals(patch.className()) || !name.equals(patch.methodName()))
            throw new AssertionError("Wrong strict receiver for " + fixture);
        Method[] receivers = Arrays.stream(owner.getDeclaredMethods())
            .filter(method -> method.getName().equals(name)).toArray(Method[]::new);
        if (receivers.length != 1) throw new AssertionError("Expected a unique installed receiver");
        for (var phase : java.util.List.of(Patch.OnEnter.class, Patch.OnExit.class)) {
            if (!entry && phase == Patch.OnEnter.class) continue;
            var advice = Arrays.stream(fixture.getDeclaredMethods())
                .filter(method -> method.isAnnotationPresent(phase)).findFirst().orElseThrow();
            var bound = new Class<?>[receivers[0].getParameterCount()];
            for (var parameter : advice.getParameters()) {
                var result = parameter.getAnnotation(Patch.Return.class);
                if (result != null && (!result.readOnly() || parameter.getType() != receivers[0].getReturnType()))
                    throw new AssertionError("Wrong observed result for " + advice);
                var argument = parameter.getAnnotation(Patch.Argument.class);
                if (argument == null) continue;
                if (!argument.readOnly() || bound[argument.value()] != null)
                    throw new AssertionError("Fixture must only observe each native argument once");
                bound[argument.value()] = parameter.getType();
            }
            if (!Arrays.equals(bound, receivers[0].getParameterTypes()))
                throw new AssertionError(advice + " does not bind " + receivers[0]);
        }
    }
}
