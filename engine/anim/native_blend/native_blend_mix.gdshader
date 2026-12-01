// 混合状态：标准 alpha（`src*a + dst*(1-a)`）。承载原生 0 覆盖、8 朝白提亮、14 参数插值、
// 18 灰度——这四种都只依赖源像素，混合数学见 `native_blend.gdshaderinc`（唯一实现）。
shader_type canvas_item;
render_mode unshaded;

#include "res://engine/anim/native_blend/native_blend.gdshaderinc"

void fragment() {
	COLOR = native_blend_mix_color(COLOR);
}
