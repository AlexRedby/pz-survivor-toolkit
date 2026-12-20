package net.alexredby.pztoolkitjavapatches

import java.io.BufferedReader
import java.io.ByteArrayInputStream
import java.io.DataInputStream
import java.io.IOException
import java.io.InputStreamReader
import java.io.StringReader
import java.nio.charset.StandardCharsets
import se.krka.kahlua.converter.KahluaConverterManager
import se.krka.kahlua.integration.expose.LuaJavaClassExposer
import se.krka.kahlua.vm.KahluaTable
import zombie.Lua.KahluaNumberConverter
import java.nio.file.Files
import java.nio.file.Path
import se.krka.kahlua.j2se.J2SEPlatform
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.JavaFunction
import se.krka.kahlua.vm.KahluaThread

object SourceProofChecks {
    @JvmStatic
    fun main(args: Array<String>) {
        checkProof(false)
        checkProof(true)
        println("SOURCE_PROOF_CHECKS_PASS (Lua and accelerated checksums in native UTF16 Kahlua)")
        kotlin.system.exitProcess(0)
    }

    private fun checkProof(accelerated: Boolean) {
        val root = Path.of(System.getProperty("pz.test.project"))
        val platform = J2SEPlatform()
        val environment = platform.newEnvironment()
        val thread =
            KahluaThread(platform, environment).apply {
                debugOwnerThread = Thread.currentThread()
            }
        val matches = JavaFunction { frame, count ->
            frame.push(QueueLeafTransferFacts.luaMetatableMatches(frame.get(0), if (count > 1) frame.get(1) else null))
            1
        }
        environment.rawset("NativeMetatableMatches", matches)
        environment.rawset("toolkitLuaMetatableMatches", matches)
        val owner = platform.newTable() as KahluaTableImpl
        val parent = platform.newTable() as KahluaTableImpl
        val replacement = platform.newTable() as KahluaTableImpl
        var callbacks = 0
        replacement.rawset("__metatable", parent)
        replacement.rawset("__index", JavaFunction { _, _ ->
            callbacks++
            error("Metatable identity must not invoke Lua or inherited callbacks")
        })
        check(QueueLeafTransferFacts.luaMetatableMatches(owner, null))
        owner.metatable = parent
        check(QueueLeafTransferFacts.luaMetatableMatches(owner, parent))
        check(!QueueLeafTransferFacts.luaMetatableMatches(owner, null))
        owner.metatable = replacement
        environment.rawset("TestProtectedOwner", owner)
        environment.rawset("TestVisibleParent", parent)
        val visible = LuaCompiler.loadis(
            "return getmetatable(TestProtectedOwner)==TestVisibleParent".reader(),
            "=(protected metatable diagnostic)", environment,
        )
        check(thread.call(visible, emptyArray<Any?>()) == true) { "Protected parent fixture is not concealed" }
        check(!QueueLeafTransferFacts.luaMetatableMatches(owner, parent)) { "Protected replacement escaped actual-parent proof" }
        check(QueueLeafTransferFacts.luaMetatableMatches(owner, replacement))
        owner.setRewriteTable(platform.newTable())
        check(!QueueLeafTransferFacts.luaMetatableMatches(owner, replacement)) { "Rewritten owner was accepted" }
        owner.setRewriteTable(null)
        replacement.setRewriteTable(platform.newTable())
        check(!QueueLeafTransferFacts.luaMetatableMatches(owner, replacement)) { "Rewritten expected parent was accepted" }
        replacement.setRewriteTable(null)
        check(!QueueLeafTransferFacts.luaMetatableMatches(Any(), null))
        check(!QueueLeafTransferFacts.luaMetatableMatches(owner, Any()))
        check(!QueueLeafTransferFacts.luaMetatableMatches(KahluaTableImpl(java.util.HashMap()), null))
        check(callbacks == 0)
        environment.rawset("TestProtectedOwner", null)
        environment.rawset("TestVisibleParent", null)
        var nativeLines = 0
        var buffered = 0
        var interleaveOpen: (() -> Unit)? = null
        Files.newBufferedReader(
                root.resolve(
                    "PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/SourceProof.lua",
                ),
            )
            .use { reader ->
                val loader = if (accelerated) {
                    environment.rawset("pairs", (environment.rawget("table") as KahluaTable).rawget("pairs"))
                    val bound = QueueBindingCompiler.compile(reader.readText(), "SourceProof.lua", environment, true)
                    val bindings = bound.prototype.prototypes.filter { it.constants.any { c -> c is JavaFunction } }
                    val matchesOwner = bindings.single { it.numParams == 5 }
                    val slot = matchesOwner.constants.indices.single { matchesOwner.constants[it] is JavaFunction }
                    val prepare = matchesOwner.constants[slot] as JavaFunction
                    matchesOwner.constants[slot] = JavaFunction { frame, n ->
                        val returned = prepare.call(frame, n)
                        val wrap = frame.get(frame.top - 1) as? JavaFunction
                        if (wrap != null) frame.set(frame.top - 1, JavaFunction { result, size ->
                            val input = result.get(0)
                            interleaveOpen?.invoke()
                            wrap.call(result, size).also {
                                val output = result.get(result.top - 1)
                                if (output is DataInputStream && output !== input) buffered++
                            }
                        })
                        returned
                    }
                    val owner = bindings.single { it.numParams == 3 }
                    val index = owner.constants.indices.single { owner.constants[it] is JavaFunction }
                    val helper = owner.constants[index] as JavaFunction
                    owner.constants[index] = JavaFunction { frame, count ->
                        helper.call(frame, count).also { if (it == 2) nativeLines++ }
                    }
                    bound
                } else LuaCompiler.loadis(reader, "SourceProof.lua", environment)
                environment.rawset("TestLoadSourceProof", loader)
                environment.rawset("TestSourceProof", thread.call(loader, emptyArray<Any?>()))
            }
        // Kahlua's compiler truncates non-ASCII literals; reader strings arrive from Java intact.
        environment.rawset("TestUnicodeA", "A洗😀é")
        environment.rawset("TestUnicodeB", "第二行")
        Files.newBufferedReader(root.resolve("tests/test_source_proof.lua")).use { reader ->
            thread.call(
                LuaCompiler.loadis(reader, "test_source_proof.lua", environment),
                emptyArray<Any?>(),
            )
        }
        // Exact native reader strings matter: DataInputStream.readLine maps
        // bytes to chars, whereas BufferedReader below decodes UTF-8. Do not
        // replace either with a uniform file decoder when optimizing checksums.
        val converters = KahluaConverterManager()
        KahluaNumberConverter.install(converters)
        val exposer = object : LuaJavaClassExposer(converters, platform, environment) {
            override fun shouldExpose(type: Class<*>?): Boolean =
                type == BufferedReader::class.java || type == DataInputStream::class.java
        }
        exposer.exposeLikeJava(BufferedReader::class.java, environment)
        exposer.exposeLikeJava(DataInputStream::class.java, environment)
        val checksum = (environment.rawget("TestSourceProof") as KahluaTable).rawget("checksum")
        val texts = listOf("", "\n", "\r\n", "\r", "ASCII", "a\rb\nc\r\n", "\n\n", "\u0000",
            "\uFEFFA洗😀e\u0301", "\uD800", "\uDC00", "\uD800A")
        fun reader(text: String, mode: Int): java.io.Closeable = when (mode) {
            0 -> BufferedReader(StringReader(text))
            1 -> BufferedReader(InputStreamReader(ByteArrayInputStream(text.toByteArray(StandardCharsets.UTF_8)), StandardCharsets.UTF_8))
            else -> DataInputStream(ByteArrayInputStream(text.toByteArray(StandardCharsets.UTF_8)))
        }
        @Suppress("DEPRECATION")
        fun normalized(text: String, mode: Int): String = reader(text, mode).use { input ->
            buildString {
                while (true) {
                    val line = when (input) {
                        is BufferedReader -> input.readLine()
                        is DataInputStream -> input.readLine()
                        else -> error("reader")
                    } ?: break
                    append(line).append('\n')
                }
            }
        }
        fun expected(text: String, adler: Boolean, limit: Double): Double? {
            if (text.isNotEmpty() && text.length.toDouble() > limit) return null
            if (!adler) return text.fold(5381L) { hash, char -> (hash * 33 + char.code) and 0xffffffffL }.toDouble()
            // Independent weighted-sum Adler oracle, not the Lua recurrence.
            var a = 1L
            var b = text.length.toLong()
            for ((index, char) in text.withIndex()) {
                a += char.code
                b += (text.length - index).toLong() * char.code
            }
            return ((b % 65521) * 65536 + a % 65521).toDouble()
        }
        if (accelerated) {
            val files = zombie.ZomboidFileSystem.instance
            val work = Path.of(System.getProperty("pz.test.cache"))
            files.setCacheDir(work.resolve("cache").toString())
            files.init()
            val path = "media/lua/shared/timedactions/isbasetimedaction.lua"
            val overlay = work.resolve("overlay.lua")
            val old = files.activeFileMap.put(path, overlay.toString())
            val method = zombie.Lua.LuaManager.GlobalObject::class.java.getMethod("getGameFilesInput", String::class.java)
            environment.rawset("getGameFilesInput", null)
            exposer.exposeGlobalClassFunction(environment, method.declaringClass, method, "getGameFilesInput")
            val proof = environment.rawget("TestSourceProof") as KahluaTable
            val matchesFile = proof.rawget("matches")
            val contents = "A洗\r\n\u0000B\r\n" + "line\n".repeat(2000)
            Files.writeString(overlay, contents)
            val units = normalized(contents, 2)
            val digest = expected(units, true, Double.POSITIVE_INFINITY)!!
            val input = method.declaringClass.getDeclaredField("inStream").apply { isAccessible = true }
            fun checkClosed(stream: DataInputStream) {
                // An open stream at EOF still answers available() with zero.
                check(runCatching { stream.available() }.exceptionOrNull() is IOException) { "Native reader escaped close" }
            }
            fun verifyFile(hit: Boolean, success: Boolean = true, limit: Int = units.length) {
                val before = buffered
                val result = thread.call(matchesFile, arrayOf<Any?>(path, digest, null, true, limit.toDouble()))
                check(result == success) { "Overlay match=$result, expected $success" }
                check(buffered == before + if (hit) 1 else 0) { "Unexpected native buffering count $buffered, before $before, hit=$hit" }
                checkClosed(input.get(null) as DataInputStream)
            }
            try {
                verifyFile(true)
                verifyFile(true, false, units.length - 1)
                // A second real open can replace the global field before the
                // first reader reaches the wrapper. Neither stream is ours to buffer.
                var outer: DataInputStream? = null
                interleaveOpen = {
                    outer = input.get(null) as DataInputStream
                    zombie.Lua.LuaManager.GlobalObject.getGameFilesInput(path).use { check(it !== outer) }
                }
                try { verifyFile(false) } finally { interleaveOpen = null }
                checkClosed(checkNotNull(outer))
                val opener = environment.rawget("getGameFilesInput")
                environment.rawset("getGameFilesInput", JavaFunction { frame, _ ->
                    frame.push(zombie.Lua.LuaManager.GlobalObject.getGameFilesInput(frame.get(0) as String))
                })
                verifyFile(false)
                environment.rawset("getGameFilesInput", opener)
                fun substitute(table: KahluaTable, key: String, run: () -> Unit) {
                    val original = table.rawget(key) as JavaFunction
                    table.rawset(key, JavaFunction { frame, n -> original.call(frame, n) })
                    try { run() } finally { table.rawset(key, original) }
                }
                substitute(environment, "pcall") { verifyFile(false) }
                substitute(environment, "type") { verifyFile(false) }
                substitute(environment.rawget("string") as KahluaTable, "byte") { verifyFile(false) }
                val classes = environment.rawget("__classmetatables") as KahluaTable
                val meta = classes.rawget(DataInputStream::class.java) as KahluaTable
                val methods = meta.rawget("__index") as KahluaTable
                for (key in listOf("readLine", "close")) substitute(methods, key) { verifyFile(false) }
                // A directory exists but cannot be opened as a file. B42's
                // opener logs that failure and can reuse the last (closed)
                // stream. It must take the ordinary path and reject the pin.
                files.activeFileMap[path] = work.toString()
                verifyFile(false, false)
                files.activeFileMap[path] = overlay.toString()
                Files.writeString(overlay, "changed")
                verifyFile(true, false)
            } finally {
                if (old == null) files.activeFileMap.remove(path) else files.activeFileMap[path] = old
            }
        }
        for (text in texts) for (mode in 0..2) {
            val units = normalized(text, mode)
            for (adler in listOf(false, true)) for (limit in listOf(-1.0, 0.0, 1.0, 1.5, 2.0, 3.0,
                units.length.toDouble(), Double.NaN, Double.POSITIVE_INFINITY)) {
                reader(text, mode).use { input ->
                    val actual = thread.call(checksum, arrayOf(input, adler, limit))
                    check(actual == expected(units, adler, limit)) { "Native reader checksum parity: mode=$mode adler=$adler limit=$limit" }
                }
            }
        }
        if (accelerated) {
            val before = nativeLines
            val exercise = LuaCompiler.loadstring(
                """
                local original, reads, calls = string.byte, 0, 0
                local reader = { readLine = function()
                    reads = reads + 1
                    if reads == 2 then
                        string.byte = function(s, i)
                            calls = calls + 1
                            return original(s, i) + 1
                        end
                    elseif reads == 3 then string.byte = original end
                    if reads <= 3 then return 'A' end
                end }
                local result = TestSourceProof.checksum(reader, true)
                assert(calls == 1 and reads == 4)
                return result
                """.trimIndent(),
                "=(live byte replacement)", environment,
            )
            check(thread.call(exercise, emptyArray<Any?>()) == expected("A\nB\nA\n", true, 6.0))
            check(nativeLines - before == 2) { "Expected native Adler only before and after the replacement" }
        }
    }
}
