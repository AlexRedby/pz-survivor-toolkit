package net.alexredby.pztoolkitjavapatches

import me.zed_0xff.zombie_buddy.Accessor
import org.joml.Matrix4f
import zombie.characters.CharacterTimedActions.LuaTimedActionNew
import zombie.characters.IsoGameCharacter
import zombie.characters.IsoPlayer
import zombie.characters.NetworkPlayerAI
import zombie.characters.NetworkZombieAI
import zombie.characters.animals.IsoAnimal
import zombie.core.network.ByteBufferReader
import zombie.core.skinnedmodel.ModelManager
import zombie.core.skinnedmodel.model.ItemModelRenderer
import zombie.core.skinnedmodel.model.ModelSlotRenderData
import zombie.inventory.InventoryItem
import zombie.iso.IsoObject
import zombie.iso.Vector2
import zombie.iso.objects.IsoWorldInventoryObject
import zombie.network.GameClient
import zombie.network.GameServer
import zombie.network.IConnection
import zombie.network.fields.character.ConnectionPlayer
import zombie.network.packets.EquipPacket
import zombie.network.packets.character.AnimalPacket
import zombie.network.packets.character.ZombiePacket
import zombie.pathfind.PathFindBehavior2
import zombie.radio.devices.DeviceData
import zombie.scripting.objects.ModelScript
import zombie.vehicles.VehicleInterpolation

/** Hash policy is evaluated one field at a time by Main, in its original cold-start order. */
internal object MainPolicy {
    @JvmStatic
    fun videoSupported(): Boolean =
        BytecodeSupport.supports(
            "org/lwjglx/opengl/Display.class",
            "3b49c8639b52dcfe11daa70c3d397ea8b55c22fb09b9ede2f7b523fee3b7b525",
        )

    @JvmStatic
    fun zombieSupported(): Boolean =
        BytecodeSupport.supports(
            "zombie/characters/NetworkZombieAI.class",
            "0c130e916fa0bf0e61d3b4c6c78ff3866952cde0156b17a1508e7faa8f1c83d1",
        )

    @JvmStatic
    fun vehicleOwnershipSupported(): Boolean =
        BytecodeSupport.supports(
            "zombie/vehicles/BaseVehicle.class",
            "d26e15d4a0be400591b6b3de6b35f91fe10ce68fb48bd2000a73d7cd122fdb6e",
        )

    @JvmStatic
    fun vehicleSupported(): Boolean =
        BytecodeSupport.supports(
            "zombie/vehicles/VehicleInterpolation.class",
            "4cca6a3955e65539c91a3f9a5c2a6e13cf552b11358f704f71b9c1124c360a9e",
        )

    @JvmStatic
    fun animalSupported(): Boolean =
        BytecodeSupport.supports(
            "zombie/characters/NetworkPlayerAI.class",
            "4054f86380f62c2cfdd143712714c6dbd4d45eae0f16f8243f02a12d53f55398",
        ) &&
            BytecodeSupport.supports(
                "zombie/vehicles/BaseVehicle.class",
                "d26e15d4a0be400591b6b3de6b35f91fe10ce68fb48bd2000a73d7cd122fdb6e",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/packets/character/AnimalPacket.class",
                "c8f60d21aa1b6418d1868dc09e19c2a0e5df3ce4fab2185b22555d8d51f2dff7",
            )

    @JvmStatic
    fun equipmentSupported(): Boolean =
        BytecodeSupport.supports(
            "zombie/network/packets/EquipPacket.class",
            "9e6006e8c98b4d2dde2f226859248fcff3fb1b9f05cbd9aef05c7c8cf038536d",
        ) &&
            BytecodeSupport.supports(
                "zombie/network/ZomboidNetData.class",
                "abb936adab371b793d764f0114edc05fbff0cc35069ccc3cffca0ff98e4d95ea",
            )

