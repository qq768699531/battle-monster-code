// 混合状态：乘法（`dst*src`）。承载原生 20 号 `GRP_MODE_MULTIPLY`——
// 源颜色按 alpha 预混向 1 再交给混合单元，透明像素不把底图压暗（否则物件边缘出黑边）。
// 混合数学见 `native_blend.gdshaderinc`（唯一实现）。
shader_type canvas_item;
render_mode unshaded, blend_mul;

#include "res://engine/anim/native_blend/native_blend.gdshaderinc"

void fragment() {
	COLOR = native_blend_mul_color(COLOR);
}
