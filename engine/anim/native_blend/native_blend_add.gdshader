// 混合状态：加算（`dst + src*a`）。承载原生 22 号加算，以及 21／23 号的**近似**：
//   22 `GRP_MODE_ADD`   = `lerp(dst, min(dst+src,1), src.a)` = `dst + a*src`，与混合单元逐像素等价；
//   21 `GRP_MODE_SCREEN`（`1-(1-d)(1-s)`）与 23／默认 `max(d, s)`（取大变亮）都依赖目标缓冲区、
//      且是非线性的，Godot 不暴露混合因子（没有 `INV_DST_COLOR`，也没有 MIN/MAX 方程），
//      所以在「不读屏」的前提下按加算落地：亮斑叠在暗底上时 `d+s` 与 `screen`／`max` 几乎重合，
//      差异集中在底图本身已经很亮的重叠区（加算会先撞顶）。逐屏实测差异见 `docs/PROGRESS.md`。
// 混合数学见 `native_blend.gdshaderinc`（唯一实现）。
shader_type canvas_item;
render_mode unshaded, blend_add;

#include "res://engine/anim/native_blend/native_blend.gdshaderinc"

void fragment() {
	COLOR = native_blend_add_color(COLOR);
}
