package net.alexredby.pztoolkitjavapatches;

import java.io.File;
import java.lang.instrument.Instrumentation;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.FutureTask;
import me.zed_0xff.zombie_buddy.Accessor;
import me.zed_0xff.zombie_buddy.Loader;
import me.zed_0xff.zombie_buddy.Patch;
import me.zed_0xff.zombie_buddy.PatchEngine;
import zombie.GameWindow;
import zombie.ZomboidFileSystem;
import zombie.asset.AssetManagers;
import zombie.core.skinnedmodel.advancedanimation.AnimNodeAsset;
import zombie.core.skinnedmodel.advancedanimation.AnimNodeAssetManager;
import zombie.core.skinnedmodel.advancedanimation.AnimationSet;
import zombie.network.GameClient;
import zombie.network.GameServer;

/** Probe the woven resolver on real game assets and isolated common/versioned mod roots. */
public final class AnimalAnimationRootsChecks {
    private static final String PARENT = "media/AnimSets/cow";
    private static final String STATE = PARENT + "/idle";
    private static final RuntimeException INTERRUPT = new RuntimeException("aborted parse");
    private static File missing;
    private static int hits;
    private static boolean interrupt;

    private static void check(boolean ok, String message) {
        if (!ok) throw new AssertionError(message);
    }

    @Patch(className="zombie.ZomboidFileSystem", methodName="resolveAllFiles", strictMatch=true)
    public static class Observe {
        @Patch.OnEnter public static void begin(@Patch.Argument(0) String path,
                @Patch.Argument(1) java.io.FileFilter filter, @Patch.Argument(2) boolean recursive) {
            AnimalAnimationRootsChecks.observe(path);
        }
    }

    public static void observe(String path) {
        if (missing == null || !AnimalAnimationRoots.skip(missing, path, true)) return;
        hits++;
        if (interrupt) throw INTERRUPT;
    }

    private static Path mod(Path cache, String id) throws Exception {
        Path root = cache.resolve("mods").resolve(id);
        for (String layer : List.of("common", "42")) {
            Path dir = Files.createDirectories(root.resolve(layer));
            Files.writeString(dir.resolve("mod.info"), "name=" + id + "\nid=" + id + "\nmodversion=test\n");
        }
        var files = ZomboidFileSystem.instance;
        files.setModIdToDir(id, root.toString());
        files.getModIDs().add(id);
        return root;
    }

    private static void writeNode(Path root, String relative, String name) throws Exception {
        String key = PARENT + "/" + relative + ".xml";
        Path path = root.resolve(key);
        Files.createDirectories(path.getParent());
        Files.writeString(path, "<animNode><m_Name>" + name + "</m_Name><m_AnimName>Cow_Idle01</m_AnimName></animNode>");
        ZomboidFileSystem.instance.activeFileMap.put(key.toLowerCase(Locale.ROOT), path.toString());
    }

    private static List<String> load(boolean eligible) {
        hits = 0;
        var set = AnimationSet.GetAnimationSet("cow", true);
        check((hits != 0) == eligible, "wrong woven scope " + hits);
        check(!AnimalAnimationRoots.skip(missing, STATE, true), "leaked after load");
        check(AnimationSet.GetAnimationSet("cow", false) == set, "changed native set cache");
        List<String> result = new ArrayList<>();
        for (var entry : set.states.entrySet()) {
            var state = entry.getValue();
            check(state.set == set, "state owner");
            result.add(entry.getKey());
            for (var node : state.nodes) {
                check(node.parentState == state, "node owner");
                result.add(entry.getKey() + "/" + node.name + "/" + node.animName);
            }
        }
        return result;
    }

