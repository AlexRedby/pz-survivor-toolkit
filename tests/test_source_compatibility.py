"""Read-only production source-proof checks and external cart-repair behavior."""
from contextlib import redirect_stdout
from hashlib import sha256
import io
import json
import re
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from lupa.lua51 import LuaRuntime

from tools import check_source_compatibility as compatibility
from tools.mod_integrations import REVIEWED_INPUTS

PROJECT = Path(__file__).resolve().parents[1]
OPERATIONS = next(spec for spec in REVIEWED_INPUTS
                  if spec.feature == 'grooming' and spec.path.endswith('/ActionQueueOperations.lua'))
CART_REPAIR = next(spec for spec in REVIEWED_INPUTS if spec.feature == 'cart-repair')
PROOF = PROJECT / 'PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/SourceProof.lua'


class ProductionQueueApprovals(unittest.TestCase):
    def test_controller_change_selects_current_lifecycle_clothing_and_policy_approvals(self):
        chain = [f'media/lua/client/PZSurvivorToolkit/ActionQueue{part}.lua'
                 for part in ('', 'Lifecycle', 'Clothing', 'Policy')]
        prefix = 'PZSurvivorToolkit/42/'
        output = io.StringIO()
        with redirect_stdout(output):
            code = compatibility.main(['--changed', prefix + chain[0], '--json'])
        rows = json.loads(output.getvalue())['inputs']
        self.assertEqual(0, code, rows)
        self.assertEqual(chain[:-1], [row['input'] for row in rows])
        self.assertEqual([[prefix + path] for path in chain[1:]],
                         [row['consumers'] for row in rows])
        self.assertEqual([('begin', 'matched'), ('stop', 'matched')],
                         [(callback['name'], callback['status']) for callback in rows[0]['callbacks']])

    def test_local_approvals_and_test_paths_match_the_repository(self):
        for spec in REVIEWED_INPUTS:
            if spec.mod != 'PZSurvivorToolkit':
                continue
            with self.subTest(source=spec.path, consumer=spec.consumer):
                row = compatibility.check_input(spec, PROJECT)
                self.assertEqual('matched', row['status'], row)
                for test in spec.tests:
                    self.assertTrue((PROJECT / 'tests' / test).is_file(), test)

    def test_compiler_approvals_match_exact_current_lua_sources(self):
        compiler_source = PROJECT / 'JavaPatches/src/net/alexredby/pztoolkitjavapatches/QueueBindingCompiler.kt'
        compiler = compiler_source.read_text(encoding='utf-8')
        lua = PROJECT / 'PZSurvivorToolkit/42/media/lua'
        for pin, relative in (
            ('POLICY_SHA', 'client/PZSurvivorToolkit/ActionQueuePolicy.lua'),
            ('PROOF_SHA', 'shared/PZSurvivorToolkit/SourceProof.lua'),
            ('COMPAT_SHA', 'client/PZSurvivorToolkit/ActionQueueCompat.lua'),
            ('CARTS_SHA', 'client/PZSurvivorToolkit/ActionQueueCarts.lua'),
        ):
            with self.subTest(source=relative):
                # The runtime hashes the UTF-8 input as read, including line endings.
                actual = sha256((lua / relative).read_bytes()).hexdigest()
                approved = re.findall(rf'(?m)^[ \t]*private const val {pin}\s*=\s*"([0-9a-f]{{64}})"', compiler)
                self.assertEqual([actual], approved, f'Review {pin} in QueueBindingCompiler.kt')


def lua_checksum(lines, adler, limit=2000000):
    lua = LuaRuntime(unpack_returned_tuples=True)
    proof = lua.execute(PROOF.read_text())
    reader = lua.eval('function(lines) local i=0; return {readLine=function() i=i+1; return lines[i] end} end')(lua.table_from(lines))
    return proof.checksum(reader, adler, limit)


