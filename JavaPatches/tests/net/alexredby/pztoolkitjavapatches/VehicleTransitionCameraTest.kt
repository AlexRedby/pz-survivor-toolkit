package net.alexredby.pztoolkitjavapatches

import me.zed_0xff.zombie_buddy.Patch
import org.joml.Matrix4f
import org.joml.Vector2f
import org.joml.Vector3f
import zombie.core.opengl.MatrixStack
import zombie.core.skinnedmodel.advancedanimation.AnimNode
import zombie.core.skinnedmodel.advancedanimation.AnimState
import zombie.core.skinnedmodel.advancedanimation.AnimationVariableSource
import zombie.iso.IsoCamera
import zombie.iso.IsoUtils
import zombie.iso.PlayerCamera

object VehicleTransitionCameraTest {
    private fun close(expected: Float, actual: Float, message: String) {
        check(kotlin.math.abs(expected - actual) < .00002f) { "$message: $expected != $actual" }
    }

    private fun handoff(entering: Boolean) {
        val state = VehicleTransitionCamera.Follow()
        val exterior = Vector2f(20.8f, 15.4f)
        val interior = Vector2f(20f, 15f)
        val native = if (entering) exterior else interior
        val end = if (entering) interior else exterior
        state.update(native.x, native.y, null, 0f)
        var lastX = native.x
        var lastY = native.y
        for (frame in 0..100) {
            val phase = frame / 100f
            val seated = VehicleTransitionRender.seating(if (entering) phase else 1f - phase)
            val target = Vector2f(exterior).lerp(interior, seated)
            val offset = state.update(native.x, native.y, target, .01f)
            close(target.x, native.x + offset.x, "camera did not follow doorway pose")
            close(target.y, native.y + offset.y, "camera did not follow doorway depth")
            if (frame > 0) {
                check(kotlin.math.abs(target.x - lastX) < .025f) { "camera jumped in doorway" }
                check(kotlin.math.abs(target.y - lastY) < .025f) { "camera jumped in doorway depth" }
            }
            lastX = target.x
            lastY = target.y
        }
        val offset = state.update(end.x, end.y, null, .01f)
        close(lastX, end.x + offset.x, "native seat handoff jumped horizontally")
        close(lastY, end.y + offset.y, "native seat handoff jumped vertically")
    }

    private fun cancellation() {
        for (entering in listOf(true, false)) {
            for (phase in listOf(.05f, .4f, .75f, .95f)) {
                val state = VehicleTransitionCamera.Follow()
                val actor = if (entering) Vector2f(20.8f, 15.4f) else Vector2f(20f, 15f)
                state.update(actor.x, actor.y, null, 0f)
                val target = Vector2f(20.8f, 15.4f).lerp(
                    Vector2f(20f, 15f),
                    VehicleTransitionRender.seating(if (entering) phase else 1f - phase),
                )
                state.update(actor.x, actor.y, target, .01f)
                // Cancellation may put the actor at either endpoint independently of the clip.
                val cancelled = Vector2f(20f, 15f)
                var offset = state.update(cancelled.x, cancelled.y, null, 0f)
                close(target.x, cancelled.x + offset.x, "cancel snapped camera horizontally")
                close(target.y, cancelled.y + offset.y, "cancel snapped camera vertically")
                val residual = Vector2f(offset)
                offset = state.update(cancelled.x + .05f, cancelled.y + .03f, null, .02f)
                check(offset.lengthSquared() <= residual.lengthSquared()) { "cancel residual grew" }
                // Walking after abort carries the residual rather than pinning the player in place.
                close(residual.x * kotlin.math.exp(-.02f / .12f), offset.x, "walking absorbed by settle")
                repeat(100) { state.update(cancelled.x + .05f, cancelled.y + .03f, null, .02f) }
                close(0f, state.offset.x, "cancel did not restore native camera")
                close(0f, state.offset.y, "cancel left a depth residual")
            }
        }
        val slow = VehicleTransitionCamera.Follow()
        val fast = VehicleTransitionCamera.Follow()
        for (state in listOf(slow, fast)) {
            state.update(0f, 0f, Vector2f(1f, 1f), .01f)
            state.update(0f, 0f, null, 0f)
        }
        repeat(30) { slow.update(0f, 0f, null, 1f / 30f) }
        repeat(144) { fast.update(0f, 0f, null, 1f / 144f) }
        close(slow.offset.x, fast.offset.x, "settling depends on framerate")
        slow.update(0f, 0f, Vector2f(1f, 1f), 0f)
        slow.update(30f, 30f, null, .01f)
        close(0f, slow.offset.x, "teleport inherited a stale transition")
        fast.update(0f, 0f, Vector2f(1f, 1f), 0f)
        fast.update(0f, 0f, null, 2f)
        close(0f, fast.offset.x, "suspended session inherited a stale transition")
    }