    @JvmStatic
    fun medicalBodyDamageSupported(): Boolean =
        QueueManagerSupport.ACTION_SUPPORTED && BytecodeSupport.supports(
            "zombie/network/packets/BodyDamageUpdatePacket.class",
            "f7737b6e618e693e5be5b29d76851d4f581fececbfa5ad12c709d81aee9aa0aa",
        ) &&
            BytecodeSupport.supports(
                "zombie/network/fields/character/OnlinePlayer.class",
                "c92e8b944a586e93e3a855e1c886de0127310290dd22bc0c092bb4aff5f816bd",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/packets/BodyDamageUpdatePacket\$Type.class",
                "bd3a7f11b23ff5c8d578ae9faaa85dd6f399db05dfb096cf01e5c01239dfeede",
            )

    @JvmStatic
    fun medicalTimedActionSupported(): Boolean =
        QueueManagerSupport.ACTION_SUPPORTED && BytecodeSupport.supports(
            "zombie/network/PZNetKahluaTableImpl.class",
            "86c260cb7233e0684766957141cd55e7a475c163bbafa285db6b58200dc6fbb4",
        ) &&
            BytecodeSupport.supports(
                "zombie/core/NetTimedAction.class",
                "40dda71986dfdac9ac5332ca471d25ec8fadf65ed622b3f19512e38309e206f7",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/packets/NetTimedActionPacket.class",
                "9cb604c83db6c649df060cf3228b475163aebb1232a8926deaf13a5b3d2394bc",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/Action.class",
                "19eac0c47039721228c35bc23204a34899a7bee4ea97a0564e0d1f8254a3ac31",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/fields/character/PlayerID.class",
                "18b3204bb706364655dfa832390d2473b0c02dbf9bb4936b5e128749932616b7",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/ZomboidNetData.class",
                "abb936adab371b793d764f0114edc05fbff0cc35069ccc3cffca0ff98e4d95ea",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/fields/IDShort.class",
                "852188ce7dceb2a40c32ae233d6fcdbdec3cc74dd45d9d5151334308f514cdcd",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/network/ByteBufferReader.class",
                "1c2731f2a49b57d2ad895069d499705f8492e3cb6ac275a8f1163b4940e370ff",
            )

    @JvmStatic
    fun mediaSupported(): Boolean =
        BytecodeSupport.supports(
            "zombie/radio/devices/DeviceData.class",
            "2eccb8c42e45e1b79d403d0a46b73e6d793ec35c08d210190b8f700287b4d448",
        )

    @JvmStatic
    fun buildSupported(): Boolean =
        QueueManagerSupport.ACTION_SUPPORTED && BytecodeSupport.supports(
            "zombie/core/BuildAction.class",
            "f005b49889ac5eadf8860180c285b98929c8c14dfc1130d22b84679edfd9e303",
        ) &&
            BytecodeSupport.supports(
                "zombie/core/ActionManager.class",
                "499b2d6179fc96a49e150f5dcb92ee813973491e4abd50335249430080d7cf25",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/Action.class",
                "19eac0c47039721228c35bc23204a34899a7bee4ea97a0564e0d1f8254a3ac31",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/packets/BuildActionPacket.class",
                "e634b3486cb5216cc826e73db24d9cd9e2718b7182af3a617633119095d40acf",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/packets/GeneralActionPacket.class",
                "e2d14e57520245a85578d6159d0b21815f94729e9a651afcaee92fdd4f69ec41",
            )

    // Animation sampling is shared: motion cadence and its footprint reserve read the same
    // native clips and skeleton that held rendering uses. Render-data buffers are separate.
    fun cartNativeCharacterSupported(): Boolean =
        BytecodeSupport.supports(
            "zombie/characters/IsoPlayer.class",
            "a0eac6432d3d8a434e27d447f43e4ebf6045e340a0979f379b86d794b6563ac5",
        ) &&
            BytecodeSupport.supports(
                "zombie/characters/IsoGameCharacter.class",
                "5d10d108bb5980fe625a5e46e1618c8a662c503800ea887e47d17de0227d29d6",
            )

