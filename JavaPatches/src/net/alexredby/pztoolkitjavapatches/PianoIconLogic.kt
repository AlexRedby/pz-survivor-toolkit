package net.alexredby.pztoolkitjavapatches

import java.lang.reflect.Field
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.Collections
import java.util.HexFormat
import java.util.WeakHashMap
import zombie.core.textures.Texture
import zombie.entity.ComponentType
import zombie.scripting.ScriptParser
import zombie.scripting.entity.GameEntityScript
import zombie.scripting.entity.components.crafting.CraftRecipe
import zombie.scripting.entity.components.crafting.CraftRecipeComponentScript
import zombie.scripting.entity.components.spriteconfig.SpriteConfigScript

object PianoIconLogic {
    @JvmField
    val SUPPORTED =
        BytecodeSupport.supports(
            "zombie/scripting/entity/GameEntityScript.class",
            "46f84e8c06283571c1ec1dd9f059851c5c295ab3dd24e17f3859ab5594c31a8b",
        ) &&
            BytecodeSupport.supports(
                "zombie/scripting/entity/components/crafting/CraftRecipeComponentScript.class",
                "3d1678dc0dd7cee3bd388fd25e1645fefbf6d06e10e21cb3ba7f3a9141ec319f",
            ) &&
            BytecodeSupport.supports(
                "zombie/scripting/entity/components/crafting/CraftRecipe.class",
                "b08342a558670fa4237b16e173159aeb07a7e30f4e728986875faab3335611ba",
            ) &&
            BytecodeSupport.supports(
                "zombie/scripting/entity/components/spriteconfig/SpriteConfigScript.class",
                "fe1547c52c9da4dfa426e61b1b217d0624947db18c44a1144d341332e0b0ca19",
            ) &&
            BytecodeSupport.supports(
                "zombie/scripting/ScriptParser.class",
                "5f33328e2551fd40797697c15a9381b770fb547ac027f199e7dfc9172ac78f87",
            ) &&
            BytecodeSupport.supports(
                "zombie/core/textures/Texture.class",
                "33182d8ecb605dbbc0c0b7d7463074bfb8667abce6ffb5ed8e3e0b24e9b94958",
            )

    const val TILE = "recreational_01_28"
    private val nativeRecipes =
        Collections.synchronizedMap(WeakHashMap<CraftRecipeComponentScript?, State>())

    // Checking support must not resolve game classes before the startup preloads.
    private object IconField {
        val value: Field? = iconField()
    }

    private class State {
        val loader: Thread = Thread.currentThread()
        var corrected = false
    }

    @JvmStatic
    fun prepare() {
        if (SUPPORTED) {
            GameEntityScript::class.java.name
            CraftRecipeComponentScript::class.java.name
            CraftRecipe::class.java.name
        }
    }

    private fun iconField(): Field? =
        try {
            CraftRecipe::class.java.getDeclaredField("iconName").apply { isAccessible = true }
        } catch (error: ReflectiveOperationException) {
            null
        } catch (error: RuntimeException) {
            null
        }

    @JvmStatic
    fun loaded(entity: GameEntityScript?, body: String?, supported: Boolean) {
        nativeRecipes.keys.removeIf { component ->
            (component ?: throw NullPointerException()).parent === entity
        }
        if (
            !supported ||
                entity == null ||
                body == null ||
                entity.moduleName != "Base" ||
                entity.name != "Piano" ||
                entity.modID != "pz-vanilla"
        )
            return
        val parsed = ScriptParser.parse(body)
        val block = parsed.getBlock("entity", "Piano")
        if (parsed.children.size != 1 || block == null) return
        val canonical = StringBuilder()
        block.prettyPrint(0, canonical)
        // Only the complete shipped B42.21 entity, including its recipe and all four faces.
        val hash =
            HexFormat.of()
                .formatHex(
                    MessageDigest.getInstance("SHA-256")
                        .digest(
                            canonical.toString().toByteArray(StandardCharsets.UTF_8),
                        ),
                )
        if (hash != "f6c9951020208becfe1f41c13baabc21c93da0bb7d7cbc8bf1e3766ee3635854") return
        val recipe =
            entity.getComponentScriptFor<CraftRecipeComponentScript>(ComponentType.CraftRecipe)
        if (recipe != null && recipe.craftRecipe.iconName == null) nativeRecipes[recipe] = State()
    }

