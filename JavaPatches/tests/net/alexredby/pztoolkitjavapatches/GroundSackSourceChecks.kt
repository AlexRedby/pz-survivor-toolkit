package net.alexredby.pztoolkitjavapatches

import java.io.ByteArrayOutputStream
import java.io.Reader
import java.io.StringReader
import java.nio.file.Files
import java.nio.file.Path
import java.util.Locale
import me.zed_0xff.zombie_buddy.PatchEngine
import se.krka.kahlua.converter.KahluaConverterManager
import se.krka.kahlua.integration.LuaCaller
import se.krka.kahlua.j2se.J2SEPlatform
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.KahluaThread
import zombie.Lua.LuaManager
import zombie.ZomboidFileSystem

/** Current native source, scoped Reader provenance and actual Kahlua payment differential. */
object GroundSackSourceChecks {
    private const val NAME = "ISShovelGround.lua"
    private val bomb = object : Reader() {
        override fun read(buffer: CharArray, offset: Int, length: Int): Int = error("foreign Reader consumed")
        override fun close(): Unit = error("borrowed Reader closed")
    }
    private fun compiled(source: String): ByteArray {
        val closure = LuaCompiler.loadis(StringReader(source), NAME, LuaManager.env)
        return ByteArrayOutputStream().apply { closure.prototype.dump(this) }.toByteArray()
    }
    private fun lua(source: String): Any? = LuaManager.thread.call(
        LuaCompiler.loadstring(source, "ground-sack-native-differential", LuaManager.env), emptyArray<Any?>(),
    )
    private fun <T> scoped(file: String, supported: Boolean = true, block: () -> T): T {
        val previous = NativeIgnitionSource.begin(file, supported)
        return try { block() } finally { NativeIgnitionSource.end(previous) }
    }
    private const val SETUP = """
        local calls={}
        local function record(value) calls[#calls+1]=value end
        require=function() end
        ISBaseTimedAction={derive=function(self,name)
            local class={Type=name};class.__index=class;return setmetatable(class,{__index=self})
        end}
        local terrain=mode=='sand' and 'sand' or mode=='gravel' and 'gravel' or 'dirt'
        local fullType=terrain=='sand' and 'Base.Sandbag' or terrain=='gravel' and 'Base.Gravelbag' or 'Base.Dirtbag'
        ItemTag={HOLD_DIRT='hold-dirt'}
        getSprite=function() return {} end
        local square={getObjects=function() return {size=function() return 0 end} end}
        local ground={getModData=function() return {} end,hasModData=function() return false end,
            setSprite=function() record('sprite') end,RemoveAttachedAnims=function() record('blend') end,
            transmitUpdatedSpriteToClients=function() record('sprite-packet') end,
            transmitModData=function() record('mod-packet') end}
        instanceof=function(value,kind) return value==ground and kind=='IsoObject' end
        ISShovelGroundCursor={GetDirtGravelSand=function() return mode=='wrong-kind' and 'sand' or terrain,ground end}
        local input={used=.25,container=true,hasTag=function() return mode~='partial' end,
            getCurrentUsesFloat=function(self) return self.used end,getUseDelta=function() return .25 end,
            setUsedDelta=function(self,value) self.used=value;record('partial-fill') end}
        local output={used=0,getUseDelta=function() return .25 end,
            setUsedDelta=function(self,value) self.used=value;record('first-fill') end}
        local inventory={Remove=function(_,item) assert(item==input);input.container=nil;record('remove') end,
            AddItem=function(_,kind) assert(kind==fullType);record('add');if mode~='no-output' then return output end end}
        local tool={}
        local actor={primary=tool,secondary=input,getInventory=function() return inventory end,
            isPrimaryHandItem=function(self,item) return self.primary==item end,
            isSecondaryHandItem=function(self,item) return self.secondary==item end,
            removeFromHands=function(self,item) assert(item==input);self.secondary=nil;record('clear-hand') end,
            setPrimaryHandItem=function(self,item) self.primary=item;record('primary') end,
            setSecondaryHandItem=function(self,item) self.secondary=item;record('secondary') end,
            getPrimaryHandItem=function(self) return self.primary end}
        sendRemoveItemFromContainer=function(_,item) assert(item==input);record('remove-packet') end
        sendAddItemToContainer=function(_,item) assert(item==output or mode=='no-output' and item==nil);record('add-packet') end
        sendItemStats=function(item) assert(item==input or item==output);record('stats') end
        sendEquip=function(item) assert(item==actor);record('equip-packet') end
        wormCheck=function(item,held,sq) assert(item==actor and held==tool and sq==square);record('worm') end
        local observed=0
        if mode=='no-toolkit' then PZSurvivorToolkit=nil
        elseif mode=='foreign-toolkit' then PZSurvivorToolkit=17
        elseif mode=='lookup-error' then PZSurvivorToolkit=setmetatable({},{__index=function() error('lookup error') end})
        else PZSurvivorToolkit={GroundSackResults={created=function(action,item)
            assert(action.emptyBag==input and item==output and input.container==nil)
            assert(output.used==.25 and actor.secondary==output and calls[#calls]=='equip-packet')
            observed=observed+1
            if mode=='observer-error' then error('observer failure') end
        end}} end
        """
    private fun run(source: String, mode: String): String = lua(
        "local mode='$mode'\n" + SETUP + source + "\n" + """
        local action=setmetatable({character=actor,emptyBag=input,newBag=fullType,sandTile=mode=='foreign-target' and {} or ground},ISShovelGround)
        local paid=action:shovelGround(square)
        return tostring(paid)..'|'..tostring(observed)..'|'..tostring(ISShovelGround.toolkitGroundResults)..'|'..table.concat(calls,',')
        """,
    ) as String

