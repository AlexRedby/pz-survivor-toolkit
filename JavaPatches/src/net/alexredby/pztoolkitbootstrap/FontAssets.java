package net.alexredby.pztoolkitbootstrap;

import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.HexFormat;
import zombie.GameWindow;
import zombie.ZomboidFileSystem;
import zombie.fileSystem.FileSystem;
import zombie.fileSystem.TexturePackDevice;

public final class FontAssets {
    public static final boolean SUPPORTED = supports("zombie/core/textures/Texture.class",
        "33182d8ecb605dbbc0c0b7d7463074bfb8667abce6ffb5ed8e3e0b24e9b94958")
        && supports("zombie/core/fonts/AngelCodeFont.class",
            "27fdd562f80f360315b7a4567d7d91df5cef1be62971a5ea8d4093a8b28c448a")
        && supports("zombie/GameWindow.class",
            "96b23027e1959d92a71ab8cc6e5510a1746664b9453030c0a8461264ae0bd336")
        && supports("zombie/fileSystem/FileSystemImpl.class",
            "a270fffe2e1b907217d05fd4669a57caeebb31fa378403a50ef818f8b44b75bd");

    private FontAssets() { }

    private static boolean supports(String resource, String expected) {
        try (var stream = FontAssets.class.getClassLoader().getResourceAsStream(resource)) {
            return stream != null && expected.equals(HexFormat.of().formatHex(
                MessageDigest.getInstance("SHA-256").digest(stream.readAllBytes())));
        } catch (Exception error) {
            return false;
        }
    }

    private static void beforeFonts() {
        if (GameWindow.fileSystem == null || GameWindow.texturePackTextures.containsKey("mainfont_0")
            && GameWindow.texturePackTextures.containsKey("mainfont2_0")) return;
        if (Files.isRegularFile(Path.of(ZomboidFileSystem.instance.getString("media/mainfont_0.png")))
            || Files.isRegularFile(Path.of(ZomboidFileSystem.instance.getString("media/mainfont2_0.png")))) return;
        if (!matches("media/mainfont.fnt", "de5192f3338de13bfc59bb095561617a7f963bea0727842c7280aa2935827dd5")
            || !matches("media/mainfont2.fnt", "c3a1f68e8c28e334947e4fb0c7f08eb96553b8db37618fbb2563fe4c081ef6c4")
            || !matches("media/texturepacks/UI.pack", "5602977888d065a4d73e3aa8a0ff97e78ab2dc69941ff7ea4ba9b339fba32e8d")) return;
        // Initial fonts precede initShared; LoadTexturePack itself draws text and would recurse.
        var entries = new FileSystem.TexturePackTextures();
        if (GameWindow.fileSystem.getTexturePackDevice("UI") == null) {
            GameWindow.fileSystem.mountTexturePack("UI", entries, 2);
        } else {
            // Mod-pack lookup rebuilding clears these entries before the second font initialization.
            try {
                new TexturePackDevice("UI", 2).getSubTextureInfo(entries);
            } catch (java.io.IOException error) {
                return;
            }
        }
        for (String name : new String[]{"mainfont_0", "mainfont2_0"}) {
            var texture = entries.get(name);
            if (texture != null) GameWindow.texturePackTextures.putIfAbsent(name, texture);
        }
    }

    public static String pageName(String name, boolean supported) {
        if (!supported || name == null) return name;
        if (name.endsWith("mainfont_0.png") || name.endsWith("mainfont2_0.png")) {
            for (String relative : new String[]{"media/mainfont_0.png", "media/mainfont2_0.png"}) {
                if (nativePath(name, relative)
                    && !Files.isRegularFile(Path.of(ZomboidFileSystem.instance.getString(relative)))) {
                    beforeFonts();
                    break;
                }
            }
            return name;
        }
        if (!name.endsWith("zomboidDialogue.bmfc_0.png")) return name;
        String original = ZomboidFileSystem.instance.getString("media/fonts/zomboidDialogue.bmfc_0.png");
        if (!nativePath(name, original) || Files.isRegularFile(Path.of(original))
            || !matches("media/fonts/zomboidDialogue.fnt", "88e77f8683e2b8599c6e4cd9ed29beb3852e8e947c3d7f8ca501bcfa0e5dcd20")) return name;
        String corrected = ZomboidFileSystem.instance.getString("media/fonts/zomboidDialogue_0.png");
        return Files.isRegularFile(Path.of(corrected)) ? corrected : name;
    }

    private static boolean nativePath(String name, String relative) {
        String normalized = name.replace('\\', '/');
        return normalized.equals(relative.replace('\\', '/'))
            || normalized.equals(Path.of(relative).toAbsolutePath().normalize().toString().replace('\\', '/'));
    }

    private static boolean matches(String relative, String expected) {
        try (var stream = Files.newInputStream(Path.of(ZomboidFileSystem.instance.getString(relative)))) {
            var digest = MessageDigest.getInstance("SHA-256");
            try (var input = new java.security.DigestInputStream(stream, digest)) {
                input.transferTo(java.io.OutputStream.nullOutputStream());
            }
            return expected.equals(HexFormat.of().formatHex(digest.digest()));
        } catch (Exception error) {
            return false;
        }
    }
}