    private fun delayedNativeOrigin() {
        for (entering in listOf(true, false)) {
            val state = VehicleTransitionCamera.Follow()
            val old = if (entering) Vector2f(20.8f, 15.4f) else Vector2f(20f, 15f)
            val next = if (entering) Vector2f(20f, 15f) else Vector2f(20.8f, 15.4f)
            state.update(old.x, old.y, next, .01f)
            // Flags may clear before passenger.offset or vehicle membership changes.
            val before = Vector2f(state.update(old.x, old.y, null, .01f)).add(old)
            // Entry changes the passenger offset first; the actor catches up on its next update.
            val actor = if (entering) old else next
            var offset = state.update(
                actor.x, actor.y, null, 0f, next.x, next.y, originChanged = true,
            )
            close(before.x, actor.x + offset.x, "delayed seat-origin handoff jumped")
            close(before.y, actor.y + offset.y, "delayed seat-origin depth handoff jumped")
            offset = state.update(next.x, next.y, null, 0f, next.x, next.y)
            close(before.x, next.x + offset.x, "actor catch-up changed the camera origin")
            close(before.y, next.y + offset.y, "actor catch-up changed camera depth")
            repeat(100) { state.update(next.x, next.y, null, .02f) }
            close(0f, state.offset.length(), "delayed native handoff did not settle")
        }
        val state = VehicleTransitionCamera.Follow()
        close(
            0f, state.update(0f, 0f, null, 0f, 1f, 1f, true).length(),
            "ordinary native vehicle follow acquired an unrequested camera lease",
        )
    }

    private fun heightProjection() {
        fun screen(x: Float, y: Float, z: Float) = Vector2f(
            IsoUtils.XToScreen(x, y, z, 0), IsoUtils.YToScreen(x, y, z, 0),
        )
        for (ground in listOf(0f, 1f, 2.6f)) {
            for (vehicleHeight in listOf(.075f, .11f, .23f)) {
                for (entering in listOf(true, false)) {
                    val state = VehicleTransitionCamera.Follow()
                    val exterior = Vector2f(20.8f, 15.4f)
                    val interior = Vector2f(20f, 15f)
                    val actor = if (entering) exterior else interior
                    val nativeZ = ground + vehicleHeight
                    val actual = VehicleTransitionCamera.plane(actor.x, actor.y, nativeZ)
                    for (step in 0..100) {
                        val seated = VehicleTransitionRender.seating(
                            if (entering) step / 100f else 1f - step / 100f,
                        )
                        val xy = Vector2f(exterior).lerp(interior, seated)
                        val z = ground + vehicleHeight * seated
                        val target = VehicleTransitionCamera.plane(xy.x, xy.y, z)
                        val offset = state.update(actual.x, actual.y, target, .01f)
                        val expected = screen(xy.x, xy.y, z)
                        val projected = screen(actor.x + offset.x, actor.y + offset.y, nativeZ)
                        check(kotlin.math.abs(expected.x - projected.x) < .001f) {
                            "height correction changed horizontal projection"
                        }
                        check(kotlin.math.abs(expected.y - projected.y) < .001f) {
                            "height correction did not match native vertical projection"
                        }
                    }
                    val end = if (entering) interior else exterior
                    val endZ = if (entering) nativeZ else ground
                    val lastTarget = Vector2f(state.offset).add(actual)
                    val endPlane = VehicleTransitionCamera.plane(end.x, end.y, endZ)
                    val released = state.update(
                        endPlane.x, endPlane.y, null, 0f, originChanged = true,
                    )
                    close(lastTarget.x, endPlane.x + released.x, "height snapped at seat release")
                    close(lastTarget.y, endPlane.y + released.y, "height snapped at release depth")
                    repeat(100) { state.update(endPlane.x, endPlane.y, null, .02f) }
                    close(0f, state.offset.length(), "height lease did not return to native camera")
                }
            }
        }
        // First reservation changes native camera Z before the entry track is allocated.
        val first = VehicleTransitionCamera.Follow()
        val reserved = VehicleTransitionCamera.plane(20f, 15f, .11f)
        val zeroStage = VehicleTransitionCamera.plane(20f, 15f, 0f)
        val offset = first.update(reserved.x, reserved.y, zeroStage, 0f)
        close(0f, IsoUtils.XToScreen(offset.x, offset.y, 0f, 0), "reservation moved horizontal camera")
        check(kotlin.math.abs(
            IsoUtils.YToScreen(20f, 15f, 0f, 0) -
                IsoUtils.YToScreen(20f + offset.x, 15f + offset.y, .11f, 0),
        ) < .001f) { "first reservation retained the native height snap" }
        val cancelled = VehicleTransitionCamera.Follow()
        val partial = VehicleTransitionCamera.plane(20.3f, 15.1f, .055f)
        cancelled.update(reserved.x, reserved.y, partial, .01f)
        val beforeCancel = Vector2f(cancelled.update(reserved.x, reserved.y, null, 0f)).add(reserved)
        val ground = VehicleTransitionCamera.plane(20f, 15f, 0f)
        val afterCancel = cancelled.update(
            ground.x, ground.y, null, 0f, originChanged = true,
        )
        close(beforeCancel.x, ground.x + afterCancel.x, "cancelled native height changed horizontal anchor")
        close(beforeCancel.y, ground.y + afterCancel.y, "cancelled native height changed vertical anchor")
        repeat(100) { cancelled.update(ground.x, ground.y, null, .02f) }
        close(0f, cancelled.offset.length(), "cancelled camera height did not settle")
        val walking = VehicleTransitionCamera.Follow()
        val floor = VehicleTransitionCamera.plane(20f, 15f, 2.6f)
        close(
            0f, walking.update(floor.x, floor.y, null, .01f).length(),
            "normal floor/head camera height was filtered",
        )
    }

