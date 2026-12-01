shader_type canvas_item;
// 标题背景图层的对比度调整（黑电平压到纯黑、亮部拉开）：近黑的图像边界因此变成纯黑并与
// 背景融合，图层内容本身保留。
// 这是**逐层**的源像素运算（`COLOR` 已含纹理采样），不读屏幕、不需要拷贝点，也不依赖
// `CanvasGroup`（实测组捕获不到这批帧精灵，会输出空白）。
render_mode unshaded;
uniform float contrast = 1.6;

void fragment() {
	COLOR.rgb = clamp((COLOR.rgb - 0.5) * contrast + 0.5, 0.0, 1.0);
}
