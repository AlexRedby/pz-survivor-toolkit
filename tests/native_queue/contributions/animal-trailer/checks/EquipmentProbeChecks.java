import java.lang.reflect.Field;
import sun.misc.Unsafe;
import net.alexredby.animalhandsrace.Main;
import zombie.characters.IsoPlayer;
import zombie.characters.animals.IsoAnimal;
import zombie.inventory.InventoryItem;
import zombie.network.fields.character.AnimalID;
import zombie.network.fields.vehicle.VehicleID;
import zombie.network.packets.EquipPacket;
import zombie.network.packets.character.AnimalCommandPacket;
import zombie.vehicles.BaseVehicle;

/** Isolated native field/copy checks, never a socket, decoder replay or gameplay claim. */
public final class EquipmentProbeChecks {
    static void require(boolean value, String reason) { if (!value) throw new AssertionError(reason); }
    public static void main(String[] args) throws Exception {
        Field unsafeField = Unsafe.class.getDeclaredField("theUnsafe");
        unsafeField.setAccessible(true);
        Unsafe unsafe = (Unsafe)unsafeField.get(null);
        IsoPlayer player = (IsoPlayer)unsafe.allocateInstance(IsoPlayer.class);
        IsoAnimal animal = (IsoAnimal)unsafe.allocateInstance(IsoAnimal.class);
        BaseVehicle vehicle = (BaseVehicle)unsafe.allocateInstance(BaseVehicle.class);
        InventoryItem item = (InventoryItem)unsafe.allocateInstance(InventoryItem.class);
        EquipPacket equipment = new EquipPacket();
        Main.playerField(equipment).setPlayer(player);
        Main.playerField(equipment).setId((short)73);
        require(Main.player(equipment) == player, "native equipment ConnectionPlayer must resolve exact player");
        AnimalCommandPacket decoded = new AnimalCommandPacket();
        decoded.type = AnimalCommandPacket.Type.RemoveAndGrabAnimalFromTrailer;
        Main.playerField(decoded).copy(Main.playerField(equipment));
        Main.field(decoded, "animalId", AnimalID.class).set(animal);
        Main.field(decoded, "animalId", AnimalID.class).setID((short)84);
        Main.field(decoded, "vehicleId", VehicleID.class).set(vehicle);
        Main.field(decoded, "vehicleId", VehicleID.class).setID((short)95);
        decoded.item = item; decoded.flags = 7; decoded.x = 11; decoded.y = 12; decoded.z = 1;
        AnimalCommandPacket retained = Main.retainedCopy(decoded);
        require(retained != decoded, "packet singleton must not be retained");
        require(Main.playerField(retained) != Main.playerField(decoded), "player fields must not alias");
        require(Main.playerField(retained).getPlayer() == player && Main.playerField(retained).getId() == 73,
                "decoded online ID must survive copy without local-index re-encoding");
        Main.playerField(decoded).setPlayer(null); Main.playerField(decoded).setId((short)-1);
        Main.field(decoded, "animalId", AnimalID.class).setID((short)-1);
        Main.field(decoded, "vehicleId", VehicleID.class).set(null);
        decoded.item = null; decoded.flags = 0; decoded.x = decoded.y = decoded.z = 0;
        require(Main.playerField(retained).getPlayer() == player && Main.playerField(retained).getId() == 73,
                "singleton reuse must not overwrite retained player");
        require(Main.field(retained, "animalId", AnimalID.class).getAnimal() == animal
                && Main.field(retained, "animalId", AnimalID.class).getID() == 84,
                "retained animal must preserve exact native identity");
        require(Main.field(retained, "vehicleId", VehicleID.class).getVehicle() == vehicle
                && Main.field(retained, "vehicleId", VehicleID.class).getID() == 95,
                "retained vehicle must preserve exact native identity");
        require(retained.item == item && retained.flags == 7 && retained.x == 11 && retained.y == 12 && retained.z == 1,
                "grant fields changed during singleton reuse");
        try { Main.field(equipment, "player", AnimalID.class); throw new AssertionError("wrong type accepted"); }
        catch (IllegalStateException expected) { require(expected.getMessage().contains("ConnectionPlayer"), "diagnostic lost actual type"); }
        require(Main.reset().equals("clean"), "initial reset");
        Main.pending = retained;
        require(Main.reset().startsWith("FAIL") && Main.pending == retained, "reset must preserve pending grant");
        Main.pending = null; Main.armed = true;
        require(Main.reset().startsWith("FAIL"), "armed reset must fail");
        Main.armed = false;
        require(Main.reset().equals("clean"), "clean reset");
        System.out.println("ANIMAL_EQUIPMENT_PROBE_CHECKS_PASS nativeConnectionPlayer=true retainedIdentity=true singletonReuse=true resetGuards=true");
    }
}
