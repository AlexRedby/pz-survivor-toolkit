package net.alexredby.vehiclelightsfixture;

import java.lang.ref.WeakReference;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Map;
import org.joml.Matrix4f;
import org.joml.Quaternionf;
import org.joml.Vector3f;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.ZomboidFileSystem;
import zombie.characters.IsoGameCharacter.TorchInfo;
import zombie.characters.IsoPlayer;
import zombie.core.skinnedmodel.HelperFunctions;
import zombie.core.skinnedmodel.model.ModelInstance;
import zombie.core.skinnedmodel.model.ModelInstanceRenderData;
import zombie.iso.IsoCell;
import zombie.iso.IsoWorld;
import zombie.iso.LightingJNI;
import zombie.network.GameClient;
import zombie.network.GameServer;
import zombie.vehicles.BaseVehicle;
import zombie.vehicles.VehiclePart;
import zombie.vehicles.VehiclesDB2;

/** Test-only SP streaming observers. Never saves, unloads, rebuilds or repairs a vehicle. */
public final class PickupReloadProbe {
    private static int sql = -1, x, y, z, chunkX, chunkY;
    private static boolean witnessedUnload;
    private static WeakReference<BaseVehicle> original = new WeakReference<>(null);
    // Only numeric copies survive departure: neither models nor parts pin the old vehicle.
    private static final Map<String, double[]> baseline = new LinkedHashMap<>();
    private static final String[] REMOVED = {"WindowFrontLeft", "DoorFrontLeft"};
    private static final String[] RETAINED = {"WindowFrontRight", "DoorFrontRight", "EngineDoor"};

    private static void disposable() {
        if (!Main.ownedCache() || GameClient.client || GameServer.server
                || !Files.isRegularFile(Path.of(ZomboidFileSystem.instance.getCacheDir(), "pickup-reload-test.txt")))
            throw new IllegalStateException("Owned disposable single-player pickup reload fixture required");
    }

    private static IsoCell cell() { return IsoWorld.instance.getCell(); }

    private static void pickup(BaseVehicle vehicle) {
        disposable();
        if (vehicle == null || vehicle.getScript() == null || !"Base.PickUpTruck".equals(vehicle.getScript().getFullName()))
            throw new IllegalArgumentException("Native VVA pickup required");
        if (sql >= 0 && vehicle.getSqlId() != sql) throw new IllegalArgumentException("Pickup SQL identity changed");
    }

    private static Object field(Object owner, String name) {
        try {
            var field = owner.getClass().getDeclaredField(name);
            field.setAccessible(true);
            return field.get(owner);
        } catch (ReflectiveOperationException e) { throw new IllegalStateException("Native observer field " + name, e); }
    }

    private static boolean dbLoaded() {
        // B42.22.2 isVehicleLoaded accepts a BaseVehicle; inspect the same SQL set
        // directly so observing absence never requires retaining that vehicle.
        var main = field(VehiclesDB2.instance, "main");
        return ((gnu.trove.set.hash.TIntHashSet)field(main, "loadedIds")).contains(sql);
    }

    @LuaMethod(name="pickupReloadBegin", global=true)
    public static int begin(BaseVehicle vehicle) {
        disposable();
        if (sql >= 0) throw new IllegalStateException("Pickup reload observation already active");
        pickup(vehicle);
        if (vehicle.getSqlId() < 0 || vehicle.chunk == null || vehicle.getSquare() == null)
            throw new IllegalStateException("Pickup has no persistent loaded identity");
        sql = vehicle.getSqlId(); x = (int)Math.floor(vehicle.getX()); y = (int)Math.floor(vehicle.getY());
        z = (int)Math.floor(vehicle.getZ()); chunkX = vehicle.chunk.wx; chunkY = vehicle.chunk.wy;
        original = new WeakReference<>(vehicle); witnessedUnload = false; baseline.clear();
        return sql;
    }

