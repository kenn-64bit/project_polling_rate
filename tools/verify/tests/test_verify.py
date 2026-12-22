"""Unit tests of the verifier's pure helpers (stdlib unittest): globbing, change parsing, anti-cheat, baseline."""

from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("verify_core", HERE.parent / "verify.py")
verify = importlib.util.module_from_spec(spec)
sys.modules["verify_core"] = verify
spec.loader.exec_module(verify)


def anti_cheat(path: str, added: list[str], removed: list[str] | None = None) -> verify.Run:
    run = verify.Run()
    diffs = {path: {"added": list(enumerate(added, 1)), "removed": removed or []}}
    verify.check_anti_cheat(run, diffs)
    return run


class GlobTests(unittest.TestCase):
    def test_double_star_matches_root_and_nested(self) -> None:
        self.assertTrue(verify.matches("a.gd", ["**/*.gd"]))
        self.assertTrue(verify.matches("scripts/combat/a.gd", ["**/*.gd"]))
        self.assertFalse(verify.matches("scripts/a.py", ["**/*.gd"]))

    def test_protected_prefix_and_braces(self) -> None:
        self.assertTrue(verify.matches("tools/verify/verify.py", ["tools/verify/**"]))
        self.assertTrue(verify.matches("x/y.png", ["**/*.{png,svg}"]))
        self.assertFalse(verify.matches("tools/other.py", ["tools/verify/**"]))

    def test_paths_with_spaces(self) -> None:
        self.assertTrue(verify.matches("scripts/new file.gd", ["**/*.gd"]))


class ChangeParsingTests(unittest.TestCase):
    def test_rename_delete_modify(self) -> None:
        raw = "M\0a.gd\0D\0b.gd\0R100\0old name.gd\0new name.gd\0"
        changed, deleted, renamed = verify.parse_name_status(raw)
        self.assertEqual(sorted(changed), ["a.gd", "new name.gd"])
        self.assertEqual(sorted(deleted), ["b.gd", "old name.gd"])
        self.assertEqual(renamed, [("old name.gd", "new name.gd")])

    def test_path_outside_repo_is_rejected(self) -> None:
        with self.assertRaises(verify.HarnessError):
            verify.safe_path("../outside.txt")


class AntiCheatTests(unittest.TestCase):
    def test_bare_warning_ignore_fails(self) -> None:
        self.assertTrue(anti_cheat("a.gd", ["@warning_ignore"]).failed())

    def test_named_but_unexplained_warning_ignore_fails(self) -> None:
        self.assertTrue(anti_cheat("a.gd", ['@warning_ignore("unused_variable")', "var x: int = 1"]).failed())

    def test_explained_warning_ignore_passes(self) -> None:
        run = anti_cheat("a.gd", ["# signal is emitted from other classes", '@warning_ignore("unused_signal")'])
        self.assertFalse(run.failed())

    def test_noqa_needs_code_and_reason(self) -> None:
        marker = "# no" + "qa"  # built in pieces so this file does not trip its own check
        self.assertTrue(anti_cheat("a.py", [f"x = 1  {marker}"]).failed())
        self.assertTrue(anti_cheat("a.py", [f"x = 1  {marker}: E501"]).failed())
        self.assertFalse(anti_cheat("a.py", [f"x = 1  {marker}: E501 - long url"]).failed())

    def test_skip_needs_reason(self) -> None:
        self.assertTrue(anti_cheat("t.py", ["@unittest." + "skip"]).failed())
        self.assertFalse(anti_cheat("t.py", ['@unittest.skip("needs a GPU on CI")']).failed())

    def test_loosened_godot_warning_fails(self) -> None:
        run = anti_cheat(
            "project.godot", ["gdscript/warnings/untyped_declaration=0"], ["gdscript/warnings/untyped_declaration=2"]
        )
        self.assertTrue(run.failed())

    def test_stricter_godot_warning_passes(self) -> None:
        run = anti_cheat("project.godot", ["gdscript/warnings/shadowed_variable=2"], [])
        self.assertFalse(run.failed())

    def test_fewer_assertions_is_review_only(self) -> None:
        run = anti_cheat("tests/test_x.gd", [], ["_check(true, 'a')", "_check(true, 'b')"])
        self.assertFalse(run.failed())
        self.assertTrue(any("fewer assertions" in r for r in run.reviews))


