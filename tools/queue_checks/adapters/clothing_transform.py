"""Selected Open Jackets transformation, independent native SP/Host authority."""
import json
from pathlib import Path
import re
import shutil
from .. import report
from ..mod_selection import metadata, mod_ids

MODS = [mod for mod in mod_ids(metadata(Path(__file__).resolve().parents[3] / 'SurvivorQoL-selected.ini')['Mods']) if mod != 'P4TidyUpMeister']
CASES = ('editor-on', 'editor-off')
PREFIX = '[CLOTHING_TRANSFORM] '


def definitions():
    return {'clothing-transform': dict(status='ready', clients=1, default_mods=MODS,
        scenario_actions={'explicit-open': dict(mods=MODS, checks={name: {case: dict(effectsVerified=True, serverAuthorityVerified=True) for case in CASES} for name in ('success-queued', 'server-authority')},
            scope='Actual selected Open Jackets menu callback transforms worn Jacket_WhiteTINT into a new Jacket_WhiteTINTOPEN in its custom body slot. Editor on then off in the same disposable lifecycle, P4 absent. Exact client/authority output identity, old item absent, condition/favorite and unrelated worn/hands preserved. No visual rendering, remote appearance, insulation, or later transformation during unrelated cleanup claim.')},
        cases=[dict(id=case, producer='fixture', capability='effect', kinds=['sp', 'mp'], modes=['toolkit'], languages=['EN']) for case in CASES])}


def validate(selection):
    if (selection.get('cases') != list(CASES) or selection.get('mods') != MODS or selection.get('kind') not in ('sp', 'mp')
            or selection.get('mode') != 'toolkit' or selection.get('clients') != 1 or selection.get('languages') != ['EN']
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Clothing transform requires ordered editor on/off, full selected minus P4 and one EN SP/menu-Host client')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / 'clothing-transform').rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')), root / 'health/shared/QueueHealthEvents.lua']


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for side, name in [('client', 'ZZStartup.lua'), ('server', 'ZZStartupServer.lua')]:
            shutil.copy2(root / 'startup' / side / name, lua / side / name)
        shutil.copy2(root / 'health/shared/QueueHealthEvents.lua', lua / 'shared')
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY', failure_markers=['[QUEUE_TEST] FAIL clothing-transform'], sandbox={'Zombies': 6})


def complete(selection, role, text):
    return role == 'client1' and text.count(PREFIX + 'COMPLETE') == 1


def raw(text, marker):
    return [json.loads(m.group(1)) for m in re.finditer(re.escape(PREFIX + marker + ' ') + r'([^\n]+)', text)]


def verify(root, selection, catalog):
    root = Path(root);issues=[];outcomes=[]
    client=(root / 'client1-launch.log').read_text(errors='replace')
    authority=(root / 'server-launch.log').read_text(errors='replace') if selection['kind']=='mp' else client
    rows=[row for row in report.events(client) if row.get('suite')=='clothing-transform' and row.get('event')=='case']
    prepared,verified=raw(authority,'PREPARED'),raw(authority,'VERIFIED')
    if len(rows)!=len(CASES) or len(prepared)!=len(CASES) or len(verified)!=len(CASES):issues.append('Missing/duplicated transform evidence')
    for index,case in enumerate(CASES):
        errors=[];row=rows[index] if index<len(rows) else {};ids=row.get('ids',{});value=row.get('client',{})
        if (row.get('actor')!='client1' or row.get('kind')!=selection['kind'] or row.get('mode')!=selection['mode'] or row.get('status')!='passed' or row.get('id')!=case or row.get('queueIdle') is not True or row.get('editorEnabled') is not (case=='editor-on')
                or row.get('nativeDuration')!=1 or row.get('producer')!='ISInventoryPaneContextMenu.onClothingItemExtra' or row.get('settleMilliseconds',0)<2000):errors.append('Native producer, idle or editor evidence differs')
        if index>=len(prepared) or ids!=prepared[index] or index>=len(verified) or row.get('server')!=verified[index]:errors.append('Independent authority evidence differs')
        if (ids.get('case')!=case or ids.get('fullType')!='Base.Jacket_WhiteTINT' or ids.get('location')!='base:jacket'
                or value.get('case')!=case or value.get('oldId')!=ids.get('id') or type(value.get('id')) is not int or value.get('id')==ids.get('id')
                or value.get('fullType')!='Base.Jacket_WhiteTINTOPEN' or value.get('location')!='spnopencloth:jacket_open' or value.get('oldAbsent') is not True):errors.append('Exact native variant identity/slot differs')
        for observed in (value,row.get('server',{})):
            if (observed.get('id')!=value.get('id') or observed.get('condition')!=7 or observed.get('favorite') is not True
                    or observed.get('primary')!=ids.get('primary') or observed.get('secondary')!=ids.get('secondary')
                    or not isinstance(observed.get('wetness'),(int,float)) or not 0<=observed['wetness']<=30):errors.append('Native copied state or hands differ')
            expected={slot:item for slot,item in ids.get('worn',{}).items() if slot!='base:jacket'}
            expected['spnopencloth:jacket_open']=value.get('id')
            if observed.get('worn')!=expected:errors.append('Unrelated worn state differs')
        issues += [case+': '+error for error in errors]
        outcomes.append(dict(actor='client1',case=case,status='failed' if errors else 'passed',reason='; '.join(errors),outcome=dict(effectsVerified=not errors,serverAuthorityVerified=not errors)))
    if not complete(selection,'client1',client):issues.append('Missing unique transform completion')
    return dict(issues=issues,outcomes=outcomes,evidence={'limits':['Native menu callback, not physical input or visual appearance. One client; no remote appearance/insulation or transformation during unrelated cleanup coverage.']})