    @LuaMethod(name="pickupReloadTeleport", global=true)
    public static void teleport(double px, double py, double pz) {
        disposable();
        if (!Double.isFinite(px) || !Double.isFinite(py) || !Double.isFinite(pz))
            throw new IllegalArgumentException("Finite debug destination required");
        IsoPlayer player = IsoPlayer.getInstance();
        if (player == null || player.getVehicle() != null) throw new IllegalStateException("Unoccupied native SP player required");
        // Same engine operation as DebugGlobalObjectStateUI/StreamMapWindow.
        player.teleportTo((float)px, (float)py, (float)pz);
    }

    @LuaMethod(name="pickupReloadFind", global=true)
    public static BaseVehicle find() {
        disposable();
        if (sql < 0) return null;
        BaseVehicle found = null;
        for (var vehicle : cell().getVehicles()) {
            if (vehicle.getSqlId() != sql) continue;
            if (found != null) throw new IllegalStateException("Duplicate loaded pickup SQL identity");
            found = vehicle;
        }
        if (found != null) {
            pickup(found);
            if (witnessedUnload && found == original.get())
                throw new IllegalStateException("Pickup returned as original Java instance");
        }
        return found;
    }

    private static boolean cellAbsent() {
        for (var vehicle : cell().getVehicles()) if (vehicle.getSqlId() == sql) return false;
        for (var vehicle : cell().addVehicles) if (vehicle.getSqlId() == sql) return false;
        return true;
    }

    @LuaMethod(name="pickupReloadIsUnloaded", global=true)
    public static boolean isUnloaded() {
        disposable();
        boolean absent = sql >= 0 && cell().getGridSquare(x,y,z) == null && cell().getChunk(chunkX,chunkY) == null
            && cellAbsent() && !dbLoaded();
        witnessedUnload |= absent;
        return absent;
    }

    @LuaMethod(name="pickupReloadUnloaded", global=true)
    public static String unloaded() {
        disposable();
        boolean absent = isUnloaded();
        return "{\"sql\":" + sql + ",\"unloaded\":" + absent + ",\"squareAbsent\":"
            + (cell().getGridSquare(x,y,z) == null) + ",\"chunkAbsent\":" + (cell().getChunk(chunkX,chunkY) == null)
            + ",\"cellAbsent\":" + cellAbsent() + ",\"dbLoaded\":" + dbLoaded()
            + ",\"witnessedUnload\":" + witnessedUnload + "}";
    }

    private static boolean settled(BaseVehicle.ModelInfo info) {
        var part = info.part;
        if (part == null || part.getDoor() == null) return true;
        var expected = part.getAnimById(part.getDoor().isOpen() ? "Opened" : "Closed");
        var track = info.track;
        var player = info.modelInstance == null ? null : info.modelInstance.animPlayer;
        return expected != null && !expected.animate && track != null && track.getClip() != null
            && player != null && player.isReady() && !player.isBoneTransformsNeedFirstFrame()
            && player.getMultiTrack().getIndexOfTrack(track) >= 0 && !track.isPlaying
            && track.getClip().name.equals(expected.anim) && track.reverse == expected.reverse
            && Math.abs(track.getCurrentAnimationTime() - (expected.reverse ? track.getDuration() : 0f)) < .00001f;
    }

    private static boolean selected(String id) {
        return id.equals("EngineDoor") || id.startsWith("DoorFront") || id.startsWith("WindowFront")
            || id.startsWith("Tire") || id.equals("Windshield") || id.equals("WindshieldRear");
    }

    private static void number(StringBuilder out, double value) {
        out.append(Double.isFinite(value) ? Double.toString(value) : "null");
    }

    private static void array(StringBuilder out, double[] values) {
        out.append('[');
        for (int i=0;i<values.length;i++) { if (i>0) out.append(','); number(out,values[i]); }
        out.append(']');
    }

