shader_type canvas_item;
render_mode unshaded, blend_disabled;

// 原生 Evt_eftSET：GRP_MODE_GRAY（1）把之后绘制的画面转灰度，
// GRP_MODE_DARK（2）按 0x909090 压暗。
// 本材质挂在 `World` 的 `CanvasGroup` 上：`TEXTURE` 是这一组图层自己的渲染目标，不是屏幕纹理，
// 所以不触发 framebuffer 拷贝。灰度与压暗都是线性算子，对合成图与逐层施加等价。
uniform int mode = 1;
uniform vec3 dark_color = vec3(0.5647059, 0.5647059, 0.5647059);

void fragment() {
	vec4 source = texture(TEXTURE, UV);
	vec3 color = source.rgb;
	if (mode == 1) {
		float gray = floor(dot(color, vec3(0.299, 0.587, 0.114)) * 255.0) / 255.0;
		COLOR = vec4(vec3(gray), source.a);
	} else if (mode == 2) {
		COLOR = vec4(floor(color * dark_color * 255.0) / 255.0, source.a);
	} else {
		COLOR = vec4(color, source.a);
	}
}
