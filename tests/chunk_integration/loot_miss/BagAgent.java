package toolkit.lootmiss;

import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.ProtectionDomain;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import net.bytebuddy.jar.asm.ClassReader;
import net.bytebuddy.jar.asm.ClassVisitor;
import net.bytebuddy.jar.asm.ClassWriter;
import net.bytebuddy.jar.asm.MethodVisitor;
import static net.bytebuddy.jar.asm.Opcodes.*;

/** Startup transformer for a private BagMissCheck JVM only. The signed game JAR stays intact. */
public final class BagAgent {
    private static final String HASH = "94567bc99e6359152e77f48b9958cd56ee58b1f311445662a524bc44f147019a";
    private static final String PICKER = "zombie/inventory/ItemPickerJava";
    private static final String BAG = "Lzombie/inventory/types/InventoryContainer;";
    private static final String ACTOR = "Lzombie/characters/IsoGameCharacter;";
    private static final String METHOD = "(Lzombie/inventory/ItemPickInfo;" + BAG + ACTOR
            + "L" + PICKER + "$ItemPickerContainer;Z)V";
    private static final String INPUT = "L" + PICKER + "$ItemPickerItem;" + ACTOR
            + "Lzombie/inventory/ItemContainer;FZ";
    private static final String CHECK = "(F" + INPUT + "Ljava/lang/String;Lzombie/scripting/objects/Item;" + BAG + "F)F";

    private static void require(boolean ok, String message) {
        if (!ok) throw new IllegalArgumentException(message);
    }

    private static List<String> categories(ClassReader reader) {
        List<String> names = new ArrayList<>();
        reader.accept(new ClassVisitor(ASM9) {
            @Override public MethodVisitor visitMethod(int access, String name, String desc, String sig, String[] errors) {
                if (!name.equals("getLootModifierFromType") || !desc.equals("(Ljava/lang/String;)F")) return null;
                return new MethodVisitor(ASM9) {
                    @Override public void visitFieldInsn(int op, String owner, String field, String type) {
                        if (op == GETSTATIC && owner.equals(PICKER) && type.equals("F")) names.add(field);
                    }
                };
            }
        }, 0);
        require(names.size() == 21 && names.stream().distinct().count() == 21, "Unreviewed category fields");
        return names;
    }

    static byte[] transform(byte[] bytes) throws Exception {
        String actual = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes));
        require(actual.equals(HASH), "Expected an unmodified B42.23 ItemPickerJava, got " + actual);
        ClassReader reader = new ClassReader(bytes);
        List<String> fields = categories(reader);
        ClassWriter writer = new ClassWriter(reader, ClassWriter.COMPUTE_MAXS);
        int[] counts = new int[2];
        reader.accept(new ClassVisitor(ASM9, writer) {
            @Override public MethodVisitor visitMethod(int access, String name, String desc, String sig, String[] errors) {
                MethodVisitor raw = super.visitMethod(access, name, desc, sig, errors);
                if (!name.equals("rollContainerItemInternal") || !desc.equals(METHOD)) return raw;
                return new MethodVisitor(ASM9, raw) {
                    boolean drawPending;

                    @Override public void visitInsn(int op) {
                        super.visitInsn(op);
                        if (drawPending) {
                            require(op == I2F, "Unexpected draw conversion");
                            super.visitInsn(DUP); // Original value stays on the stack for FCMPG.
                            drawPending = false;
                            counts[0]++;
                        }
                    }

                    @Override public void visitMethodInsn(int op, String owner, String call, String type, boolean itf) {
                        if (op == INVOKESTATIC && owner.equals(PICKER) && call.equals("getActualSpawnChance")) {
                            require(counts[0] == 1 && type.equals("(" + INPUT + ")F"), "Unexpected chance call");
                            // Slots in the pinned method, after native Empty handling.
                            super.visitVarInsn(ALOAD, 13); // resolved key
                            super.visitVarInsn(ALOAD, 14); // script, possibly null
                            super.visitVarInsn(ALOAD, 1);  // bag
                            for (int i = 0; i < fields.size(); i++) {
                                super.visitFieldInsn(GETSTATIC, PICKER, fields.get(i), "F");
                                if (i > 0) super.visitMethodInsn(INVOKESTATIC, "java/lang/Math", "max", "(FF)F", false);
                            }
                            super.visitMethodInsn(INVOKESTATIC, "toolkit/lootmiss/BagMissCheck", "compare", CHECK, false);
                            counts[1]++;
                            return;
                        }
                        super.visitMethodInsn(op, owner, call, type, itf);
                        if (counts[1] == 0 && op == INVOKESTATIC && owner.equals("zombie/core/random/Rand")
                                && call.equals("Next") && type.equals("(I)I")) drawPending = true;
                    }
                };
            }
        }, 0);
        require(counts[0] == 1 && counts[1] == 1, "Expected one nested comparison");
        return writer.toByteArray();
    }

    public static void premain(String mode, Instrumentation instrumentation) {
        String main = "toolkit.lootmiss.BagMissCheck " + mode;
        require((mode.equals("shadow") || mode.equals("candidate"))
                && main.equals(System.getProperty("sun.java.command")), "Isolated check only");
        Path jar = Path.of(System.getProperty("pz.test.jar"));
        instrumentation.addTransformer(new ClassFileTransformer() {
            @Override public byte[] transform(ClassLoader loader, String name, Class<?> previous,
                                               ProtectionDomain domain, byte[] bytes) {
                if (!PICKER.equals(name)) return null;
                try {
                    require(previous == null && loader == BagAgent.class.getClassLoader()
                            && jar.equals(Path.of(domain.getCodeSource().getLocation().toURI())),
                            "Unexpected input loader");
                    return BagAgent.transform(bytes);
                } catch (Exception failure) {
                    // The JVM can ignore transformer exceptions. The driver also verifies actual hook coverage.
                    failure.printStackTrace();
                    return null;
                }
            }
        });
    }
}
