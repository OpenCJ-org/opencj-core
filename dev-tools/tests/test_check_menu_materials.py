"""Unit tests for check_menu_materials.py: menu pictures on 2D and on fogged technique
sets, in the form Unlinker writes them."""

import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_menu_materials import check_dump, unlit_technique  # noqa: E402

TECHSETS = {
    "2d": '"unlit":\n  vertcol_simple2d;\n',
    # As Unlinker writes the stock effect set: several labels share one technique.
    "effect": '"unlit":\n"emissive":\n"fakelight view":\n  vertcol_simple_fog_dtex;\n\n'
              '"solid wireframe":\n  wireframe_solid_dtex;\n',
    "effect_add_nofog": '"unlit":\n  vertcol_simple_nofog_add;\n',
}


def write_dump(folder, menu_lines, materials):
    root = Path(folder)
    (root / "ui_mp" / "scriptmenus").mkdir(parents=True)
    (root / "materials").mkdir()
    (root / "techsets").mkdir()
    (root / "ui_mp" / "scriptmenus" / "opencj_panel.menu").write_text("".join(menu_lines))
    for name, techset in materials.items():
        (root / "materials" / f"{name}.json").write_text(json.dumps({"techniqueSet": techset}))
    for name, text in TECHSETS.items():
        (root / "techsets" / f"{name}.techset").write_text(text)
    return root


class UnlitTechniqueTest(unittest.TestCase):
    def test_shared_labels(self):
        self.assertEqual(unlit_technique(TECHSETS["effect"]), "vertcol_simple_fog_dtex")
        self.assertEqual(unlit_technique(TECHSETS["2d"]), "vertcol_simple2d")


class MenuMaterialsTest(unittest.TestCase):
    def test_fogged_waypoint_icon_is_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            root = write_dump(folder, [
                '            background                  "opencj_guide_course"\n',
                '            background                  "opencj_checkpoint_cyan"\n',
                '            background                  "opencj_checkpoint_cyan_obj"\n',
                '            background                  "flash_nofog"\n',
                '            background                  "white"\n',
            ], {"opencj_guide_course": "2d", "opencj_checkpoint_cyan": "effect",
                "opencj_checkpoint_cyan_obj": "2d", "flash_nofog": "effect_add_nofog"})
            checked, missing, problems = check_dump(root)
            self.assertEqual(checked, 4)
            self.assertEqual(missing, {"white"})
            self.assertEqual(len(problems), 1)
            self.assertIn("opencj_panel.menu:2: opencj_checkpoint_cyan", problems[0])
            self.assertIn("fogged", problems[0])


if __name__ == "__main__":
    unittest.main()