class SourceChecksum(unittest.TestCase):
    def test_java_line_delimiters_and_eof(self):
        cases = [('', []), ('A', ['A']), ('A\n', ['A']), ('A\r', ['A']), ('A\r\n', ['A']),
                 ('A\rB\r\nC\n\n', ['A', 'B', 'C', '']), ('\r\n', ['']),
                 ('A\u0085B\u2028C\u2029D\vE\f', ['A\u0085B\u2028C\u2029D\vE\f'])]
        for text, lines in cases:
            with self.subTest(text=text):
                self.assertEqual(lines, compatibility.reader_lines(text))
                for adler in (True, False):
                    self.assertEqual(lua_checksum(lines, adler), compatibility.source_checksum(text, adler))

    def test_utf16_and_limits_match_production(self):
        for text, expected_djb, expected_adler in [('', 5381, 1), ('ASCII', 2776777944, 95289716),
                                                  ('A洗😀é', 3486596461, 541533351)]:
            for adler, expected in ((True, expected_adler), (False, expected_djb)):
                self.assertEqual(expected, lua_checksum([text] if text else [], adler))
                self.assertEqual(expected, compatibility.source_checksum(text, adler))
        for text, units in [('A', 2), ('😀', 3), ('', 0), ('\n', 1), ('A\nB', 4)]:
            lines = compatibility.reader_lines(text)
            for limit in (0, units, max(0, units - 1)):
                for adler in (True, False):
                    self.assertEqual(lua_checksum(lines, adler, limit), compatibility.source_checksum(text, adler, limit))
        self.assertIsNone(compatibility.source_checksum('A' * 2000000))


