package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import java.security.MessageDigest
import java.util.HexFormat
import me.zed_0xff.zombie_buddy.Exposer
import se.krka.kahlua.converter.KahluaConverterManager
import se.krka.kahlua.j2se.J2SEPlatform
import se.krka.kahlua.j2se.KahluaTableImpl
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.JavaFunction
import se.krka.kahlua.vm.KahluaThread
import se.krka.kahlua.vm.LuaClosure
import se.krka.kahlua.vm.Prototype
import zombie.Lua.KahluaNumberConverter
import zombie.Lua.LuaManager

/** Actual selected source, native compiler/captures and runtime delegate guard.
 * World effects below are explicit doubles, not SP/Host qualification.
 */
object AnimalMeatDelegateChecks {
    private fun filename(p: Prototype, name: String) { p.filename=name;p.prototypes.forEach { filename(it,name) } }
    @JvmStatic fun main(args: Array<String>) {
        val selected = System.getenv("PZ_TEST_ANIMAL_RECOVERY_SOURCE")?.let(Path::of)
            ?: System.getenv("PZ_TEST_WORKSHOP")?.let {
                Path.of(it, "3776221203/mods/WildernessProgressionArcheryNexusCompanion/42/media/lua/server/WPANC_ArrowRecoveryServer.lua")
            }
            ?: error("Set PZ_TEST_WORKSHOP to the Workshop content root or PZ_TEST_ANIMAL_RECOVERY_SOURCE to the selected source")
        val bytes=Files.readAllBytes(selected)
        check(HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes))=="1c11556bd20017f0ede0e4795e53e9ebb840536c3ebc51fac1d822cff80e1d43")
        check(LuaCaptureFacts.SUPPORTED)
        LuaManager.platform=J2SEPlatform();LuaManager.env=LuaManager.platform.newEnvironment()
        val env=LuaManager.env
        val converters=KahluaConverterManager();KahluaNumberConverter.install(converters)
        LuaManager.exposer=LuaManager.Exposer(converters,LuaManager.platform,env)
        Exposer.addClassWithGlobalLuaMethod(LuaCaptureFacts::class.java);Exposer.afterExposeAll()
        val thread=KahluaThread(LuaManager.platform,env).apply { debugOwnerThread=Thread.currentThread() };LuaManager.thread=thread
        val noArgs=emptyArray<Any?>()
        fun run(text: String,name: String="delegate-test"): Any? {
            val c=LuaCompiler.loadstring(text,name,env);filename(c.prototype,name)
            return thread.call(c,noArgs)
        }
        env.rawset("getFilenameOfClosure",JavaFunction { frame,_ -> frame.push((frame.get(0) as? LuaClosure)?.prototype?.filename);1 })
        env.rawset("toolkitLuaMetatableMatches",JavaFunction { frame,count -> frame.push(QueueLeafTransferFacts.luaMetatableMatches(frame.get(0),if(count>1)frame.get(1)else null));1 })
        val project=Path.of(System.getProperty("pz.test.project"))
        env.rawset("Proof",run(Files.readString(project.resolve("PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/SourceProof.lua")),"SourceProof.lua"))
        run("""
            sourceTrusted=true
            Proof.matches=function(path,checksum,mod,adler)
                return sourceTrusted and path=='media/lua/server/WPANC_ArrowRecoveryServer.lua'
                    and checksum==4055608426 and mod=='WildernessProgressionArcheryNexusCompanion' and adler==true
            end
            function getActivatedMods() return {contains=function(_,id) return id=='WildernessProgressionArcheryNexusCompanion' end} end
            function isClient() return false end
            local noop=function() end
            local event={Add=noop,Remove=noop}
            Events={OnTick=event,OnGameStart=event,OnServerStarted=event,OnWeaponHitCharacter=event,OnZombieDead=event}
            WPANC={ArrowRecovery={consumeAnimalRecovery=function(body,actor) recoveryCalls=recoveryCalls+1;recoveredBody=body;recoveredActor=actor end}}
            recoveryCalls=0
            ButcheringUtil={butcherAnimalFromGround=function()return true end,
                isHookUsingSameCharacter=function()return true end,getAllPartsDef=function()return{}end,
                setUsingPlayerForHook=noop,updateCorpseDatas=noop}
            ISBaseTimedAction={derive=function(_,name)return{Type=name}end}
            local hooks={restoreOwnedFunction=noop,removeEventHandler=noop}
            function require(name)
                if name=='PZSurvivorToolkit/SourceProof' then return Proof end
                if name=='WPANC_Hooks' then return hooks end
                return {install=noop}
            end
        """.trimIndent())
        run(Files.readString(Path.of("media/lua/shared/TimedActions/Animals/ISRemoveMeatFromAnimal.lua")),"ISRemoveMeatFromAnimal.lua")
        val native=(env.rawget("ISRemoveMeatFromAnimal") as KahluaTableImpl).delegate["complete"] as LuaClosure
        check(LuaPrototypeFingerprint.tree(native.prototype)=="b8ed9e11f0ab3a1dd4b4fe0f193439d690b43047709afa14c09a99347997942b")
        run(String(bytes,Charsets.UTF_8),"WPANC_ArrowRecoveryServer.lua")
        val classTable=env.rawget("ISRemoveMeatFromAnimal") as KahluaTableImpl
        val wrapper=classTable.delegate["complete"] as LuaClosure
        check(wrapper.prototype.numParams==1 && wrapper.prototype.isVararg && wrapper.upvalues.size==4)
        check(wrapper.upvalues[1].getValue()===native)
        check(LuaPrototypeFingerprint.tree(wrapper.prototype)=="30683385b742775308ea8eb63b8af395f933235453e744b01e52459f09e56bd9")
        env.rawset("Delegate",run(Files.readString(project.resolve("PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueAnimalMeatDelegate.lua")),"ActionQueueAnimalMeatDelegate.lua"))
        run("guard=assert(Delegate.capture(ISRemoveMeatFromAnimal));assert(guard())")
        fun valid()=run("return guard()")
        val foreign=LuaCompiler.loadstring("return false","ISRemoveMeatFromAnimal.lua",env)
        wrapper.upvalues[1].setValue(foreign);check(valid()==false)
        wrapper.upvalues[1].setValue(native);check(valid()==true)
        val nested=wrapper.prototype.prototypes[0]
        val word=nested.code[0];nested.code[0]=word xor 64;check(valid()==false);nested.code[0]=word
        check(valid()==true)
        run("saved=WPANC.ArrowRecovery.removeMeatPredecessor;WPANC.ArrowRecovery.removeMeatPredecessor=function()return true end;assert(not guard());WPANC.ArrowRecovery.removeMeatPredecessor=saved;assert(guard())")
        run("saved=WPANC;WPANC={ArrowRecovery=saved.ArrowRecovery};assert(not guard());WPANC=saved;assert(guard())")
        run("sourceTrusted=false;assert(not Delegate.capture(ISRemoveMeatFromAnimal));sourceTrusted=true")
        run("saved=toolkitLuaCaptureFactsMatch;toolkitLuaCaptureFactsMatch=function()return true end;assert(not guard());toolkitLuaCaptureFactsMatch=saved;assert(guard())")
        run("""
            local noop=function()end
            Perks={Butchering={}}
            ZombRand=function()return 0 end;ZombRandFloat=function()return 0 end;addBloodSplat=noop
            syncVisuals=noop;syncClothingFields=noop;sendHumanVisual=noop
            local data={parts=true,BloodQty=0}
            local actor={addBlood=noop}
            local body={getModData=function()return data end,getTypeAndBreed=function()return 'cowholstein' end,transmitModData=noop}
            local hook={getSquare=function()return{}end}
            local action={body=body,character=actor,hook=hook,perkLevel=0}
            assert(ISRemoveMeatFromAnimal.complete(action)==true)
            assert(data.parts==nil and data.BloodQty==0)
            assert(recoveryCalls==1 and recoveredBody==body and recoveredActor==actor)
            assert(guard())
        """.trimIndent())
        println("ANIMAL_MEAT_DELEGATE_CHECKS_PASS")
    }
}