    private fun cartCharactersSupported(): Boolean =
        cartNativeCharacterSupported() &&
            BytecodeSupport.supports(
                "zombie/iso/IsoMovingObject.class",
                "5c48b89651bb18af44c0ffb227776240a88f4652ac6dafdbd6c4d092c959bf9a",
            )

    private fun cartAnimationSupported(): Boolean =
        BytecodeSupport.supports(
            "zombie/core/skinnedmodel/animation/AnimationPlayer.class",
            "1e5574e1642395f5dabeaeb43300e344cef50e5f969695a640ba819edf4dbe89",
        ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/SkinningData.class",
                "1ee3fea347d68d2197f1015201841d5981e8806792168364a837b8b2391dfe7b",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/animation/AnimationClip.class",
                "374d961e0aa023873b726e467101c4be74d65caaafbb9f3e7f8cea148b25c859",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/ModelManager.class",
                "1e8e2b3b8534ae6c0ad0e73db7e4e15ab8595650bac74f0120c70c84c0cb924a",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/advancedanimation/AdvancedAnimator.class",
                "59d3e9a1d52dd22ad7f8a51a318b11ed2d3aeccfee743826e7bd34ed4f286266",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/advancedanimation/LiveAnimNode.class",
                "9675fe3174fa36bf48e0334215cbd4f835e23c6eeefabdceb1b3ebc28a8b1776",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/animation/AnimationTrack.class",
                "990df4493b06d948e5e5581b26e21311e62c983cc0f98b80ff4ee10a06a846fd",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/animation/AnimationMultiTrack.class",
                "d633f7a99d2976388fda266a17fdaa0b35d2701140199e2b530c1af6a26f700e",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/animation/LiveAnimationTrackEntries.class",
                "f637e225d3b2dbbd42752facb8324304067246e189aa53f7e33aa16d5cfd8be9",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/SkinningBone.class",
                "719a4302a3ffda99c8f8feaaae930d6709eb1f30d15f448820c3910935117503",
            )

    @JvmStatic
    fun cartSupported(): Boolean =
        cartCharactersSupported() &&
            cartAnimationSupported() &&
            BytecodeSupport.supports(
                "zombie/characters/component/CharacterInputComponent.class",
                "3c688f1198a178869d33211c92189b92d78893bdeb27bfb6e4ea1f666fa00886",
            ) &&
            BytecodeSupport.supports(
                "zombie/pathfind/PathFindBehavior2.class",
                "9b2b1c5cdc9a12c8eadcd05ba2d1f61bb403bb550f743fb41a8973450de1a22e",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/advancedanimation/AnimNode.class",
                "1b7cdc17098c2db683ab31b77a937b38b04ce275cb4c9582890afb97c5ce4dbe",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/advancedanimation/Anim2DBlendPicker.class",
                "445b3cab515d642eb67ed10b6ff84cc6c5a1ef4cd249d32ce1de6270ffb39446",
            )

