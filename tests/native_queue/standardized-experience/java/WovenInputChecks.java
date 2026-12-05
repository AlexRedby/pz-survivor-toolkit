package net.alexredby.stexperienceinput;

import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.lang.reflect.Field;
import java.lang.reflect.Modifier;
import java.lang.reflect.Proxy;
import java.security.ProtectionDomain;
import java.util.HashMap;
import java.util.Map;
import me.zed_0xff.zombie_buddy.Loader;
import me.zed_0xff.zombie_buddy.PatchEngine;
import net.bytebuddy.ByteBuddy;
import net.bytebuddy.dynamic.loading.ClassReloadingStrategy;
import net.bytebuddy.implementation.MethodDelegation;
import net.bytebuddy.jar.asm.ClassReader;
import net.bytebuddy.jar.asm.ClassVisitor;
import net.bytebuddy.jar.asm.MethodVisitor;
import net.bytebuddy.jar.asm.Opcodes;
import zombie.core.Core;
import zombie.input.GameKeyboard;
import zombie.input.KeybindId;
import zombie.input.Mouse;
import zombie.ui.UITextEntryInterface;
import static net.bytebuddy.matcher.ElementMatchers.*;

/** Headless actual-installed-body weaving checks. No GameWindow/game/world is started.
 * Only for testing the active advice branch, substitute the scene guard and screen
 * projection in this child JVM. This is not input/gameplay qualification. */
