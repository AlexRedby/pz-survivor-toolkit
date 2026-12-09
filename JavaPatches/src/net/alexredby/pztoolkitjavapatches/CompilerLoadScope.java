package net.alexredby.pztoolkitjavapatches;

import java.io.Reader;
import java.io.StringReader;
import java.nio.file.Path;
import java.util.function.BiFunction;
import java.util.function.Predicate;

/** Match one compiler input to its owning native RunLua call and preserve the reader on a miss. */
public final class CompilerLoadScope {
    static final boolean SUPPORTED =
        BytecodeSupport.supports("zombie/Lua/LuaManager.class", "8613349b0e0fdb663fc16ef4397ca60ef7135925fa6116f92d958ea97d09eb32")
        && BytecodeSupport.supports("se/krka/kahlua/luaj/compiler/LuaCompiler.class", "dd2b68ac4ce7a8e65cd7c3b11a3c1672a2471b824a675d4085e7b07041d4cbad")
        && BytecodeSupport.supports("zombie/ZomboidFileSystem.class", "9f902cc912c7802a08f80614f5f8d3b74f249fc5f2c0204eb759f2e74dda175e")
        && BytecodeSupport.supports("zombie/gameStates/ChooseGameInfo.class", "5b124fe4e6f8525ed431e8c1ef62238597a7981276c13c3ddaa39c1ca1cee4b0")
        && BytecodeSupport.supports("zombie/gameStates/ChooseGameInfo$Mod.class", "9f304e567f306ff43db87e85927b794be2727f5d5cb6bafbe9c6c3802de08224");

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
    private final String correctionMessage;

    CompilerLoadScope(int maxSourceChars, Predicate<Source> revalidate,
                      BiFunction<Source, String, String> transform, String correctionMessage) {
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
        System.out.println(correctionMessage);
        return new StringReader(transformed);
    }
}