    @JvmStatic
    fun cartRenderSupported(): Boolean =
        cartCharactersSupported() &&
            cartAnimationSupported() &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/ModelSlotRenderData.class",
                "346c319e92ca2ae9a81afc8f2dcbdf48e99f7f884c8f41e0d57010cf0c033f2a",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/ModelInstanceRenderData.class",
                "8229f8e72031a31f3e38d5b621622e79ee6b7f1e2528fc8742d22718b68e5a56",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/advancedanimation/AnimatedModel\$AnimatedModelInstanceRenderData.class",
                "3a40b3c8b3f39d2475cfe51fbe1ce32f13b990c8404a79649173e75d986ed155",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/ModelManager\$ModelSlot.class",
                "0617eb94086d12c44c9b836c62dd1a0d74c44ca1647dbb01866afd948a33e089",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/ModelInstance.class",
                "8d4bc66d817ad648176d3cc27f121494e9486b584ee7cabff66cf2e20ef48289",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/Model.class",
                "12294100c4aff0272826096122c83ca33d38bf342a4a604689400eb41cf88ffb",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/ModelMesh.class",
                "7add3e8a7ffdb534f7c57c1acd1eba48225e2758d6a11924b132211c85fb2dec",
            ) &&
            BytecodeSupport.supports(
                "zombie/scripting/objects/ModelScript.class",
                "d853ac13aa3702fb5bb6b39e4c2ff08473462b53dcf4fac962eaa171bb9aeb72",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/HelperFunctions.class",
                "61009668619cf5aa676e7058fa572d129198d31f5be6a54200a77f508826ed19",
            )

    @JvmStatic
    fun cartInjurySupported(): Boolean =
        Main.CART_SUPPORTED &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/advancedanimation/AnimLayer.class",
                "dd53bf0235a8ef65edb71049bbadea742dcfbfaa0c8a1da7781a26b3282feb01",
            )

    @JvmStatic
    fun cartSyncSupported(): Boolean =
        cartNativeCharacterSupported() &&
            BytecodeSupport.supports(
                "zombie/network/packets/character/PlayerPacket.class",
                "2b441ba8abf90b71dbc3d4a0091607a4a847602ea2357cd660e3cd32cca1b69f",
            ) &&
            BytecodeSupport.supports(
                "zombie/network/packets/VariableSyncPacket.class",
                "98610e44c6e0256fd6c3393126d56c3314306dcd3a9912bfad4054d030364444",
            ) &&
            BytecodeSupport.supports(
                "zombie/characters/NetworkPlayerAI.class",
                "4054f86380f62c2cfdd143712714c6dbd4d45eae0f16f8243f02a12d53f55398",
            ) &&
            BytecodeSupport.supports(
                "zombie/characters/NetworkCharacterAI.class",
                "7ec30ba9fc20cd90ab14c36907c89ccba11faf29c506739e0998c167c598c4c8",
            )

    @JvmStatic
    fun cartObserverSupported(): Boolean =
        Main.CART_RENDER_SUPPORTED &&
            Main.CART_SYNC_SUPPORTED &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/ModelCameraRenderData.class",
                "62fe74b8116809d43c5d798c8d638c632ef6dca22fb37bdbde6dabd8a625f897",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/textures/TextureDraw.class",
                "d602006055d324763e2278416dfef6ca3787b91c070d2ef4c420a950f6d81fb0",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/opengl/CharacterModelCamera.class",
                "2aecdf733008e6558db9a98ea799dcd76e3ee2cad9371a6c790aa780c2877d9f",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/sprite/IsoSprite.class",
                "fcf76db6c4eaa9cbc9bc9f28c4533ee7d72a063aa8750569981a0a19be304a75",
            )

    @JvmStatic
    fun cartWheelSupported(): Boolean =
        Main.CART_RENDER_SUPPORTED &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/VertexBufferObject.class",
                "9548415619074b6ebba619c2b5ce546b3f0e0812a5e3b6155c5a0892511b53a1",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/shader/Shader.class",
                "2cd982e0539d0b0f1bce23319eb9d341b43db5783d895fb2d13ed393182709e1",
            )

    @JvmStatic
    fun cartTransitionSupported(): Boolean =
        Main.CART_RENDER_SUPPORTED &&
            BytecodeSupport.supports(
                "zombie/iso/IsoGridSquare.class",
                "18df2aee0b4ddadc394acd6ff2e6ed036210d1c671531312282c1b0154fa2ad7",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/objects/IsoWorldInventoryObject.class",
                "12edc00703293816a009ca8fc049d4ff01f6238da5624274686f5127e884d31c",
            ) &&
            BytecodeSupport.supports(
                "zombie/iso/fboRenderChunk/FBORenderObjectOutline.class",
                "b5f93314c703f79bc90cfeffbf752f9f1a0408a3332040cb683a842bfcda028d",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/ItemModelRenderer.class",
                "06b552d8ce7404487410e7d7f0399f1069f0dd4552c26b67eeb0c3ec417aaa92",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/WorldItemAtlas\$ItemParams.class",
                "f1488f3272689688846b873114d094ddda3985a3c96306a0635fcc44fa8374ec",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/skinnedmodel/model/WorldItemModelDrawer.class",
                "be36bca7c363cb005f4b55fc90a3b4758d9cab3b688180b8bea37d4995aac7b6",
            )

    @JvmStatic
    fun completionSupported(): Boolean =
        BytecodeSupport.supports(
            "zombie/characters/CharacterTimedActions/LuaTimedActionNew.class",
            "020a9e5c22b25bdffca7f396612d420e9cea6f78f7432015ac146f19728ac1a6",
        ) &&
            BytecodeSupport.supports(
                "zombie/characters/CharacterTimedActions/BaseAction.class",
                "ce23d4ebefaf3f35b15d24e5139a1d5a9e3bdc97d176d20307dafdaf8c3b3392",
            ) &&
            BytecodeSupport.supports(
                "zombie/characters/IsoGameCharacter.class",
                "5d10d108bb5980fe625a5e46e1618c8a662c503800ea887e47d17de0227d29d6",
            ) &&
            BytecodeSupport.supports(
                "se/krka/kahlua/integration/LuaCaller.class",
                "0443930027e8f312ae9cb192c628f4b6c10743204597c508f8693cfd7bd79d0b",
            )
}

