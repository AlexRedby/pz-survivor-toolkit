package net.alexredby.pztoolkitjavapatches

import java.nio.file.Files
import java.nio.file.Path
import se.krka.kahlua.luaj.compiler.LuaCompiler
import se.krka.kahlua.vm.LuaClosure
import sun.misc.Unsafe
import zombie.Lua.LuaManager
import zombie.characters.IsoPlayer
import zombie.characters.animals.IsoAnimal
import zombie.characters.animals.datas.AnimalData
import zombie.core.NetTimedAction
import zombie.core.Transaction.TransactionState
import zombie.inventory.InventoryItem
import zombie.network.fields.character.ConnectionPlayer

/** Real installed compiler/source and native identities; payment effects are controlled test inputs. */
internal object ShearOutcomeChecks {
    fun run(player: IsoPlayer, other: IsoPlayer, connection: ActionAcknowledgementChecks.Connection) {
        check(ShearActionOutcomes.supported)
        val unsafe=Unsafe::class.java.getDeclaredField("theUnsafe").apply { isAccessible=true }.get(null) as Unsafe
        val source=Files.readString(Path.of("media/lua/shared/TimedActions/Animals/ISShearAnimal.lua"))
        val thread=LuaManager.thread;val env=LuaManager.env
        env.rawset("setmetatable",LuaManager.platform.newEnvironment().rawget("setmetatable"))
        val base=Files.readString(Path.of("media/lua/shared/TimedActions/ISBaseTimedAction.lua"))
        val baseConstructor=base.substring(base.indexOf("function ISBaseTimedAction:new ("))
        thread.call(LuaCompiler.loadstring("ISBaseTimedAction={derive=function(self) local o={};setmetatable(o,self);self.__index=self;return o end};require=function()end\n"+
            baseConstructor+"\n"+source,"ISShearAnimal.lua",env),emptyArray<Any?>())
        val make=LuaCompiler.loadstring("Perks={Husbandry=0};return ISShearAnimal:new({getPerkLevel=function()return 0 end},"+
            "{getData=function()return{getWoolQuantity=function()return 3 end}end},{getType=function()return 'SheepShears' end})",
            "native-shear-constructor-fixture",env)
        val original=(env.rawget("ISShearAnimal") as se.krka.kahlua.vm.KahluaTable).rawget("animEvent") as LuaClosure
        val animal=unsafe.allocateInstance(IsoAnimal::class.java) as IsoAnimal
        val data=unsafe.allocateInstance(AnimalData::class.java) as AnimalData
        NativeFixtureAccess.set(animal,"data",data)
        val tool=unsafe.allocateInstance(InventoryItem::class.java) as InventoryItem
        fun action(owner: IsoPlayer=player): NetTimedAction = NetTimedAction().apply {
            type="ISShearAnimal"
            NativeFixtureAccess.set(this,"id",47.toByte())
            NativeFixtureAccess.set(this,"state",TransactionState.Accept)
            NativeFixtureAccess.get<ConnectionPlayer>(this,"player").set(owner)
            action=(thread.call(make,emptyArray<Any?>()) as se.krka.kahlua.vm.KahluaTable).also {
                check((it as se.krka.kahlua.j2se.KahluaTableImpl).delegate["animEvent"]==null)
                check(it.metatable===env.rawget("ISShearAnimal") && it.metatable.rawget("__index")===it.metatable)
                check(it.rawget("animEvent")===original) { "native instance metatable did not resolve inherited animEvent" }
                it.rawset("character",owner);it.rawset("animal",animal)
                it.rawset("shear",tool);it.rawset("netAction",this)
            }
            ActionAcknowledgements.started(this)
        }
        fun finish(action: NetTimedAction, state: TransactionState=TransactionState.Done): Any? {
            NativeFixtureAccess.set(action,"state",state)
            ActionAcknowledgements.settled(java.util.ArrayList(listOf(action)),false)
            check(ActionAcknowledgements.token(action)==null)
            return connection.messages.last().rawget("shearOutcome")
        }
        fun payment(action: NetTimedAction, before: Float, after: Float, result: Boolean=true, fail: Throwable?=null, force: Boolean=false) {
            data.woolQty=before
            val scope=ShearActionOutcomes.enter(action,"update") ?: error("stock scope refused")
            try {
                val receipt=ShearActionOutcomes.paying(animal,player,tool) ?: error("own payment refused")
                data.woolQty=after
                ShearActionOutcomes.paid(receipt,result,fail)
                if (force) action.forceComplete()
            } finally { ShearActionOutcomes.leave(scope) }
        }
        val normal=action();payment(normal,1f,0f)
        check(finish(normal)=="completed")
        // Stock Host animation timing can deliver one hit before a normal
        // timer expiry. Normal completion earns return with the actual paid yield.
        val timed=action();payment(timed,2f,1f)
        check(finish(timed)=="completed")
        val lastHitStress=action();payment(lastHitStress,1f,0f,force=true)
        check(finish(lastHitStress)=="unfinished") { "stress on the last hit restored the shears" }
        val externalStop=action();payment(externalStop,1f,0f);externalStop.forceComplete()
        check(finish(externalStop)=="unfinished") { "an external stop inherited return authority from the last hit" }
        val exhaustedNextTick=action();payment(exhaustedNextTick,1f,0f)
        payment(exhaustedNextTick,0f,0f,result=false,force=true)
        check(finish(exhaustedNextTick)=="completed")
        // Our stress Done was only partial. A later actor's final debit cannot
        // promote our frozen evidence, including reuse of the same transaction.
        val partial=action();payment(partial,5f,4f,force=true)
        val foreign=action(other)
        data.woolQty=1f
        val foreignScope=ShearActionOutcomes.enter(foreign,"update")!!
        try {
            val debit=ShearActionOutcomes.paying(animal,other,tool)!!
            data.woolQty=0f;ShearActionOutcomes.paid(debit,true,null)
        } finally { ShearActionOutcomes.leave(foreignScope) }
        check(finish(partial)=="unfinished")
        NativeFixtureAccess.set(foreign,"state",TransactionState.Done)
        ActionAcknowledgements.settled(java.util.ArrayList(listOf(foreign)),false)
        val latePayment=action();payment(latePayment,5f,4f,force=true)
        payment(latePayment,1f,0f)
        check(finish(latePayment)=="unfinished") { "later own work upgraded an earlier unfinished forced endpoint" }
        val beforePayment=action();beforePayment.forceComplete();payment(beforePayment,1f,0f)
        check(finish(beforePayment)=="unfinished") { "pre-payment forceComplete was mistaken for natural completion" }
        val noYield=action();payment(noYield,0f,0f,result=false,force=true)
        check(finish(noYield)=="unfinished") { "a different actor's exhausted resource earned our return" }
        for (case in listOf("false","throw","no-debit")) {
            val failed=action()
            payment(failed,1f,if(case=="no-debit")1f else 0f,case!="false",if(case=="throw") IllegalStateException() else null)
            check(finish(failed)=="unfinished") { case }
        }
        val canceled=action();payment(canceled,1f,0f)
        check(finish(canceled,TransactionState.Reject)==null) { "Reject earned a normal return" }
        val stopped=action();payment(stopped,1f,0f)
        ActionAcknowledgements.settled(java.util.ArrayList(listOf(stopped)),true)
        check(connection.messages.last().rawget("state")=="canceled" && connection.messages.last().rawget("shearOutcome")==null)
        val unknown=action()
        unknown.action.rawset("animEvent",LuaCompiler.loadstring("return nil","modified",env))
        check(ShearActionOutcomes.enter(unknown,"update")==null)
        data.woolQty=0f
        check(finish(unknown)=="unavailable") { "public target state forged source-qualified evidence" }
        val nested=action();data.woolQty=1f
        val outer=ShearActionOutcomes.enter(nested,"update")!!
        val unrelated=NetTimedAction().apply { type="OtherAction" }
        val mask=ShearActionOutcomes.enter(unrelated,"update")
        check(ShearActionOutcomes.paying(animal,player,tool)==null) { "nested unrelated event borrowed outer authority" }
        ShearActionOutcomes.leave(mask)
        check(ShearActionOutcomes.paying(animal,other,tool)==null) { "other actor borrowed own scope" }
        ShearActionOutcomes.leave(outer)
        check(ShearActionOutcomes.paying(animal,player,tool)==null) { "event retained payment authority" }
        check(finish(nested)=="unfinished")
        check(ShearActionOutcomes.enter(unrelated,"update")==null)
        println("SHEAR_OUTCOME_CHECKS_PASS (stock compiler/constructors, natural paid timer, forced exhausted/unfinished endpoint, foreign debit, frozen interruption, source refusal, failure, cancellation, nested scope retirement)")
    }
}
