package net.alexredby.pztoolkitjavapatches;

import java.io.IOException;
import java.io.Reader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import me.zed_0xff.zombie_buddy.Patch;
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Scope;
import net.alexredby.pztoolkitjavapatches.CompilerLoadScope.Source;
import zombie.ZomboidFileSystem;
import zombie.gameStates.ChooseGameInfo;

/** Amend the reviewed compiler input, preserving Workshop files and the original renderer. */
public final class CleanUIFoodAge {
    public static final String INPUT_SHA256 = "7a6a92a82a82e12bd332c1a2152f9d9528ad0e8cb2895c372cec3243f3dae0f4";
    public static final String OUTPUT_SHA256 = "ad883f5bd099013a62213c9b466303543f87646c65454a133879a8899cdc57ea";
    public static final String TARGET = "media/lua/client/ISUI/ISInventoryPane.lua";
    public static final String VANILLA_TARGET = "media/lua/client/CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPane.lua";
    public static final String VANILLA_INPUT_SHA256 = "b734229ab5a94dc32589cd7f8715fb675e5e63831596b835b0097c3d8d2d2501";
    public static final String VANILLA_OUTPUT_SHA256 = "e954789d74ec9ac07d75758754a07a7a43ce5552825a13f995a2168fc318f5c8";
    private record ReviewedPanes(String enhancedInput, String enhancedOutput, String vanillaInput, String vanillaOutput) { }
    private static final ReviewedPanes[] REVIEWED_PANES = {
        new ReviewedPanes(INPUT_SHA256, OUTPUT_SHA256, VANILLA_INPUT_SHA256, VANILLA_OUTPUT_SHA256),
        new ReviewedPanes(
            "ff5bde8a4adc4e76d70e13ac4d541e0e023e9e3f1170054aeb7e10910e81f1aa",
            "54853f6fd6521fbccbe3a887956ec6afd8c6b0aeacf5ca0bd41b0b933337ca6e",
            "b2312aaeec4e8bdba3341520f0e4883626c11c1a05b0ae52d93b7b05754af674",
            "98bdf32ceb6491fd79f1090962462188156f0632f163b989710a8edb6df3d85c"),
        new ReviewedPanes(
            "e45fec52f1a26f4be6e5cb9438913f4aba5ffa832ff29718d961942558216258",
            "764e7f3039def8dc36136ced0f40b5606c812a27950921e881b9f0b15fe2f545",
            "10d7793967755817b34251faa95eb36a96758d89bccec6ecd95debf679c818bc",
            "f5e2ab31dbcf30930a366ebfcb44e959e5d8d12d635e863dd50e79d0dc4ae87b"),
        new ReviewedPanes(
            "34e7b696f17417b0e93cbb6b4d31e49b70bf5d2efa9e7975b362dd42df32ca0a",
            "d38245619889bc1787746a02e00c85f8618b216fc82652a94b49337a24761aba",
            "7cec73702f1635d9a02b1f0c41ddc8e0502ef7f52e5a950ebbff57451f368b21",
            "f47c291d0d54715cd611b85305f944da78ff8d5071abae542e87d838824562f3"),
    };
    private static final int MAX_SOURCE_CHARS = 1024 * 1024;
    public static final boolean SUPPORTED = CompilerLoadScope.SUPPORTED;
    static final CompilerLoadScope LOADING = new CompilerLoadScope(MAX_SOURCE_CHARS, null,
        (source, text) -> transformSource(source.target(), text),
        source -> "[PZToolkitJavaPatches] CleanUI food-age compiler input corrected");

    private CleanUIFoodAge() { }

    public static Scope begin(String file, boolean supported) {
        return LOADING.begin(candidateSource(file, supported));
    }

    public static void end(Scope previous) {
        LOADING.end(previous);
    }

    private static Source candidateSource(String file, boolean supported) {
        if (!supported || file == null) return null;
        String normalized = file.replace('\\', '/');
        String target;
        if (normalized.equals(TARGET) || normalized.endsWith("/" + TARGET)) target = TARGET;
        else if (normalized.equals(VANILLA_TARGET) || normalized.endsWith("/" + VANILLA_TARGET)) target = VANILLA_TARGET;
        else return null;
        try {
            ZomboidFileSystem files = ZomboidFileSystem.instance;
            if (!files.getModIDs().contains("CleanUI")) return null;
            ChooseGameInfo.Mod mod = ChooseGameInfo.getModDetails("CleanUI");
            if (mod == null || mod.getVersionDir() == null) return null;
            Path expected = Path.of(mod.getVersionDir()).resolve(target);
            String resolved = files.getString(normalized);
            return Files.isRegularFile(expected) && Files.isSameFile(expected, Path.of(resolved))
                ? new Source(target, resolved, expected) : null;
        } catch (IOException | RuntimeException error) {
            return null;
        }
    }

    /** Pure source gate shared with the native Food differential regression. */
    public static String transformSource(String source) {
        return transformSource(TARGET, source);
    }

    /** The target and its reviewed digest must agree; a source alone cannot cross target scopes. */
    public static String transformSource(String target, String source) {
        if (source == null) return null;
        boolean vanilla = VANILLA_TARGET.equals(target);
        if (!vanilla && !TARGET.equals(target)) return source;
        String input = sha256(source);
        for (ReviewedPanes panes : REVIEWED_PANES) {
            if (input.equals(vanilla ? panes.vanillaInput() : panes.enhancedInput())) {
                return vanilla ? transformVanillaSource(source, panes) : transformEnhancedSource(source, panes);
            }
        }
        return source;
    }

