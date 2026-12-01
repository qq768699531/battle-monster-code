// 混合状态：加算（`dst + src*a`）。承载原生 22 号加算，以及 21／23 号的**近似**：
//   22 `GRP_MODE_ADD`   = `lerp(dst, min(dst+src,1), src.a)` = `dst + a*src`，与混合单元逐像素等价；
//   21 `GRP_MODE_SCREEN`（`1-(1-d)(1-s)`）与 23／默认 `max(d, s)`（取大变亮）都依赖目标缓冲区、
//      且是非线性的，Godot 不暴露混合因子（没有 `INV_DST_COLOR`，也没有 MIN/MAX 方程），
//      所以在「不读屏」的前提下按加算落地：亮斑叠在暗底上时 `d+s` 与 `screen`／`max` 几乎重合，
//      差异集中在底图本身已经很亮的重叠区（加算会先撞顶）。
//
// 实测（2026-12-01，固定背景 + 固定动作帧，13 个混合场景 / 616 帧，对旧读屏实现逐像素比对）：
//   差异像素占比 ≤1.88%、最大通道差 ≤97/255，全部落在 21／23 的亮斑重叠区与旧实现自带的 5 位取整；
//   `elogo`／`map11`／`map12`／`map13` 为 0 差异。光晕类（`book_monster_effect`、
//   `status_portrait_effect`）最明显：加算让光晕更亮更大。试过改走标准 alpha 混合，
//   结果更差（差异升到 2.01%、最大通道差 194）。结论：**保留加算近似**；若日后判定光晕不可接受，
//   唯一能完全还原的做法是给这两层单独保留一次读屏（整帧 1 次拷贝），代价是重新引入屏幕采样。
// 混合数学见 `native_blend.gdshaderinc`（唯一实现）。
shader_type canvas_item;
render_mode unshaded, blend_add;

#include "res://engine/anim/native_blend/native_blend.gdshaderinc"

void fragment() {
	COLOR = native_blend_add_color(COLOR);
}
