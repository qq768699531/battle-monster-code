#!/usr/bin/env python3
"""Check first-party conditional expressions and control-flow nesting."""

import argparse
import ast
from collections import Counter
from pathlib import Path
import re
import subprocess
import sys
import traceback

from gdtoolkit.parser import parser
from lark import Tree
from lark.exceptions import LarkError


ROOT = Path(__file__).resolve().parent.parent
GD_FUNCTIONS = {"func_def", "static_func_def", "lambda"}
GD_BRANCHES = {
    "if_branch", "elif_branch", "else_branch", "for_stmt",
    "for_stmt_typed", "while_stmt", "match_stmt",
}
PY_FUNCTIONS = (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda)
PY_BRANCHES = (ast.If, ast.For, ast.AsyncFor, ast.While, ast.Match, ast.Try, ast.TryStar)
SHADER_TOKENS = re.compile(
    r'(?P<block>/\*[\s\S]*?\*/)|(?P<line>//[^\r\n]*)|'
    r'(?P<string>"(?:\\.|[^"\\])*")|(?P<question>\?)|'
    r'(?P<unclosed_comment>/\*)|(?P<unclosed_string>")'
)


def gd_violations(source):
    results = []
    root = parser.parse(source, gather_metadata=True)

    def visit(node, depth, in_function):
        if not isinstance(node, Tree):
            return
        kind = str(node.data)
        if kind in GD_FUNCTIONS:
            depth = 0
            in_function = True
        if kind == "test_expr" and any(str(child) == "if" for child in node.children):
            results.append(("ternary", node.meta.line))
        if in_function and kind in GD_BRANCHES:
            depth += 1
            if depth == 4:
                results.append(("nesting", node.meta.line))
        for child in node.children:
            visit(child, depth, in_function)

    visit(root, 0, False)
    return results


def python_violations(source, filename):
    results = []
    root = ast.parse(source, filename=filename)

    def visit(node, depth, in_function, parent):
        if isinstance(node, PY_FUNCTIONS):
            depth = 0
            in_function = True
        if isinstance(node, ast.IfExp):
            results.append(("ternary", node.lineno))
        is_elif = (
            isinstance(node, ast.If)
            and isinstance(parent, ast.If)
            and node in parent.orelse
            and node.col_offset == parent.col_offset
        )
        if in_function and isinstance(node, PY_BRANCHES) and not is_elif:
            depth += 1
            if depth == 4:
                results.append(("nesting", node.lineno))
        for child in ast.iter_child_nodes(node):
            visit(child, depth, in_function, node)

    visit(root, 0, False, None)
    return results


def shader_violations(source):
    results = []
    for token in SHADER_TOKENS.finditer(source):
        if token.lastgroup in {"unclosed_comment", "unclosed_string"}:
            raise ValueError(f"unterminated shader {token.lastgroup}")
        if token.lastgroup == "question":
            results.append(("ternary", source.count("\n", 0, token.start()) + 1))
    return results


def powershell_violations(path):
    command = [
        "pwsh", "-NoProfile", "-NonInteractive", "-File",
        str(ROOT / "tools" / "check_powershell_control_flow.ps1"), "-Path", str(path),
    ]
    output = subprocess.run(command, capture_output=True, text=True, encoding="utf-8", check=False)
    if output.returncode:
        raise ValueError(f"PowerShell parser failed: {output.stderr.strip()}")
    results = []
    for line in output.stdout.splitlines():
        rule, number = line.split("|")
        results.append((rule, int(number)))
    return results


def tracked_files():
    output = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard",
         "--", "*.gd", "*.py", "*.gdshader", "*.gdshaderinc", "*.ps1"], cwd=ROOT
    )
    return [ROOT / path for path in output.decode("utf-8").split("\0") if path]


def check_file(path):
    source = path.read_text(encoding="utf-8-sig")
    if path.suffix == ".gd":
        return gd_violations(source)
    if path.suffix == ".py":
        return python_violations(source, str(path))
    if path.suffix in {".gdshader", ".gdshaderinc"}:
        return shader_violations(source)
    if path.suffix == ".ps1":
        return powershell_violations(path)
    raise ValueError(f"unsupported file: {path}")


def main():
    arguments = argparse.ArgumentParser(description=__doc__)
    arguments.add_argument("paths", nargs="*", type=Path)
    arguments.add_argument("--summary", action="store_true")
    options = arguments.parse_args()
    files = options.paths
    if not files:
        files = tracked_files()
    totals = Counter()
    failed = False
    for path in files:
        try:
            violations = check_file(path)
        except (OSError, SyntaxError, ValueError, LarkError) as error:
            print(f"{path}: {error}", file=sys.stderr)
            traceback.print_exception(error, file=sys.stderr)
            failed = True
            continue
        for rule, line in violations:
            totals[(path.suffix, rule)] += 1
            if not options.summary:
                print(f"{path}:{line}: {rule}")
    for (suffix, rule), count in sorted(totals.items()):
        print(f"{suffix} {rule}: {count}")
    print(f"Checked {len(files)} files; shader nesting and CMD are not checked.")
    if failed:
        return 2
    if totals:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