    /** Native transforms and render readiness are always observed. The installed
     * importer leaves skinned-mesh bounds at inverted Float.MAX_VALUE sentinels;
     * those are explicitly unavailable, never evidence of deformed geometry.
     * Static/rigid bounds are measured only when the importer supplies an AABB. */
    private record Bound(boolean measured, boolean valid, double[] values, double[] transforms, String status) {}

    private static Bound unavailable(String reason) { return new Bound(false,false,null,null,reason); }

    private static double[] matrix(Matrix4f value) {
        float[] elements=new float[16];value.get(elements);
        double[] result=new double[16];
        for(int i=0;i<16;i++) result[i]=elements[i];
        return result;
    }

    private static boolean usable(Matrix4f value) {
        for(double element:matrix(value)) if(!Double.isFinite(element)) return false;
        return Math.abs(value.determinant())>Float.MIN_NORMAL;
    }

    private static Bound bounds(BaseVehicle vehicle, ModelInstance instance, Matrix4f nativeTransform) {
        if (instance == null || instance.model == null || !instance.model.isReady()
                || instance.model.mesh == null || !instance.model.mesh.isReady() || instance.model.mesh.vb == null
                || !Float.isFinite(instance.scale) || instance.scale <= 0) return unavailable("model-not-ready");
        var mesh=instance.model.mesh;
        var transform=new Matrix4f(nativeTransform);
        ModelInstanceRenderData.postMultiplyMeshTransform(transform,mesh);
        var physical=BaseVehicle.allocTransform();
        Quaternionf rotation;
        try {rotation=vehicle.getWorldTransform(physical).getRotation(new Quaternionf());}
        finally {BaseVehicle.releaseTransform(physical);}
        rotation.y=-rotation.y;rotation.z=-rotation.z;
        var frame=new Matrix4f().rotation(rotation.invert());
        var localTransform=new Matrix4f(frame).mul(transform);
        if(!usable(localTransform)) return unavailable("invalid-render-transform");
        org.lwjgl.util.vector.Matrix4f skin=null;
        Matrix4f skinMatrix=new Matrix4f();
        if(!instance.model.isStatic && mesh.skinningData!=null) {
            var script=instance.modelScript;var player=instance.animPlayer;
            if(script==null || script.boneWeights.size()!=1 || Math.abs(script.boneWeights.get(0).weight-1f)>.00001f
                    || player==null || !player.isReady() || player.isBoneTransformsNeedFirstFrame())
                return unavailable("rigid-skin-unavailable");
            Integer bone=mesh.skinningData.boneIndices.get(script.boneWeights.get(0).boneName);
            var palette=player.getSkinTransforms(mesh.skinningData);
            if(bone==null || bone<0 || bone>=palette.length || palette[bone]==null) return unavailable("skin-bone-unavailable");
            skin=palette[bone];
            skinMatrix=zombie.core.math.PZMath.convertMatrix(skin,new Matrix4f()).transpose();
            if(!usable(skinMatrix)) return unavailable("invalid-skin-transform");
        }
        double[] transformValues=new double[32];
        System.arraycopy(matrix(localTransform),0,transformValues,0,16);
        System.arraycopy(matrix(skinMatrix),0,transformValues,16,16);
        boolean ordered=mesh.minXyz.isFinite() && mesh.maxXyz.isFinite()
            && mesh.minXyz.x<=mesh.maxXyz.x && mesh.minXyz.y<=mesh.maxXyz.y && mesh.minXyz.z<=mesh.maxXyz.z;
        if(!ordered) return new Bound(false,true,null,transformValues,"transform-only-bounds-unavailable");
        double[] result={Double.POSITIVE_INFINITY,Double.POSITIVE_INFINITY,Double.POSITIVE_INFINITY,
            Double.NEGATIVE_INFINITY,Double.NEGATIVE_INFINITY,Double.NEGATIVE_INFINITY};
        boolean finite=true,located=true;
        for(int i=0;i<8;i++) {
            var point=new zombie.core.skinnedmodel.Vector3((i&1)==0?mesh.minXyz.x:mesh.maxXyz.x,
                (i&2)==0?mesh.minXyz.y:mesh.maxXyz.y,(i&4)==0?mesh.minXyz.z:mesh.maxXyz.z);
            if(skin!=null) {
                var posed=new zombie.core.skinnedmodel.Vector3();
                HelperFunctions.ApplyBlendBone(1f,skin,point,new zombie.core.skinnedmodel.Vector3(),posed,
                    new zombie.core.skinnedmodel.Vector3());point=posed;
            }
            var rendered=localTransform.transformPosition(new Vector3f(point.x(),point.y(),point.z()));
            float[] components={rendered.x,rendered.y,rendered.z};
            for(int axis=0;axis<3;axis++) {
                finite &= Float.isFinite(components[axis]);located &= Math.abs(components[axis])<=12;
                result[axis]=Math.min(result[axis],components[axis]);result[axis+3]=Math.max(result[axis+3],components[axis]);
            }
        }
        double largest=0,second=0;
        for(int axis=0;axis<3;axis++) {
            double span=result[axis+3]-result[axis];
            if(span>largest) {second=largest;largest=span;} else second=Math.max(second,span);
        }
        boolean volume=largest>.08 && second>.025;
        return new Bound(true,finite && located && volume,result,transformValues,
            !finite?"nonfinite":!located?"mispositioned":!volume?"collapsed":"measured");
    }

