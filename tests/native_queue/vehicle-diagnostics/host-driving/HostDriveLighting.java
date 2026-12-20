package net.alexredby.hostdrivefixture;

import java.io.IOException;
import java.lang.invoke.MethodHandles;
import java.lang.invoke.VarHandle;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.function.Consumer;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.core.opengl.Shader;
import zombie.core.textures.ColorInfo;
import zombie.core.textures.TextureDraw;
import zombie.iso.IsoCamera;
import zombie.iso.IsoChunk;
import zombie.iso.IsoGridSquare;
import zombie.iso.IsoObject;
import zombie.iso.IsoWorld;
import zombie.iso.fboRenderChunk.FBORenderChunk;
import zombie.iso.fboRenderChunk.ObjectRenderInfo;

/** Read-only signatures of calls actually observed inside lighting-only bakes.
 * No game-object reference survives a callback. Equality is a diagnostic lead,
 * never permission to reuse classification or suppress drawing/side effects. */
public final class HostDriveLighting {
    private static final int CAPACITY = 50_000, EVENTS_PER_ROW = 16_384;
    private static final long EVENTS_PER_RUN = 8_000_000L, OBSERVER_BUDGET_NS = 2_000_000_000L;
    private static final int VISIBLE = 0, CLASS_INPUT = 1, CLASS_RESULT = 2, FLOOR = 3, DRAW = 4;
    private static final int RGBA = 5, VERTICES = 6, SEAMS = 7;
    private static final String[] STREAMS = {"visible", "class_objects", "class_result", "floor_call", "floor_tile",
        "floor_rgba", "floor_vertices", "seam_vertices"};
    private static final long SEED_A = 0xcbf29ce484222325L, SEED_B = 0x9e3779b97f4a7c15L;
    private static Thread owner;
    private static Path file;
    private static VarHandle renderInfo;
    private static long[][] hashes;
    private static int[][] counts;
    private static int[] token, frame, player, zoom, chunkIdentity, wx, wy, z, bottom, top, flags;
    private static long[] loadedFrame, observerNs;
    private static int used, active = -1, rowEvents;
    private static long allEvents, observerTotal, limitedRows, errors, eligible, orphaned;
    private static long visibleHooks, classHooks, floorHooks, drawHooks, vertexHooks, seamHooks;
    private static boolean stopped;

    static void begin(Path cache, boolean server) {
        if (server) return;
        Path enabled = cache.resolve("host-lighting-enabled.txt");
        if (!Files.isRegularFile(enabled) || Files.isSymbolicLink(enabled)) return;
        try {
            if (!Files.readString(enabled).equals("driving-muldraugh\n"))
                throw new IllegalStateException("Invalid lighting observer ownership marker");
            // Read the existing slot directly: getRenderInfo can allocate lazily.
            // No accessor, renderer, light getter or game-state writer is invoked.
            renderInfo = MethodHandles.privateLookupIn(IsoObject.class, MethodHandles.lookup())
                .findVarHandle(IsoObject.class, "renderInfo", ObjectRenderInfo[].class);
        } catch (IOException | ReflectiveOperationException failed) {
            throw new IllegalStateException("Cannot initialize the lighting observer", failed);
        }
        file = cache.resolve("host-lighting-client.csv");
        hashes = new long[STREAMS.length * 2][CAPACITY];
        counts = new int[STREAMS.length][CAPACITY];
        token = new int[CAPACITY]; frame = new int[CAPACITY]; player = new int[CAPACITY];
        zoom = new int[CAPACITY]; chunkIdentity = new int[CAPACITY];
        wx = new int[CAPACITY]; wy = new int[CAPACITY]; z = new int[CAPACITY];
        bottom = new int[CAPACITY]; top = new int[CAPACITY]; flags = new int[CAPACITY];
        loadedFrame = new long[CAPACITY]; observerNs = new long[CAPACITY];
        used = 0; active = -1; allEvents = observerTotal = limitedRows = errors = eligible = orphaned = 0;
        visibleHooks = classHooks = floorHooks = drawHooks = vertexHooks = seamHooks = 0; stopped = false;
        owner = Thread.currentThread();
    }

