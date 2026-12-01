shader_type canvas_item;
// 标题背景对象（Loop）的图层后处理：不再叠黑做边缘渐变，而是调整整组图层的对比度
// （黑电平压到纯黑、亮部拉开）。近黑的图像边界因此变成纯黑并与背景融合，图层内容本身保留。
// 材质挂在 `title_loop` 的 `CanvasGroup` 上：`TEXTURE` 是这组图层自己的渲染目标，不读屏幕。
render_mode unshaded;
uniform float contrast = 1.6;

void fragment() {
	vec4 source = texture(TEXTURE, UV);
	vec3 adjusted = clamp((source.rgb - 0.5) * contrast + 0.5, 0.0, 1.0);
	// 保留组自身的 alpha：组外没有图层的像素不能被填成黑块。
	COLOR = vec4(adjusted, source.a);
}
