shader_type canvas_item;
render_mode unshaded, blend_disabled;

// 原生 Evt_eftSET：GRP_MODE_GRAY（1）把之后绘制的画面转灰度，
// GRP_MODE_DARK（2）按 0x909090 压暗。
// TEXTURE 是世界视图的现有渲染目标，不涉及 HUD 或额外的屏幕复制。
// 原版沙漠逐行横向偏移最多 2 个逻辑像素，64 行一个波长；默认速度每 3.2 秒循环。
// 连续正弦是对原版离散行位移的视觉近似；相位由场景动画驱动。
uniform int mode = 0;
uniform bool heat_haze = false;
uniform float heat_phase = 0.0;
uniform vec3 dark_color = vec3(0.5647059, 0.5647059, 0.5647059);

void fragment() {
	vec2 sample_uv = UV;
	if (heat_haze) {
		float row = UV.y / TEXTURE_PIXEL_SIZE.y;
		float phase = 6.28318530718 * (row / 64.0 + heat_phase);
		sample_uv.x = clamp(UV.x + sin(phase) * 2.0 * TEXTURE_PIXEL_SIZE.x,
			TEXTURE_PIXEL_SIZE.x * 0.5, 1.0 - TEXTURE_PIXEL_SIZE.x * 0.5);
	}
	vec4 source = texture(TEXTURE, sample_uv);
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
