package net.alexredby.stexperienceinput;

import java.nio.file.Files;
import java.nio.file.Path;
import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.ZomboidFileSystem;
import zombie.characters.IsoPlayer;
import zombie.characters.IsoZombie;
import zombie.core.Core;
import zombie.core.GameVersion;
import zombie.input.KeybindId;
import zombie.input.Mouse;
import zombie.iso.IsoCamera;
import zombie.iso.IsoUtils;
import zombie.iso.IsoWorld;
import zombie.network.GameClient;
import zombie.network.GameServer;
import zombie.pathfind.PolygonalMap2;
import zombie.popman.NetworkZombiePacker;

/** Test-only logical input and native cleanup for the disposable Host's owned targets. */
public final class Main {
    private static volatile int drive = -1;
    private static volatile int gait;
    private static volatile boolean aiming;
    private static volatile boolean target;
    private static float targetX, targetY, targetZ;
    private static volatile IsoPlayer owner;
    private static volatile String approvedCache;
    private static volatile String approvedActor;

    public static void main(String[] args) throws Exception {
        approvedCache = ZomboidFileSystem.instance.getCacheDir();
        String marker = Files.readString(Path.of(approvedCache, "stexperience-input-stand.txt"));
        String prefix = "disposable-standardized-experience-input\n";
        if (!marker.equals(prefix + "sp\n") && !marker.equals(prefix + "client1\n")
                && !marker.equals(prefix + "client2\n") && !marker.equals(prefix + "server\n"))
            throw new IllegalStateException("Disposable Standardized Experience profile required");
        approvedActor = marker.substring(prefix.length()).trim();
        if (!Core.getInstance().getGameVersion().equals(GameVersion.parse("42.22.2")))
            throw new IllegalStateException("Input producer requires native B42.22.2 qualification");
        System.out.println("[STEX_INPUT] LOADED isolated=true osInput=false");
    }

    public static boolean active() {
        return drive >= 0 && approvedCache != null && !GameServer.server
            && IsoWorld.instance != null
            && owner != null && owner == IsoPlayer.getInstance() && owner.isLocalPlayer()
            && owner.getPlayerNum() == 0 && !owner.isDead()
            && (GameClient.client
                ? ("client1".equals(approvedActor) || "client2".equals(approvedActor))
                    && approvedActor.equals(owner.getUsername()) && owner.getOnlineID() >= 0
                : "sp".equals(approvedActor) && "QueueStartup".equals(IsoWorld.instance.getWorld()))
            && approvedCache.equals(ZomboidFileSystem.instance.getCacheDir());
    }

    @LuaMethod(name="stexFixtureInput", global=true)
    public static void input(int direction, int speed, boolean aim) {
        if (direction == -1) {
            drive = -1; aiming = false; target = false; owner = null;
            return;
        }
        if (direction < 0 || direction > 8 || speed < 0 || speed > 2)
            throw new IllegalArgumentException("Invalid bounded input command");
        owner = IsoPlayer.getInstance();
        drive = direction; gait = speed; aiming = aim;
        if (!active()) {
            drive = -1; owner = null;
            throw new IllegalStateException("Owned disposable actor/world required");
        }
        if (Core.getInstance().isToggleToRun() || Core.getInstance().isToggleToSprint()
                || Core.getInstance().isToggleToAim() || Core.getInstance().isOptiondblTapJogToSprint())
            throw new IllegalStateException("Fresh profile must use held Run/Sprint/Aim bindings");
    }

    @LuaMethod(name="stexFixtureAim", global=true)
    public static void aim(float x, float y, float z) {
        if (!active() || !Float.isFinite(x) || !Float.isFinite(y) || !Float.isFinite(z)
                || Math.abs(x-owner.getX()) > 15 || Math.abs(y-owner.getY()) > 15
                || z < owner.getZ() || z > owner.getZ()+1)
            throw new IllegalArgumentException("Aim point must belong to the loaded owned scene");
        if (IsoWorld.instance.getCell().getGridSquare((int)x, (int)y, (int)owner.getZ()) == null)
            throw new IllegalStateException("Aim point is not loaded");
        targetX=x; targetY=y; targetZ=z; target=true;
    }

    @LuaMethod(name="stexFixtureInputActive", global=true)
    public static boolean bound() { return active(); }

    @LuaMethod(name="stexFixtureZombiesEnabled", global=true)
    public static boolean zombiesEnabled() {
        if(!active())throw new IllegalStateException("Owned native target scene required");
        return !IsoWorld.getZombiesDisabled();
    }

