#!/usr/bin/env python3
"""Check first-party conditional expressions and control-flow nesting.

Batch files are limited to simple PowerShell launcher statements; unknown
syntax fails the check instead of being assumed to have no control flow.
"""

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
from tree_sitter import Language, Parser
import tree_sitter_glsl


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
SHADER_UNIFORM_HINT = re.compile(
    r"(\buniform[ \t]+[A-Za-z_]\w*[ \t]+[A-Za-z_]\w*[ \t]*)(:[^;=\r\n]*)(?=[;=])"
)
SHADER_BRANCHES = {
    "if_statement", "for_statement", "while_statement", "do_statement", "switch_statement",
}
CMD_STATEMENT = re.compile(
    r'@?echo[ \t]+off|setlocal|'
    r'(?:powershell|pwsh)[ \t]+-NoProfile[ \t]+-ExecutionPolicy[ \t]+Bypass'
    r'[ \t]+-File[ \t]+"%~dp0[A-Za-z0-9_.-]+\.ps1"[ \t]+%\*|'
    r'exit[ \t]+/b[ \t]+%ERRORLEVEL%',
    re.IGNORECASE,
)
CMD_COMMENT = re.compile(r'rem(?:[ \t]+[^&|<>^()%!\r\n]*)?', re.IGNORECASE)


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


def shader_parse_error(node):
    if node.is_error or node.is_missing:
        return node
    for child in node.children:
        error = shader_parse_error(child)
        if error is not None:
            return error
    return None


def shader_violations(source):
    results = []
    for token in SHADER_TOKENS.finditer(source):
        if token.lastgroup in {"unclosed_comment", "unclosed_string"}:
            raise ValueError(f"unterminated shader {token.lastgroup}")
        if token.lastgroup == "question":
            results.append(("ternary", source.count("\n", 0, token.start()) + 1))

    def mask_hint(match):
        return match.group(1) + re.sub(r"[^\r\n]", " ", match.group(2))

    parsed_source = SHADER_UNIFORM_HINT.sub(mask_hint, source).encode("utf-8")
    shader_parser = Parser(Language(tree_sitter_glsl.language()))
    root = shader_parser.parse(parsed_source).root_node
    if root.has_error:
        error = shader_parse_error(root)
        if error is None:
            raise ValueError("shader syntax cannot be parsed; no nesting result is available")
        snippet = error.text.decode("utf-8", errors="replace")
        raise ValueError(f"shader syntax cannot be parsed at line {error.start_point.row + 1}: {snippet!r}")

    def visit(node, depth, in_function):
        if node.type == "function_definition":
            depth = 0
            in_function = True
        is_elif = node.type == "if_statement" and node.parent.type == "else_clause"
        if in_function and node.type in SHADER_BRANCHES and not is_elif:
            depth += 1
            if depth == 4:
                results.append(("nesting", node.start_point.row + 1))
        for child in node.named_children:
            visit(child, depth, in_function)

    visit(root, 0, False)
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


def cmd_violations(source):
    for line_number, line in enumerate(source.splitlines(), 1):
        statement = line.strip()
        if not statement:
            continue
        if CMD_COMMENT.fullmatch(statement) or CMD_STATEMENT.fullmatch(statement):
            continue
        raise ValueError(f"unsupported batch syntax at line {line_number}: {line!r}")
    return []


def tracked_files():
    output = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard",
         "--", "*.gd", "*.py", "*.gdshader", "*.gdshaderinc", "*.ps1", "*.cmd", "*.bat",
         ":(exclude)addons/**"], cwd=ROOT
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
    if path.suffix.lower() == ".ps1":
        return powershell_violations(path)
    if path.suffix.lower() in {".cmd", ".bat"}:
        return cmd_violations(source)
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
    print(f"Checked {len(files)} files; batch files use a restricted launcher syntax.")
    if failed:
        return 2
    if totals:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
