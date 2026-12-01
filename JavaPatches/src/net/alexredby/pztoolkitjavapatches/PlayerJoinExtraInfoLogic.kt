package net.alexredby.pztoolkitjavapatches

import java.lang.instrument.ClassFileTransformer
import java.lang.instrument.Instrumentation
import java.security.ProtectionDomain
import me.zed_0xff.zombie_buddy.Accessor
import me.zed_0xff.zombie_buddy.Loader
import net.bytebuddy.jar.asm.ClassReader
import net.bytebuddy.jar.asm.ClassVisitor
import net.bytebuddy.jar.asm.ClassWriter
import net.bytebuddy.jar.asm.MethodVisitor
import net.bytebuddy.jar.asm.Opcodes
import zombie.characters.IsoPlayer
import zombie.core.raknet.UdpConnection
import zombie.network.GameServer
import zombie.network.IConnection
import zombie.network.PacketTypes.PacketType
import zombie.network.packets.INetworkPacket

/** ExtraInfo join snapshots share ConnectedPlayer's recipient and ordered delivery stream. */
internal object PlayerJoinExtraInfoLogic {
    private const val TARGET = "zombie/network/GameServer"
    private const val JOIN = "receivePlayerConnect"
    private const val JOIN_DESCRIPTOR =
        "(Lzombie/core/network/ByteBufferReader;Lzombie/network/IConnection;Ljava/lang/String;)V"
    private const val CONNECTED_DESCRIPTOR =
        "(Lzombie/characters/IsoPlayer;Lzombie/network/IConnection;)V"
    private const val EXTRA_DESCRIPTOR =
        "(Lzombie/characters/IsoPlayer;Lzombie/core/raknet/UdpConnection;Z)V"
    private var installed = false
    @Volatile private var woven = false

    @JvmField
    val SUPPORTED =
        arrayOf(
                "network/GameServer" to
                    "efc98251a41d4d56a1d5ebd944e0c8a2bfa15270dabfd307107e59191f2ededf",
                "network/packets/ExtraInfoPacket" to
                    "20b6453e296b783b4f8853094316ff1cf466bc3c62555c603c64bb63c2405ed6",
                "network/packets/connection/ConnectedPacket" to
                    "d62327380d9b3fb3d50ed9947c8e7673b6b70fe92d5fc520df8d33780cc051c2",
                "network/packets/INetworkPacket" to
                    "379d43baf329ab04ee27c390b72f19906007a0f296c6932028966e9f8cd00a71",
                "network/PacketTypes\$PacketType" to
                    "fe3411ff586ab5cb1c051be844e99fd58b8411712115d44411b46625d70a4116",
                "network/IConnection" to
                    "41a37902542751f149e22947a6a46ca12503d5700618c2f2e741618353da91e9",
                "core/raknet/UdpConnection" to
                    "9efbe65d4d728cb3b1e7827e4f639bab3aae049f910343c9b9a1c7b4fe228622",
                "network/fields/character/OnlinePlayer" to
                    "e9f370600998964634e186ee02ecf05612e993a4f0b1537d43c64e4b7ca1f208",
            )
            .all { (name, hash) -> BytecodeSupport.supports("zombie/$name.class", hash) }

    private class OrderedJoinConnection(private val recipient: IConnection) :
        IConnection by recipient {
        override fun endPacket(priority: Int, reliability: Int, channel: Byte) {
            recipient.endPacket(
                priority,
                PacketType.ConnectedPlayer.packetReliability,
                PacketType.ConnectedPlayer.orderingChannel,
            )
        }
    }

    @JvmStatic
    fun sendSnapshot(player: IsoPlayer?, connection: IConnection?) {
        // The native join broadcast excludes clients still loading, even though its preceding
        // ConnectedPlayer loop visits them. They receive snapshots in their own existing replay.
        if (!SUPPORTED || !GameServer.server || player == null ||
            connection !is UdpConnection || !connection.isFullyConnected()) return
        // Keep native packet creation, serialization, caching, cancellation and logging. Only
        // this send uses ordered transport; later flag/role broadcasts retain native behavior.
        INetworkPacket.send(OrderedJoinConnection(connection), PacketType.ExtraInfo, player, true)
    }

    @JvmStatic
    fun connected(player: IsoPlayer?, connection: IConnection?) {
        GameServer.sendPlayerConnected(player, connection)
        sendSnapshot(player, connection)
    }