    private static String transformEnhancedSource(String source, ReviewedPanes panes) {
        String result = replaceOnce(source, "local CLEANUI_COLLAPSED_FOOD_AGE_UPDATE_LIMIT = 50\n", "");
        result = replaceOnce(result,
            "    -- Large collapsed food stacks used to update dozens of items every render, even off-screen.\n"
            + "    -- Keep the extra freshness update visible-only and throttled; the first displayed item still\n"
            + "    -- follows the normal vanilla render path every frame.\n",
            "    -- Refresh every member so older food beyond the displayed header can change freshness.\n"
            + "    -- Keep this visible-only and throttled; the first displayed item still follows the\n"
            + "    -- normal vanilla render path every frame.\n");
        result = replaceOnce(result,
            "    if now ~= 0 and lastUpdate ~= 0 and (now - lastUpdate) < CLEANUI_COLLAPSED_FOOD_AGE_UPDATE_INTERVAL_MS then return end\n",
            "    if now ~= 0 and lastUpdate ~= 0 and now >= lastUpdate and (now - lastUpdate) < CLEANUI_COLLAPSED_FOOD_AGE_UPDATE_INTERVAL_MS then return end\n");
        result = replaceOnce(result,
            "    if itemGroup.cleanUILargeStackOptimized and maxIndex - startIndex + 1 > CLEANUI_COLLAPSED_FOOD_AGE_UPDATE_LIMIT then\n"
            + "        maxIndex = math.min(maxIndex, startIndex + CLEANUI_COLLAPSED_FOOD_AGE_UPDATE_LIMIT - 1)\n"
            + "    end\n", "");
        result = replaceOnce(result,
            "\nlocal function CleanUI_truncateForWeightColumn(text, width, font)\n",
            "\nCleanUI_ToolkitFoodAge = {\n"
            + "    protocol = 1,\n"
            + "    enhancedSourceSha256 = \"" + panes.enhancedInput() + "\",\n"
            + "    updateCollapsedStack = CleanUI_updateCollapsedFoodStackAge,\n"
            + "}\n\nlocal function CleanUI_truncateForWeightColumn(text, width, font)\n");
        return result != null && panes.enhancedOutput().equals(sha256(result)) ? result : source;
    }

    private static String transformVanillaSource(String source, ReviewedPanes panes) {
        String result = replaceOnce(source,
            "                    -- Update all food items in a collapsed stack so they separate when freshness changes.\n"
            + "                    for k3,v3 in ipairs(v.items) do\n"
            + "                        v3:updateAge()\n"
            + "                    end\n",
            "                    -- Preserve off-screen ageing while sharing CleanUI's one-second full-stack updater.\n"
            + "                    local foodAge = CleanUI_ToolkitFoodAge\n"
            + "                    if type(foodAge) == \"table\" and foodAge.protocol == 1\n"
            + "                            and foodAge.enhancedSourceSha256 == \"" + panes.enhancedInput() + "\"\n"
            + "                            and type(foodAge.updateCollapsedStack) == \"function\" then\n"
            + "                        foodAge.updateCollapsedStack(v, true)\n"
            + "                    else\n"
            + "                        -- Unknown or unpatched enhanced sources retain the original vanilla work.\n"
            + "                        for k3,v3 in ipairs(v.items) do\n"
            + "                            v3:updateAge()\n"
            + "                        end\n"
            + "                    end\n");
        return result != null && panes.vanillaOutput().equals(sha256(result)) ? result : source;
    }

    private static String replaceOnce(String source, String before, String after) {
        if (source == null) return null;
        int start = source.indexOf(before);
        if (start < 0 || source.indexOf(before, start + before.length()) >= 0) return null;
        return source.substring(0, start) + after + source.substring(start + before.length());
    }

    private static String sha256(String source) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(source.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException error) {
            throw new AssertionError(error);
        }
    }

    /** The native RunLua owner still closes its original reader, including on compilation failure. */
    public static Reader compilerInput(Reader reader, String name, boolean supported) throws IOException {
        return LOADING.compilerInput(reader, name, supported);
    }

    @Patch(className="zombie.Lua.LuaManager", methodName="RunLua", warmUp=true, strictMatch=true)
    public static class LoadingSource {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                                 @Patch.Local("toolkitCleanUIFoodAge") Scope previous) {
            previous = begin(file, SUPPORTED);
        }
        @Patch.OnExit(onThrowable=Throwable.class)
        public static void exit(@Patch.Argument(0) String file, @Patch.Argument(1) boolean rewrite,
                                @Patch.Local("toolkitCleanUIFoodAge") Scope previous) {
            end(previous);
        }
    }

    @Patch(className="se.krka.kahlua.luaj.compiler.LuaCompiler", methodName="loadis", warmUp=true, strictMatch=true)
    public static class CompilingSource {
        @Patch.OnEnter
        public static void enter(@Patch.Argument(value=0, readOnly=false) Reader reader,
                                 @Patch.Argument(1) String name,
                                 @Patch.Argument(2) se.krka.kahlua.vm.KahluaTable environment,
                                 @Patch.Argument(3) se.krka.kahlua.vm.ChunkOrigin origin) throws IOException {
            reader = compilerInput(reader, name, SUPPORTED);
        }
    }
}
