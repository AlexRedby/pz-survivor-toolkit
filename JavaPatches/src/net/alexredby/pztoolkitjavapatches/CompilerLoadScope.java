package net.alexredby.pztoolkitjavapatches;

import java.io.Reader;
import java.io.StringReader;
import java.nio.file.Path;
import java.util.function.BiFunction;
import java.util.function.Function;
import java.util.function.Predicate;

/** Match one compiler input to its owning native RunLua call and preserve the reader on a miss. */
public final class CompilerLoadScope {
    static final boolean SUPPORTED =
        BytecodeSupport.supports("zombie/Lua/LuaManager.class", "4c4bbedbee887fc6a0d9d53e99f9933cc4a3eed26f2200f91c0ff2d48b3196d8")
        && BytecodeSupport.supports("se/krka/kahlua/luaj/compiler/LuaCompiler.class", "3d8c10992d9a7c68ae8fa2fc1b5558e4cabb7e065053eaab706f37335325bf19")
        && BytecodeSupport.supports("zombie/ZomboidFileSystem.class", "d0fd5f975bc3b94d1721bcd7f485c3e0068d1cdb66baf68d6dd2d18af37ee39d")
        && BytecodeSupport.supports("zombie/gameStates/ChooseGameInfo.class", "40d7232dd9454865d3b694c3be8233a59ece1cd6e69114f24515fea00322ac17")
        && BytecodeSupport.supports("zombie/gameStates/ChooseGameInfo$Mod.class", "c56ac72c69811db045ee0b96c849ea477a8339f8dc7b65a96c7dc063359ce797");

    record Source(String target, String resolved, Path provider) { }

    public static final class Scope {
        final Source source;
        boolean claimed;

        private Scope(Source source) {
            this.source = source;
        }
    }

    private final ThreadLocal<Scope> loading = new ThreadLocal<>();
    private final int maxSourceChars;
    private final Predicate<Source> revalidate;
    private final BiFunction<Source, String, String> transform;
    private final Function<Source, String> correctionMessage;

    CompilerLoadScope(int maxSourceChars, Predicate<Source> revalidate,
                      BiFunction<Source, String, String> transform, Function<Source, String> correctionMessage) {
        this.maxSourceChars = maxSourceChars;
        this.revalidate = revalidate;
        this.transform = transform;
        this.correctionMessage = correctionMessage;
    }

    Scope current() {
        return loading.get();
    }

    Scope begin(Source source) {
        Scope previous = current();
        // An unrelated nested load still masks the parent's candidate.
        loading.set(new Scope(source));
        return previous;
    }

    void end(Scope previous) {
        if (previous == null) loading.remove();
        else loading.set(previous);
    }

    Reader compilerInput(Reader reader, String name, boolean supported) {
        Scope scope = current();
        if (!supported || scope == null || scope.source == null || scope.claimed) return reader;
        Source source = scope.source;
        String basename = source.target().substring(source.target().lastIndexOf('/') + 1);
        if (!CompilerInputName.matches(name, basename, source.resolved())) return reader;
        scope.claimed = true;
        if (revalidate != null && !revalidate.test(source)) return reader;

        CompilerReaderInput.Captured captured = CompilerReaderInput.capture(reader, maxSourceChars);
        String original = captured.getText();
        if (original == null) return captured.getReader();
        String transformed = transform.apply(source, original);
        if (transformed == original) return captured.getReader();
        System.out.println(correctionMessage.apply(source));
        return new StringReader(transformed);
    }
}