    private fun provisionalSelection() {
        fun node(clip: String) = AnimNode().apply {
            animName = clip
            isLooped = false
            isAnimReverse = false
        }
        val toolkit = node(VehicleTransitionRender.CLIP)
        check(VehicleTransitionCamera.compatibleNodes(listOf(toolkit), true))
        check(!VehicleTransitionCamera.compatibleNodes(listOf(toolkit), false))
        check(!VehicleTransitionCamera.compatibleNodes(emptyList(), true))
        for (clip in listOf("Bob_Idle", "Bob_Jeep_Wrangler_Enter", "Bob_CustomVehicleEnter")) {
            check(!VehicleTransitionCamera.compatibleNodes(listOf(node(clip)), true)) {
                "non-Toolkit reservation acquired a provisional camera target"
            }
        }
        val custom = node("Bob_Jeep_Wrangler_Enter").apply { priority = 100 }
        val state = AnimState().apply {
            name = "enter"
            nodes.add(custom)
            nodes.add(toolkit)
        }
        val selected = state.getAnimNodes(AnimationVariableSource(), ArrayList())
        check(!VehicleTransitionCamera.compatibleNodes(selected, true)) {
            "native custom-node selection fell through to the Toolkit default"
        }
        toolkit.isLooped = true
        check(!VehicleTransitionCamera.compatibleNodes(listOf(toolkit), true))
        toolkit.isLooped = false
        toolkit.alternateAnims = listOf("Bob_CustomVehicleEnter")
        check(!VehicleTransitionCamera.compatibleNodes(listOf(toolkit), true))
    }

