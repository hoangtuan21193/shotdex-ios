"""ui-refactor 4.1-4.3: Tools/design-lint and the build-check Stop hook's lint
step, on a throwaway repo, so a change to either cannot quietly stop finding
a new violation (or start blocking on someone else's).

Run: python3 -m unittest discover -s Tools/tests
"""
import importlib.machinery
import importlib.util
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
REPO = TOOLS.parent


def load(name, path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


LINT = load("design_lint", TOOLS / "design-lint")


def hits(*lines):
    return [rule for line in LINT.blank_code(list(lines)) for rule, pattern, _ in LINT.RULES
            for _ in pattern.finditer(line)]


class LexerAndRuleTests(unittest.TestCase):
    def test_comments_and_strings_do_not_count(self):
        self.assertEqual(hits('let a = "Divider()" // Color(.systemGray)'), [])
        self.assertEqual(hits("/* Divider() /* nested */", "cornerRadius: 12 */ let x = 1"), [])
        self.assertEqual(hits('let s = """', "Divider()", '"""'), [])

    def test_interpolation_is_code_and_raw_strings_close(self):
        self.assertEqual(hits('Text("\\(Color(.secondaryLabel))")'), ["system-color"])
        self.assertEqual(hits('Text("\\(n == 1 ? "photo" : "photos") .accentColor")'), [])
        self.assertEqual(hits('let r = #"\\"# ; Divider()'), ["divider"])

    def test_an_unterminated_string_does_not_swallow_the_file(self):
        self.assertEqual(hits('let bad = "open', "Divider()"), ["divider"])

    def test_every_match_on_a_line_counts(self):
        self.assertEqual(hits("Divider(); Divider()"), ["divider", "divider"])

    def test_what_design_md_allows_is_not_flagged(self):
        self.assertEqual(hits("Color(.secondarySystemFill)", "Color(.systemRed)",
                              "RoundedRectangle(cornerRadius: 4, style: .continuous)",
                              "RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous)",
                              ".strokeBorder(theme.accent, style: StrokeStyle(lineWidth: 1, dash: [5]))",
                              ".background(.clear, in: Capsule())", "Color(red: c.red, green: c.green, blue: 0)",
                              "theme.accentColor", ".shadow(radius: 12)"), [])

    def test_what_design_md_forbids_is_flagged(self):
        self.assertEqual(hits("Color(.secondaryLabel)"), ["system-color"])
        self.assertEqual(hits(".tint(.accentColor)"), ["accent-color"])
        self.assertEqual(hits("Color(white: 24 / 255)"), ["raw-color"])
        self.assertEqual(hits("RoundedRectangle(cornerRadius: 12, style: .continuous)"), ["raw-radius"])
        self.assertEqual(hits("DarkroomTheme.label(.caption)"), ["static-theme"])
        self.assertEqual(hits("DarkroomTheme.uiBackground"), [])
        self.assertEqual(hits(".background(theme.accent, in: Capsule())"), ["hand-shape"])
        self.assertEqual(hits(".preferredColorScheme(.dark)"), ["color-scheme"])


class RepoFixture(unittest.TestCase):
    """A throwaway repo with its own copy of the tool, so ROOT, baseline and
    exceptions all live in the temp dir."""

    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        (self.root / "Tools").mkdir()
        shutil.copy(TOOLS / "design-lint", self.root / "Tools" / "design-lint")
        (self.root / "docs" / "design").mkdir(parents=True)
        self.write("ShotDex/Features/Old/Old.swift", "let a = Color(.secondaryLabel)\n")
        self.lint("--update-baseline")

    def write(self, rel, text):
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def lint(self, *args):
        return subprocess.run([sys.executable, str(self.root / "Tools" / "design-lint"), *args],
                              cwd=self.root, capture_output=True, text=True)


class RatchetTests(RepoFixture):
    def test_the_seeded_repo_is_clean(self):
        self.assertEqual(self.lint().returncode, 0)

    def test_a_new_violation_fails_and_names_the_line(self):
        self.write("ShotDex/Features/New/New.swift", "import SwiftUI\nlet b = Color(.systemGray3)\n")
        run = self.lint()
        self.assertEqual(run.returncode, 1)
        self.assertRegex(run.stdout, r"New\.swift:2:\d+: warning: \[design-lint system-color\]")
        self.assertEqual(len(run.stdout.splitlines()), 1)

    def test_an_allow_needs_a_reason_of_three_characters(self):
        for comment, code in [("allow system-color — swatch", 0), ("allow system-color -- swatch", 0),
                              ("allow system-color: swatch", 0), ("allow system-color — abc", 0),
                              ("allow system-color—swatch", 0), ("allow system-color-swatch", 1),
                              ("allow system-color — ab", 1), ("allow system-color — a   ", 1),
                              ("allow system-color", 1), ("allow system-color, — swatch", 1)]:
            with self.subTest(comment=comment):
                self.write("ShotDex/Features/New/A.swift", f"let b = Color(.systemGray3) // design-lint: {comment}\n")
                run = self.lint()
                self.assertEqual(run.returncode, code)
                self.assertNotIn("unknown rule", run.stderr)

    def test_an_allow_above_covers_the_next_line_only(self):
        for text, code in [("// design-lint: allow divider — demo\nDivider()\n", 0),
                           ("// design-lint: allow divider — demo\n// more why\nDivider()\n", 0),
                           ("// design-lint: allow divider — demo\n\nDivider()\n", 1),
                           ("// design-lint: allow divider — demo\nlet x = 1\nDivider()\n", 1),
                           ("Divider(); let c = Color(.systemGray3) // design-lint: allow divider — demo\n", 1)]:
            with self.subTest(text=text):
                self.write("ShotDex/Features/New/A.swift", text)
                self.assertEqual(self.lint().returncode, code)

    def test_an_unknown_rule_in_an_allow_is_reported(self):
        self.write("ShotDex/Features/New/A.swift", "Divider() // design-lint: allow divider,bogus — demo\n")
        run = self.lint()
        self.assertEqual(run.returncode, 2)
        self.assertIn("unknown rule 'bogus'", run.stderr)

    def test_the_baseline_only_shrinks(self):
        self.write("ShotDex/Features/Old/Old.swift", "let a = Color(.secondaryLabel)\nlet c = Color(.separator)\n")
        self.assertEqual(self.lint("--update-baseline").returncode, 1)
        self.write("ShotDex/Features/Old/Old.swift", "let a = 1\n")
        self.assertRegex(self.lint().stderr, r"baseline can drop by 1\b")
        self.assertEqual(self.lint("--update-baseline").returncode, 0)
        self.assertNotIn("Old.swift", (self.root / "docs/design/lint-baseline.txt").read_text())

    def test_a_moved_file_can_be_rebaselined(self):
        (self.root / "ShotDex/Features/Old/Old.swift").unlink()
        self.write("ShotDex/Features/Moved/Old.swift", "let a = Color(.secondaryLabel)\n")
        self.assertEqual(self.lint().returncode, 1)
        self.assertEqual(self.lint("--update-baseline").returncode, 0)
        self.assertEqual(self.lint().returncode, 0)

    def test_a_broken_baseline_is_a_config_error_not_a_violation(self):
        (self.root / "docs/design/lint-baseline.txt").write_text("nonsense\n")
        run = self.lint()
        self.assertEqual(run.returncode, 2)
        self.assertIn("design-lint: error:", run.stderr)


class ExceptionAndContextTests(RepoFixture):
    def exceptions(self, *rows):
        (self.root / "docs/design/lint-exceptions.txt").write_text("\n".join(rows) + "\n")

    def test_an_exception_glob_stays_in_its_folder_and_rule(self):
        self.exceptions("ShotDex/Features/Photo/*.swift divider why")
        self.write("ShotDex/Features/Photo/A.swift", "Divider()\n")
        self.assertEqual(self.lint().returncode, 0)
        self.write("ShotDex/Features/Photo/Sub/B.swift", "Divider()\n")
        self.assertIn("Sub/B.swift", self.lint().stdout)
        (self.root / "ShotDex/Features/Photo/Sub/B.swift").unlink()
        self.write("ShotDex/Features/Photo/A.swift", "Divider()\nlet c = Color(.systemGray3)\n")
        self.assertEqual(self.lint().returncode, 1)

    def test_an_exception_glob_is_anchored_at_the_repo(self):
        self.exceptions("Features/Photo/*.swift divider why")
        self.write("ShotDex/Features/Photo/A.swift", "Divider()\n")
        self.assertEqual(self.lint().returncode, 1)

    def test_a_stale_exception_row_is_reported(self):
        self.exceptions("# comment", "", "ShotDex/Nowhere/*.swift divider why")
        run = self.lint()
        self.assertEqual(run.returncode, 2)
        self.assertRegex(run.stderr, r"lint-exceptions\.txt:3: .*matches nothing")

    def test_a_broken_exception_row_is_a_config_error(self):
        self.exceptions("ShotDex/A.swift divider")
        self.assertEqual(self.lint().returncode, 2)

    def test_a_menu_separator_is_not_a_divider_violation(self):
        for text, code in [('Menu("A") {\n  Button("x") {}\n  Divider()\n}\n', 0),
                           ("x.contextMenu {\n  Divider()\n}\n", 0),
                           ("func overflowMenuItems() -> some View {\n  Divider()\n}\n", 0),
                           ("VStack {\n  Divider()\n}\n", 1),
                           ("Menu {\n  VStack {\n    Divider()\n  }\n}\n", 1),
                           ("var body: some View {\n  Divider()\n}\n", 1),
                           ('Menu("A") {\n  Section("S") {}\n}\n', 0),
                           ('List {\n  Section("S") {}\n}\n', 1)]:
            with self.subTest(text=text):
                self.write("ShotDex/Features/New/A.swift", text)
                self.assertEqual(self.lint().returncode, code)

    def test_glyph_sizing_is_fine_outside_tier_d_only(self):
        glyph = 'Image(systemName: "x")\n  .font(.system(size: 13))\n'
        for folder, text, code in [("Library", glyph, 0), ("EditingTools", glyph, 0),
                                   ("Library", 'Text("x")\n  .font(.system(size: 13))\n', 1),
                                   ("Library", 'Image(systemName: "x")\n\n\n\n  .font(.system(size: 13))\n', 1),
                                   ("Editing", glyph, 1), ("Collage", glyph, 1), ("VideoStudio", glyph, 1),
                                   ("Watermark", glyph, 1), ("Compression", glyph, 1)]:
            with self.subTest(folder=folder, text=text):
                path = self.write(f"ShotDex/Features/{folder}/G.swift", text)
                self.assertEqual(self.lint().returncode, code)
                path.unlink()

    def test_theme_and_component_folders_are_not_linted(self):
        for folder in LINT.SKIP_DIRS:
            with self.subTest(folder=folder):
                path = self.write(f"{folder}X.swift", "Divider()\n")
                self.assertEqual(self.lint().returncode, 0)
                path.unlink()

    def test_paths_outside_the_app_are_refused_not_passed(self):
        for arg in ["../elsewhere.swift", "/tmp/x.swift", "Tools"]:
            with self.subTest(arg=arg):
                run = self.lint(arg)
                self.assertEqual(run.returncode, 2)
                self.assertIn("not linted", run.stderr)

    def test_path_mode_ratchets_only_the_named_files(self):
        self.write("ShotDex/Features/New/A.swift", "Divider()\n")
        self.assertEqual(self.lint("ShotDex/Features/Old/Old.swift").returncode, 0)
        self.assertEqual(self.lint("ShotDex/Features/New").returncode, 1)
        self.assertEqual(self.lint("ShotDex/Features/Gone.swift").returncode, 0)
        self.assertEqual(self.lint("--update-baseline", "ShotDex").returncode, 2)


class StopHookTests(RepoFixture):
    """build-check.py's lint step: what blocks the session, what is a note."""

    def setUp(self):
        super().setUp()
        self.hook = load("build_check", REPO / ".claude" / "hooks" / "build-check.py")
        self.hook.ROOT = self.root.resolve()

    def test_a_new_violation_in_an_edited_file_blocks(self):
        self.write("ShotDex/Features/New/New.swift", "let b = Color(.secondaryLabel)\n")
        issues, notes = self.hook.design_lint_issues(["ShotDex/Features/New/New.swift"])
        self.assertEqual(len(issues), 1)
        self.assertIn("[design-lint system-color]", next(iter(issues))[4])

    def test_someone_elses_violation_is_only_a_note(self):
        self.write("ShotDex/Features/New/New.swift", "let b = Color(.secondaryLabel)\n")
        issues, notes = self.hook.design_lint_issues(["ShotDex/Features/Other/Mine.swift"])
        self.assertEqual(issues, set())
        self.assertTrue(any("New.swift" in n for n in notes))

    def test_a_bash_edit_blocks_on_every_file(self):
        self.write("ShotDex/Features/New/New.swift", "let b = Color(.secondaryLabel)\n")
        issues, _ = self.hook.design_lint_issues(["<bash>"])
        self.assertEqual(len(issues), 1)

    def test_a_clean_lint_writes_the_smaller_baseline(self):
        self.write("ShotDex/Features/Old/Old.swift", "let a = 1\n")
        issues, notes = self.hook.design_lint_issues(["ShotDex/Features/Old/Old.swift"])
        self.assertEqual(issues, set())
        self.assertTrue(any(re.search(r"baseline 1\D+0", n) for n in notes))
        self.assertNotIn("Old.swift", (self.root / "docs/design/lint-baseline.txt").read_text())

    def test_a_broken_config_is_a_note_not_a_block(self):
        (self.root / "docs/design/lint-baseline.txt").write_text("nonsense\n")
        issues, notes = self.hook.design_lint_issues(["<bash>"])
        self.assertEqual(issues, set())
        self.assertTrue(any(n.startswith("design-lint: error:") for n in notes))

    def test_a_crashed_lint_is_a_note_not_a_block(self):
        (self.root / "Tools" / "design-lint").write_text("import sys\nprint('boom', file=sys.stderr)\nsys.exit(1)\n")
        issues, notes = self.hook.design_lint_issues(["<bash>"])
        self.assertEqual(issues, set())
        self.assertTrue(any("boom" in n for n in notes))

    def test_only_someone_elses_violation_is_not_read_as_a_crash(self):
        self.write("ShotDex/Features/New/New.swift", "Divider()\n")
        _, notes = self.hook.design_lint_issues(["ShotDex/Features/Other/Mine.swift"])
        self.assertFalse(any("exit 1" in n for n in notes))


class RepoIsCleanTest(unittest.TestCase):
    """A repo-state gate, not a unit test: it reads the live checkout, so
    another agent's uncommitted violation turns it red (the Stop hook only
    notes those)."""

    def test_the_real_app_has_no_new_violation(self):
        run = subprocess.run([sys.executable, str(TOOLS / "design-lint"), "--quiet"], cwd=REPO,
                             capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stdout[-2000:])


if __name__ == "__main__":
    unittest.main()
