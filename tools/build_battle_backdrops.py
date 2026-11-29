"""生成战斗背景的图集与场景：原生 `obj/map<N>.ani` + `obj/map<N>_<层>_<变体>.fbm`。

原生 `Battle_mapDraw` 画四层：a（后景）、b（地面）、c（前景）、d（顶景），
`Battle_Map_resLOAD` 按战斗背景号（`n99`，十位是组、个位是 a 变体）加载
`obj/map<组>_a_<变体>`、`_b_1`、`_c_1`、`_d_1` 四张图集与 `obj/map<组>.ani`。

本工具把每张图集按 ANI 的图层几何烤成场景（与 `castle_back/ground/front` 同一套结构）：
`back`（a）、`ground`（b）、`front`（c）、`top`（d）。图集按原始 identity 共享放在
`backdrops/atlas/`，场景按战斗背景号放在 `backdrops/map<号>/`。

用法（在 battle-monster-code 根执行）：
    python tools/build_battle_backdrops.py --check   # 只重生成 31 号并与 castle_* 比对
    python tools/build_battle_backdrops.py           # 全量生成
"""
from __future__ import annotations

import argparse
import math
import os
import re
import sys
import tempfile

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DECOMPILE = os.path.join(os.path.dirname(ROOT), "battle-monster-decompile")
OBJ = os.path.join(DECOMPILE, "native-assets", "obj")
OUT = os.path.join(ROOT, "game", "battle", "presentation", "backdrops")
CASTLE = os.path.join(ROOT, "game", "battle", "presentation")

sys.path.insert(0, os.path.join(DECOMPILE, "tools", "legacy"))
import ani  # noqa: E402
import fbm  # noqa: E402

## 原生 `BattleCanvas_load:42-57`：世界地图图标 → 两选一的战斗背景号。
V25 = [11, 12, 21, 21, 31, 31, 13, 22, 41, 42, 51, 51]
## 同上 `:44-47`：战斗类型 5..9（联网）从这九个号里随机。
V26 = [11, 12, 13, 21, 22, 31, 41, 42, 51]

## 战斗背景号 → 各层图集 identity。号码十位是 ANI 组（`obj/map<组>.ani` 提供图层几何），
## 个位只在 a 层选变体；21／22 的 b／c 来自 2 组、a／d 分别来自 2 组与 1 组。
BACKDROPS = {
    11: {"back": "map1_a_1", "ground": "map1_b_1", "front": "map1_c_1", "top": "map1_d_1"},
    12: {"back": "map1_a_2", "ground": "map1_b_1", "front": "map1_c_1", "top": "map1_d_1"},
    13: {"back": "map1_a_3", "ground": "map1_b_1", "front": "map1_c_1", "top": "map1_d_1"},
    21: {"back": "map2_a_1", "ground": "map2_b_1", "front": "map2_c_1", "top": "map1_d_1"},
    22: {"back": "map1_a_3", "ground": "map2_b_1", "front": "map2_c_1", "top": "map1_d_1"},
    31: {"back": "map3_a_1", "ground": "map3_b_1", "front": "map3_c_1"},
    41: {"back": "map4_a_1", "ground": "map4_b_1", "front": "map4_c_1"},
    42: {"back": "map4_a_2", "ground": "map4_b_1", "front": "map4_c_1"},
    51: {"back": "map5_a_1", "ground": "map5_b_1"},
}
## 四层在原生的绘制顺序（`Battle_mapDraw` 的四次 `Object_drawBASIC`）：a、b → 对象 → c、d。
ROLE_ACTION = {"back": 0, "ground": 1, "front": 2, "top": 3}


## 31 号不生成：迁移时已入库的 `castle_back/ground/front` 就是它的三层（与本工具的
## 输出逐像素一致，`--check` 以它们为基准），直接沿用，避免同一份图集存两份。
DEFAULT_IDS = [backdrop_id for backdrop_id in sorted(BACKDROPS) if backdrop_id != 31]