/** Business logic behind Main's Java annotation and writable-advice adapters. */
internal object MainSupport {
    @JvmStatic
    @Throws(ClassNotFoundException::class)
    fun startup() {
        // Prepare targets before ZombieBuddy installs advice; order is significant for cold
        // startup.
        FluidContainerNames.prepare()
        PianoIcon.prepare()
        BasementRoomLookup.prepare()
        BasementHallKey.prepare()
        MannequinZoneData.prepare()
        BarricadedDoorPaths.prepare()
        VehicleInventoryOrdering.prepare()
        CarriedFoodPayload.prepare()
        val itemBatches = ItemBatchAdmission.install(ItemBatchAdmission.SUPPORTED)
        val itemClock = ItemTransactionClock.install(ItemTransactionClock.SUPPORTED)
        val hostLoader = HostLoader.install()
        val cutawaySouthEdge = !GameServer.server && CutawaySouthEdge.install()
        // Define before patch registration: recursive loads during another transform bypass
        // instrumentation.
        if (Main.CART_SUPPORTED || Main.CART_RENDER_SUPPORTED)
            Class.forName(
                "zombie.core.skinnedmodel.ModelManager",
                false,
                Main::class.java.classLoader,
            )
        System.out.println(
            "[PZToolkitJavaPatches] Experimental B42.23.0 patch: zombie=" +
                Main.ZOMBIE_SUPPORTED +
                ", vehicle=" +
                Main.VEHICLE_SUPPORTED +
                ", vehicleOwnership=" +
                Main.VEHICLE_OWNERSHIP_SUPPORTED +
                ", vehicleInventoryOrdering=" + VehicleInventoryOrdering.SUPPORTED +
                ", playerJoinOrdering=" + PlayerJoinOrdering.SUPPORTED +
                ", vvaDoorDelta=" +
                VehicleDoorDeltaAnimationLogic.SUPPORTED +
                ", vehicle-part-adoption=" + VehiclePartAdoptionLogic.SUPPORTED +
                ", media=" +
                Main.MEDIA_SUPPORTED +
                ", radioInventoryOff=" +
                RadioInventoryState.SUPPORTED +
                ", build=" +
                Main.BUILD_SUPPORTED +
                ", cutawaySouthEdge=" +
                cutawaySouthEdge +
                ", translucentSquareUnion=" +
                translucentSquareUnion +
                ", worldItemTextureDimensions=" +
                worldItemTextureDimensions +
                ", video=" +
                Main.VIDEO_SUPPORTED +
                ", animal=" +
                Main.ANIMAL_SUPPORTED +
                ", equipment=" +
                Main.EQUIPMENT_SUPPORTED +
                ", cart=" +
                Main.CART_SUPPORTED +
                ", cartRender=" +
                Main.CART_RENDER_SUPPORTED +
                ", cartInjury=" +
                Main.CART_INJURY_SUPPORTED +
                ", cartSync=" +
                Main.CART_SYNC_SUPPORTED +
                ", medicalTimedAction=" +
                Main.MEDICAL_TIMED_ACTION_SUPPORTED +
                ", medicalBodyDamage=" +
                Main.MEDICAL_BODY_DAMAGE_SUPPORTED +
                ", fluids=" +
                FluidContainerNames.SUPPORTED +
                ", piano=" +
                PianoIcon.SUPPORTED +
                ", basementRooms=" +
                BasementRoomLookup.SUPPORTED +
                ", basementHall=" +
                BasementHallKey.SUPPORTED +
                ", mannequin=" +
                MannequinZoneData.SUPPORTED +
                ", itemTransactions=" +
                QueueManagerSupport.ITEM_SUPPORTED +
                ", itemBatchAdmission=" +
                itemBatches +
                ", itemTransactionClock=" +
                itemClock +
                ", actionManager=" +
                QueueManagerSupport.ACTION_SUPPORTED +
                ", actionCompletion=" +
                Main.COMPLETION_SUPPORTED +
                ", actionAcknowledgements=" +
                ActionAcknowledgements.SUPPORTED +
                ", craftBench=" +
                CraftBenchReferences.SUPPORTED +
                ", barricadedDoors=" +
                BarricadedDoorPaths.SUPPORTED +
                ", cutawaySouthEdge=" +
                cutawaySouthEdge +
                ", hostLoader=" +
                hostLoader,
        )
    }