public final class WovenInputChecks {
    private static Instrumentation instrumentation;
    private static volatile boolean fixture;
    public static void premain(String args, Instrumentation value) { instrumentation=value; }
    public static boolean enabled() { return fixture; }
    public static class Guard { public static boolean active() { return fixture; } }
    public static class Projection {
        public static int point(boolean x,boolean raw) { return x ? (raw?111:222) : (raw?333:444); }
    }
    private static void set(Class<?> type,String name,Object value) throws Exception {
        Field field=type.getDeclaredField(name);field.setAccessible(true);field.set(null,value);
    }
    private static void check(boolean value,String message) { if(!value)throw new AssertionError(message); }
    private static void command(int drive,int gait,boolean aim) throws Exception {
        set(Main.class,"drive",drive);set(Main.class,"gait",gait);set(Main.class,"aiming",aim);set(Main.class,"target",false);
    }
    private static Map<String,Integer> calls(byte[] bytes,String method,String descriptor) {
        Map<String,Integer> calls=new HashMap<>();
        new ClassReader(bytes).accept(new ClassVisitor(Opcodes.ASM9) {
            @Override public MethodVisitor visitMethod(int access,String name,String desc,String signature,String[] exceptions) {
                if(!method.equals(name)||!descriptor.equals(desc))return null;
                return new MethodVisitor(Opcodes.ASM9) {
                    @Override public void visitMethodInsn(int opcode,String owner,String name,String desc,boolean itf) {
                        if(owner.equals("net/alexredby/stexperienceinput/Main"))calls.merge(name+desc,1,Integer::sum);
                    }
                };
            }
        },0);
        return calls;
    }
    public static void main(String[] args) throws Exception {
        check(instrumentation!=null,"Explicit child-JVM agent required");
        check(!Main.active(),"Input must be inert outside the owned scene");
        Main.input(-1,0,false);
        try { Main.aim(Float.NaN,0,0);throw new AssertionError("Foreign aim point accepted"); }
        catch(IllegalArgumentException expected) { }
        for(var method:Main.class.getDeclaredMethods()) {
            if(java.util.Set.of("active","key","rawKey","button","uiButton","point").contains(method.getName()))
                check(Modifier.isPublic(method.getModifiers())&&Modifier.isStatic(method.getModifiers()),"Inline helper is not publicly callable: "+method);
        }
        var core=Core.getInstance();
        String[] names={"Forward","Left","Right","Backward","Run","Sprint"};
        KeybindId[] ids={KeybindId.FORWARD,KeybindId.LEFT,KeybindId.RIGHT,KeybindId.BACKWARD,KeybindId.RUN,KeybindId.SPRINT};
        int[] keys={17,30,32,31,42,56};
        for(int i=0;i<keys.length;i++)core.addKeyBinding(names[i],keys[i],0,false,false,false);
        core.addKeyBinding("Aim",Mouse.BTN_OFFSET+1,0,false,false,false);
        boolean[] down=new boolean[256];down[42]=true;
        set(GameKeyboard.class,"down",down);
        Mouse.buttonDownStates=new boolean[8];Mouse.buttonDownStates[0]=true;Mouse.uiCaptured=new boolean[8];
        set(Mouse.class,"x",321);set(Mouse.class,"y",123);
        int[] original={Mouse.getX(),Mouse.getY(),Mouse.getXA(),Mouse.getYA()};
        boolean[] originalKeys=new boolean[keys.length];
        for(int i=0;i<keys.length;i++)originalKeys[i]=GameKeyboard.isKeyDown(keys[i]);
        set(Loader.class,"g_instrumentation",instrumentation);
        PatchEngine.applyPatches("net.alexredby.stexperienceinput",WovenInputChecks.class.getClassLoader());
        Map<String,byte[]> woven=new HashMap<>();
        ClassFileTransformer recorder=new ClassFileTransformer() {
            @Override public byte[] transform(ClassLoader loader,String name,Class<?> type,ProtectionDomain domain,byte[] bytes) {
                if(name.equals("zombie/input/GameKeyboard")||name.equals("zombie/input/Mouse"))woven.put(name,bytes.clone());
                return null;
            }
        };
        instrumentation.addTransformer(recorder,true);
        instrumentation.retransformClasses(GameKeyboard.class,Mouse.class);
        instrumentation.removeTransformer(recorder);
        check(woven.size()==2,"Actual native classes were not both woven");
        check(calls(woven.get("zombie/input/GameKeyboard"),"isKeyDown","(I)Z").getOrDefault("key(I)Z",0)==1,"Exact int advice absent or duplicate");
        check(calls(woven.get("zombie/input/GameKeyboard"),"isKeyDownRaw","(I)Z").getOrDefault("rawKey(I)Z",0)==1,"Raw int advice absent or duplicate");
        check(calls(woven.get("zombie/input/GameKeyboard"),"isKeyDown","(Ljava/lang/String;)Z").isEmpty(),"String alias was directly patched");
        check(calls(woven.get("zombie/input/GameKeyboard"),"isKeyDown","(Lzombie/input/KeybindId;)Z").isEmpty(),"KeybindId alias was directly patched");
        for(String name:new String[]{"getX","getY","getXA","getYA"})
            check(calls(woven.get("zombie/input/Mouse"),name,"()I").getOrDefault("point()Z",0)==1,"Mouse advice absent or duplicate: "+name);
        for(int i=0;i<keys.length;i++) {
            check(GameKeyboard.isKeyDown(keys[i])==originalKeys[i],"Inactive native int body changed");
            check(GameKeyboard.isKeyDown(names[i])==originalKeys[i],"Inactive String alias changed");
            check(GameKeyboard.isKeyDown(ids[i])==originalKeys[i],"Inactive KeybindId alias changed");
        }
        check(Mouse.getX()==original[0]&&Mouse.getY()==original[1]&&Mouse.getXA()==original[2]&&Mouse.getYA()==original[3],"Inactive native mouse getter changed");
        check(Mouse.isButtonDown(0)&&Mouse.isButtonDownUICheck(0),"Inactive native buttons changed");
        new ByteBuddy().redefine(Main.class)
            .method(named("active").and(takesArguments(0))).intercept(MethodDelegation.to(Guard.class))
            .method(named("point").and(takesArguments(boolean.class,boolean.class))).intercept(MethodDelegation.to(Projection.class))
            .make().load(Main.class.getClassLoader(),ClassReloadingStrategy.of(instrumentation));
        fixture=true;
        int[] directions={0,1,2,4,8,3,10,12,5};
        for(int drive=0;drive<=8;drive++)for(int gait=0;gait<=2;gait++) {
            command(drive,gait,false);
            for(int i=0;i<keys.length;i++) {
                boolean expected=i<4?(directions[drive]&(1<<i))!=0:i==4?gait==1:gait==2;
                check(GameKeyboard.isKeyDownRaw(keys[i])==expected,"Woven raw-key slot writeback failed");
                check(GameKeyboard.isKeyDown(keys[i])==expected,"Woven int-key slot writeback failed");
                check(GameKeyboard.isKeyDown(names[i])==expected,"Native String alias did not reach the exact int override");
                check(GameKeyboard.isKeyDown(ids[i])==expected,"Native KeybindId alias did not reach the exact int override");
            }
        }
        command(1,0,false);
        Core.currentTextEntryBox=(UITextEntryInterface)Proxy.newProxyInstance(WovenInputChecks.class.getClassLoader(),new Class<?>[]{UITextEntryInterface.class},
            (proxy,method,values)->method.getName().equals("isDoingTextEntry")?true:null);
        check(GameKeyboard.isKeyDownRaw(keys[0])&&!GameKeyboard.isKeyDown(keys[0]),"Native text-entry guard was bypassed");
        Core.currentTextEntryBox=null;
        command(0,0,true);
        check(Mouse.isButtonDown(1)&&Mouse.isButtonDownUICheck(1),"Woven logical aim button did not write back");
        Mouse.uiCaptured[1]=true;
        check(Mouse.isButtonDown(1)&&!Mouse.isButtonDownUICheck(1),"Native UI-capture guard was bypassed");
        Mouse.uiCaptured[1]=false;
        set(Main.class,"target",true);
        check(Mouse.getX()==222&&Mouse.getY()==444&&Mouse.getXA()==111&&Mouse.getYA()==333,"Woven coordinate dispatch or helper visibility failed");
        fixture=false;
        ClassReloadingStrategy.of(instrumentation).reset(Main.class);
        Main.input(-1,0,false);
        check(!Main.active(),"Original scene guard not restored");
        for(int i=0;i<keys.length;i++)check(GameKeyboard.isKeyDown(keys[i])==originalKeys[i],"Native keyboard did not resume after release");
        check(Mouse.getX()==original[0]&&Mouse.getXA()==original[2],"Native coordinates did not resume after release");
        System.out.println("STEX_INPUT_WOVEN_PASS actualInstalledTargets=true exactIntOnly=true aliases=true helperAccess=true returnWriteback=true nativeUIAndTextGuards=true released=true gameStarted=false");
    }
}
