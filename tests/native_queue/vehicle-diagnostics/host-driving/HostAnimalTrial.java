package net.alexredby.hostdrivefixture;

import java.lang.management.ManagementFactory;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Set;
import java.util.TreeSet;
import zombie.GameWindow;
import zombie.characters.animals.AnimalDefinitions;
import zombie.core.skinnedmodel.advancedanimation.AnimationSet;
import zombie.network.GameClient;
import zombie.network.GameServer;

/** Menu Host diagnostic only. Never initialize definitions or populate action groups here. */
final class HostAnimalTrial {
    private static final Set<String> REVIEWED = Set.of(
        "buck", "chick", "cockerel", "cow", "cowcalf", "doe", "ewe", "fawn", "hen", "lamb",
        "mouse", "pig", "piglet", "rabbit", "rabkitten", "raccoon", "ram", "rat", "turkey", "turkeypoult");
    private static String entryKeys;
    private static String variant;

    static String keys(Iterable<String> names) {
        var selected = new TreeSet<String>();
        for (String name : names) {
            if (name != null && REVIEWED.contains(name)) selected.add(name);
        }
        if (selected.isEmpty()) throw new IllegalStateException("No reviewed animal animation keys");
        return String.join(",", selected);
    }

    private static String currentKeys() {
        var defs = AnimalDefinitions.animalDefs;
        if (defs == null) throw new IllegalStateException("Expected loaded native animal definitions");
        var names = new java.util.ArrayList<String>();
        for (var def : defs.values()) if (def != null) names.add(def.animset);
        return keys(names);
    }

    static void enter(Path cache) throws java.io.IOException {
        if (GameServer.server || !GameClient.client || Thread.currentThread() != GameWindow.gameThread)
            throw new IllegalStateException("Animal preparation requires the client game thread");
        String arm = Files.readString(cache.resolve("host-animal-trial.txt"));
        if (!arm.equals("lazy") && !arm.equals("prepare")) throw new IllegalStateException("Invalid animal trial");
        var mem = ManagementFactory.getPlatformMXBean(com.sun.management.ThreadMXBean.class);
        long start = System.nanoTime(), cpu = Main.cpu(), bytes = mem.getCurrentThreadAllocatedBytes();
        String keys = currentKeys();
        if (arm.equals("prepare")) {
            for (String key : keys.split(",")) {
                AnimationSet set = AnimationSet.GetAnimationSet(key, false);
                if (set == null || !key.equals(set.name) || set.states.isEmpty())
                    throw new IllegalStateException("Incomplete native animation set " + key);
            }
        }
        long wall = System.nanoTime() - start, cost = Main.cpu() - cpu, allocated = mem.getCurrentThreadAllocatedBytes() - bytes;
        entryKeys = keys;
        variant = arm;
        System.out.println("[HOST_DRIVE] ANIMAL_ENTRY mode=" + arm + " wall=" + wall + " cpu=" + cost
            + " bytes=" + allocated + " keys=" + keys);
    }

    static void verify(Path cache) throws java.io.IOException {
        // Read only. Looking up the sets again could hide a reset after the entry hook.
        if (Thread.currentThread() != GameWindow.gameThread || !currentKeys().equals(entryKeys)
                || !Files.readString(cache.resolve("host-animal-trial.txt")).equals(variant))
            throw new IllegalStateException("Missing entry witness or changed animal definition keys");
        System.out.println("[HOST_DRIVE] ANIMAL_READY mode=" + variant + " keys=" + entryKeys);
        entryKeys = variant = null;
    }
}
