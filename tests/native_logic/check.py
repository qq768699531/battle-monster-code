"""Validate the design catalog. Optional native inventory is read-only."""
import argparse
import csv
import json
import re
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent
HEAD = "id 模块 优先级 场景 前置与输入 操作 预期结果 原版依据 证据状态".split()
BOOKS = dict(combat="C", monsters="M", world="W", progress="P", online="N", catalog="D", sessions="S", windows="U")
REF = re.compile(r"(\w+):(\d+)(?:-(\d+))?")


def check(condition, where):
    if not condition:
        raise ValueError(where)


def cases(functions):
    result = {}
    for name, prefix in BOOKS.items():
        with (ROOT / (name + ".tsv")).open(encoding="utf-8-sig", newline="") as source:
            rows = csv.reader(source, delimiter="\t")
            check(next(rows) == HEAD, name)
            for n, row in enumerate(rows, 1):
                key = f"{prefix}{n:03}"
                check(len(row) == len(HEAD) and all(s.strip() for s in row), key)
                check(row[0] == key and key not in result, key)
                check(row[2] in {"P0", "P1", "P2"} and row[8] in {"已核实", "待取证"}, key)
                result[key] = row
    for row in result.values():
        for raw in row[7].split("；"):
            match = REF.fullmatch(raw)
            check(match, (row[0], raw))
            symbol, first, last = match.groups()
            end = int(last or first)
            check(0 < int(first) <= end, raw)
            if functions is not None:
                check(symbol in functions and end <= functions[symbol], (row[0], raw))
    return result


def check_execution(rules):
    seen = set()
    tests = {}
    results = Counter()
    python_suites = {"test_server.py": ROOT.parents[1] / "tools/service/test_server.py",
                     "test_native_rank.py": ROOT.parents[1] / "tools/service/test_native_rank.py",
                     "test_native_market.py": ROOT.parents[1] / "tools/service/test_native_market.py"}
    with (ROOT / "execution.tsv").open(encoding="utf-8-sig", newline="") as source:
        rows = csv.reader(source, delimiter="\t")
        check(next(rows) == "id 测试文件 测试函数 结果 备注".split(), "execution.tsv")
        for key, filename, name, result, note in rows:
            check(key in rules and key not in seen, key)
            seen.add(key)
            check(filename in python_suites or re.fullmatch(r"test_\w+\.gd", filename), filename)
            if filename not in tests:
                path = python_suites.get(filename, ROOT.parent / "unit" / filename)
                text = path.read_text(encoding="utf-8")
                pattern = r"^    def (test_\w+)\(" if filename in python_suites else r"^func (test_\w+)\("
                tests[filename] = set(re.findall(pattern, text, re.M))
            check(name in tests[filename], (key, filename, name))
            check(result in {"通过", "修复后通过", "部分验证", "等效验证", "失败", "移植差异", "项目规则"}, key)
            check(result == "通过" or note.strip() not in {"", "—"}, key)
            results[result] += 1
    gaps = set()
    with (ROOT / "gaps.tsv").open(encoding="utf-8-sig", newline="") as source:
        rows = csv.reader(source, delimiter="\t")
        check(next(rows) == ["id", "原因"], "gaps.tsv")
        for key, reason in rows:
            check(key in rules and key not in seen and key not in gaps, key)
            check(reason.strip() not in {"", "—"}, key)
            gaps.add(key)
    missing = rules.keys() - seen - gaps
    check(not missing, sorted(missing))
    print("execution", len(seen), results, "gaps", sorted(gaps))


def write_table(path, headers, rows):
    with path.open("w", encoding="utf-8-sig", newline="") as target:
        writer = csv.writer(target, delimiter="\t", lineterminator="\n")
        writer.writerow(headers)
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--native", type=Path, help="Local decompile repository")
    parser.add_argument("--out", type=Path, help="Export design and optional native inventory")
    args = parser.parse_args()
    functions = None
    if args.native:
        source = args.native / "ida/ida_snapshot/functions.jsonl"
        with source.open(encoding="utf-8") as records:
            functions = {r["name"]: len((r["pseudocode"] or "").splitlines())
                         for r in map(json.loads, records)}
    rules = cases(functions)
    check_execution(rules)
    print(len(rules), Counter(r[2] for r in rules.values()), Counter(r[8] for r in rules.values()))
    if args.out:
        args.out.mkdir(parents=True, exist_ok=True)
        write_table(args.out / "cases.tsv", HEAD, rules.values())
    if not args.native:
        return
    references = defaultdict(set)
    for key, row in rules.items():
        for ref in row[7].split("；"):
            references[ref.split(":")[0]].add(key)
    print("symbols", len(functions), "referenced", len(references))
    if args.out:
        write_table(args.out / "symbols.tsv", ["原版函数", "伪代码行数", "直接引用用例"],
                    ([k, v, " ".join(sorted(references.get(k, ())))] for k, v in sorted(functions.items())))


if __name__ == "__main__":
    main()