    private record Geometry(boolean ready, boolean measured, boolean removedModelsAbsent, String json,
                            String panels, Map<String,double[]> values) {}

    private static void boundJson(StringBuilder out, String key, Bound bound, boolean pose) {
        if(out.length()>1) out.append(',');
        out.append("{\"part\":\"").append(key).append("\",\"measured\":").append(bound.measured)
            .append(",\"valid\":").append(bound.valid).append(",\"status\":\"").append(bound.status)
            .append("\",\"settled\":").append(pose).append(",\"bounds\":");
        if(bound.values==null) out.append("null"); else array(out,bound.values);
        out.append(",\"transforms\":");
        if(bound.transforms==null) out.append("null"); else array(out,bound.transforms);
        out.append('}');
    }

    private static double[] signature(Bound bound) {
        if(bound.transforms==null) return null;
        double[] values=java.util.Arrays.copyOf(bound.transforms,bound.measured?38:32);
        if(bound.measured) System.arraycopy(bound.values,0,values,32,6);
        return values;
    }

    private static Geometry geometry(BaseVehicle vehicle) {
        Map<String,double[]> values = new LinkedHashMap<>();
        StringBuilder out = new StringBuilder("[");
        var slot = vehicle.getSprite() == null ? null : vehicle.getSprite().modelSlot;
        Bound body=bounds(vehicle,slot == null ? null : slot.model,vehicle.renderTransform);
        values.put("body",signature(body));boundJson(out,"body",body,true);
        boolean ready=body.valid, measured=body.measured;
        Map<String,Integer> counts = new LinkedHashMap<>();
        for (var info : vehicle.models) {
            String id = info.part == null ? "" : info.part.getId();
            if (!selected(id)) continue;
            counts.merge(id,1,Integer::sum);
            String key = id + "/" + info.scriptModel.getId();
            Bound bound = bounds(vehicle,info.modelInstance,info.renderTransform);
            values.put(key,signature(bound));boundJson(out,key,bound,settled(info));
            ready &= bound.valid && settled(info);measured &= bound.measured;
        }
        boolean removedModelsAbsent=true;
        for(String id:REMOVED) {
            removedModelsAbsent &= counts.getOrDefault(id,0)==0;
            ready &= vehicle.getPartById(id)!=null && vehicle.getPartById(id).getInventoryItem()==null;
        }
        ready &= removedModelsAbsent;
        StringBuilder panels=new StringBuilder("[");
        for(String id:new String[]{"WindowFrontLeft","DoorFrontLeft","WindowFrontRight","DoorFrontRight","EngineDoor"}) {
            if(panels.length()>1) panels.append(',');
            var part=vehicle.getPartById(id);
            boolean installed=part!=null && part.getInventoryItem()!=null;
            int visible=counts.getOrDefault(id,0);
            panels.append("{\"part\":\"").append(id).append("\",\"installed\":").append(installed)
                .append(",\"visibleModels\":").append(visible).append(",\"ghost\":").append(!installed && visible>0)
                .append(",\"open\":").append(part!=null && part.getDoor()!=null && part.getDoor().isOpen()).append('}');
        }
        panels.append(']');
        for (String id : RETAINED) ready &= counts.getOrDefault(id,0)>0
            && vehicle.getPartById(id) != null && vehicle.getPartById(id).getInventoryItem() != null;
        int wheels=0;
        for (var entry : counts.entrySet()) if(entry.getKey().startsWith("Tire")) wheels+=entry.getValue();
        ready &= wheels==4 && counts.getOrDefault("Windshield",0)>0 && counts.getOrDefault("WindshieldRear",0)>0;
        if (witnessedUnload) {
            ready &= !baseline.isEmpty() && values.keySet().equals(baseline.keySet());
            for(var entry : baseline.entrySet()) {
                double[] current = values.get(entry.getKey()), before=entry.getValue();
                if(current==null || before==null || current.length!=before.length) {ready=false;continue;}
                for(int i=0;i<current.length;i++) ready &= Math.abs(current[i]-before[i])<.08;
            }
        }
        return new Geometry(ready,measured,removedModelsAbsent,out.append(']').toString(),panels.toString(),values);
    }

