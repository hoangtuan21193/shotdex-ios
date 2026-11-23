"""FS-18 AC-13/AC-1 (Tools/mac-hit-targets) and AC-17/18/23 (Tools/mac-keymap-check):
the two Mac sweeps on made-up inputs, so a change to either cannot quietly stop finding.

Run: python3 -m unittest discover -s Tools/tests
"""
import importlib.machinery
import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]


def control(label, x, y, w, h, kind="button", identifier="", enabled=True):
    return {"type": kind, "label": label, "identifier": identifier, "value": "",
            "x": x, "y": y, "width": w, "height": h, "enabled": enabled, "selected": False}


WINDOW = {"type": "window", "label": "Library", "identifier": "driver.window", "value": "",
          "x": 0, "y": 0, "width": 1024, "height": 752, "enabled": True, "selected": False}


class HitTargetTests(unittest.TestCase):
    def sweep(self, rows, name="dump.json"):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / name
            path.write_text(json.dumps(rows))
            (Path(folder) / "report.json").write_text(json.dumps({"not": "a dump"}))
            done = subprocess.run([sys.executable, str(TOOLS / "mac-hit-targets"), folder],
                                  capture_output=True, text=True)
            return done.returncode, done.stdout

    def test_the_minimum_is_20_by_16(self):
        code, out = self.sweep([WINDOW, control("Narrow", 100, 200, 19, 16), control("Short", 200, 200, 20, 15),
                                control("Fine", 300, 200, 20, 16)])
        self.assertEqual(code, 1)
        self.assertIn("“Narrow” 19×16", out)
        self.assertIn("“Short” 20×15", out)
        self.assertNotIn("“Fine”", out)

    def test_a_toolbar_control_past_the_edge_is_clipped_one_at_the_edge_is_not(self):
        code, out = self.sweep([WINDOW, control("At Edge", 994, 10, 30, 28)])
        self.assertEqual(code, 0, out)
        code, out = self.sweep([WINDOW, control("Past Edge", 995, 10, 30, 28)])
        self.assertEqual(code, 1)
        self.assertIn("clipped", out)

    def test_overflow_chevron_counts_as_cut(self):
        code, out = self.sweep([WINDOW, control("more toolbar items", 979, 10, 38, 28)])
        self.assertEqual(code, 1)
        self.assertIn("overflow", out)

    def test_scroller_parts_zero_size_and_scrolled_content_are_left_out(self):
        code, out = self.sweep([WINDOW, control("", 1010, 300, 11, 400, enabled=False),
                                control("Key Handler", 0, 0, 0, 0),
                                control("Photo 9", -2, 668, 84, 84)])
        self.assertEqual(code, 0, out)

    def test_a_dump_without_a_window_is_not_a_pass(self):
        code, out = self.sweep([control("Fine", 300, 200, 20, 16)])
        self.assertEqual(code, 1)
        self.assertIn("window size unknown", out)

    def test_a_window_with_no_area_is_not_a_pass(self):
        empty = dict(WINDOW, width=0, height=0)
        code, out = self.sweep([empty, control("Tiny", 10, 10, 4, 4)])
        self.assertEqual(code, 1)

    def test_report_json_and_non_dumps_are_skipped_not_crashed_on(self):
        code, out = self.sweep({"steps": []})
        self.assertEqual(code, 1)
        self.assertIn("not a dump", out)
        self.assertNotIn("Traceback", out)
        self.assertNotIn("report.json", out)


def load_keymap_check():
    loader = importlib.machinery.SourceFileLoader("mac_keymap_check", str(TOOLS / "mac-keymap-check"))
    spec = importlib.util.spec_from_loader("mac_keymap_check", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


class KeymapCheckTests(unittest.TestCase):
    def setUp(self):
        self.check = load_keymap_check()

    def test_the_repo_is_clean(self):
        done = subprocess.run([sys.executable, str(TOOLS / "mac-keymap-check")], capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stdout)

    def test_the_map_is_read(self):
        cases = self.check.map_cases()
        self.assertIn("toggleInspector", cases)
        toolbars = self.check.map_toolbars()
        self.assertEqual(toolbars["back"], {"library", "viewer", "editor", "cull"})
        self.assertEqual(self.check.editor_tools(),
                         {"editorAdjust", "editorCrop", "editorMask", "editorHeal", "editorMarkup"})
        self.assertEqual(len(self.check.editor_shortcut_cases()), 9)

    def test_a_marker_is_found_up_to_three_lines_above(self):
        lines = ["// keymap: page's own", "a", "b", "c", "x.keyboardShortcut(.space)"]
        self.assertIsNone(self.check.marker(lines, 4, "keymap"))
        self.assertEqual(self.check.marker(lines, 3, "keymap"), "page's own")

    def test_a_typed_key_is_flagged_and_a_mapped_one_is_not(self):
        self.assertIsNone(self.check.MAPPED_KEY.search('("t", modifiers: .command)'))
        self.assertIsNotNone(self.check.MAPPED_KEY.search("(EditorShortcut.undo.key)"))
        self.assertIsNotNone(self.check.MAPPED_KEY.search("(.defaultAction)"))

    def test_a_tooltip_that_spells_a_key(self):
        spells = self.check.KEY_IN_WORDS.search
        self.assertTrue(spells('"Favorite (.)"'))
        self.assertTrue(spells('"Edit this photo (⌘E)"'))
        self.assertTrue(spells('"Reject (X)"'))
        self.assertFalse(spells('"Show the photos without border"'))
        self.assertTrue(self.check.FROM_MAP.search("MacCommand.favorite.help"))

    def test_first_argument_stops_at_the_top_level_comma(self):
        text = 'Label(isOn ? f("a", b) : "c", systemImage: "x")'
        self.assertEqual(self.check.first_argument(text, text.index("(")), 'isOn ? f("a", b) : "c"')


if __name__ == "__main__":
    unittest.main()
