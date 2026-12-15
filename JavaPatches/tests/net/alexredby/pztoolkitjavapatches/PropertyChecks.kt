package net.alexredby.pztoolkitjavapatches

import java.io.ByteArrayOutputStream
import zombie.core.TilePropertyAliasMap
import zombie.core.properties.IsoPropertyType
import zombie.core.properties.PropertyContainer
import zombie.debug.DebugLog
import zombie.debug.DebugType
import zombie.debug.LogSeverity

object PropertyChecks {
    @JvmStatic
    fun main(args: Array<String>) {
        val log = ByteArrayOutputStream()
        val logger = DebugLog.getInstance()
        DebugType.WorldGen.setLogSeverity(LogSeverity.Error)
        logger.setStdOut(log)
        logger.setStdErr(log)
        try {
            val inputs =
                linkedMapOf(
                    "ladderW" to arrayListOf(""),
                    "ladderN" to arrayListOf(""),
                    "ladderE" to arrayListOf(""),
                    "ladderS" to arrayListOf(""),
                    "WindowShape" to arrayListOf("1", "19"),
                )
            val aliases = TilePropertyAliasMap.instance
            aliases.Generate(inputs.mapKeysTo(LinkedHashMap()) { String(it.key.toCharArray()) })
            check(IsoPropertyType.lookup("WindowShape") === IsoPropertyType.WINDOW_SHAPE)
            for ((name, values) in inputs) {
                val type = IsoPropertyType.lookup(name)
                val id = aliases.getIDFromPropertyName(name)
                check(id >= 0 && aliases.properties[id].propertyName === type.getName()) {
                    "Native alias did not preserve the canonical name for $name"
                }
                for ((valueId, value) in values.withIndex()) {
                    check(aliases.getIDFromPropertyValue(id, value) == valueId)
                    val container = PropertyContainer()
                    container.set(name, value)
                    check(container.get(type) == value && container.get(name) == value) {
                        "String and typed access disagree for $name"
                    }
                }
            }
            check(
                "IsoPropertyTypeNotFoundException" !in log.toString() &&
                    "Property Name not found" !in log.toString()
            ) { "Native property lookup failed: $log" }
        } finally {
            logger.setStdOut(System.out)
            logger.setStdErr(System.err)
        }
        println("PROPERTY_CHECKS_PASS (native WindowShape and ladders, alias IDs, typed and string access)")
    }
}