    private record Lamps(boolean ready, String json) {}

    private static Lamps lamps(BaseVehicle vehicle) {
        var registered = new ArrayList<TorchInfo>();
        LightingJNI.getTorches(registered);
        boolean ready = vehicle.getHeadlightsOn() && vehicle.getHeadlightCanEmmitLight();
        StringBuilder out=new StringBuilder("[");
        for (String id : new String[]{"HeadlightLeft","HeadlightRight"}) {
            VehiclePart part=vehicle.getPartById(id);
            if(out.length()>1) out.append(',');
            out.append("{\"part\":\"").append(id).append('"');
            if(part==null || part.getLight()==null || part.getInventoryItem()==null || !part.getLight().active) {
                ready=false;out.append(",\"active\":false}");continue;
            }
            int nativeId=-1;
            for(int i=0;i<vehicle.getLightCount();i++) if(vehicle.getLightByIndex(i)==part)
                nativeId=4096+vehicle.getId()*10+i; // LightingJNI.checkLights B42.22.2.
            var expected=TorchInfo.alloc();
            boolean matched=false; int illuminated=0, samples=0;
            try {
                expected.set(part);
                for(var torch:registered) if(torch.id==nativeId && torch.cone && torch.dist>3 && torch.strength>0
                        && Math.hypot(torch.x-expected.x,torch.y-expected.y)<.05
                        && Math.hypot(torch.angleX-expected.angleX,torch.angleY-expected.angleY)<.01) matched=true;
                // Native result lights prove the cone reaches real road squares,
                // not merely that the VehicleLight or emissive texture is active.
                for(int distance:new int[]{4,7,10}) {
                    var square=cell().getGridSquare((int)Math.floor(expected.x+expected.angleX*distance),
                        (int)Math.floor(expected.y+expected.angleY*distance),z);
                    if(square==null || square.lighting[0]==null) continue;
                    samples++;
                    var lighting=square.lighting[0];
                    for(int i=0;i<lighting.resultLightCount();i++) {
                        var result=lighting.getResultLight(i);
                        if(result.id==nativeId && (result.flags & zombie.iso.IsoGridSquare.ResultLight.RLF_TORCH)!=0
                                && result.r+result.g+result.b>0) {illuminated++;break;}
                    }
                }
                ready &= matched && expected.dist>10 && expected.strength>0;
                out.append(",\"active\":true,\"registrationAvailable\":").append(vehicle.getId()!=-1)
                    .append(",\"nativeId\":").append(nativeId).append(",\"registered\":").append(matched)
                    .append(",\"beamSquares\":").append(illuminated).append(",\"sampleSquares\":").append(samples)
                    .append(",\"origin\":[");number(out,expected.x);out.append(',');number(out,expected.y);
                out.append("],\"distance\":");number(out,expected.dist);out.append(",\"strength\":");number(out,expected.strength);
                out.append('}');
            } finally {TorchInfo.release(expected);}
        }
        return new Lamps(ready,out.append(']').toString());
    }

