package net.alexredby.pztoolkitjavapatches

import se.krka.kahlua.vm.JavaFunction
import se.krka.kahlua.vm.KahluaTable

/** Shared fixtures use the production predicate even when __metatable hides the parent. */
internal fun KahluaTable.installMetatableMatches() {
    val matches = JavaFunction { frame, count ->
        frame.push(QueueLeafTransferFacts.luaMetatableMatches(frame.get(0), if (count > 1) frame.get(1) else null))
        1
    }
    rawset("NativeMetatableMatches", matches)
    rawset("toolkitLuaMetatableMatches", matches)
}