    private fun renderProjection() {
        val camera = PlayerCamera(0)
        camera.offX = 120f
        camera.offY = 350f
        camera.rightClickX = 17.3f
        camera.rightClickY = -8.7f
        val offset = Vector2f(-.65f, .22f)
        val snapshot = VehicleTransitionCamera.ProjectionSnapshot(
            0, camera.offX, camera.offY,
            IsoUtils.XToScreen(offset.x, offset.y, 0f, 0),
            IsoUtils.YToScreen(offset.x, offset.y, 0f, 0),
        )
        check(snapshot.matches(camera))
        val copy = PlayerCamera(0)
        copy.copyFrom(camera)
        check(snapshot.matches(copy)) { "native render-state camera lost its frame correction" }
        check(!snapshot.matches(PlayerCamera(1))) { "split-screen camera accepted another player's correction" }
        copy.offX += 1f
        check(!snapshot.matches(copy)) { "a different camera frame accepted stale correction" }
        for (screenWidth in listOf(800, 1600)) {
            for (zoom in listOf(1f, 1.5f, 2f)) {
                val screenHeight = screenWidth * 9 / 16
                val width = (screenWidth * zoom).toInt()
                val height = (screenHeight * zoom).toInt()
                val projection = Matrix4f().setOrtho(
                    -width / 3840f, width / 3840f, -height / 3840f, height / 3840f, -10f, 10f,
                )
                val modelview = Matrix4f().scaling(.04714f).rotateX(.5235988f).rotateY(2.3561945f)
                    .translate(.2f, -.4f, .7f)
                val native = Matrix4f(projection).mul(modelview)
                snapshot.shift(projection, width, height)
                val corrected = Matrix4f(projection).mul(modelview)
                for (point in listOf(Vector3f(), Vector3f(1f, 2f, .3f), Vector3f(-2f, .5f, 1f))) {
                    val a = native.transformPosition(point, Vector3f())
                    val b = corrected.transformPosition(point, Vector3f())
                    val dx = (b.x - a.x) * screenWidth / 2f
                    val dy = -(b.y - a.y) * screenHeight / 2f
                    // The expected shift is recovered by subtracting two Float viewport coordinates.
                    val pixelTolerance = 2f * Math.ulp(screenWidth.toFloat())
                    check(kotlin.math.abs(dx + snapshot.pixelsX / zoom) <= pixelTolerance) {
                        "3D framebuffer horizontal shift differs from 2D follow: $dx"
                    }
                    check(kotlin.math.abs(dy + snapshot.pixelsY / zoom) <= pixelTolerance) {
                        "3D framebuffer vertical shift differs from 2D follow: $dy"
                    }
                    check(a.z.toRawBits() == b.z.toRawBits()) { "camera follow changed fragment depth" }
                }
                // worldToUI and actual model drawing construct separate projections. Both must
                // produce the same correction before the native subpixel jitter comparison.
                val gameProjection = Matrix4f().setOrtho(-1f, 1f, -1f, 1f, -10f, 10f)
                val renderProjection = Matrix4f(gameProjection)
                snapshot.shift(gameProjection, width, height)
                snapshot.shift(renderProjection, width, height)
                check(gameProjection == renderProjection) { "game and GPU projection corrections differ" }

                val shadowStack = MatrixStack(5889)
                val modelViewStack = MatrixStack(5888)
                val shadowProjection = Matrix4f().setOrtho(-1f, 1f, -1f, 1f, -10f, 10f)
                val scope = VehicleTransitionCamera.ShadowProjectionScope(shadowStack, snapshot, width, height)
                try {
                    VehicleTransitionCamera.endShadows(null)
                    VehicleTransitionCamera.pushShadowProjection(shadowStack, shadowProjection)
                    check(shadowProjection != renderProjection) { "ordinary projection inherited a shadow correction" }
                    VehicleTransitionCamera.endShadows(scope)
                    val view = Matrix4f(modelview)
                    VehicleTransitionCamera.pushShadowProjection(modelViewStack, view)
                    check(view == modelview) { "shadow correction changed modelview or physical depth" }
                    VehicleTransitionCamera.pushShadowProjection(shadowStack, shadowProjection)
                    check(shadowProjection == renderProjection) { "shadow projection did not match the model's camera frame" }
                    VehicleTransitionCamera.pushShadowProjection(shadowStack, shadowProjection)
                    check(shadowProjection == renderProjection) { "shadow projection applied the correction twice" }
                    val unrelated = Matrix4f()
                    val thread = Thread {
                        VehicleTransitionCamera.pushShadowProjection(shadowStack, unrelated)
                    }
                    thread.start()
                    thread.join()
                    check(unrelated == Matrix4f()) { "shadow render scope escaped its thread" }
                } finally {
                    VehicleTransitionCamera.endShadows(null)
                }
                val unscoped = Matrix4f()
                VehicleTransitionCamera.pushShadowProjection(shadowStack, unscoped)
                check(unscoped == Matrix4f()) { "finished shadow render changed a later projection" }
            }
        }
        val invalid = Matrix4f()
        snapshot.shift(invalid, 0, 0)
        check(invalid == Matrix4f()) { "uninitialized viewport changed its projection" }
    }

