package net.alexredby.pztoolkitjavapatches;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;

/** Cold-start hash failures use isolated mod classes; native game classes remain unchanged. */
public final class CartCapabilityChecks {
    private static final String PACKAGE = "net.alexredby.pztoolkitjavapatches.";

    private static final class IsolatedPolicy extends ClassLoader {
        private final String incompatible;
        private final boolean missing;

        IsolatedPolicy(String incompatible, boolean missing) {
            super(CartCapabilityChecks.class.getClassLoader());
            this.incompatible = incompatible;
            this.missing = missing;
        }

        @Override
        protected Class<?> loadClass(String name, boolean resolve) throws ClassNotFoundException {
            if (!name.startsWith(PACKAGE)) return super.loadClass(name, resolve);
            synchronized (getClassLoadingLock(name)) {
                Class<?> type = findLoadedClass(name);
                if (type == null) {
                    String resource = name.replace('.', '/') + ".class";
                    try (InputStream stream = getParent().getResourceAsStream(resource)) {
                        if (stream == null) throw new ClassNotFoundException(name);
                        byte[] bytes = stream.readAllBytes();
                        type = defineClass(name, bytes, 0, bytes.length);
                    } catch (IOException error) {
                        throw new ClassNotFoundException(name, error);
                    }
                }
                if (resolve) resolveClass(type);
                return type;
            }
        }

        @Override
        public InputStream getResourceAsStream(String resource) {
            if (!resource.equals(incompatible)) return super.getResourceAsStream(resource);
            if (missing) return null;
            try (InputStream stream = getParent().getResourceAsStream(resource)) {
                if (stream == null) throw new AssertionError("missing native fixture: " + resource);
                byte[] bytes = stream.readAllBytes();
                bytes[0] ^= 1;
                return new ByteArrayInputStream(bytes);
            } catch (IOException error) {
                throw new AssertionError(resource, error);
            }
        }
    }

    private record Capabilities(boolean motion, boolean render, boolean sync,
                                boolean observer, boolean wheels, boolean transition) {
        static Capabilities read(String incompatible, boolean missing) throws Exception {
            ClassLoader loader = new IsolatedPolicy(incompatible, missing);
            Class<?> main = Class.forName(PACKAGE + "Main", true, loader);
            Capabilities result = new Capabilities(flag(main, "CART_SUPPORTED"),
                    flag(main, "CART_RENDER_SUPPORTED"), flag(main, "CART_SYNC_SUPPORTED"),
                    flag(main, "CART_OBSERVER_SUPPORTED"), flag(main, "CART_WHEEL_SUPPORTED"),
                    flag(main, "CART_TRANSITION_SUPPORTED"));
            var movement = Class.forName(PACKAGE + "CartMotionSync", true, loader)
                    .getMethod("supportsMovement", boolean.class);
            if (!movement.invoke(null, false).equals(result.motion)
                    || !movement.invoke(null, true).equals(result.motion && result.sync)) {
                throw new AssertionError("Lua movement capability disagrees with native gates: " + incompatible);
            }
            return result;
        }

        private static boolean flag(Class<?> main, String name) throws Exception {
            return main.getField(name).getBoolean(null);
        }
    }

    private static void expect(String resource, boolean missing, Capabilities expected) throws Exception {
        Capabilities actual = Capabilities.read(resource, missing);
        if (!actual.equals(expected)) throw new AssertionError(
                (missing ? "missing " : "incompatible ") + resource + ": " + actual + "; expected " + expected);
    }

    public static void main(String[] args) throws Exception {
        Capabilities supported = new Capabilities(true, true, true, true, true, true);
        expect(null, false, supported);
        for (String resource : new String[]{
                "zombie/core/skinnedmodel/model/ModelSlotRenderData.class",
                "zombie/core/skinnedmodel/model/ModelInstanceRenderData.class",
                "zombie/core/skinnedmodel/advancedanimation/AnimatedModel$AnimatedModelInstanceRenderData.class",
                "zombie/core/skinnedmodel/ModelManager$ModelSlot.class",
                "zombie/core/skinnedmodel/model/ModelInstance.class",
                "zombie/core/skinnedmodel/model/Model.class",
                "zombie/core/skinnedmodel/model/ModelMesh.class",
                "zombie/scripting/objects/ModelScript.class",
                "zombie/core/skinnedmodel/HelperFunctions.class"}) {
            for (boolean missing : new boolean[]{false, true}) {
                expect(resource, missing, new Capabilities(true, false, true, false, false, false));
            }
        }
        for (String resource : new String[]{
                "zombie/network/packets/character/PlayerPacket.class",
                "zombie/network/packets/VariableSyncPacket.class",
                "zombie/characters/NetworkPlayerAI.class",
                "zombie/characters/NetworkCharacterAI.class"}) {
            expect(resource, false, new Capabilities(true, true, false, false, true, true));
        }
        for (String resource : new String[]{
                "zombie/characters/component/CharacterInputComponent.class",
                "zombie/pathfind/PathFindBehavior2.class",
                "zombie/core/skinnedmodel/advancedanimation/AnimNode.class",
                "zombie/core/skinnedmodel/advancedanimation/Anim2DBlendPicker.class"}) {
            expect(resource, false, new Capabilities(false, true, true, true, true, true));
        }
        for (String resource : new String[]{
                "zombie/core/skinnedmodel/animation/AnimationPlayer.class",
                "zombie/core/skinnedmodel/model/SkinningData.class",
                "zombie/core/skinnedmodel/animation/AnimationClip.class",
                "zombie/core/skinnedmodel/ModelManager.class",
                "zombie/core/skinnedmodel/animation/AnimationTrack.class",
                "zombie/core/skinnedmodel/advancedanimation/AdvancedAnimator.class",
                "zombie/core/skinnedmodel/advancedanimation/LiveAnimNode.class",
                "zombie/core/skinnedmodel/animation/AnimationMultiTrack.class",
                "zombie/core/skinnedmodel/animation/LiveAnimationTrackEntries.class",
                "zombie/core/skinnedmodel/model/SkinningBone.class"}) {
            expect(resource, false, new Capabilities(false, false, true, false, false, false));
        }
        expect("zombie/core/skinnedmodel/ModelCameraRenderData.class", false,
                new Capabilities(true, true, true, false, true, true));
        expect("zombie/core/skinnedmodel/model/VertexBufferObject.class", false,
                new Capabilities(true, true, true, true, false, true));
        expect("zombie/core/skinnedmodel/model/ItemModelRenderer.class", false,
                new Capabilities(true, true, true, true, true, false));
        expect(null, false, supported);
        System.out.println("CART_CAPABILITY_CHECKS_PASS (isolated native hash failures; motion/render/transport boundaries)");
    }
}
