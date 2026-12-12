-- Handcraft edit refusal is independent of the reviewed evolved producer.
if not NativeActionRoot or not ((NativeCookCraftPanelSourcePath and NativeNeatCraftPanelSourcePath)or NativeWishlistWorkshopRoot) then
    if TestCoverage then TestCoverage('refusal-boundary','skipped','Current crafting-provider refusal requires native and Workshop sources.')end
    return
end
TestProjectCookBalanceFixtureOnly=true
local setup=assert(loadfile(ProjectRoot..'/tests/test_project_cook_balance.lua'))()
TestProjectCookBalanceFixtureOnly=nil
NC_CraftActionPanel,PJCK_EvoPanel=nil,nil
local compat=setup(nil,true,true)
assert(not compat.verifySources('Neat_Crafting'),'current Neat producer unexpectedly matches the legacy audited contract')
assert(not compat.isInstalled('Neat_Crafting') and not compat.isInstalled('Neat_Crafting_Progressive')
    and NC_CraftActionPanel==nil, 'the Neat panel alone cannot qualify progressive transfers')
assert(compat.verifySources('Project_Cook')and compat.isInstalled('Project_Cook')and PJCK_EvoPanel,
    'reviewed evolved source was coupled to the refused handcraft provider')
assert(compat.isInstalled('Project_Cook_Balance')and PJCK_CraftActionPanel,
    'refusing handcraft edits disabled the independently proven completion repair')
assert(not compat.isCraftOwner('NC_CraftActionPanel',{}, {})
    and not compat.isCraftOwner('PJCK_CraftActionPanel',{}, {}),
    'balance-only or unknown provider acquired a handcraft edit contract')
print('PASS panel-only Neat refusal and independent Project Cook evolved and balance contracts')
if TestCoverage then TestCoverage('refusal-boundary','passed','Panel-only Neat remains protected. Project Cook qualification is independent.')end