    private fun nativeHookSignatures() {
        // Check the typed argument bindings on the patch and resolve that overload in the game.
        fun signature(type: Class<*>, hook: String = "exit"): List<Class<*>> {
            val patch = type.getAnnotation(Patch::class.java)
            val method = type.declaredMethods.single { it.name == hook }
            val arguments = method.parameters.mapNotNull { parameter ->
                parameter.getAnnotation(Patch.Argument::class.java)?.let { it.value to parameter.type }
            }.sortedBy { it.first }
            check(arguments.map { it.first } == arguments.indices.toList())
            val types = arguments.map { it.second }
            Class.forName(patch.className, false, type.classLoader)
                .getDeclaredMethod(patch.methodName, *types.toTypedArray())
            return types
        }
        check(signature(Main.VehicleTransitionCameraProjection::class.java) ==
            listOf(Float::class.javaPrimitiveType, Float::class.javaPrimitiveType, Float::class.javaPrimitiveType)) {
            "camera projection hook does not select the native three-float overload"
        }
        val gpu = listOf(
            Float::class.javaPrimitiveType, Float::class.javaPrimitiveType,
            Float::class.javaPrimitiveType, Float::class.javaPrimitiveType, Boolean::class.javaPrimitiveType,
        )
        check(signature(Main.VehicleTransitionCameraRenderProjection::class.java) == gpu)
        check(signature(Main.VehicleTransitionCameraRenderProjection2D::class.java) == gpu)
        check(signature(Main.VehicleTransitionCameraCopy::class.java) == listOf(PlayerCamera::class.java))
        check(signature(Main.VehicleTransitionCameraShadows::class.java) == listOf(ArrayList::class.java))
        check(signature(Main.VehicleTransitionCameraShadowProjection::class.java, "enter") == listOf(Matrix4f::class.java))
        val shadowExit = Main.VehicleTransitionCameraShadows::class.java.getDeclaredMethod(
            "exit", ArrayList::class.java, VehicleTransitionCamera.ShadowProjectionScope::class.java,
        ).getAnnotation(Patch.OnExit::class.java)
        check(shadowExit.onThrowable.java == Throwable::class.java) { "failed shadow draw leaked its projection scope" }
    }

    @JvmStatic
    fun main(args: Array<String>) {
        check(VehicleTransitionCamera.SUPPORTED) { "native camera bytecode changed" }
        handoff(true)
        handoff(false)
        cancellation()
        delayedNativeOrigin()
        heightProjection()
        provisionalSelection()
        renderProjection()
        nativeHookSignatures()
        val patch = Main.VehicleTransitionCameraCenter::class.java.getAnnotation(Patch::class.java)
        check(patch.className == "zombie.iso.PlayerCamera" && patch.methodName == "center")
        val camera = PlayerCamera(0)
        camera.deferedX = .2f
        camera.deferedY = -.3f
        camera.rightClickX = 34f
        camera.rightClickY = -17f
        camera.zoom = 1.5f
        val previous = IsoCamera.getCameraCharacter()
        try {
            IsoCamera.clearCameraCharacter()
            Main.VehicleTransitionCameraCenter.enter(camera, .2f, -.3f)
            close(.2f, camera.deferedX, "camera without follow target was changed")
            close(-.3f, camera.deferedY, "camera without follow target was changed")
            camera.deferedX += 10f
            camera.deferedY += 10f
            Main.VehicleTransitionCameraCenter.exit(camera, .2f, -.3f, null)
            close(.2f, camera.deferedX, "deferred movement was not restored")
            close(-.3f, camera.deferedY, "deferred depth was not restored")
            close(34f, camera.rightClickX, "native panning changed")
            close(-17f, camera.rightClickY, "native panning depth changed")
            close(1.5f, camera.zoom, "native zoom changed")
        } finally {
            IsoCamera.setCameraCharacter(previous)
        }
        println("VEHICLE_TRANSITION_CAMERA_PASS")
    }
}
