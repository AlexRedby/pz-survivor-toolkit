"""Fail-closed receipts for the selected native clothing transform lane."""
from copy import deepcopy
import json
from pathlib import Path
import tempfile
import unittest

from tools.queue_checks.adapters import clothing_transform as adapter


class ClothingTransformAdapterTests(unittest.TestCase):
    def test_exact_client_and_independent_authority_receipts(self):
        selection=dict(kind='mp',mode='toolkit')
        rows=[];prepared=[];verified=[]
        for index,case in enumerate(adapter.CASES):
            original=100+index;new=200+index
            baseline=dict(case=case,id=original,fullType='Base.Jacket_WhiteTINT',location='base:jacket',condition=7,favorite=True,wetness=30,
                          primary=False,secondary=False,worn={'base:jacket':original,'base:shirt':300})
            result=dict(case=case,oldId=original,id=new,fullType='Base.Jacket_WhiteTINTOPEN',location='spnopencloth:jacket_open',oldAbsent=True,
                        condition=7,favorite=True,wetness=29,primary=False,secondary=False,worn={'spnopencloth:jacket_open':new,'base:shirt':300})
            rows.append(dict(actor='client1',kind='mp',mode='toolkit',suite='clothing-transform',event='case',id=case,status='passed',ids=baseline,client=result,server=result,
                             editorEnabled=case=='editor-on',nativeDuration=1,producer='ISInventoryPaneContextMenu.onClothingItemExtra',queueIdle=True,settleMilliseconds=2000))
            prepared.append(baseline);verified.append(result)
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            def verify(changed=rows,authority=verified):
                client='\n'.join('[QUEUE_CHECK] '+json.dumps(row) for row in changed)+'\n[CLOTHING_TRANSFORM] COMPLETE\n'
                server='\n'.join('[CLOTHING_TRANSFORM] PREPARED '+json.dumps(row) for row in prepared)+'\n'
                server+='\n'.join('[CLOTHING_TRANSFORM] VERIFIED '+json.dumps(row) for row in authority)
                (root/'client1-launch.log').write_text(client);(root/'server-launch.log').write_text(server)
                return adapter.verify(root,selection,{})['issues']
            self.assertEqual(verify(),[])
            for mutation in ('same-id','wrong-slot','stale-original','changed-shirt','changed-hand','authority-missing','editor-unchanged','missing-case'):
                with self.subTest(mutation=mutation):
                    changed=deepcopy(rows);authority=deepcopy(verified)
                    if mutation=='same-id':changed[0]['client']['id']=100
                    elif mutation=='wrong-slot':changed[0]['client']['location']='base:jacket'
                    elif mutation=='stale-original':changed[0]['client']['oldAbsent']=False
                    elif mutation=='changed-shirt':changed[0]['client']['worn']['base:shirt']=301
                    elif mutation=='changed-hand':changed[0]['client']['primary']=301
                    elif mutation=='authority-missing':authority=[]
                    elif mutation=='editor-unchanged':changed[1]['editorEnabled']=True
                    elif mutation=='missing-case':changed.pop()
                    self.assertTrue(verify(changed,authority))
