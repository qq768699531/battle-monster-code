"""Validate the design catalog. Optional native inventory is read-only."""
import argparse
import csv
import json
import re
import struct
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent
HEAD = "id 模块 优先级 场景 前置与输入 操作 预期结果 原版依据 证据状态".split()
BOOKS = dict(combat="C", monsters="M", world="W", progress="P", online="N", catalog="D", sessions="S")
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
                     "test_native_market.py": ROOT.parents[1] / "tools/service/test_native_market.py",
                     "test_native_data.py": ROOT / "test_native_data.py"}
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


def event_targets(assets, cases_by_id):
    triggers = ["W001", "W002", "W003", "W004 W005", "W006", "W007",
                "W008 W009", "W006", "W006", "W010"]
    actions = defaultdict(list)
    for key, row in cases_by_id.items():
        if row[1] == "剧情指令" and row[3][:2].isdigit():
            actions[int(row[3][:2])].append(key)
    check(set(actions) == set(range(35)), "操作码 0–34 缺项")
    for path in sorted((assets / "evt").glob("*.qst")):
        data = path.read_bytes()
        count, = struct.unpack_from("<I", data)
        check(count > 0 and len(data) >= 4 + 11 * count, path)
        for index in range(count):
            code = data[4 + 11 * index]
            if index == 0:
                check(code < len(triggers), path)
                yield "剧情触发", f"{path.stem}#0", f"触发 {code}", triggers[code]
            else:
                check(code in actions, (path, index, code))
                yield "剧情步骤", f"{path.stem}#{index}", f"指令 {code:02}", " ".join(actions[code])


def table_targets(assets):
    refs = dict(attr="C126", basic="M047 M048", food="W112 W113 W114",
                guild="W105 W106", mon="M010 M039", skill="M056 M059",
                stts="M074 M075 M076")
    for name, related in refs.items():
        path = assets / "common" / f"item_{name}.dat"
        data = path.read_bytes()
        offsets = struct.unpack_from(f"<{data[0]}I", data, 1)
        for group, pos in enumerate(offsets):
            count_at = pos + 1 + data[pos]
            count = data[count_at]
            yield "数据组", f"{path.stem}#{group}", f"条数 {count}", "D014"
            for index, offset in enumerate(struct.unpack_from(f"<{count}I", data, count_at + 1)):
                check(offset < len(data), path)
                yield "数据条目", f"{path.stem}#{group}.{index}", "按组与条目索引定位", related
    for path in sorted((assets / "map").glob("*.mif")):
        yield "地图", path.stem, "按图内有效格及实际传送记录展开", "W063 W065 W066 W069 W071"


def quest_targets(assets):
    data = (assets / "qst/qstlist.sub").read_bytes()
    count, = struct.unpack_from("<I", data)
    offsets = struct.unpack_from(f"<{count}I", data, 4)
    for pointer, end in zip(offsets, [*offsets[1:], len(data)]):
        npc, size = struct.unpack_from("<BH", data, pointer)
        check(pointer + 3 + 21 * size == end, npc)
        for index in range(size):
            pos = pointer + 3 + 21 * index
            quest = data[pos]
            item, qty, gold, exp = struct.unpack_from("<HBII", data, pos + 10)
            expected = f"无加成时经验 {exp}，金币 {gold}，物品 {item}×{qty}"
            yield "支线任务", f"NPC{npc}/Q{quest}", expected, "D003 D005 W117 W123 W124 W126"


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
    assets = args.native / "native-assets"
    targets = [*event_targets(assets, rules), *quest_targets(assets), *table_targets(assets)]
    counts = Counter(row[0] for row in targets)
    check(all(counts[x] for x in ("剧情触发", "支线任务", "地图", "数据条目")), counts)
    check(len(set((t[0], t[1]) for t in targets)) == len(targets), "重复资源定位")
    for row in targets:
        check(set(row[3].split()) <= rules.keys(), row)
    references = defaultdict(set)
    for key, row in rules.items():
        for ref in row[7].split("；"):
            references[ref.split(":")[0]].add(key)
    print("symbols", len(functions), "referenced", len(references), "targets", len(targets), counts)
    if args.out:
        write_table(args.out / "targets.tsv", ["范围", "资源定位", "检查内容", "关联规则候选"], targets)
        write_table(args.out / "symbols.tsv", ["原版函数", "伪代码行数", "直接引用用例"],
                    ([k, v, " ".join(sorted(references.get(k, ())))] for k, v in sorted(functions.items())))


if __name__ == "__main__":
    main()
