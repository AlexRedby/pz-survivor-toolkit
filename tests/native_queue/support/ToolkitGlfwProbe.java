import java.nio.ByteBuffer;
import org.lwjgl.glfw.GLFW;
import org.lwjgl.glfw.GLFWErrorCallback;
import org.lwjgl.opengl.GL;
import org.lwjgl.opengl.GL11;
import org.lwjgl.system.MemoryUtil;

/** NSGL readback and a desktop-free window routing client. */
public final class ToolkitGlfwProbe {
    public static void main(String[] args) throws Exception {
        GLFWErrorCallback.createPrint(System.err).set();
        if (args.length > 0) {
            routingClient(args[0].equals("owner"));
            return;
        }
        GLFW.glfwInitHint(GLFW.GLFW_COCOA_CHDIR_RESOURCES, GLFW.GLFW_FALSE);
        GLFW.glfwInitHint(GLFW.GLFW_COCOA_MENUBAR, GLFW.GLFW_FALSE);
        if (!GLFW.glfwInit()) throw new IllegalStateException("GLFW init failed");
        long window = 0;
        try {
            long monitor = GLFW.glfwGetPrimaryMonitor();
            if (monitor == 0 || GLFW.glfwGetVideoMode(monitor) == null)
                throw new IllegalStateException("Connected display/video mode unavailable");
            GLFW.glfwDefaultWindowHints();
            GLFW.glfwWindowHint(GLFW.GLFW_VISIBLE, GLFW.GLFW_FALSE);
            GLFW.glfwWindowHint(GLFW.GLFW_FOCUSED, GLFW.GLFW_FALSE);
            GLFW.glfwWindowHint(GLFW.GLFW_FOCUS_ON_SHOW, GLFW.GLFW_FALSE);
            window = GLFW.glfwCreateWindow(32, 32, "Toolkit hidden framebuffer probe", 0, 0);
            if (window == 0) throw new IllegalStateException("Hidden native window unavailable");
            GLFW.glfwMakeContextCurrent(window);
            GL.createCapabilities();
            GL11.glClearColor(0.25f, 0.5f, 0.75f, 1.0f);
            GL11.glClear(GL11.GL_COLOR_BUFFER_BIT);
            ByteBuffer pixel = MemoryUtil.memAlloc(4);
            try {
                GL11.glReadPixels(0, 0, 1, 1, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, pixel);
                int[] expected = {64, 128, 191, 255};
                for (int i = 0; i < 4; i++) {
                    if (Math.abs(Byte.toUnsignedInt(pixel.get(i)) - expected[i]) > 2)
                        throw new IllegalStateException("Native framebuffer readback mismatch at channel " + i);
                }
                int error = GL11.glGetError();
                if (error != GL11.GL_NO_ERROR) throw new IllegalStateException("OpenGL error: " + error);
                System.out.println("[QUEUE_TEST] GLFW_FRAMEBUFFER_READY monitor=" + monitor
                    + " renderer=" + GL11.glGetString(GL11.GL_RENDERER));
            } finally { MemoryUtil.memFree(pixel); }
            recoveryViewportChecks(window);
        } finally {
            if (window != 0) GLFW.glfwDestroyWindow(window);
            GLFW.glfwTerminate();
        }
    }

    private static void routingClient(boolean owner) throws Exception {
        GLFW.glfwInitHint(GLFW.GLFW_PLATFORM, GLFW.GLFW_PLATFORM_NULL);
        if (!GLFW.glfwInit() || GLFW.glfwGetPlatform() != GLFW.GLFW_PLATFORM_NULL)
            throw new IllegalStateException("Desktop-free GLFW platform unavailable");
        long window = 0;
        try {
            ToolkitWindowBootstrap.glfwDefaultWindowHints();
            GLFW.glfwWindowHint(GLFW.GLFW_CLIENT_API, GLFW.GLFW_NO_API);
            GLFW.glfwWindowHint(GLFW.GLFW_VISIBLE, GLFW.GLFW_FALSE);
            int width = Integer.parseInt(System.getProperty("toolkit.test.windowWidth"));
            int height = Integer.parseInt(System.getProperty("toolkit.test.windowHeight"));
            window = GLFW.glfwCreateWindow(width, height, "Toolkit routing probe", 0, 0);
            if (window == 0) throw new IllegalStateException("Routing probe window unavailable");
            ToolkitWindowBootstrap.glfwShowWindow(window);
            if (owner) {
                if (GLFW.glfwGetWindowOpacity(window) != 0.0f)
                    throw new AssertionError("Owner revealed before recovery");
                GLFW.glfwSetWindowSize(window, 864, height);
                System.out.println("[QUEUE_TEST] WINDOW_REDUCED " + windowSize(window));
                long deadline = System.nanoTime() + 15_000_000_000L;
                while (GLFW.glfwGetWindowOpacity(window) == 0.0f) {
                    if (System.nanoTime() >= deadline) throw new AssertionError("Owner did not recover");
                    ToolkitWindowBootstrap.glfwPollEvents();
                    Thread.sleep(10);
                }
            }
            if (GLFW.glfwGetWindowOpacity(window) != 1.0f)
                throw new AssertionError("Routed window was not revealed");
            System.out.println("[QUEUE_TEST] WINDOW_SIZE " + windowSize(window));
            System.in.read();
        } finally {
            if (window != 0) ToolkitWindowBootstrap.glfwDestroyWindow(window);
            GLFW.glfwTerminate();
        }
    }

    private static String windowSize(long window) {
        int[] width = new int[1], height = new int[1];
        GLFW.glfwGetWindowSize(window, width, height);
        return width[0] + "x" + height[0];
    }

    private static void recoveryViewportChecks(long window) {
        int width = 800, height = 600;
        int[] deliveredSize = new int[2];
        boolean[] overrideResize = {false};
        GLFW.glfwSetWindowSize(window, width, height);
        GLFW.glfwSetWindowSizeCallback(window, (handle, resizedWidth, resizedHeight) -> {
            deliveredSize[0] = resizedWidth;
            deliveredSize[1] = resizedHeight;
            if (overrideResize[0] && resizedWidth == width) GLFW.glfwSetWindowSize(handle, 640, height);
        });
        try {
            GLFW.glfwSetWindowOpacity(window, 0.0f);
            GLFW.glfwSetWindowSize(window, 640, height);
            GLFW.glfwPollEvents();
            if (deliveredSize[0] != 640 || deliveredSize[1] != height)
                throw new AssertionError("Native resize callback did not report the reduced viewport");
            ToolkitWindowBootstrap.revealRecoveredWindow(window, width, height);
            if (deliveredSize[0] != width || deliveredSize[1] != height || GLFW.glfwGetWindowOpacity(window) != 1.0f)
                throw new AssertionError("Recovered viewport did not reach the resize callback before reveal");

            GLFW.glfwSetWindowOpacity(window, 0.0f);
            GLFW.glfwSetWindowSize(window, 640, height);
            overrideResize[0] = true;
            try {
                ToolkitWindowBootstrap.revealRecoveredWindow(window, width, height);
                throw new AssertionError("Window resized again during recovery was revealed");
            } catch (IllegalStateException expected) {
                if (!expected.getMessage().contains("Recovered viewport is") || GLFW.glfwGetWindowOpacity(window) != 0.0f)
                    throw expected;
            }
            System.out.println("[QUEUE_TEST] GLFW_VIEWPORT_RECOVERY_READY");
        } finally {
            var callback = GLFW.glfwSetWindowSizeCallback(window, null);
            if (callback != null) callback.free();
        }
    }
}