    static void beginLevel(int bakeToken, IsoChunk chunk, int level, float scale, int lo, int hi, long mask) {
        if (Thread.currentThread() != owner) return;
        long began = System.nanoTime();
        if (active >= 0) { flags[active] |= 2; orphaned++; active = -1; }
        if (mask != FBORenderChunk.DIRTY_LIGHTING) return;
        eligible++;
        if (stopped || used == CAPACITY) { stopped = true; limitedRows++; return; }
        int i = used++;
        active = i; rowEvents = 0;
        token[i] = bakeToken; frame[i] = IsoWorld.instance.getFrameNo();
        player[i] = IsoCamera.frameState.playerIndex; zoom[i] = Float.floatToRawIntBits(scale);
        chunkIdentity[i] = System.identityHashCode(chunk); loadedFrame[i] = chunk.loadedFrame;
        wx[i] = chunk.wx; wy[i] = chunk.wy; z[i] = level; bottom[i] = lo; top[i] = hi;
        for (int stream = 0; stream < STREAMS.length; stream++) {
            hashes[2 * stream][i] = SEED_A;
            hashes[2 * stream + 1][i] = SEED_B;
        }
        cost(i, began);
    }

    static void endLevel(int bakeToken) {
        if (Thread.currentThread() != owner || active < 0) return;
        long began = System.nanoTime();
        int i = active;
        if (token[i] != bakeToken) { flags[i] |= 2; orphaned++; }
        // A visible-square classification visits its nonempty native object list.
        // A mismatch exposes a failed private-overload hook rather than equality.
        if ((counts[VISIBLE][i] == 0) != (counts[CLASS_RESULT][i] == 0)) flags[i] |= 4;
        flags[i] |= 1;
        active = -1;
        cost(i, began);
    }

    private static int event(int kind) {
        if (Thread.currentThread() != owner || active < 0) return -1;
        if (kind == VISIBLE) visibleHooks++;
        else if (kind == CLASS_RESULT) classHooks++;
        else if (kind == FLOOR) floorHooks++;
        else if (kind == DRAW) drawHooks++;
        else if (kind == VERTICES) vertexHooks++;
        else if (kind == SEAMS) seamHooks++;
        if ((flags[active] & 8) != 0) return -1;
        if (++rowEvents > EVENTS_PER_ROW || ++allEvents > EVENTS_PER_RUN) {
            flags[active] |= 8;
            if (allEvents > EVENTS_PER_RUN) stopped = true;
            return -1;
        }
        return active;
    }

    private static void word(int stream, int i, long value) {
        hashes[2 * stream][i] = (hashes[2 * stream][i] ^ value) * 0x100000001b3L;
        long b = hashes[2 * stream + 1][i] ^ (value + 0x9e3779b97f4a7c15L);
        hashes[2 * stream + 1][i] = Long.rotateLeft(b, 27) * 0x94d049bb133111ebL;
    }
    private static void square(int stream, int i, IsoGridSquare square) {
        word(stream, i, square == null ? 0 : 1);
        if (square != null) {
            word(stream, i, square.x); word(stream, i, square.y); word(stream, i, square.z);
        }
    }
    private static void object(int stream, int i, IsoObject object) {
        square(stream, i, object.square);
        word(stream, i, System.identityHashCode(object));
        word(stream, i, System.identityHashCode(object.getClass()));
        var sprite = object.sprite;
        word(stream, i, sprite == null ? 0 : System.identityHashCode(sprite));
        word(stream, i, sprite == null ? -1 : sprite.id);
        word(stream, i, Float.floatToRawIntBits(object.offsetX));
        word(stream, i, Float.floatToRawIntBits(object.offsetY));
        word(stream, i, Float.floatToRawIntBits(object.renderDepthAdjust));
    }
    private static void result(int stream, int i, IsoObject object, int index) {
        var info = ((ObjectRenderInfo[]) renderInfo.get(object))[index];
        word(stream, i, info.layer == null ? -1 : info.layer.ordinal());
        word(stream, i, Float.floatToRawIntBits(info.targetAlpha));
        word(stream, i, Float.floatToRawIntBits(info.renderAlpha));
        word(stream, i, info.cutaway ? 1 : 0); word(stream, i, info.cutawayOutline ? 1 : 0);
        word(stream, i, Float.floatToRawIntBits(info.renderWidth));
        word(stream, i, Float.floatToRawIntBits(info.renderHeight));
    }
    private static void cost(int i, long began) {
        long elapsed = System.nanoTime() - began;
        observerNs[i] += elapsed; observerTotal += elapsed;
        if (observerTotal > OBSERVER_BUDGET_NS) { flags[i] |= 8; stopped = true; }
    }
    private static void failure(int i) { flags[i] |= 16; errors++; }