    @JvmStatic
    fun beginPerformed(action: LuaTimedActionNew?): ActionCompletion.Scope? {
        var scope = ActionCompletion.begin(action, "perform", Main.COMPLETION_SUPPORTED)
        if (
            scope == null &&
                Main.COMPLETION_SUPPORTED &&
                Main.CART_TRANSITION_SUPPORTED &&
                CartTransition.observePickupPerform(action)
        )
            scope = ActionCompletion.observeOnly(action, "perform")
        return scope
    }

    @JvmStatic
    fun performed(action: LuaTimedActionNew?, scope: ActionCompletion.Scope?, failure: Throwable?) {
        ActionCompletion.end(scope, failure)
        if (Main.CART_TRANSITION_SUPPORTED && Main.COMPLETION_SUPPORTED)
            CartTransition.pickupPerformed(action, scope, failure)
    }

    @JvmStatic
    fun equipmentParsed(packet: EquipPacket?, reader: ByteBufferReader?, connection: IConnection?) {
        Main.EquipmentEcho.incomplete = null
        if (!GameClient.client || !Main.EQUIPMENT_SUPPORTED) return
        val player = Accessor.tryGet<ConnectionPlayer>(packet, "player", null)
        if (!reader!!.bb.hasRemaining()) {
            if (Main.CART_TRANSITION_SUPPORTED && player != null)
                CartTransition.pickupEquipped(player.getPlayer(), connection)
            return
        }
        if (player != null && player.getPlayer() != null && player.getPlayer().isLocalPlayer())
            Main.EquipmentEcho.incomplete = packet
    }

    @JvmStatic
    fun equipmentEcho(packet: EquipPacket?): Boolean {
        if (!GameClient.client || !Main.EQUIPMENT_SUPPORTED) return false
        // An early Equip returns before the remaining hand is parsed; acknowledging it would clear
        // the server's new animal.
        val skip = Main.EquipmentEcho.incomplete === packet
        Main.EquipmentEcho.incomplete = null
        return skip
    }

