package net.alexredby.pztoolkitjavapatches;

import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.scripting.entity.components.crafting.CraftRecipe;

/** Inspect callback metadata without executing a recipe or creating an item. */
public final class RecipeItemProperties {
    static final boolean SUPPORTED = BytecodeSupport.supports(
        "zombie/scripting/entity/components/crafting/CraftRecipe.class",
        "b08342a558670fa4237b16e173159aeb07a7e30f4e728986875faab3335611ba");

    @LuaMethod(name="toolkitRecipeHasItemTest", global=true)
    public static Boolean hasItemTest(CraftRecipe recipe) {
        return read(recipe, SUPPORTED);
    }

    static Boolean read(CraftRecipe recipe, boolean supported) {
        return supported && recipe != null ? Boolean.valueOf(recipe.hasLuaCall(CraftRecipe.LuaCall.OnTest)) : null;
    }

    @LuaMethod(name="toolkitRecipeOnCreate", global=true)
    public static String onCreate(CraftRecipe recipe) {
        return readOnCreate(recipe, SUPPORTED);
    }

    static String readOnCreate(CraftRecipe recipe, boolean supported) {
        return supported && recipe != null ? recipe.getLuaCallString(CraftRecipe.LuaCall.OnCreate) : null;
    }

    private RecipeItemProperties() {}
}
