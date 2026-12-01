// 原生像素操作的唯一实现：把「源像素」算成「参与混合的颜色 + alpha」，混合本身交给固定功能。
//
// 原生 `JC_grpSetMODE` 改的是 GL 混合状态，GPU 在光栅化时顺手就混好，目标缓冲区从不被读回。
// 这里走同一条路：**本文件及其使用方一律不采样 screen_texture**——采样一次就会触发一次整屏
// framebuffer 拷贝，野外一屏几十个物件时那是主要卡顿来源（一个读屏图层一次整屏 blit）。
//
// 三份 wrapper 只差 `render_mode`，因为混合状态是编译期固定的，而原生模式落在三个方程里：
//   native_blend_mix.gdshader  0/8/14/18  `src*a + dst*(1-a)`
//   native_blend_mul.gdshader  20         `dst*src`（按 alpha 预混向 1，透明像素不压暗底图）
//   native_blend_add.gdshader  22/21/23   `dst + src*a`（21／23 只能近似，实测与结论见该文件头）
//
// 6 位取整（`limits = 31/63/31`）保留在源像素计算里，与原生软件路径逐位一致。
uniform int native_mode = 0;
uniform int native_alpha = 16;
uniform int native_brightness = 0;
uniform vec3 native_gray_channels = vec3(1.0);
uniform bool grayscale = false;
// 整屏填充（原生 `Map_eftDRAW`）：直接输出 tint，不取纹理颜色。
uniform bool fill = false;
uniform vec4 tint = vec4(1.0);

const vec3 NATIVE_LIMITS = vec3(31.0, 63.0, 31.0);

// 源像素 → 这一层要交给混合单元的颜色；alpha 缩放只用于原生 14 号（按参数与底图插值）。
vec4 native_blend_source(vec4 source) {
	if (fill) {
		return vec4(tint.rgb, tint.a);
	}
	if (grayscale) {
		vec3 bits = floor(source.rgb * 255.0 / vec3(8.0, 4.0, 8.0));
		float value = bits.r * 128.0 + bits.g * 160.0 + bits.b * 64.0;
		source.rgb = vec3(floor(value / 512.0) / 31.0,
			floor(value / 256.0) / 63.0, floor(value / 512.0) / 31.0);
	}
	vec3 source_bits = round(source.rgb * NATIVE_LIMITS) / NATIVE_LIMITS;
	// 0 号是纯覆盖、14 号只动 alpha：这两种不量化源颜色。
	vec3 result = source.rgb;
	float alpha_scale = 1.0;
	if (native_mode == 8) {
		vec3 bits = round(source.rgb * NATIVE_LIMITS);
		result = (bits + floor((NATIVE_LIMITS - bits) * float(native_brightness) / 256.0)) / NATIVE_LIMITS;
	} else if (native_mode == 14) {
		alpha_scale = float(native_alpha) / 16.0;
	} else if (native_mode == 18) {
		vec3 bits = round(source.rgb * NATIVE_LIMITS);
		float value = bits.r * 128.0 + bits.g * 160.0 + bits.b * 64.0;
		vec3 gray_bits = vec3(floor(value / 512.0), floor(value / 256.0), floor(value / 512.0));
		result = gray_bits * native_gray_channels / NATIVE_LIMITS;
	} else if (native_mode != 0) {
		// 20/21/22/23：源颜色进 6 位空间再参与运算（与原生的取整位置一致）。
		result = source_bits;
	}
	return vec4(result, source.a * alpha_scale);
}

// 0/8/14/18：直接交给标准 alpha 混合。
vec4 native_blend_mix_color(vec4 source) {
	return native_blend_source(source);
}

// 20：`dst * (1 - a + a*src)` = `dst * mix(1, src, a)`；透明像素乘 1，不压暗底图。
vec4 native_blend_mul_color(vec4 source) {
	vec4 value = native_blend_source(source);
	return vec4(mix(vec3(1.0), value.rgb, source.a), 1.0);
}

// 22：`dst + a*src`；21／23 同出口（加算近似）。
vec4 native_blend_add_color(vec4 source) {
	return native_blend_source(source);
}