    @JvmStatic fun main(args: Array<String>) {
        zombie.core.random.RandStandard.INSTANCE.init();zombie.core.random.RandLua.INSTANCE.init()
        val files=ZomboidFileSystem.instance
        files.setCacheDir(System.getProperty("pz.test.cache"));files.init()
        check(NativeIgnitionSource.SUPPORTED) { "installed loader/compiler/filesystem bytes unsupported" }
        LuaManager.platform=J2SEPlatform();LuaManager.env=LuaManager.platform.newEnvironment()
        LuaManager.thread=KahluaThread(LuaManager.platform,LuaManager.env).apply { debugOwnerThread=Thread.currentThread() }
        LuaManager.caller=LuaCaller(KahluaConverterManager())
        val target=GroundSackSource.TARGET
        val nativeFile=files.mediaRootFile.toPath().resolve(target.removePrefix("media/")).toRealPath()
        val original=Files.readString(nativeFile)
        val fixed=GroundSackSource.transformSource(target,original)!!
        check(fixed!==original) { "installed stock ground source differs from reviewed hash" }
        check(GroundSackSource.transformSource(target,fixed)===fixed) { "source transformed twice" }
        check(GroundSackSource.transformSource("foreign",original)===original)
        check(GroundSackSource.transformSource(target,null)==null)
        val unknown=original+"\n"
        check(GroundSackSource.transformSource(target,unknown)===unknown) { "unknown source accepted" }
        check(original.count { it=='\n' }==fixed.count { it=='\n' }) { "native source lines shifted" }
        val before=LuaCompiler.loadis(StringReader(original),NAME,LuaManager.env).prototype.prototypes
        val after=LuaCompiler.loadis(StringReader(fixed),NAME,LuaManager.env).prototype.prototypes
        check(before.size==after.size && before.indices.all { before[it].lines.first()==after[it].lines.first() }) {
            "existing native closure first-line identities shifted"
        }
        val ordinary=run(original,"ordinary")
        val observed=run(fixed,"ordinary")
        check(ordinary.replace("|0|nil|","|1|true|")==observed) { "native creation effects or exact output callback changed: $ordinary / $observed" }
        for (mode in listOf("sand","gravel")) {
            val stock=run(original,mode)
            val paid=run(fixed,mode)
            check(stock.replace("|0|nil|","|1|true|")==paid) { "selected material callback mismatch: $mode" }
        }
        for (mode in listOf("partial","no-output","no-toolkit","foreign-toolkit","lookup-error","foreign-target","wrong-kind")) {
            val stock=run(original,mode)
            val patched=run(fixed,mode)
            check(stock.replace("|nil|","|true|")==patched) { "optional observation changed native payment: $mode: $stock / $patched" }
        }
        check(run(fixed,"observer-error")==observed) { "observer error interrupted paid native body" }

        val key=target.lowercase(Locale.ROOT)
        files.activeFileMap[key]=nativeFile.toString()
        check(NativeIgnitionSource.compilerInput(bomb,NAME,true)===bomb) { "unscoped input consumed" }
        scoped(target,false) { check(NativeIgnitionSource.compilerInput(bomb,NAME,true)===bomb) }
        val override=Path.of(System.getProperty("pz.test.cache"),"mods/Override").resolve(target)
        Files.createDirectories(override.parent);Files.writeString(override,original)
        files.activeFileMap[key]=override.toString()
        for (request in listOf(target,nativeFile.toString(),override.toString())) scoped(request) {
            check(NativeIgnitionSource.compilerInput(bomb,NAME,true)===bomb) { "foreign provider accepted: $request" }
        }
        files.activeFileMap[key]=nativeFile.toString()
        scoped(target) {
            files.activeFileMap[key]=override.toString()
            check(NativeIgnitionSource.compilerInput(bomb,NAME,true)===bomb) { "stale provider consumed Reader" }
            files.activeFileMap[key]=nativeFile.toString()
            check(NativeIgnitionSource.compilerInput(bomb,NAME,true)===bomb) { "rejected provider reused" }
        }
        scoped(target) {
            check(NativeIgnitionSource.compilerInput(bomb,"/foreign/$NAME",true)===bomb)
            check(NativeIgnitionSource.compilerInput(bomb,NAME,false)===bomb)
            check(NativeIgnitionSource.compilerInput(StringReader(unknown),NAME,true).readText()==unknown)
            check(NativeIgnitionSource.compilerInput(bomb,NAME,true)===bomb) { "claimed compiler scope reused" }
        }
        scoped(target) {
            scoped("unrelated.lua") { check(NativeIgnitionSource.compilerInput(bomb,NAME,true)===bomb) }
            check(NativeIgnitionSource.compilerInput(StringReader(original),NAME,true).readText()==fixed)
        }
        val expected=compiled(fixed)
        val stock=compiled(original)
        check(!expected.contentEquals(stock))
        PatchEngine.applyPatches("net.alexredby.pztoolkitjavapatches",GroundSackSourceChecks::class.java.classLoader)
        scoped(target) { check(compiled(original).contentEquals(expected)) { "woven compiler Reader not replaced" } }
        check(compiled(original).contentEquals(stock)) { "unscoped woven compiler changed" }
        lua("require=function() end; ISBaseTimedAction={derive=function(self,name) local c={Type=name};c.__index=c;return c end}")
        LuaManager.loaded.remove(target);LuaManager.RunLua(target,false)
        check(lua("return ISShovelGround.toolkitGroundResults")==true) { "native RunLua did not mark instrumented class" }
        files.activeFileMap[key]=override.toString()
        LuaManager.loaded.remove(target);LuaManager.RunLua(target,false)
        check(lua("return ISShovelGround.toolkitGroundResults")==null) { "foreign same-text provider acquired instrumented marker" }
        check(Files.readString(nativeFile)==original) { "physical native source modified" }
        println("GROUND_SACK_SOURCE_CHECKS_PASS (stock hash/provider gates, unchanged native payment, exact AddItem local, guarded callback, stable closure lines and woven native loading)")
    }
}