    private static void scope() throws Exception {
        var outer = AnimalAnimationRoots.enter("cow");
        try {
            check(AnimalAnimationRoots.skip(missing, PARENT, false), "no negative parent");
            check(!AnimalAnimationRoots.skip(missing, STATE, false), "wrong walk kind");
            for (String path : List.of(PARENT, PARENT + "calf/idle", STATE + "/nested",
                    PARENT + "/../other", PARENT + "/..", PARENT + "/idle\\nested", "media/AnimSets/Cow/idle")) {
                check(!AnimalAnimationRoots.skip(missing, path, true), "foreign path " + path);
            }
            check(!AnimalAnimationRoots.skip(new File("bad\0root"), PARENT, false), "invalid path");
            for (String key : List.of("zombie", "cow", "cowcalf", "Cow", "custom")) {
                var nested = AnimalAnimationRoots.enter(key);
                try {
                    check(!AnimalAnimationRoots.skip(missing, STATE, true), "inherited scope " + key);
                } finally {
                    AnimalAnimationRoots.leave(nested);
                }
            }
            FutureTask<Boolean> worker = new FutureTask<>(() -> {
                if (AnimalAnimationRoots.skip(missing, STATE, true)) return true;
                var before = AnimalAnimationRoots.enter("cow");
                try {
                    return AnimalAnimationRoots.skip(missing, PARENT, false);
                } finally {
                    AnimalAnimationRoots.leave(before);
                }
            });
            new Thread(worker).start();
            check(!worker.get(), "worker inherited or opened scope");
            check(AnimalAnimationRoots.skip(missing, STATE, true), "lost outer scope");
        } finally {
            AnimalAnimationRoots.leave(outer);
        }
    }

    public static void main(String[] args) throws Exception {
        Path cache = Path.of(System.getProperty("pz.test.cache"));
        var files = ZomboidFileSystem.instance;
        files.setCacheDir(cache.toString());
        files.init();
        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches", AnimalAnimationRootsChecks.class.getClassLoader());
        // A direct first use here can pass even when the real first use happens inside
        // another class transformation in the game and misses instrumentation.
        Instrumentation agent = Accessor.tryGet(Loader.class, "g_instrumentation", null);
        check(agent != null && java.util.Arrays.stream(agent.getAllLoadedClasses()).anyMatch(c ->
                c.getName().equals("zombie.core.skinnedmodel.advancedanimation.AnimationSet")),
                "AnimationSet was not loaded during patch installation");
        GameWindow.gameThread = Thread.currentThread();
        AnimNodeAssetManager.instance.create(AnimNodeAsset.ASSET_TYPE, new AssetManagers(null));
        var active = mod(cache, "AnimalProvider");
        var late = mod(cache, "AnimalInitiallyEmpty").resolve("42");
        missing = late.toFile();
        writeNode(active.resolve("common"), "idle/more", "shadowed");
        writeNode(active.resolve("common"), "extra/nested/test", "nested");
        writeNode(active.resolve("42"), "idle/more", "winning");
        writeNode(active.resolve("42"), "versioned/test", "versioned");
        scope();
        GameServer.server = true;
        var original = load(false);
        check(original.contains("idle/winning/Cow_Idle01") && !original.contains("idle/shadowed/Cow_Idle01")
                && original.contains("extra/nested/Cow_Idle01") && original.contains("versioned/versioned/Cow_Idle01"),
                "native fixture did not resolve overrides " + original);
        GameServer.server = false;
        AnimationSet.Reset();
        check(original.equals(load(true)), "changed SP output or node order");
        GameClient.client = true;
        check(original.equals(load(true)), "changed client output or node order");
        interrupt = true;
        try {
            new AnimationSet().Load("cow");
            throw new AssertionError("parse interruption missed");
        } catch (RuntimeException error) {
            if (error != INTERRUPT) throw error;
        } finally {
            interrupt = false;
        }
        check(!AnimalAnimationRoots.skip(missing, STATE, true), "leaked on exception");
        writeNode(late, "idle/more", "replacement");
        writeNode(late, "late/test", "newState");
        missing = late.getParent().resolve("common").toFile();
        var refreshed = load(true);
        check(refreshed.contains("idle/replacement/Cow_Idle01") && refreshed.contains("late/newState/Cow_Idle01"),
                "stale after forced load");
        AnimationSet.Reset();
        check(refreshed.equals(load(true)), "stale after reset");
        System.out.println("ANIMAL_ANIMATION_ROOTS_PASS");
    }
}