    private fun canonical(bytes: ByteArray): ByteArray {
        val writer = ClassWriter(0)
        writer.visit(Opcodes.V17, Opcodes.ACC_PUBLIC, TARGET, null, "java/lang/Object", null)
        ClassReader(bytes).accept(
            object : ClassVisitor(Opcodes.ASM9) {
                override fun visitMethod(
                    access: Int, name: String?, descriptor: String?, signature: String?,
                    exceptions: Array<out String>?,
                ): MethodVisitor? =
                    if (name == JOIN && descriptor == JOIN_DESCRIPTOR)
                        writer.visitMethod(access, name, descriptor, signature, exceptions)
                    else null
            },
            ClassReader.SKIP_DEBUG,
        )
        writer.visitEnd()
        return writer.toByteArray()
    }

    @JvmStatic
    fun weave(bytes: ByteArray?): ByteArray? {
        if (!SUPPORTED || bytes == null) return null
        val original = PlayerJoinExtraInfo::class.java.classLoader
            .getResourceAsStream("$TARGET.class")?.use { it.readAllBytes() } ?: return null
        // Another mod's changed join implementation is left intact. Both native loops and the
        // obsolete broadcast change atomically, while unrelated methods can retain other patches.
        if (!canonical(original).contentEquals(canonical(bytes))) return null
        val reader = ClassReader(bytes)
        val writer = ClassWriter(reader, ClassWriter.COMPUTE_MAXS)
        var connectedCalls = 0
        var extraCalls = 0
        reader.accept(
            object : ClassVisitor(Opcodes.ASM9, writer) {
                override fun visitMethod(
                    access: Int, name: String?, descriptor: String?, signature: String?,
                    exceptions: Array<out String>?,
                ): MethodVisitor? {
                    val output = super.visitMethod(access, name, descriptor, signature, exceptions)
                    if (name != JOIN || descriptor != JOIN_DESCRIPTOR) return output
                    return object : MethodVisitor(Opcodes.ASM9, output) {
                        override fun visitMethodInsn(
                            opcode: Int, owner: String?, name: String?, descriptor: String?,
                            isInterface: Boolean,
                        ) {
                            if (opcode == Opcodes.INVOKESTATIC && owner == TARGET) {
                                if (name == "sendPlayerConnected" && descriptor == CONNECTED_DESCRIPTOR) {
                                    super.visitMethodInsn(opcode,
                                        "net/alexredby/pztoolkitjavapatches/PlayerJoinExtraInfo",
                                        "connected", descriptor, false)
                                    connectedCalls++
                                    return
                                }
                                if (name == "sendPlayerExtraInfo" && descriptor == EXTRA_DESCRIPTOR) {
                                    // The appended recipient snapshot replaces this early broadcast.
                                    super.visitInsn(Opcodes.POP)
                                    super.visitInsn(Opcodes.POP2)
                                    extraCalls++
                                    return
                                }
                            }
                            super.visitMethodInsn(opcode, owner, name, descriptor, isInterface)
                        }
                    }
                }
            },
            0,
        )
        return if (connectedCalls == 2 && extraCalls == 1) writer.toByteArray() else null
    }

    /** Called under the facade monitor during startup, before native join handling. */
    @JvmStatic
    fun install(): Boolean {
        if (!SUPPORTED) return false
        if (installed) return woven
        val instrumentation = Accessor.tryGet<Instrumentation>(Loader::class.java, "g_instrumentation", null)
            ?: return false
        if (!instrumentation.isRetransformClassesSupported) return false
        val transformer = object : ClassFileTransformer {
            override fun transform(
                loader: ClassLoader?, name: String?, type: Class<*>?, domain: ProtectionDomain?,
                bytes: ByteArray?,
            ): ByteArray? {
                if (name != TARGET) return null
                return try { weave(bytes).also { woven = it != null } }
                catch (error: Exception) { woven = false; null }
            }
        }
        instrumentation.addTransformer(transformer, true)
        try {
            val loaded = instrumentation.allLoadedClasses.firstOrNull { it.name == TARGET.replace('/', '.') }
            if (loaded != null) instrumentation.retransformClasses(loaded)
            else Class.forName(TARGET.replace('/', '.'), false, PlayerJoinExtraInfo::class.java.classLoader)
            if (woven) { installed = true; return true }
        } catch (error: Exception) { woven = false }
        catch (error: LinkageError) { woven = false }
        instrumentation.removeTransformer(transformer)
        System.err.println("[PZToolkitJavaPatches] Disabled player join ExtraInfo: native join hook unavailable")
        return false
    }
}