    @LuaMethod(name="stexFixtureVisible", global=true)
    public static boolean visible(IsoZombie zombie) {
        if(!active() || zombie==null || zombie.getCell()!=IsoWorld.instance.getCell())
            throw new IllegalStateException("Loaded native target scene required");
        return zombie.isVisibleToPlayer[owner.getPlayerNum()];
    }

    @LuaMethod(name="stexFixtureRemoveHostTarget", global=true)
    public static void removeHostTarget(IsoZombie zombie) {
        if (!isDisposableHostServer() || zombie == null || zombie.getOnlineID() < 0 || !zombie.isUseless())
            throw new IllegalStateException("Owned disposable Host target required");
        NetworkZombiePacker.getInstance().deleteZombie(zombie);
        zombie.removeFromWorld();
        zombie.removeFromSquare();
    }

    @LuaMethod(name="stexFixtureSyncHostXP", global=true)
    public static void syncHostXP(IsoPlayer player) {
        if (!isDisposableHostServer() || player == null || player.getOnlineID() < 0
                || !("client1".equals(player.getUsername()) || "client2".equals(player.getUsername())))
            throw new IllegalStateException("Owned disposable Host actor required for XP setup");
        player.getNetworkCharacterAI().syncXp();
    }

    private static boolean isDisposableHostServer() {
        return GameServer.server && approvedCache != null
            && ("server".equals(approvedActor) || "client1".equals(approvedActor))
            && approvedCache.equals(ZomboidFileSystem.instance.getCacheDir());
    }

    @LuaMethod(name="stexFixtureLane", global=true)
    public static boolean lane(float x,float y,int z,int dx,int dy,int length) {
        if (!active() || !Float.isFinite(x) || !Float.isFinite(y)
                || Math.abs(x-owner.getX())>96 || Math.abs(y-owner.getY())>96 || z!=(int)owner.getZ()
                || Math.abs(dx)+Math.abs(dy)!=1 || length<1 || length>8)
            throw new IllegalArgumentException("Owned bounded native lane query required");
        float sx=x-dx*.7f, sy=y-dy*.7f;
        float ex=x+dx*(length+.5f), ey=y+dy*(length+.5f);
        if (IsoWorld.instance.getCell().getGridSquare((int)Math.floor(sx),(int)Math.floor(sy),z)==null
                || IsoWorld.instance.getCell().getGridSquare((int)Math.floor(ex),(int)Math.floor(ey),z)==null)
            return false;
        for(float offset:new float[]{-.4f,0,.4f}) {
            if(PolygonalMap2.instance.lineClearCollide(sx+dy*offset,sy-dx*offset,
                    ex+dy*offset,ey-dx*offset,z,owner,PolygonalMap2.LCC_ZERO))return false;
        }
        return true;
    }

    public static boolean key(int key) {
        if (key>=Mouse.BTN_OFFSET) return uiButton(key-Mouse.BTN_OFFSET);
        if (Core.currentTextEntryBox!=null && Core.currentTextEntryBox.isDoingTextEntry()) return false;
        return rawKey(key);
    }
    public static boolean rawKey(int key) {
        Core core=Core.getInstance();
        if (aiming && key==core.getKey(KeybindId.AIM)) return true;
        if (gait>0 && key==core.getKey(gait==1 ? KeybindId.RUN : KeybindId.SPRINT)) return true;
        if (drive==0) return false;
        KeybindId first=switch(drive) {
            case 1,5 -> KeybindId.FORWARD;
            case 2,6 -> KeybindId.LEFT;
            case 3,8 -> KeybindId.RIGHT;
            default -> KeybindId.BACKWARD;
        };
        KeybindId second=switch(drive) {
            case 5 -> KeybindId.LEFT; case 6 -> KeybindId.BACKWARD;
            case 7 -> KeybindId.RIGHT; case 8 -> KeybindId.FORWARD;
            default -> null;
        };
        return key==core.getKey(first) || second!=null && key==core.getKey(second);
    }
    public static boolean button(int button) {
        int binding=Core.getInstance().getKey(KeybindId.AIM);
        return aiming && binding>=Mouse.BTN_OFFSET && button==binding-Mouse.BTN_OFFSET;
    }
    public static boolean uiButton(int button) {
        return button>=0 && Mouse.uiCaptured!=null && button<Mouse.uiCaptured.length
            && !Mouse.uiCaptured[button] && button(button);
    }
    public static boolean point() { return active() && aiming && target; }
    public static int point(boolean x, boolean raw) {
        float value=x ? IsoUtils.XToScreenExact(targetX,targetY,targetZ,0)
            : IsoUtils.YToScreenExact(targetX,targetY,targetZ,0);
        return Math.round(raw ? value/Core.getInstance().getZoom(0) : value);
    }

