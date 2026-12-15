package net.alexredby.pztoolkitjavapatches

import java.lang.reflect.Method
import java.util.ArrayList
import java.util.LinkedHashMap
import se.krka.kahlua.integration.expose.LuaJavaInvoker
import se.krka.kahlua.integration.expose.MultiLuaJavaInvoker
import se.krka.kahlua.integration.expose.caller.MethodCaller
import se.krka.kahlua.j2se.KahluaTableImpl
import zombie.Lua.LuaManager

/** Shared metadata-only trust boundary. No actors, inventories or event handlers are called. */
internal object LuaFactApi {
    internal val SUPPORTED = arrayOf(
        "se/krka/kahlua/vm/LuaCallFrame.class" to "5262c43f69d463803a0dc1605e4e0edb8a6ae4d768b62c58feaab141a1c3c890",
        "se/krka/kahlua/vm/LuaClosure.class" to "dad30322246a6a243e973751a0fae4b85129f924c519ef6e3876256aa76c3422",
        "se/krka/kahlua/vm/Coroutine.class" to "b0ecb5f6f004ed43e356d5177403fee4b190e58f659709cc34b9bc89beb6dfa4",
        "se/krka/kahlua/vm/KahluaThread.class" to "8586dd96bf2f71d9b28d5dd75e01a21d4616fc8556503d79133289379859821c",
        "se/krka/kahlua/j2se/KahluaTableImpl.class" to "1e79dbff83e85c8863df63f7847d3a506fddbaefa423cb676734751599db1aea",
        "se/krka/kahlua/integration/expose/LuaJavaInvoker.class" to "ae43d379ead9d5d83150d61a1d7d2050923f400a65d9975f525ae6fd6b9b73ea",
        "se/krka/kahlua/integration/expose/MultiLuaJavaInvoker.class" to "a4def79afdfee62153c7b2e217347725ac58e831459fd8d1c2b59d33df94da2d",
        "se/krka/kahlua/integration/expose/caller/MethodCaller.class" to "511ba515b1d0e6acd1671aea0195d37e3302eb7e992c73543a5844d6a5a6d098",
    ).all { (path, hash) -> BytecodeSupport.supports(path, hash) }
    private val invokerCaller = field(LuaJavaInvoker::class.java, "caller")
    private val callerMethod = field(MethodCaller::class.java, "method")
    private fun field(type: Class<*>, name: String) = if (!SUPPORTED) null else try {
        type.getDeclaredField(name).apply { isAccessible = true }
    } catch (_: Exception) { null }
    fun plain(value: Any?): KahluaTableImpl? {
        if (value?.javaClass != KahluaTableImpl::class.java) return null
        return (value as KahluaTableImpl).takeIf {
            it.metatable == null && it.rewriteTable == null && it.delegate.javaClass == LinkedHashMap::class.java
        }
    }
    fun canonical(function: Any?, method: Method): Boolean {
        if (!SUPPORTED) return false
        val invoker = when (function?.javaClass) {
            LuaJavaInvoker::class.java -> function as LuaJavaInvoker
            MultiLuaJavaInvoker::class.java -> {
                val values = (function as MultiLuaJavaInvoker).invokers
                if (values.javaClass != ArrayList::class.java || values.size != 1) return false
                values[0]
            }
            else -> return false
        }
        if (invoker.javaClass != LuaJavaInvoker::class.java) return false
        val caller = invokerCaller?.get(invoker) ?: return false
        return caller.javaClass == MethodCaller::class.java && callerMethod?.get(caller) == method
    }
    fun entry(name: String, method: Method, args: Array<Any?>): Boolean {
        if (!SUPPORTED) return false
        val thread = LuaManager.thread ?: return false
        if (thread.debugOwnerThread !== Thread.currentThread()) return false
        val env = plain(LuaManager.env) ?: return false
        if (thread.environment !== env) return false
        val frame = thread.currentCoroutine?.currentCallFrame() ?: return false
        if (frame.nArguments != args.size || !canonical(frame.javaFunction, method)
            || frame.javaFunction !== env.delegate[name]) return false
        return args.indices.all { frame.get(it) === args[it] }
    }
}
