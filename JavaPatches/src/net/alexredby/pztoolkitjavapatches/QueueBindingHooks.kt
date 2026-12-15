package net.alexredby.pztoolkitjavapatches

import java.io.IOException
import java.io.Reader
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.vm.ChunkOrigin
import se.krka.kahlua.vm.KahluaTable
import se.krka.kahlua.vm.LuaClosure

/** Shared native implementation gate; Java advice is only the argument write-back bridge. */
internal object QueueBindingHooks {
    @JvmField
    val SUPPORTED =
        BytecodeSupport.supports(
            "zombie/Lua/LuaManager.class",
            "4c4bbedbee887fc6a0d9d53e99f9933cc4a3eed26f2200f91c0ff2d48b3196d8",
        ) &&
            BytecodeSupport.supports(
                "zombie/ZomboidFileSystem.class",
                "d0fd5f975bc3b94d1721bcd7f485c3e0068d1cdb66baf68d6dd2d18af37ee39d",
            ) &&
            BytecodeSupport.supports(
                "zombie/gameStates/ChooseGameInfo.class",
                "40d7232dd9454865d3b694c3be8233a59ece1cd6e69114f24515fea00322ac17",
            ) &&
            BytecodeSupport.supports(
                "zombie/gameStates/ChooseGameInfo\$Mod.class",
                "c56ac72c69811db045ee0b96c849ea477a8339f8dc7b65a96c7dc063359ce797",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/luaj/compiler/LuaCompiler.class",
                "3d8c10992d9a7c68ae8fa2fc1b5558e4cabb7e065053eaab706f37335325bf19",
            ) &&
            BytecodeSupport.supports(
                "org/luaj/kahluafork/compiler/LexState.class",
                "a62f7b21625e55af375ceafe1eb47cc46f2b28793756785edd94e0ede4dd1da1",
            ) &&
            BytecodeSupport.supports(
                "org/luaj/kahluafork/compiler/FuncState.class",
                "31bcbaf00a15d48377f0968c9122604983e2da69c600bfbd1f4a1d128a80ae79",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/vm/ChunkOrigin.class",
                "c2eb2889840e1480f237c28d37d7a38339467a7d6db5be1e88af9b5949af4f70",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/vm/Prototype.class",
                "39f1ccecc16a616978e64ecc349592c21f313ad4008a24de3748eb0a82ba402d",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/vm/KahluaThread.class",
                "8586dd96bf2f71d9b28d5dd75e01a21d4616fc8556503d79133289379859821c",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/vm/LuaClosure.class",
                "dad30322246a6a243e973751a0fae4b85129f924c519ef6e3876256aa76c3422",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/vm/LuaCallFrame.class",
                "5262c43f69d463803a0dc1605e4e0edb8a6ae4d768b62c58feaab141a1c3c890",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/vm/Coroutine.class",
                "b0ecb5f6f004ed43e356d5177403fee4b190e58f659709cc34b9bc89beb6dfa4",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/j2se/KahluaTableImpl.class",
                "1e79dbff83e85c8863df63f7847d3a506fddbaefa423cb676734751599db1aea",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/stdlib/TableLib.class",
                "80cca0fe8a961c818735e2aa34639a15fbaf1e086f76f339df3bb8b1c89b1de0",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/vm/KahluaUtil.class",
                "9983228947218119e6920b3d542919e1ca33a88436e336f86ec5b64d9f9fe4be",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/stdlib/BaseLib.class",
                "03816f584acbe2ef78e167f3e7ef4773865adc5a68c7ee9732cfa7ba81f4a927",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/Core.class",
                "920a9545a41d1897a4e70d32facdbba8c51c7b9896c96d3531895f934dbcfbb5",
            )

    data class Compilation(val reader: Reader, val closure: LuaClosure?)

    @JvmStatic
    @Throws(IOException::class)
    @JvmOverloads
    fun compilerInput(
        reader: Reader,
        name: String?,
        environment: KahluaTable?,
        supported: Boolean,
        origin: ChunkOrigin = ChunkOrigin.NONE,
    ): Compilation {
        val prepared = QueueBindingSource.prepare(reader, name, supported)
        val source = prepared.text
        if (source == null || environment !is KahluaTableImpl || prepared.module == null) {
            return Compilation(prepared.reader, null)
        }
        // This recursive native compilation cannot claim the already-consumed outer source scope.
        val closure = QueueBindingCompiler.compile(source, name!!, environment, true, origin)
        return Compilation(prepared.reader, closure)
    }
}
