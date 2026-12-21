package net.alexredby.pztoolkitjavapatches;

public final class CartCapabilityChecks {
    private record Capabilities(boolean motion, boolean render, boolean sync,
                                boolean observer, boolean wheels, boolean transition) {
        static Capabilities read(String incompatible, boolean missing) throws Exception {
            var loader = new IsolatedPatchLoader(incompatible, missing);
            Class<?> main = loader.patch("Main");
            Capabilities result = new Capabilities(flag(main, "CART_SUPPORTED"),
                    flag(main, "CART_RENDER_SUPPORTED"), flag(main, "CART_SYNC_SUPPORTED"),
                    flag(main, "CART_OBSERVER_SUPPORTED"), flag(main, "CART_WHEEL_SUPPORTED"),
                    flag(main, "CART_TRANSITION_SUPPORTED"));
            var movement = loader.patch("CartMotionSync")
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
