shader_type canvas_item;

// 灰阶（原生 `GRP_MODE_GRAY`）的逐像素公式，取自 `EFC_pixel_GRAY_Proc`。
// `JC_grpSetMODE` 的 default 分支把 17（`GRP_MODE_TYPE.GRP_MODE_GRAY`）直接写进
// `PixelData.pixel_operation_index`，`JC_pxlInitialize` 再把 `PixelProc[17]` 填成该函数；
// `EFC_pixel_GRAY_Proc:6-9` 等价于：
//   灰阶码 g5 = (R5*128 + G6*160 + B5*64) >> 9
//   输出 565 = RGB565(R5 = g5, G6 = 同一和值 >>8, B5 = g5)
// 其中 160 = `src & 0x7E0` 的 32 基项 + `(src << 21) >> 26 << 7` 的 128 补项（G6 权重）。
// 原生源像素本来就在 565 帧缓冲里，8 位贴图进来时按 `EX_grpGetPixelFromRGB` 的 >>3／>>2 截断量化。

#include "res://engine/anim/monster_animation/ani_brightness.gdshaderinc"

void fragment() {
	COLOR = ani_brightness_color(COLOR);
}