def fail(message: str) -> None:
    raise SystemExit(message)


def load_ani(group: int) -> dict:
    path = os.path.join(OBJ, "map%d.ani" % group)
    if not os.path.exists(path):
        fail("缺少 ANI: " + path)
    with open(path, "rb") as handle:
        doc, _, _ = ani._decode(handle.read())
    return doc


def load_frames(identity: str) -> list[Image.Image]:
    path = os.path.join(OBJ, identity + ".fbm")
    if not os.path.exists(path):
        fail("缺少 fbm: " + path)
    data = fbm.load_fbm(path)
    frames = []
    for index in range(int(data["frameCount"])):
        rendered = fbm.render_fbm_frame(data, index, transparency="native", color_mode="original")
        frames.append(Image.frombytes("RGBA", (int(rendered["width"]), int(rendered["height"])),
                                      bytes(rendered["rgba"])))
    return frames


def pack(frames: list[Image.Image]) -> tuple[Image.Image, list[tuple[int, int, int, int]]]:
    """原打包器是均匀网格：列数 = ceil(sqrt(帧数))，每格取最大帧宽高，按行排。"""
    count = len(frames)
    columns = max(1, math.ceil(math.sqrt(count)))
    rows = math.ceil(count / columns)
    cell_w = max(frame.width for frame in frames)
    cell_h = max(frame.height for frame in frames)
    atlas = Image.new("RGBA", (columns * cell_w, rows * cell_h), (0, 0, 0, 0))
    rects = []
    for index, frame in enumerate(frames):
        x = (index % columns) * cell_w
        y = (index // columns) * cell_h
        atlas.paste(frame, (x, y))
        rects.append((x, y, frame.width, frame.height))
    return atlas, rects


def layer_transform(layer: dict, size: tuple[int, int]) -> tuple[float, ...]:
    """ANI 图层 → Godot Transform2D：`Object_drawSPRITE` 的屏幕点 (x, y) 取反，
    镜像位（slot_flags 的 0x40）用 scale.x = −1 并平移到右边缘。"""
    width = size[0]
    x = -int(layer.get("x", 0))
    y = -int(layer.get("y", 0))
    mirror = int(layer.get("slot_flags", 0)) >> 6
    if mirror & 1:
        return (-1, 0, 0, 1, x + width, y)
    return (1, 0, 0, 1, x, y)


def transform_text(value: tuple[float, ...]) -> str:
    return "Transform2D(%s)" % ", ".join(str(int(v)) if float(v).is_integer() else str(v)
                                         for v in value)


def atlas_block(identity: str, rects: list[tuple[int, int, int, int]]) -> tuple[str, str]:
    ext_id = "Sheet_" + identity
    lines = ['[ext_resource type="Texture2D" path="res://game/battle/presentation/backdrops/atlas/'
             + identity + '.webp" id="' + ext_id + '"]']
    for index, (x, y, w, h) in enumerate(rects):
        lines += ["", '[sub_resource type="AtlasTexture" id="Atlas_%03d"]' % index,
                  "atlas = ExtResource(%s)" % dump_str(ext_id),
                  "region = Rect2(%d, %d, %d, %d)" % (x, y, w, h)]
    return "\n".join(lines), ext_id


def dump_str(value: str) -> str:
    return '"' + value + '"'


def animation_block(clip: str, frame: dict, rect_indices: list[int],
                    transforms: list[tuple[float, ...]], bounds: tuple[int, int, int, int],
                    frame_count: int, layer_count: int) -> str:
    lines = ["[sub_resource type=\"Animation\" id=\"%s\"]" % clip,
             "resource_local_to_scene = true",
             "resource_name = \"%s\"" % clip,
             "length = 0.05", "step = 0.05", "loop_mode = 0",
             "metadata/frame_count = %d" % frame_count,
             "metadata/bounds = Rect2(%d, %d, %d, %d)" % bounds]
    track = 0
    lines += _track(track, ".:metadata/frame_motion", "[Vector2(0, 0)]")
    track += 1
    present = len(frame["layers"])
    for index in range(layer_count):
        if index < present:
            lines += _track(track, "Layer%03d:texture" % index,
                            "[SubResource(\"Atlas_%03d\")]" % rect_indices[index])
            track += 1
            lines += _track(track, "Layer%03d:transform" % index,
                            "[" + transform_text(transforms[index]) + "]")
            track += 1
        lines += _track(track, "Layer%03d:visible" % index,
                        "[true]" if index < present else "[false]")
        track += 1
        lines += _track(track, "Layer%03d:material" % index, "[null]")
        track += 1
        lines += _track(track, "Buffer%03d:copy_mode" % index, "[0]")
        track += 1
    return "\n".join(lines)


def _track(index: int, path: str, value: str) -> list[str]:
    return ["tracks/%d/type = \"value\"" % index,
            "tracks/%d/path = NodePath(\"%s\")" % (index, path),
            "tracks/%d/interp = 0" % index,
            "tracks/%d/keys = {" % index,
            '"times": PackedFloat32Array(0),',
            '"transitions": PackedFloat32Array(1),',
            '"update": 1,',
            '"values": ' + value,
            "}"]


def bounds_of(frames: list[dict], rects: list[tuple[int, int, int, int]],
              transforms: list[list[tuple[float, ...]]]) -> tuple[int, int, int, int]:
    xs, ys = [], []
    for frame_index, frame in enumerate(frames):
        for layer_index, _layer in enumerate(frame["layers"]):
            x0 = transforms[frame_index][layer_index][4]
            y0 = transforms[frame_index][layer_index][5]
            _rx, _ry, w, h = rects[int(frame["layers"][layer_index]["image"])]
            xs += [x0, x0 + w]
            ys += [y0, y0 + h]
    return (int(min(xs)), int(min(ys)), int(max(xs) - min(xs)), int(max(ys) - min(ys)))


def build_role(backdrop_id: int, role: str, identity: str, group: int, out_dir: str) -> list[str]:
    doc = load_ani(group)
    action = ROLE_ACTION[role]
    actions = doc["actions"]
    if action >= len(actions) or not any(frame["layers"] for frame in actions[action]["frames"]):
        return []
    frames = load_frames(identity)
    atlas, rects = pack(frames)
    os.makedirs(os.path.join(out_dir, "atlas"), exist_ok=True)
    atlas.save(os.path.join(out_dir, "atlas", identity + ".webp"), "WEBP", lossless=True, quality=100)
    atlas_text, _ext = atlas_block(identity, rects)
    action_frames = actions[action]["frames"]
    rect_indices = [[int(layer["image"]) for layer in frame["layers"]] for frame in action_frames]
    transforms = [[layer_transform(layer, (rects[int(layer["image"])][2],
                                           rects[int(layer["image"])][3]))
                   for layer in frame["layers"]] for frame in action_frames]
    bounds = bounds_of(action_frames, rects, transforms)
    max_layers = max(len(frame["layers"]) for frame in action_frames)
    clips = ["action_%03d" % index for index in range(len(action_frames))]
    parts = ["[gd_scene load_steps=%d format=3]" % (2 + len(rects) + len(clips) + 1), "",
             atlas_text]
    parts += ["", animation_block("RESET", action_frames[0], rect_indices[0], transforms[0],
                                  bounds, len(action_frames), max_layers)]
    for clip, frame, indices, transform in zip(clips, action_frames, rect_indices, transforms):
        parts += ["", animation_block(clip, frame, indices, transform, bounds,
                                      len(action_frames), max_layers)]
    parts += ["", '[sub_resource type="AnimationLibrary" id="Library"]', "_data = {",
              '&"RESET": SubResource("RESET"),']
    parts += ['&"%s": SubResource("%s"),' % (clip, clip) for clip in clips]
    parts += ["}", ""]
    root = "%s_%s" % ("map%d" % backdrop_id, role)
    parts += ['[node name="%s" type="Node2D"]' % root, "texture_filter = 1",
              "metadata/frame_motion = Vector2(0, 0)", ""]
    for index in range(max_layers):
        frame_index = next((fi for fi, frame in enumerate(action_frames)
                            if index < len(frame["layers"])), 0)
        parts += ['[node name="Buffer%03d" type="BackBufferCopy" parent="."]' % index,
                  "copy_mode = 0", "",
                  '[node name="Layer%03d" type="Sprite2D" parent="."]' % index,
                  "centered = false",
                  'texture = SubResource("Atlas_%03d")' % rect_indices[frame_index][index],
                  "transform = " + transform_text(transforms[frame_index][index]), ""]
        if index >= len(action_frames[0]["layers"]):
            parts[-1] = "visible = false"
            parts.append("")
    parts += ['[node name="AnimationPlayer" type="AnimationPlayer" parent="."]',
              'autoplay = "%s"' % clips[0], 'libraries = { &"": SubResource("Library") }', ""]
    target = os.path.join(out_dir, "map%d" % backdrop_id, role + ".tscn")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(parts))
    return [target]


