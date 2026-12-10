from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

import check_control_flow
from check_control_flow import (
    cmd_violations, gd_violations, powershell_violations, python_violations, shader_violations,
)


class ControlFlowChecks(unittest.TestCase):
    def test_tracked_files_excludes_vendored_addons(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            plugin = root / "addons" / "gut" / "test.gd"
            plugin.parent.mkdir(parents=True)
            plugin.write_text("extends Node\n", encoding="utf-8")
            (root / "own.gd").write_text("extends Node\n", encoding="utf-8")
            subprocess.run(["git", "-C", str(root), "add", "addons/gut/test.gd"], check=True)
            with mock.patch.object(check_control_flow, "ROOT", root):
                self.assertEqual(check_control_flow.tracked_files(), [root / "own.gd"])

    def test_gdscript_syntax_and_scopes(self):
        source = """\
func outer():
	for x: int in [1]:
		match x:
			1:
				if true:
					if true:
						pass
	var f = func():
		if true:
			if true:
				if true:
					pass
	var text = "one if two else three"
	var value = 1 if true else 2
"""
        self.assertEqual(gd_violations(source), [("nesting", 6), ("ternary", 14)])

    def test_python_elif_and_nested_functions(self):
        source = """\
def outer():
    if True:
        for item in []:
            while item:
                if item:
                    pass
    elif False:
        pass
    def inner():
        if True:
            if True:
                if True:
                    pass
    text = "x if y else z"
    value = 1 if True else 2
"""
        self.assertEqual(
            python_violations(source, "example.py"),
            [("nesting", 5), ("ternary", 15)],
        )

    def test_elif_is_not_a_nested_branch(self):
        source = """\
def f():
    if True:
        pass
    elif False:
        for item in []:
            while item:
                pass
"""
        self.assertEqual(python_violations(source, "example.py"), [])

    def test_python_else_contains_a_new_if(self):
        source = """\
def f():
    if True:
        pass
    else:
        if True:
            for item in []:
                while item:
                    pass
"""
        self.assertEqual(python_violations(source, "example.py"), [("nesting", 7)])

    def test_shader_comments_and_strings_are_not_ternaries(self):
        source = '// ?\n/* ? */\n#include "question?.gdshaderinc"\nfloat x = a ? b : c;\n'
        self.assertEqual(shader_violations(source), [("ternary", 4)])
        with self.assertRaises(ValueError):
            shader_violations("/* unterminated ?")

    def test_shader_nesting_else_if_and_uniform_hints(self):
        source = """\
shader_type canvas_item;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
void fragment() {
    if (true) {
    } else if (false) {
        for (int x = 0; x < 2; x++) {
            while (x > 0) {
                if (x > 1) { break; }
            }
        }
    } else {
        if (true) {}
    }
}
"""
        self.assertEqual(shader_violations(source), [("nesting", 8)])
        with self.assertRaisesRegex(ValueError, "shader syntax cannot be parsed"):
            shader_violations("void fragment() { if ( }")

    def test_powershell_uses_syntax_tree_and_function_boundaries(self):
        source = """\
function outer {
    if ($true) {
        foreach ($x in 1) {
            while ($x) {
                if ($x) { break }
                & { if ($true) { if ($true) { if ($true) {} } } }
            }
        }
    }
    $text = "?"
    # $true ? 1 : 2
    $value = $true ? 1 : 2
}
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.ps1"
            path.write_text(source, encoding="utf-8")
            self.assertEqual(powershell_violations(path), [("nesting", 5), ("ternary", 12)])
            path.write_text("function broken {", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "PowerShell parser failed"):
                powershell_violations(path)

    def test_batch_launcher_and_unsupported_syntax(self):
        source = ('@echo off\nrem ? if else\nsetlocal\n'
                  'powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run_tests.ps1" %*\n'
                  'exit /b %ERRORLEVEL%\n')
        self.assertEqual(cmd_violations(source), [])
        for statement in ["if exist x (echo x)", "rem comment & echo hidden", "call other.cmd",
                          "rem continuation ^", 'echo "quoted"']:
            with self.subTest(statement=statement):
                with self.assertRaisesRegex(ValueError, "unsupported batch syntax at line 1"):
                    cmd_violations(statement)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "unsupported.cmd"
            path.write_text("if exist x (echo x)\n", encoding="utf-8")
            checker = Path(__file__).with_name("check_control_flow.py")
            result = subprocess.run(
                [sys.executable, str(checker), str(path)], capture_output=True,
                encoding="utf-8", timeout=20,
            )
            self.assertEqual(result.returncode, 2)
            self.assertIn("unsupported batch syntax at line 1", result.stderr)
            self.assertIn("Traceback", result.stderr)

    def test_parser_error_returns_failure_with_original_traceback(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "broken.py"
            path.write_text("def broken(:\n", encoding="utf-8")
            checker = Path(__file__).with_name("check_control_flow.py")
            result = subprocess.run(
                [sys.executable, str(checker), str(path)], capture_output=True,
                encoding="utf-8", timeout=20,
            )
            self.assertEqual(result.returncode, 2)
            self.assertIn("Traceback", result.stderr)
            self.assertIn("SyntaxError", result.stderr)


if __name__ == "__main__":
    unittest.main()