    @Patch(className="zombie.input.GameKeyboard", methodName="isKeyDown", warmUp=true, strictMatch=true)
    public static class Keys {
        @Patch.OnEnter(skipOn=true) public static boolean enter(@Patch.Argument(0) int key, @Patch.Local("fixture") boolean fixture) {
            fixture=active(); return fixture;
        }
        @Patch.OnExit public static void exit(@Patch.Argument(0) int key, @Patch.Local("fixture") boolean fixture,
                @Patch.Return(readOnly=false) boolean result) { if(fixture) result=key(key); }
    }
    @Patch(className="zombie.input.GameKeyboard", methodName="isKeyDownRaw", warmUp=true, strictMatch=true)
    public static class RawKeys {
        @Patch.OnEnter(skipOn=true) public static boolean enter(@Patch.Argument(0) int key, @Patch.Local("fixture") boolean fixture) {
            fixture=active(); return fixture;
        }
        @Patch.OnExit public static void exit(@Patch.Argument(0) int key, @Patch.Local("fixture") boolean fixture,
                @Patch.Return(readOnly=false) boolean result) { if(fixture) result=rawKey(key); }
    }
    @Patch(className="zombie.input.Mouse", methodName="isButtonDown", warmUp=true, strictMatch=true)
    public static class Buttons {
        @Patch.OnEnter(skipOn=true) public static boolean enter(@Patch.Argument(0) int button, @Patch.Local("fixture") boolean fixture) {
            fixture=active(); return fixture;
        }
        @Patch.OnExit public static void exit(@Patch.Argument(0) int button, @Patch.Local("fixture") boolean fixture,
                @Patch.Return(readOnly=false) boolean result) { if(fixture) result=button(button); }
    }
    @Patch(className="zombie.input.Mouse", methodName="isButtonDownUICheck", warmUp=true, strictMatch=true)
    public static class UIButtons {
        @Patch.OnEnter(skipOn=true) public static boolean enter(@Patch.Argument(0) int button, @Patch.Local("fixture") boolean fixture) {
            fixture=active(); return fixture;
        }
        @Patch.OnExit public static void exit(@Patch.Argument(0) int button, @Patch.Local("fixture") boolean fixture,
                @Patch.Return(readOnly=false) boolean result) { if(fixture) result=uiButton(button); }
    }
    @Patch(className="zombie.input.Mouse", methodName="getX", warmUp=true, strictMatch=true)
    public static class X {
        @Patch.OnEnter(skipOn=true) public static boolean enter(@Patch.Local("fixture") boolean fixture) { fixture=point();return fixture; }
        @Patch.OnExit public static void exit(@Patch.Local("fixture") boolean fixture,@Patch.Return(readOnly=false) int result) { if(fixture)result=point(true,false); }
    }
    @Patch(className="zombie.input.Mouse", methodName="getY", warmUp=true, strictMatch=true)
    public static class Y {
        @Patch.OnEnter(skipOn=true) public static boolean enter(@Patch.Local("fixture") boolean fixture) { fixture=point();return fixture; }
        @Patch.OnExit public static void exit(@Patch.Local("fixture") boolean fixture,@Patch.Return(readOnly=false) int result) { if(fixture)result=point(false,false); }
    }
    @Patch(className="zombie.input.Mouse", methodName="getXA", warmUp=true, strictMatch=true)
    public static class RawX {
        @Patch.OnEnter(skipOn=true) public static boolean enter(@Patch.Local("fixture") boolean fixture) { fixture=point();return fixture; }
        @Patch.OnExit public static void exit(@Patch.Local("fixture") boolean fixture,@Patch.Return(readOnly=false) int result) { if(fixture)result=point(true,true); }
    }
    @Patch(className="zombie.input.Mouse", methodName="getYA", warmUp=true, strictMatch=true)
    public static class RawY {
        @Patch.OnEnter(skipOn=true) public static boolean enter(@Patch.Local("fixture") boolean fixture) { fixture=point();return fixture; }
        @Patch.OnExit public static void exit(@Patch.Local("fixture") boolean fixture,@Patch.Return(readOnly=false) int result) { if(fixture)result=point(false,true); }
    }
}