    private static boolean identity(BaseVehicle vehicle) {
        return sql>=0 && vehicle.getSqlId()==sql && dbLoaded() && vehicle.addedToWorld
            && cell().getVehicles().contains(vehicle) && vehicle.chunk!=null && vehicle.getSquare()!=null
            && vehicle.chunk.vehicles.contains(vehicle) && (!witnessedUnload || vehicle!=original.get());
    }

    @LuaMethod(name="pickupReloadRendered", global=true)
    public static boolean rendered(BaseVehicle vehicle) {
        pickup(vehicle);
        var slot=vehicle.getSprite()==null ? null : vehicle.getSprite().modelSlot;
        return identity(vehicle) && slot!=null && slot.model!=null && slot.model.model!=null
            && slot.model.model.isReady() && slot.model.model.mesh!=null && slot.model.model.mesh.isReady()
            && slot.model.model.mesh.vb!=null;
    }

    @LuaMethod(name="pickupReloadReady", global=true)
    public static boolean ready(BaseVehicle vehicle) {
        pickup(vehicle);
        return identity(vehicle) && geometry(vehicle).ready && lamps(vehicle).ready;
    }

    @LuaMethod(name="pickupReloadObserve", global=true)
    public static String observe(String stage, BaseVehicle vehicle) {
        pickup(vehicle);
        if(stage==null || !stage.matches("[a-z-]+")) throw new IllegalArgumentException("Simple observation stage required");
        Geometry geometry=geometry(vehicle); Lamps lamps=lamps(vehicle);
        if(stage.equals("before")) {
            if(!baseline.isEmpty() || witnessedUnload) throw new IllegalStateException("Pickup baseline already frozen");
            // Part models can finish loading after the vehicle body has rendered.
            if (!identity(vehicle) || !geometry.ready || !lamps.ready) return null;
            baseline.putAll(geometry.values);
        }
        return "{\"stage\":\""+stage+"\",\"sql\":"+sql+",\"id\":"+vehicle.getId()
            +",\"sameInstance\":"+(vehicle==original.get())+",\"witnessedUnload\":"+witnessedUnload
            +",\"dbLoaded\":"+dbLoaded()+",\"identity\":"+identity(vehicle)
            +",\"geometryMeasured\":"+geometry.measured+",\"geometryReady\":"+geometry.ready+",\"lampsReady\":"+lamps.ready
            +",\"ready\":"+(identity(vehicle)&&geometry.ready&&lamps.ready)
            +",\"removedModelsAbsent\":"+geometry.removedModelsAbsent+",\"panels\":"+geometry.panels
            +",\"extentReview\":\"Runtime bounds unavailable for animated meshes; compare screenshots for deformation\""
            +",\"geometry\":"+geometry.json+",\"lamps\":"+lamps.json+"}";
    }

    @LuaMethod(name="pickupReloadFinish", global=true)
    public static void finish() {
        disposable();sql=-1;original.clear();baseline.clear();witnessedUnload=false;
    }
}
