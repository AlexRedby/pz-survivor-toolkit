package net.alexredby.hostdrivefixture;

import java.lang.reflect.Field;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import zombie.characters.IsoGameCharacter;
import zombie.characters.IsoZombie;
import zombie.core.skinnedmodel.advancedanimation.AnimationVariableSource;
import zombie.core.skinnedmodel.advancedanimation.IAnimationVariableSlot;
import zombie.network.GameClient;
import zombie.network.GameServer;

/** One disposable Host client capture. Retain lengths only, never handles or owners. */
final class HostZombieSlots {
    private final Field sourceField, slotsField;
    private final boolean reserve;
    private int characterLength, zombieLength, phases, originalLength;
    private int created, grown;

    static HostZombieSlots open(Path cache) {
        Path config = cache.resolve("host-zombie-slots.txt");
        if (!Files.isRegularFile(config)) return null;
        try {
            return switch (Files.readString(config)) {
                case "native" -> new HostZombieSlots(false);
                case "reserve" -> new HostZombieSlots(true);
                default -> throw new IllegalStateException("Unknown zombie slot mode");
            };
        } catch (java.io.IOException e) {
            throw new IllegalStateException("Cannot read zombie slot mode", e);
        }
    }

    private HostZombieSlots(boolean reserve) {
        if (GameServer.server || !GameClient.client) throw new IllegalStateException("Expected Host client");
        this.reserve = reserve;
        try {
            sourceField = IsoGameCharacter.class.getDeclaredField("gameVariables");
            slotsField = AnimationVariableSource.class.getDeclaredField("cachedGameVariableSlots");
            sourceField.setAccessible(true);
            slotsField.setAccessible(true);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException("Unsupported animation slot layout", e);
        }
    }

    private AnimationVariableSource source(IsoGameCharacter actor) throws IllegalAccessException {
        var source = actor.getGameVariablesInternal();
        if (actor.getClass() != IsoZombie.class || source == null || source.getClass() != AnimationVariableSource.class
                || source != sourceField.get(actor))
            throw new IllegalStateException("Unexpected animation owner or playback");
        return source;
    }

    void enter(IsoGameCharacter actor, boolean zombie) throws IllegalAccessException {
        if (phases != (zombie ? 1 : 0)) throw new IllegalStateException("Unexpected registration order");
        var source = source(actor);
        var slots = (IAnimationVariableSlot[]) slotsField.get(source);
        if (!zombie && (slots.length != 0 || !source.isEmpty()))
            throw new IllegalStateException("Expected new character variables");
        originalLength = slots.length;
        int hint = zombie ? zombieLength : characterLength;
        if (reserve && hint > slots.length) {
            slotsField.set(source, Arrays.copyOf(slots, hint));
            grown++;
        }
    }

    void exit(IsoGameCharacter actor, boolean zombie, Throwable failure) throws IllegalAccessException {
        var source = (AnimationVariableSource) sourceField.get(actor);
        var slots = (IAnimationVariableSlot[]) slotsField.get(source);
        int length = slots.length;
        // The game grows exactly to the highest write. Never leave speculative
        // holes at the tail if the list changed or registration failed.
        while (length > originalLength && slots[length - 1] == null) length--;
        if (reserve && length < slots.length) slotsField.set(source, Arrays.copyOf(slots, length));
        if (failure != null) return;
        if (zombie) zombieLength = length;
        else characterLength = length;
        phases++;
    }

    void complete() {
        if (phases != 2) throw new IllegalStateException("Incomplete fresh zombie registration");
        phases = 0;
        created++;
    }

    void finish() {
        if (created == 0 || phases != 0 || reserve != (grown > 0))
            throw new IllegalStateException("Incomplete zombie slot trial");
        System.out.println("[HOST_DRIVE] ZOMBIE_SLOTS mode=" + (reserve ? "reserve" : "native")
            + " created=" + created + " grown=" + grown);
    }
}