    @JvmStatic
    fun animalTrailerLocation(ai: NetworkPlayerAI?, packet: AnimalPacket?) {
        if (
            Main.AnimalTrailerLocation.disabled ||
                !GameClient.client ||
                !Main.ANIMAL_SUPPORTED ||
                packet == null ||
                (packet.location.toInt() != 0 &&
                    packet.location.toInt() != 1 &&
                    packet.location.toInt() != 3)
        )
            return
        val animal = ai!!.getCharacter() as? IsoAnimal ?: return
        try {
            val vehicle = animal.getVehicle() ?: return
            // A late trailer snapshot can re-add a grabbed animal; the next real location must
            // detach it.
            while (vehicle.getAnimals().remove(animal)) {}
            animal.setVehicle(null)
            var size = 0f
            for (remaining in vehicle.getAnimals()) size += remaining.getAnimalTrailerSize()
            vehicle.setCurrentTotalAnimalSize(size)
        } catch (error: RuntimeException) {
            Main.AnimalTrailerLocation.disabled = true
            System.err.println(
                "[PZToolkitJavaPatches] Animal trailer reconciliation disabled: $error",
            )
        }
    }

    @JvmStatic
    fun beginCartPath(path: PathFindBehavior2?) {
        if (Main.CART_SUPPORTED)
            CartSteeringHooks.beginPath(Accessor.tryGet<IsoGameCharacter>(path, "chr", null))
    }

    @JvmStatic
    fun cartPathResult(
        path: PathFindBehavior2?,
        original: PathFindBehavior2.BehaviorResult?,
    ): PathFindBehavior2.BehaviorResult? {
        var result = original
        if (Main.CART_SUPPORTED)
            result =
                CartSteeringHooks.pathResult(
                    Accessor.tryGet<IsoGameCharacter>(path, "chr", null),
                    result,
                )
        if (Main.CART_TRANSITION_SUPPORTED && Main.COMPLETION_SUPPORTED)
            result =
                CartPickupApproach.result(
                    Accessor.tryGet<IsoGameCharacter>(path, "chr", null),
                    path,
                    result,
                )
        return result
    }

    @JvmStatic
    fun cartMovement(player: IsoPlayer?, x: Float, y: Float): Vector2 {
        val step = CartSteeringHooks.movement(player, x, y)
        return CartImpactMotion.movement(player, step.x, step.y)
    }

    @JvmStatic
    fun cartHeading(character: IsoGameCharacter?) {
        if (Main.CART_TRANSITION_SUPPORTED) CartTransition.prunePickupHandoffs()
        if (
            Main.CART_SYNC_SUPPORTED && character is IsoPlayer && CartMotionSync.update(character)
        )
            return
        if (Main.CART_SUPPORTED) CartSteeringHooks.heading(character)
    }

    @JvmStatic
    fun bindCartSlot(slot: ModelSlotRenderData?, source: ModelManager.ModelSlot?) {
        if (Main.CART_OBSERVER_SUPPORTED) CartObserverRender.bind(slot, source)
        if (Main.CART_TRANSITION_SUPPORTED) CartImpactPose.bind(slot, source)
        if (Main.CART_RENDER_SUPPORTED) CartShoppingTurn.bind(slot, source)
    }

    @JvmStatic
    fun releaseCartSlot(slot: ModelSlotRenderData?) {
        if (Main.CART_OBSERVER_SUPPORTED) CartObserverRender.release(slot)
        if (Main.CART_TRANSITION_SUPPORTED) CartImpactPose.release(slot)
        if (Main.CART_RENDER_SUPPORTED) CartShoppingTurn.release(slot)
    }

    @JvmStatic
    fun shoppingWorldAtlas(params: Any?, item: InventoryItem?, script: ModelScript?) {
        if (
            Main.CART_TRANSITION_SUPPORTED &&
                item != null &&
                "SaucedCarts.ShoppingCart".equals(item.getFullType())
        ) {
            val transform = Accessor.tryGet<Matrix4f>(params, "transform", null)
            if (transform != null && script != null)
                CartWorldSupport.apply(
                    item.getFullType(),
                    transform,
                    script.scale * item.worldScale,
                )
        }
    }