    public static void visible(IsoGridSquare square) {
        if (Thread.currentThread() != owner || active < 0) return;
        long began = System.nanoTime();
        int i = event(VISIBLE);
        if (i < 0) return;
        try { counts[VISIBLE][i]++; square(VISIBLE, i, square); }
        catch (Throwable ignored) { failure(i); }
        finally { cost(i, began); }
    }
    public static void classified(int index, IsoGridSquare square, IsoObject object) {
        if (Thread.currentThread() != owner || active < 0) return;
        long began = System.nanoTime();
        int i = event(CLASS_RESULT);
        if (i < 0) return;
        try {
            counts[CLASS_INPUT][i]++; counts[CLASS_RESULT][i]++;
            square(CLASS_INPUT, i, square); object(CLASS_INPUT, i, object);
            square(CLASS_RESULT, i, square); object(CLASS_RESULT, i, object);
            result(CLASS_RESULT, i, object, index);
        } catch (Throwable ignored) { failure(i); }
        finally { cost(i, began); }
    }
    public static void floor(IsoObject object) {
        if (Thread.currentThread() != owner || active < 0) return;
        long began = System.nanoTime();
        int i = event(FLOOR);
        if (i < 0) return;
        try {
            counts[FLOOR][i]++; object(FLOOR, i, object);
            result(FLOOR, i, object, player[i]);
        } catch (Throwable ignored) { failure(i); }
        finally { cost(i, began); }
    }
    public static void vertexColors(boolean seam, int a, int b, int c, int d) {
        if (Thread.currentThread() != owner || active < 0) return;
        long began = System.nanoTime();
        int stream = seam ? SEAMS : VERTICES;
        int i = event(stream);
        if (i < 0) return;
        try {
            // Include the event ordinal to retain ordering relative to floor draws and the other shaper.
            counts[stream][i]++;
            word(stream, i, rowEvents);
            word(stream, i, a); word(stream, i, b); word(stream, i, c); word(stream, i, d);
        } catch (Throwable ignored) { failure(i); }
        finally { cost(i, began); }
    }

    public static void draw(IsoObject object, float x, float y, float z, ColorInfo color, boolean shade, boolean attached,
            Shader shader, Consumer<TextureDraw> shape, Consumer<TextureDraw> attachedShape) {
        if (Thread.currentThread() != owner || active < 0) return;
        long began = System.nanoTime();
        int i = event(DRAW);
        if (i < 0) return;
        try {
            // The color can be reused or mutated after this call. Snapshot the argument in the same event.
            counts[RGBA][i]++;
            word(RGBA, i, rowEvents);
            word(RGBA, i, color == null ? 0 : 1);
            if (color != null) {
                word(RGBA, i, Float.floatToRawIntBits(color.r)); word(RGBA, i, Float.floatToRawIntBits(color.g));
                word(RGBA, i, Float.floatToRawIntBits(color.b)); word(RGBA, i, Float.floatToRawIntBits(color.a));
            }
            counts[DRAW][i]++; object(DRAW, i, object);
            word(DRAW, i, Float.floatToRawIntBits(x)); word(DRAW, i, Float.floatToRawIntBits(y));
            word(DRAW, i, Float.floatToRawIntBits(z)); word(DRAW, i, shade ? 1 : 0);
            word(DRAW, i, attached ? 1 : 0); word(DRAW, i, System.identityHashCode(shader));
            word(DRAW, i, shape == null ? 0 : System.identityHashCode(shape.getClass()));
            word(DRAW, i, attachedShape == null ? 0 : System.identityHashCode(attachedShape.getClass()));
        } catch (Throwable ignored) { failure(i); }
        finally { cost(i, began); }
    }