class BaselineTests(unittest.TestCase):
    def test_only_new_findings_are_reported(self) -> None:
        old = verify.Finding("a.gd", 3, "gdlint", "bad name (function-name)")
        new = verify.Finding("a.gd", 9, "gdlint", "other problem (rule)")
        baseline = {verify.baseline_key(old): 1}
        fresh, covered = verify.apply_baseline([old, new], baseline)
        self.assertEqual(covered, 1)
        self.assertEqual([f.problem for f in fresh], ["other problem (rule)"])

    def test_a_second_copy_of_a_baselined_finding_is_new(self) -> None:
        f = verify.Finding("a.gd", 3, "gdlint", "bad name (function-name)")
        fresh, _ = verify.apply_baseline([f, f], {verify.baseline_key(f): 1})
        self.assertEqual(len(fresh), 1)


class ExitCodeTests(unittest.TestCase):
    def test_skip_is_neither_pass_nor_fail_and_the_first_of_1_3_4_wins(self) -> None:
        run = verify.Run()
        run.add("a", "SKIP", "n/a")
        self.assertEqual(run.exit_code(), 0)
        run.add("h", "NEEDS HUMAN")
        self.assertEqual(run.exit_code(), 4)
        run.add("c", "ERROR")
        self.assertEqual(run.exit_code(), 3)
        run.add("b", "FAIL")
        self.assertEqual(run.exit_code(), 1)


class BaselineChangeTests(unittest.TestCase):
    OLD = '{"approved_by": "me", "gdlint|a.gd|x": 2, "gdlint|b.gd|y": 1}'

    def ok(self, new: str | None, old: str | None = None) -> bool:
        return verify.baseline_change_ok(self.OLD if old is None else old, new)[0]

    def test_shrinking_is_accepted(self) -> None:
        self.assertTrue(self.ok('{"approved_by": "me", "gdlint|a.gd|x": 1}'))
        self.assertTrue(self.ok('{"approved_by": "me"}'))
        self.assertTrue(self.ok(self.OLD))  # unchanged, reordered or reformatted is not a change in content
        self.assertTrue(self.ok(None))  # deleting the file is an empty baseline

    def test_everything_else_needs_a_human(self) -> None:
        self.assertFalse(self.ok('{"approved_by": "me", "gdlint|a.gd|x": 3}'), "raised count")
        self.assertFalse(self.ok('{"approved_by": "me", "gdlint|c.gd|z": 1}'), "new key")
        self.assertFalse(self.ok('{"approved_by": "you", "gdlint|a.gd|x": 1}'), "approved_by changed")
        self.assertFalse(self.ok('{"gdlint|a.gd|x": 1}'), "approved_by removed")
        self.assertFalse(self.ok('{"approved_by": "me", "gdlint|a.gd|x": 1, "gdlint|a.gd|x": 1}'), "duplicate key")
        self.assertFalse(self.ok("{"), "invalid JSON")
        self.assertFalse(self.ok('{"approved_by": "me", "gdlint|a.gd|x": true}'), "not a count")
        self.assertFalse(verify.baseline_change_ok(None, self.OLD)[0], "first-time baseline")


class ShellQuotingTests(unittest.TestCase):
    def test_paths_with_spaces_and_metacharacters_stay_one_word(self) -> None:
        self.assertEqual(verify._dq("evals/my notes.md"), '"evals/my notes.md"')
        self.assertEqual(verify._dq('a"b$c`d'), '"a\\"b\\$c\\`d"')


if __name__ == "__main__":
    unittest.main()
