"""按 sprite_index.gd 里的 Rect2 布局，把 native-assets 的 fbm 逐帧贴回图集 webp。

丢失的文件是 content/monsters/mon2/<物种>/<identity>.webp。原始打包器没有留档，
但布局仍完整记录在 engine/data/sprite_index/sprite_index.gd（frame-NNN → 图集 + Rect2），
tscn 里的 AtlasTexture 用的也是同一组坐标，因此按坐标贴回即可像素级复原。

用法：
    python tools/recover_monster_atlas.py --list            # 只统计
    python tools/recover_monster_atlas.py --only m_b_131_1  # 试一只
    python tools/recover_monster_atlas.py                   # 全量
"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import tempfile

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DECOMPILE = os.path.join(os.path.dirname(ROOT), "battle-monster-decompile")
SPRITE_INDEX = os.path.join(ROOT, "engine", "data", "sprite_index", "sprite_index.gd")
FBM_WEBP = os.path.join(DECOMPILE, "tools", "legacy", "fbm.py")

ENTRY = re.compile(
    r'"(?P<key>mon2/[^"]+)/frame-(?P<frame>\d+)": \["(?P<path>[^"]+)", '
    r'Rect2\((?P<x>-?[\d.]+), (?P<y>-?[\d.]+), (?P<w>[\d.]+), (?P<h>[\d.]+)\)\]'
)


def load_layout() -> dict[str, dict[int, tuple[float, float, float, float]]]:
    text = open(SPRITE_INDEX, encoding="utf-8").read()
    layout: dict[str, dict[int, tuple[float, float, float, float]]] = {}
    for match in ENTRY.finditer(text):
        identity = match.group("key").split("/", 1)[1]
        rect = (float(match.group("x")), float(match.group("y")),
                float(match.group("w")), float(match.group("h")))
        layout.setdefault(identity, {})[int(match.group("frame"))] = rect
    return layout


def species_dir(identity: str) -> str:
    head, _, tail = identity.rpartition("_")
    return head if head and tail.isdigit() else identity


def build(identity: str, rects: dict[int, tuple[float, float, float, float]], dry: bool) -> str | None:
    source = os.path.join(DECOMPILE, "native-assets", "mon2", identity + ".fbm")
    if not os.path.exists(source):
        return "缺少 fbm: " + source
    width = int(max(rect[0] + rect[2] for rect in rects.values()))
    height = int(max(rect[1] + rect[3] for rect in rects.values()))
    target = os.path.join(ROOT, "content", "monsters", "mon2", species_dir(identity),
                          identity + ".webp")
    if dry:
        return "%s  %dx%d  %d 帧" % (os.path.relpath(target, ROOT), width, height, len(rects))
    with tempfile.TemporaryDirectory() as work:
        subprocess.run([sys.executable, FBM_WEBP, "webp", source, work,
                        "--transparency", "native"], check=True,
                       stdout=subprocess.DEVNULL)
        atlas = Image.new("RGBA", (width, height), (0, 0, 0, 0))
        missing = 0
        for frame, (x, y, w, h) in rects.items():
            path = os.path.join(work, "frame-%03d.webp" % frame)
            if not os.path.exists(path):
                missing += 1
                continue
            image = Image.open(path).convert("RGBA")
            if image.size != (int(w), int(h)):
                image = image.resize((int(w), int(h)))
            atlas.paste(image, (int(x), int(y)))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        atlas.save(target, "WEBP", lossless=True, quality=100)
        if missing:
            return "%s  %dx%d  %d 帧（缺 %d 帧）" % (identity, width, height, len(rects), missing)
        return "%s  %dx%d  %d 帧" % (identity, width, height, len(rects))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--only", action="append", default=[])
    args = parser.parse_args()
    layout = load_layout()
    targets = args.only or sorted(layout)
    done = 0
    for identity in targets:
        result = build(identity, layout[identity], dry=args.list)
        print(("  " if result and not result.startswith("缺少") else "!! ") + str(result))
        if result and not result.startswith("缺少"):
            done += 1
    print("完成 %d / %d" % (done, len(targets)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