    @JvmStatic
    fun worldScale(renderer: ItemModelRenderer?, item: InventoryItem?, script: ModelScript?) {
        if (
            Main.CART_TRANSITION_SUPPORTED &&
                item != null &&
                "SaucedCarts.ShoppingCart".equals(item.getFullType())
        ) {
            val transform = Accessor.tryGet<Matrix4f>(renderer, "transform", null)
            if (transform != null && script != null) {
                CartWorldSupport.applyDirect(
                    item.getFullType(),
                    transform,
                    script.scale * item.worldScale,
                )
                if (Main.CART_WHEEL_SUPPORTED) CartWheelWorld.snapshot(renderer, item, transform)
            }
        }
        if (Main.CART_TRANSITION_SUPPORTED && CartTransition.wheelbarrow(item)) {
            val transform = Accessor.tryGet<Matrix4f>(renderer, "transform", null)
            if (transform != null) {
                transform.scale(.85f)
                if (
                    script != null &&
                        item!!.getWorldItem() != null &&
                        item.getWorldItem().getItem() === item
                )
                    CartWorldSupport.apply(
                        item.getFullType(),
                        transform,
                        script.scale * item.worldScale,
                    )
                if (Main.CART_WHEEL_SUPPORTED) CartWheelWorld.snapshot(renderer, item, transform)
            }
        }
    }

    @JvmStatic
    fun hideWorldModel(renderer: ItemModelRenderer?, item: InventoryItem?): Boolean {
        val hidden = Main.CART_TRANSITION_SUPPORTED && CartTransition.hidden(item)
        if (hidden) renderer!!.reset()
        return hidden
    }

    @JvmStatic
    fun worldModelReady(
        renderer: ItemModelRenderer?,
        item: InventoryItem?,
        result: ItemModelRenderer.RenderStatus?,
    ) {
        if (Main.CART_TRANSITION_SUPPORTED) {
            if (result === ItemModelRenderer.RenderStatus.Ready)
                CartEmergencyDrop.render(renderer, item)
            else CartEmergencyDrop.clear(renderer)
        }
        if (Main.CART_WHEEL_SUPPORTED && Main.CART_TRANSITION_SUPPORTED) {
            if (result === ItemModelRenderer.RenderStatus.Ready) CartWheelWorld.ready(renderer)
            else CartWheelWorld.clear(renderer)
        }
    }

    @JvmStatic
    fun resetWorldModel(renderer: ItemModelRenderer?) {
        if (Main.CART_TRANSITION_SUPPORTED) CartEmergencyDrop.clear(renderer)
        if (Main.CART_WHEEL_SUPPORTED && Main.CART_TRANSITION_SUPPORTED)
            CartWheelWorld.clear(renderer)
    }

    @JvmStatic
    fun hideWorldOutline(obj: IsoObject?): Boolean {
        // The custom 3D cart supplies its own tint; the separate outline can flash its inventory
        // icon.
        if (!Main.CART_TRANSITION_SUPPORTED) return false
        val world = obj as? IsoWorldInventoryObject ?: return false
        return CartTransition.hidden(world.getItem()) ||
            CartTransition.supported(world.getItem()) &&
                zombie.core.Core.getInstance().isOption3DGroundItem()
    }

    @JvmStatic
    fun mediaRestart(data: DeviceData?) {
        // A successful restart must cancel the old stop tail before it silently stops playback
        // again.
        if (
            GameServer.server &&
                Main.MEDIA_SUPPORTED &&
                data!!.isPlayingMedia() &&
                !Accessor.trySet(data, "isStoppingMedia", false)
        )
            System.err.println("[PZToolkitJavaPatches] Cannot clear media stop state")
    }

    @JvmStatic
    fun zombieSpeedDecode(ai: NetworkZombieAI?, packet: ZombiePacket?) {
        if (GameClient.client && Main.ZOMBIE_SUPPORTED && ai!!.zombie.isRemoteZombie()) {
            // Sender and initial-spawn decoder use thousandths; update decoder omitted the scale.
            ai.zombie.setSpeedMod(packet!!.speedMod / 1000.0f)
        }
    }

    @JvmStatic
    fun vehicleRecovery(interpolation: VehicleInterpolation?) {
        // Called only when the buffer is empty. The new seed contains the current displayed pose.
        if (GameClient.client && Main.VEHICLE_SUPPORTED) interpolation!!.clearLast()
    }
}