    static void finish() throws IOException {
        if (Thread.currentThread() != owner) return;
        if (active >= 0) { flags[active] |= 2; orphaned++; active = -1; }
        owner = null;
        try (var out = Files.newBufferedWriter(file)) {
            out.write("bake_token,frame,player,zoom_bits,chunk_identity,loaded_frame,chunk_x,chunk_y,level,fbo_bottom,fbo_top,flags,observer_ns");
            for (String stream : STREAMS) out.write("," + stream + "_count," + stream + "_a," + stream + "_b");
            out.write("\n");
            for (int i = 0; i < used; i++) {
                out.write(token[i] + "," + frame[i] + "," + player[i] + "," + zoom[i] + "," +
                    chunkIdentity[i] + "," + loadedFrame[i] + "," + wx[i] + "," + wy[i] + "," + z[i] + "," +
                    bottom[i] + "," + top[i] + "," + flags[i] + "," + observerNs[i]);
                for (int s = 0; s < STREAMS.length; s++) out.write("," + counts[s][i] + "," + hashes[2*s][i] + "," + hashes[2*s+1][i]);
                out.write("\n");
            }
        }
        System.out.println("[HOST_DRIVE] LIGHTING rows=" + used + " eligible=" + eligible + " limitedRows=" + limitedRows +
            " events=" + allEvents + " observer_ns=" + observerTotal + " errors=" + errors + " orphaned=" + orphaned +
            " visibleHooks=" + visibleHooks + " classHooks=" + classHooks + " floorHooks=" + floorHooks + " drawHooks=" + drawHooks +
            " vertexHooks=" + vertexHooks + " seamHooks=" + seamHooks);
        // All retained data are primitives, and release the fixed buffers too.
        hashes = null; counts = null; token = frame = player = zoom = chunkIdentity = wx = wy = z = bottom = top = flags = null;
        loadedFrame = observerNs = null; renderInfo = null;
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="calculateObjectRenderInfo", strictMatch=true)
    public static class Visible {
        @Patch.OnEnter public static void before(@Patch.Argument(0) IsoGridSquare square) {
            visible(square);
        }
    }
    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="calculateObjectRenderInfo", strictMatch=true)
    public static class Classified {
        @Patch.OnExit(suppress=Throwable.class) public static void after(@Patch.Argument(0) int player,
                @Patch.Argument(1) IsoGridSquare square, @Patch.Argument(2) IsoObject object) {
            classified(player, square, object);
        }
    }
    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="renderFloor", strictMatch=true)
    public static class FloorCall {
        @Patch.OnEnter public static void before(@Patch.Argument(0) IsoObject object) { floor(object); }
    }
    @Patch(className="zombie.iso.sprite.shapers.FloorShaper", methodName="setVertColors", strictMatch=true)
    public static class FloorColors {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int a, @Patch.Argument(1) int b,
                @Patch.Argument(2) int c, @Patch.Argument(3) int d) {
            vertexColors(false, a, b, c, d);
        }
    }
    @Patch(className="zombie.tileDepth.TileSeamModifier", methodName="setVertColors", strictMatch=true)
    public static class SeamColors {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int a, @Patch.Argument(1) int b,
                @Patch.Argument(2) int c, @Patch.Argument(3) int d) {
            vertexColors(true, a, b, c, d);
        }
    }
    @Patch(className="zombie.iso.IsoObject", methodName="renderFloorTile", strictMatch=true)
    public static class FloorTile {
        @Patch.OnEnter public static void before(@Patch.This IsoObject object,
                @Patch.Argument(0) float x, @Patch.Argument(1) float y, @Patch.Argument(2) float z,
                @Patch.Argument(3) ColorInfo color, @Patch.Argument(4) boolean shade, @Patch.Argument(5) boolean attached,
                @Patch.Argument(6) Shader shader, @Patch.Argument(7) Consumer<TextureDraw> shape,
                @Patch.Argument(8) Consumer<TextureDraw> attachedShape) {
            draw(object, x, y, z, color, shade, attached, shader, shape, attachedShape);
        }
    }
}