def build(ids: list[int], out_dir: str) -> list[str]:
    written: list[str] = []
    for backdrop_id in ids:
        roles = BACKDROPS[backdrop_id]
        group = backdrop_id // 10
        for role, identity in roles.items():
            written += build_role(backdrop_id, role, identity, group, out_dir)
    return written


## 比对：生成的 31 号与现有 castle_* 三张图集逐像素、场景图层几何逐项。
def check() -> int:
    problems = 0
    with tempfile.TemporaryDirectory() as work:
        build([31], work)
        expected = {"back": "castle_back", "ground": "castle_ground", "front": "castle_front"}
        for role, castle in expected.items():
            identity = BACKDROPS[31][role]
            got = Image.open(os.path.join(work, "atlas", identity + ".webp")).convert("RGBA")
            want = Image.open(os.path.join(CASTLE, castle, castle + ".webp")).convert("RGBA")
            if got.size != want.size or got.tobytes() != want.tobytes():
                problems += 1
                print("图集不一致: %s（生成 %s vs 现有 %s）" % (identity, got.size, want.size))
            else:
                print("图集一致: %s" % identity)
            layers_got, layers_want = _layers(os.path.join(work, "map31", role + ".tscn")), \
                _layers(os.path.join(CASTLE, castle, castle + ".tscn"))
            if layers_got != layers_want:
                problems += 1
                print("图层不一致: %s\n  生成 %s\n  现有 %s" % (role, layers_got, layers_want))
            else:
                print("图层一致: %s（%d 层）" % (role, len(layers_got)))
    print("比对%s" % ("通过" if problems == 0 else "失败：%d 处" % problems))
    return problems


def _layers(path: str) -> list[tuple[str, str]]:
    text = open(path, encoding="utf-8").read()
    regions = dict(re.findall(
        r'\[sub_resource type="AtlasTexture" id="([^"]+)"\]\natlas = [^\n]*\nregion = (Rect2\([^)]*\))',
        text))
    result = []
    for block in re.finditer(r'\[node name="Layer\d+"[^\]]*\]\n(.*?)(?=\n\n|\Z)', text, re.S):
        body = block.group(1)
        transform = re.search(r"transform = (Transform2D\([^)]*\))", body)
        texture = re.search(r'texture = SubResource\("([^"]+)"\)', body)
        result.append((transform.group(1) if transform else "",
                       regions.get(texture.group(1), "") if texture else ""))
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="只重生成 31 号并与 castle_* 比对")
    parser.add_argument("--only", type=int, action="append", help="只生成指定背景号")
    args = parser.parse_args()
    if args.check:
        return 1 if check() else 0
    ids = args.only if args.only else DEFAULT_IDS
    written = build(ids, OUT)
    print("生成 %d 个文件：" % len(written))
    for path in written:
        print("  " + os.path.relpath(path, ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main())
