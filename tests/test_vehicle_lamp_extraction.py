"""Regression for geometric extraction; optional developer-tool dependencies."""
import unittest
import tempfile
from pathlib import Path
try:
    import numpy as np
    from tools.extract_vehicle_lamp_origins import sample_lamps, vva_inventory
except ModuleNotFoundError as error:
    raise unittest.SkipTest('Lamp extraction developer checks need numpy and Pillow') from error


class LampExtractionChecks(unittest.TestCase):
    def mesh(self, z=0):
        return {'transform': np.eye(4).tolist(),
                'vertices': [[0,0,z,0,0], [4,0,z,1,0], [0,0,z+4,0,1]],
                'triangles': [[0,1,2]]}

    def test_actual_lamp_mask_excludes_body_head_zone(self):
        mask=np.zeros((4,4,3),dtype=np.uint8);mask[:]=[255,0,0]
        self.assertEqual(sample_lamps([self.mesh()],mask,1,False),{})
        mask[:]=[192,0,0]
        actual=sample_lamps([self.mesh()],mask,2,False)
        np.testing.assert_allclose(actual['HeadlightLeft'],[-3,0,3])
        self.assertEqual(set(actual),{'HeadlightLeft'})

    def test_tail_zone_shared_with_front_markers_does_not_average_cabin(self):
        mask=np.zeros((4,4,3),dtype=np.uint8);mask[:]=[0,64,0]
        actual=sample_lamps([self.mesh(4),self.mesh(-8)],mask,1,False)
        # Rear cluster alone has texel-centre mean (-1.5, 0, -6.5).
        np.testing.assert_allclose(actual['HeadlightRearLeft'],[-1.5,0,-6.5])

    def test_node_transform_and_model_mirroring_are_applied(self):
        mesh=self.mesh();mesh['transform'][0][3]=10
        mask=np.zeros((4,4,3),dtype=np.uint8);mask[:]=[64,0,0]
        actual=sample_lamps([mesh],mask,1,True)
        np.testing.assert_allclose(actual['HeadlightRight'],[11.5,0,1.5])

    def test_surface_bounds_are_numeric_mask_lens_samples(self):
        mask = np.zeros((4, 4, 3), dtype=np.uint8); mask[:] = [192, 0, 0]
        details = {}
        sample_lamps([self.mesh()], mask, 1, False, details=details)
        np.testing.assert_allclose(details['HeadlightLeft']['min'], [-3.5, 0, .5])
        np.testing.assert_allclose(details['HeadlightLeft']['max'], [-.5, 0, 3.5])
        self.assertGreater(details['HeadlightLeft']['surface_area'], 0)

    def test_vva_resolves_real_part_meshes_and_excludes_unqualified_animation(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            scripts = root/'common/media/scripts/vehicles/VVA2'
            scripts.mkdir(parents=True)
            (scripts/'models.txt').write_text("""module Base {
                model VVA_Vehicles_Sport_LightFL { mesh = car/hood|Light_FrontLeft_obj, scale = .01, static = FALSE, }
                model RearLens { mesh = car/static|RearLens, scale = .004, static = TRUE, }
                model OtherAnimatedLens { mesh = car/hood|RearLens, static = FALSE, }
                template vehicle Front { part HeadlightLeft { model Default { file = VVA_Vehicles_Sport_LightFL, } } }
                template vehicle Rear { part HeadlightRearLeft { model Default { file = RearLens, } }
                    part HeadlightRearRight { model Default { file = OtherAnimatedLens, } } }
                template vehicle Changed { part HeadlightRearLeft { model Default { file = RearLens, offset = 1 0 0, } } }
            }""")
            lua = root/'common/media/lua/shared'; lua.mkdir(parents=True)
            (lua/'VVA_applyAnimations.lua').write_text("""
                VVA.addToProfile("Common",{"Front","Rear"})
                VVA.ApplyTemplateToVehicle("SportTemplate","VVA_Vehicles_Sport",{"Common"}).MarkTemp()
                VVA.CopyTemplateToVehicle("SportsCar","SportTemplate")
                -- VVA.CopyTemplateToVehicle("SportsCar","UnrelatedTemplate")
                VVA.CopyTemplateToVehicle("TunedCar","SportTemplate",{"Changed"})
            """)
            vanilla = {('StockShell', 'StockMask'): {'vehicles': ['SportsCar', 'TunedCar']}}
            profiles, skipped = vva_inventory(root, root, vanilla)
            profile = profiles[('VVA_Vehicles_Sport', 'StockMask')]
            self.assertEqual(profile['vehicles'], ['SportsCar', 'TunedCar'])
            components = {item['part']: item for item in profile['components']}
            self.assertEqual(components['HeadlightLeft']['model']['mesh'], 'car/hood|Light_FrontLeft_obj')
            self.assertEqual(components['HeadlightLeft']['clip'], ['Lights_open', '0.6666667'])
            self.assertEqual(components['HeadlightRearLeft']['file'], 'RearLens')
            self.assertNotIn('HeadlightRearRight', components)
            self.assertTrue(profile['popup'])
            self.assertEqual(skipped[0]['reason'], 'unqualified animation')

    def test_vva_attachment_coordinates_are_not_exported_as_body_points(self):
        for key in ('attachmentParent', 'attachmentSelf'):
            for attachment in ('', 'relocated_lens'):
                with self.subTest(key=key, attachment=attachment), tempfile.TemporaryDirectory() as directory:
                    root = Path(directory)
                    scripts = root/'common/media/scripts/vehicles/VVA2'
                    scripts.mkdir(parents=True)
                    (scripts/'models.txt').write_text("""module Base {
                        model RigidLens { mesh = car/static|Lens, scale = .01, static = TRUE, }
                        template vehicle Lamp { part HeadlightLeft { model Default {
                            file = RigidLens, """+key+' = '+attachment+""", } } }
                    }""")
                    lua = root/'common/media/lua/shared'; lua.mkdir(parents=True)
                    (lua/'VVA_applyAnimations.lua').write_text("""
                        VVA.ApplyTemplateToVehicle("Template","VVA_Vehicles_Rigid",{"Lamp"})
                        VVA.CopyTemplateToVehicle("StockCar","Template")
                    """)
                    vanilla = {('StockShell', 'StockMask'): {'vehicles': ['StockCar']}}
                    profiles, skipped = vva_inventory(root, root, vanilla)
                    components = profiles[('VVA_Vehicles_Rigid', 'StockMask')]['components']
                    if attachment:
                        self.assertEqual(components, [])
                        self.assertEqual(skipped[0]['reason'], 'part model attachment')
                    else:
                        self.assertEqual(components[0]['file'], 'RigidLens')
                        self.assertEqual(skipped, [])


if __name__=='__main__': unittest.main()
