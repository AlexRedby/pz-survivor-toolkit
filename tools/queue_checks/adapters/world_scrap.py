"""Native stock world furniture dismantling, cancellation and tool disposition."""
from pathlib import Path
import shutil
from .. import receipts
from .razor_restoration import MODS, audit_bridge
SUITE='world-scrap'
PREFIX='[WORLD_SCRAP] '
CASES=['held-success','active-cancel','borrowed-success','manual-override','native-cancel','optout-cancel','optout-after-pickup','optout-after-pickup-editor-off','borrowed-success-editor-off','native-cancel-editor-off','mask-success','mask-success-editor-off','mask-native-cancel','repair-held','repair-borrowed','repair-borrowed-editor-off','repair-mask']
def definitions():
    return {SUITE:dict(status='ready',clients=1,default_mods=list(MODS),cases=[dict(id=c,kinds=['sp','mp'],languages=['EN'],modes=['toolkit'],producer='fixture',capability='effect')for c in CASES])}
def validate(s):
    if (not s.get('cases')or s.get('cases')!=[c for c in CASES if c in s.get('cases',[])] or s.get('kind')not in ('sp','mp')or s.get('mode')!='toolkit'or s.get('clients')!=1 or s.get('languages')!=['EN']or s.get('mods')!=MODS or s.get('options',{}).get('queue_editor_enabled',True)is not True or s['kind']=='mp'and s.get('options',{}).get('mp_host')is not True or s.get('options',{}).get('world_template')):
        raise ValueError('World scrap requires ordered fresh SP/menu Host cases, selected pack without P4 and the fixture-managed editor bank')
def sources(project,selection):
    root=Path(project)/'tests/native_queue'
    return [*sorted((root/SUITE).rglob('*.lua')),*sorted((root/'startup').rglob('*.lua')),root/'health/shared/QueueHealthEvents.lua',root/'support/QueueEnergyPlacement.lua',Path(__file__),*verifier_sources(project,selection)]
def stage(project,output,game,jdk,selection,locations,runtime):
    validate(selection);audit_bridge(locations)
    root=Path(project)/'tests/native_queue'
    for role in runtime['roles'].values():
        lua=Path(role['cache'])/'mods/ActionQueueTest/42/media/lua'
        for relative in ['startup/client/ZZStartup.lua','startup/server/ZZStartupServer.lua','health/shared/QueueHealthEvents.lua']:
            source=root/relative;shutil.copy2(source,lua/source.parent.name/source.name)
    runtime.setdefault('fixture',{}).update(server_ready='[STARTUP_TEST] SERVER_READY',failure_markers=['[QUEUE_TEST] FAIL world-scrap'],sandbox={'Zombies':6,'MinutesPerPage':2.0})
def complete(selection,role,text):
    try:return role=='client1'and receipts.records(text,PREFIX,'COMPLETE')==[dict(cases=selection['cases'])]
    except (ValueError,TypeError):return False
def verifier_sources(project,selection):
    return [Path(__file__).with_name('world_scrap_verifier.py'),Path(receipts.__file__)]
def verify(root,selection,catalog):
    from ..provenance import run_verifier
    return run_verifier(Path(__file__).with_name('world_scrap_verifier.py'),__package__,root,selection,catalog)