class SourceCompatibility(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.consumer = self.write(OPERATIONS.consumer, (PROJECT / OPERATIONS.consumer).read_text())
        self.input = self.write('PZSurvivorToolkit/42/' + OPERATIONS.path,
                                (PROJECT / 'PZSurvivorToolkit/42' / OPERATIONS.path).read_text())

    def write(self, relative, text):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def approve(self, spec, text):
        consumer = self.root / spec.consumer
        source = consumer.read_text()
        old = compatibility.approved(compatibility.without_comments(source), spec.approval)
        consumer.write_text(source.replace(str(old), str(compatibility.source_checksum(text))))

    def test_original_a5131da0_reports_grooming_mismatch(self):
        # Read the original pair, never the parent's repaired current consumer.
        for relative in (OPERATIONS.consumer, 'PZSurvivorToolkit/42/' + OPERATIONS.path):
            result = subprocess.run(['git', 'show', 'a5131da0:' + relative], cwd=PROJECT, capture_output=True)
            if result.returncode:
                self.skipTest('Original a5131da0 sources are unavailable in this checkout')
            self.write(relative, result.stdout.decode('utf-8'))
        before = self.consumer.read_bytes()
        row = compatibility.check_input(OPERATIONS, self.root)
        self.assertEqual('changed', row['status'])
        self.assertEqual(291891945, row['expected'])
        self.assertEqual(1917338592, row['actual'])
        self.assertEqual('grooming', row['feature'])
        self.assertIn(OPERATIONS.consumer, row['consumers'])
        self.assertEqual(list(OPERATIONS.tests), row['tests'])
        self.assertTrue(all(item['status'] == 'matched' for item in row['callbacks']))
        self.assertEqual(before, self.consumer.read_bytes(), 'checker must never update approved values')

    def test_matching_changed_and_missing_are_distinct(self):
        self.approve(OPERATIONS, self.input.read_text())
        row = compatibility.check_input(OPERATIONS, self.root)
        self.assertEqual('matched', row['status'])
        self.assertEqual(lua_checksum(compatibility.reader_lines(self.input.read_text()), True), row['actual'])
        self.input.write_text(self.input.read_text() + '-- changed\n')
        self.assertEqual('changed', compatibility.check_input(OPERATIONS, self.root)['status'])
        self.input.unlink()
        row = compatibility.check_input(OPERATIONS, self.root)
        self.assertEqual('missing', row['status'])
        self.assertNotIn('actual', row)
        self.assertEqual('grooming', row['feature'])

    def test_callback_line_change_is_reported_even_with_new_approved_checksum(self):
        text = '\n' + self.input.read_text()
        self.input.write_text(text)
        self.approve(OPERATIONS, text)
        row = compatibility.check_input(OPERATIONS, self.root)
        self.assertEqual(row['expected'], row['actual'])
        self.assertEqual('changed', row['status'])
        self.assertEqual([126, 393], [item['actual'] for item in row['callbacks']])
        self.assertTrue(all(item['status'] == 'changed' for item in row['callbacks']))

    def test_missing_or_ambiguous_callback_approval_cannot_pass(self):
        source = self.consumer.read_text()
        for changed in (source.replace('firstLine(run)~=125', 'firstLine(run)~=unknown'),
                        source + '\nif firstLine(run)~=125 then return end\n'):
            self.consumer.write_text(changed)
            self.assertEqual('invalid-approval', compatibility.check_input(OPERATIONS, self.root)['status'])

    def test_comments_do_not_become_production_approvals(self):
        source = self.consumer.read_text()
        approval = next(re.finditer(OPERATIONS.approval, source))[0]
        self.consumer.write_text(source + '\n-- ' + approval + '\n--[=[\n' + approval + '\n]=]\n')
        self.approve(OPERATIONS, self.input.read_text())
        self.assertEqual('matched', compatibility.check_input(OPERATIONS, self.root)['status'])
        self.consumer.write_text('--[=[\n' + approval + '\n]=]\n')
        self.assertEqual('invalid-approval', compatibility.check_input(OPERATIONS, self.root)['status'])

    def test_strings_cannot_supply_a_missing_production_approval(self):
        source = self.consumer.read_text()
        approval = next(re.finditer(OPERATIONS.approval, source))[0]
        for fake in ('local fake="' + approval + '"\n', 'local fake=[=[' + approval + ']=]\n'):
            self.consumer.write_text(fake)
            self.assertEqual('invalid-approval', compatibility.check_input(OPERATIONS, self.root)['status'])

    def test_changed_production_algorithm_cannot_match_an_old_table_pin(self):
        spec = next(item for item in REVIEWED_INPUTS if item.mod == 'game' and item.feature == 'grooming')
        self.consumer.write_text(self.consumer.read_text().replace('matches(entry[1],entry[2],nil,true)',
                                                                  'matches(entry[1],entry[2],nil,false)'))
        row = compatibility.check_input(spec, self.root)
        self.assertEqual('invalid-approval', row['status'])
        self.assertIn('algorithm', row['reason'])

    def test_missing_consumer_and_bad_utf8_are_not_changes(self):
        self.input.write_bytes(b'\xff')
        self.assertEqual('unreadable', compatibility.check_input(OPERATIONS, self.root)['status'])
        self.consumer.unlink()
        self.assertEqual('missing', compatibility.check_input(OPERATIONS, self.root)['status'])

    def test_external_cart_repair_uses_effective_layer_and_focused_checks(self):
        consumer = self.write(CART_REPAIR.consumer, (PROJECT / CART_REPAIR.consumer).read_text())
        root = self.root / 'Carts'
        self.write('Carts/common/' + CART_REPAIR.path, 'approved common\n')
        self.write('Carts/42.24/' + CART_REPAIR.path, 'future input\n')
        current = self.write('Carts/42.23/' + CART_REPAIR.path, 'approved current\n')
        self.approve(CART_REPAIR, current.read_text())
        row = compatibility.check_input(CART_REPAIR, self.root, {'SaucedCarts': root})
        self.assertEqual('matched', row['status'])
        self.assertEqual('cart-repair', row['feature'])
        self.assertEqual([CART_REPAIR.consumer], row['consumers'])
        self.assertEqual(['tests.test_source_compatibility.CartRepairHook'], row['tests'])
        self.assertEqual('missing', compatibility.check_input(CART_REPAIR, self.root)['status'])
        current.unlink()
        self.assertEqual('changed', compatibility.check_input(CART_REPAIR, self.root, {'SaucedCarts': root})['status'])
        self.approve(CART_REPAIR, 'approved common\n')
        self.assertEqual('matched', compatibility.check_input(CART_REPAIR, self.root, {'SaucedCarts': root})['status'])
        self.assertTrue(consumer.is_file())

    def cli(self, *args):
        output = io.StringIO()
        with redirect_stdout(output):
            code = compatibility.main(['--project', str(self.root), '--json', *args])
        return code, json.loads(output.getvalue())

    def test_cli_selects_affected_consumers_and_suggests_focused_tests(self):
        self.approve(OPERATIONS, self.input.read_text())
        code, report = self.cli('--changed', 'PZSurvivorToolkit/42/' + OPERATIONS.path)
        self.assertEqual(0, code)
        self.assertEqual('passed', report['status'])
        self.assertEqual([OPERATIONS.path], [row['input'] for row in report['inputs']])
        self.assertIn('--test test_action_queue_razor_producer', report['commands'][0])
        self.assertIn('--test test_action_queue_razor_restoration', report['commands'][0])
        self.input.unlink()
        code, report = self.cli('--input', OPERATIONS.mod + ':' + OPERATIONS.path)
        self.assertEqual(1, code)
        self.assertEqual('missing', report['inputs'][0]['status'])
        code, report = self.cli('--feature', 'cart-repair', '--list')
        self.assertEqual(0, code)
        self.assertIn('tests.test_source_compatibility.CartRepairHook', report['commands'][0])

    def test_milking_checks_its_own_and_shared_installed_sources(self):
        specs = [spec for spec in REVIEWED_INPUTS if spec.feature == 'animal-stops']
        installer = specs[0].consumer
        self.write(installer, (PROJECT / installer).read_text())
        for spec in specs:
            text = spec.path + '\n'
            self.write('game/' + spec.path, text)
            self.approve(spec, text)
        game = str(self.root / 'game')
        code, report = self.cli('--changed', installer, '--game', game)
        self.assertEqual(0, code, report)
        self.assertEqual({'ISBaseTimedAction.lua', 'ISPetAnimal.lua', 'ISMilkAnimal.lua'},
                         {Path(row['input']).name for row in report['inputs']})
        self.assertIn('--test test_action_queue_animal_stops', report['commands'][0])
        milk = next(spec for spec in specs if spec.path.endswith('/ISMilkAnimal.lua'))
        self.write('game/' + milk.path, 'changed')
        observer = str(Path(installer).with_name('ActionQueueMilking.lua'))
        code, report = self.cli('--changed', observer, '--game', game)
        self.assertNotEqual(0, code)
        self.assertEqual({'ISBaseTimedAction.lua': 'matched', 'ISMilkAnimal.lua': 'changed'},
                         {Path(row['input']).name: row['status'] for row in report['inputs']})

    def test_observers_require_the_first_statement_even_after_checksum_review(self):
        for module, consumer, name in (
            ('Lifecycle', 'Clothing', 'Lifecycle.begin'),
            ('Acknowledgements', 'Clothing', 'Acknowledgements.capture'),
            ('TidyIntent', 'Restoration', 'Intent.install'),
            ('TidyIntent', 'Restoration', 'Intent.pollOwn'),
            ('TidyIntent', 'Settlement', 'Intent.confirmedEquipmentIntent'),
        ):
            with self.subTest(callback=name):
                spec = next(row for row in REVIEWED_INPUTS if row.path.endswith(f'/ActionQueue{module}.lua')
                            and row.consumer.endswith(f'/ActionQueue{consumer}.lua'))
                relative = 'PZSurvivorToolkit/42/' + spec.path
                source = (PROJECT / relative).read_text()
                # Move the first instruction without moving the function declaration.
                start = source.index('\n', source.index(f'function {name}(')) + 1
                shifted = source[:start] + '    -- intervening note\n' + source[start:]
                self.write(relative, shifted)
                self.write(spec.consumer, (PROJECT / spec.consumer).read_text())
                self.approve(spec, shifted)

                result = compatibility.check_input(spec, self.root)
                self.assertEqual(result['expected'], result['actual'])
                self.assertEqual('changed', result['status'])
                callback = next(item for item in result['callbacks'] if item['name'] == name)
                self.assertEqual('changed', callback['status'])
                self.assertEqual(callback['expected'] + 1, callback['actual'])

    def test_changed_lifecycle_identifies_the_clothing_policy_dependency_chain(self):
        chain = [spec for spec in REVIEWED_INPUTS if spec.feature == 'clothing-restoration']
        for spec in chain:
            for relative in ('PZSurvivorToolkit/42/' + spec.path, spec.consumer):
                self.write(relative, (PROJECT / relative).read_text())
        for spec in chain:
            self.approve(spec, (self.root / 'PZSurvivorToolkit/42' / spec.path).read_text())
        lifecycle_path = next(spec.consumer for spec in chain if spec.path.endswith('/ActionQueue.lua'))
        lifecycle = self.root / lifecycle_path
        lifecycle.write_text(lifecycle.read_text() + '-- changed observer\n')
        code, report = self.cli('--changed', lifecycle_path)
        self.assertEqual(1, code)
        self.assertEqual([spec.path for spec in chain], [row['input'] for row in report['inputs']])
        self.assertEqual(['matched', 'changed', 'matched'], [row['status'] for row in report['inputs']])
        self.assertEqual([spec.consumer for spec in chain], [row['consumers'][0] for row in report['inputs']])
        self.assertIn('--test test_action_queue_lifecycle', report['commands'][0])
        self.assertIn('--test test_action_queue_wring', report['commands'][0])

    def test_changed_shared_adapter_reaches_both_producers_and_their_consumers(self):
        source = 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueItemEditAdapters.lua'
        specs = compatibility.affected_inputs(REVIEWED_INPUTS, [source])
        for spec in specs:
            for path in ('PZSurvivorToolkit/42/' + spec.path, spec.consumer):
                self.write(path, (PROJECT / path).read_text(encoding='utf-8'))
        adapter = self.root / source
        adapter.write_text(adapter.read_text() + '-- changed shared predicate\n')
        code, report = self.cli('--changed', source)
        self.assertEqual(1, code)
        edges = {(Path(row['input']).stem, Path(row['consumers'][0]).stem): row['status']
                 for row in report['inputs']}
        self.assertEqual({('ActionQueueItemEditAdapters', 'ActionQueueApproach'),
                          ('ActionQueueItemEditAdapters', 'ActionQueueWring')},
                         {edge for edge, status in edges.items() if status != 'matched'})
        for edge in (('ActionQueueWring', 'ActionQueuePolicy'), ('ActionQueueWring', 'ActionQueueRestoration'),
                     ('ActionQueueApproach', 'ActionQueuePolicy')):
            self.assertEqual('matched', edges[edge])
        self.assertIn('--test test_action_queue_wring', report['commands'][0])
        self.assertIn('--test test_action_queue_spatial_edit_policy', report['commands'][0])
        self.assertIn('--cleanui-inventory-pane "$CLEANUI_PANE"', report['commands'][0])

    def test_named_value_must_guard_both_spatial_readers(self):
        spec = next(item for item in REVIEWED_INPUTS if item.path.endswith('/ActionQueueApproach.lua'))
        consumer = (PROJECT / spec.consumer).read_text()
        self.write('PZSurvivorToolkit/42/' + spec.path, (PROJECT / 'PZSurvivorToolkit/42' / spec.path).read_text())
        self.write(spec.consumer, consumer.replace(',SPATIAL_SOURCE_ADLER,', ',otherChecksum,', 1))
        self.assertEqual('invalid-approval', compatibility.check_input(spec, self.root)['status'])
        self.write(spec.consumer, consumer.replace('SPATIAL_SOURCE_ADLER=', 'SPATIAL_SOURCE_ADLER=9', 1))
        self.assertEqual('changed', compatibility.check_input(spec, self.root)['status'])

    def test_adapter_helper_must_keep_the_reviewed_algorithm(self):
        spec = next(item for item in REVIEWED_INPUTS if item.path.endswith('/EmptyFluidAction.lua'))
        consumer = (PROJECT / spec.consumer).read_text()
        self.write(spec.consumer, consumer.replace('matches(path,checksum,mod,true)', 'matches(path,checksum,mod,false)'))
        self.assertEqual('invalid-approval', compatibility.check_input(spec, self.root)['status'])

    def test_cli_never_succeeds_for_unknown_or_unmapped_selection(self):
        for args in (('--input', 'typo:path'), ('--changed', 'unmapped.lua')):
            with self.subTest(args=args), redirect_stdout(io.StringIO()), patch('sys.stderr', io.StringIO()), self.assertRaises(SystemExit) as error:
                compatibility.main(list(args))
            self.assertEqual(2, error.exception.code)


class CartRepairHook(unittest.TestCase):
    """The actual production hook runs with a source-backed proof, no game UI."""
    def test_nested_inventory_lookup_original_fallback_and_changed_source_refusal(self):
        upstream = 'function ISCartRepairAction:findRepairItem() return self.cartMaterial end\n'
        original = (PROJECT / CART_REPAIR.consumer).read_text()
        # The synthetic reviewed upstream allows deterministic offline behavior;
        # the checker independently reads the real external file when supplied.
        pin = compatibility.approved(compatibility.without_comments(original), CART_REPAIR.approval)
        hook = original.replace(str(pin), str(compatibility.source_checksum(upstream)))
        for changed in (False, True):
            lua = LuaRuntime(unpack_returned_tuples=True)
            lua.globals().proof = lua.execute(PROOF.read_text())
            lua.globals().diagnostics = lua.execute((PROJECT / 'PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/CompatibilityDiagnostics.lua').read_text())
            lua.globals().hook = hook
            lua.globals().upstream = upstream
            lua.globals().reviewed = upstream + ('-- changed\n' if changed else '')
            lua.execute('''
getActivatedMods=function()return {contains=function(_,id)return id=='SaucedCarts'end}end
getFilenameOfClosure=function()return 'ISCartRepairAction.lua'end
getModFileReader=function(mod,path,create)
 assert(mod=='SaucedCarts' and create==false)
 assert(path=='media/lua/shared/SaucedCarts/TimedActions/ISCartRepairAction.lua')
 local at=1
 return {close=function()end,readLine=function()
  if at>#reviewed then return end
  local last=reviewed:find('\\n',at,true)or #reviewed+1
  local line=reviewed:sub(at,last-1);at=last+1;return line
 end}
end
ISCartRepairAction={}
assert(loadstring(upstream,'@ISCartRepairAction.lua'))()
original=ISCartRepairAction.findRepairItem
require=function(name)if name=='PZSurvivorToolkit/SourceProof'then return proof elseif name=='PZSurvivorToolkit/CompatibilityDiagnostics'then return diagnostics end end
assert(loadstring(hook))()
''')
            if changed:
                self.assertTrue(lua.eval('ISCartRepairAction.findRepairItem==original'))
                lua.execute('''
local rows=diagnostics.snapshot()
assert(#rows==1 and rows[1].feature=='cart-repair' and rows[1].phase=='install' and rows[1].reason=='source-unverified')
assert(loadstring(hook))()
assert(#diagnostics.snapshot()==1 and ISCartRepairAction.findRepairItem==original)
local cart={};assert(ISCartRepairAction.findRepairItem({cartMaterial=cart})==cart,'source rejection lost original native lookup')
''')
            else:
                lua.execute('''
assert(ISCartRepairAction.findRepairItem~=original)
local nested,cart={},{}
local inventory={getItemById=function(_,id)assert(id==17);return nested end}
local action={repairItemId=17,character={getInventory=function()return inventory end},cartMaterial=cart}
assert(ISCartRepairAction.findRepairItem(action)==nested)
inventory.getItemById=function()return nil end
assert(ISCartRepairAction.findRepairItem(action)==cart)
action.character.getInventory=function()end
assert(ISCartRepairAction.findRepairItem(action)==cart)
''')


class CompatibilityDiagnostics(unittest.TestCase):
    def test_bounded_first_failure_scalar_snapshots_and_throwing_logger(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute("print=function()error(setmetatable({},{__tostring=function()error('must not format')end}))end")
        diagnostics = lua.execute((PROJECT / 'PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/CompatibilityDiagnostics.lua').read_text())
        lua.globals().diagnostics = diagnostics
        lua.execute('''
local object=setmetatable({},{__tostring=function()error('must not format inputs')end})
assert(not diagnostics.failure(object,'install','error'))
assert(not diagnostics.failure('grooming',object,'error'))
assert(not diagnostics.failure('grooming','install',object))
assert(diagnostics.failure('grooming','bind','source-unverified'))
assert(not diagnostics.failure('grooming','bind','changed-later'))
assert(diagnostics.failure('grooming','producer','source-unverified'))
for index=1,1000 do diagnostics.failure('feature-'..index,'install','source-unverified')end
local rows=diagnostics.snapshot();assert(#rows==64,'diagnostic retention lost its bound')
assert(rows[1].feature=='grooming'and rows[1].phase=='bind'and rows[1].reason=='source-unverified')
for _,row in ipairs(rows)do for _,value in pairs(row)do assert(type(value)=='string')end end
rows[1].reason='mutated';assert(diagnostics.snapshot()[1].reason=='source-unverified')
assert(not diagnostics.failure('overflow','install','source-unverified'))
''')