    private fun eligible(component: CraftRecipeComponentScript?, supported: Boolean): State? {
        val state = nativeRecipes[component]
        if (
            !supported ||
                component == null ||
                state == null ||
                state.loader !== Thread.currentThread()
        )
            return null
        val entity = component.parent as? GameEntityScript ?: return null
        if (
            entity.moduleName != "Base" ||
                entity.name != "Piano" ||
                entity.modID != "pz-vanilla" ||
                entity.componentScripts.size != 2 ||
                entity.getComponentScriptFor<CraftRecipeComponentScript>(
                    ComponentType.CraftRecipe,
                ) !== component ||
                entity.containsComponent(ComponentType.UiConfig)
        )
            return null
        val recipe = component.craftRecipe
        if (recipe.name != "Piano") return null
        val sprites = entity.getComponentScriptFor<SpriteConfigScript>(ComponentType.SpriteConfig)
        if (sprites == null || sprites.allTileNames.isEmpty() || TILE != sprites.allTileNames[0])
            return null
        return state
    }

    @JvmStatic
    fun headless(component: CraftRecipeComponentScript?, supported: Boolean): Boolean {
        if (!zombie.network.GameServer.server || zombie.network.ServerGUI.isCreated()) return false
        val state = eligible(component, supported)
        return state != null &&
            !state.corrected &&
            (component ?: throw NullPointerException()).craftRecipe.iconName == null &&
            component.craftRecipe.iconTexture == null
    }

    @JvmStatic
    fun resolve(component: CraftRecipeComponentScript?, supported: Boolean): Texture? {
        val state = eligible(component, supported)
        if (state == null || IconField.value == null) return null
        val recipe = (component ?: throw NullPointerException()).craftRecipe
        if (if (state.corrected) TILE != recipe.iconName else recipe.iconName != null) return null
        val texture = Texture.getSharedTexture(TILE)
        if (
            texture == null ||
                texture.isFailure ||
                texture.isDestroyed ||
                texture.width <= 0 ||
                texture.height <= 0 ||
                recipe.iconTexture != null && recipe.iconTexture !== texture
        )
            return null
        if (!state.corrected) {
            val translation = recipe.translationName
            // Native OnScriptsLoaded prepends Item_; apply the missing world-tile metadata after
            // that stage.
            recipe.Load(
                recipe.name,
                ScriptParser.parse("component CraftRecipe { Icon = $TILE, }")
                    .getBlock("component", "CraftRecipe"),
            )
            recipe.overrideTranslationName(translation)
            recipe.overrideIconTexture(texture)
            state.corrected = true
            println("[PZToolkitJavaPatches] Piano recipe icon corrected: $TILE")
        }
        return recipe.iconTexture
    }

    @JvmStatic
    fun beginScripts(recipe: CraftRecipe?, supported: Boolean): Texture? {
        if (!supported) return null
        val field = IconField.value ?: return null
        if (recipe == null || TILE != recipe.iconName) return null
        synchronized(nativeRecipes) {
            for ((component, state) in nativeRecipes) {
                if (
                    !state.corrected ||
                        (component ?: throw NullPointerException()).craftRecipe !== recipe
                )
                    continue
                val texture = resolve(component, true) ?: return null
                // This native stage calls no Lua/external callbacks; keep its input/prop validation
                // intact.
                field.set(recipe, null)
                return texture
            }
        }
        return null
    }

    @JvmStatic
    fun endScripts(recipe: CraftRecipe?, texture: Texture?) {
        if (texture == null) return
        val field = IconField.value ?: throw NullPointerException()
        field.set(recipe, TILE)
        (recipe ?: throw NullPointerException()).overrideIconTexture(texture)
    }
}
