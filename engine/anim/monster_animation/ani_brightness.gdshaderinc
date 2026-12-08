uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform bool grayscale = false;

const float CHANNEL_MAX = 255.0;
const float RED_BLUE_CODE_DIVISOR = 8.0;
const float GREEN_CODE_DIVISOR = 4.0;
const float GRAY_RED_WEIGHT = 128.0;
const float GRAY_GREEN_WEIGHT = 160.0;
const float GRAY_BLUE_WEIGHT = 64.0;
const float GRAY_RED_BLUE_DIVISOR = 512.0;
const float GRAY_GREEN_DIVISOR = 256.0;
const float RED_BLUE_LEVELS = 31.0;
const float GREEN_LEVELS = 63.0;

vec4 ani_brightness_color(vec4 source) {
	vec3 rgb = mix(source.rgb, vec3(1.0), strength);
	if (grayscale) {
		float red5 = floor(source.r * CHANNEL_MAX / RED_BLUE_CODE_DIVISOR);
		float green6 = floor(source.g * CHANNEL_MAX / GREEN_CODE_DIVISOR);
		float blue5 = floor(source.b * CHANNEL_MAX / RED_BLUE_CODE_DIVISOR);
		float luminance = red5 * GRAY_RED_WEIGHT + green6 * GRAY_GREEN_WEIGHT + blue5 * GRAY_BLUE_WEIGHT;
		rgb = vec3(floor(luminance / GRAY_RED_BLUE_DIVISOR) / RED_BLUE_LEVELS,
			floor(luminance / GRAY_GREEN_DIVISOR) / GREEN_LEVELS,
			floor(luminance / GRAY_RED_BLUE_DIVISOR) / RED_BLUE_LEVELS);
	}
	return vec4(rgb, source.a);
}
