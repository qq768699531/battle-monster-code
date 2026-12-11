// All layers choose a pixel in the same actor space before sampling their own texture.
uniform vec4 actor_inverse_basis;
uniform vec2 actor_inverse_origin;
varying flat vec4 canvas_inverse_x;
varying flat vec4 canvas_inverse_y;
varying flat vec4 canvas_inverse_t;
varying flat vec4 layer_inverse_x;
varying flat vec4 layer_inverse_y;
varying flat vec4 layer_inverse_t;
varying vec4 vertex_color;

void vertex() {
	vertex_color = COLOR;
	mat4 inverse_canvas = inverse(CANVAS_MATRIX);
	canvas_inverse_x = inverse_canvas[0];
	canvas_inverse_y = inverse_canvas[1];
	canvas_inverse_t = inverse_canvas[3];
	mat4 inverse_actor = mat4(
		vec4(actor_inverse_basis.xy, 0.0, 0.0),
		vec4(actor_inverse_basis.zw, 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0),
		vec4(actor_inverse_origin, 0.0, 1.0));
	mat4 inverse_layer = inverse(inverse_actor * MODEL_MATRIX);
	layer_inverse_x = inverse_layer[0];
	layer_inverse_y = inverse_layer[1];
	layer_inverse_t = inverse_layer[3];
}

vec4 aligned_texture(sampler2D image, vec2 uv, vec2 pixel_size, vec2 fragment_position) {
	vec2 world_pos = (canvas_inverse_x * fragment_position.x +
		canvas_inverse_y * fragment_position.y + canvas_inverse_t).xy;
	vec2 actor_pos = actor_inverse_basis.xy * world_pos.x +
		actor_inverse_basis.zw * world_pos.y + actor_inverse_origin;
	// Matrix roundoff can put the same boundary on opposite sides in different canvas transforms.
	vec2 logical_pixel = floor(actor_pos + vec2(0.0001)) + vec2(0.5);
	vec2 layer_pos = (layer_inverse_x * actor_pos.x + layer_inverse_y * actor_pos.y + layer_inverse_t).xy;
	vec2 logical_layer_pos = (layer_inverse_x * logical_pixel.x +
		layer_inverse_y * logical_pixel.y + layer_inverse_t).xy;
	vec2 delta = floor(logical_layer_pos) + vec2(0.5) - layer_pos;
	vec2 layer_dx = dFdx(layer_pos);
	vec2 layer_dy = dFdy(layer_pos);
	float determinant = layer_dx.x * layer_dy.y - layer_dy.x * layer_dx.y;
	vec2 screen_delta = vec2(layer_dy.y * delta.x - layer_dy.x * delta.y,
		-layer_dx.y * delta.x + layer_dx.x * delta.y) / determinant;
	vec2 target_uv = uv + dFdx(uv) * screen_delta.x + dFdy(uv) * screen_delta.y;
	vec2 texel = (floor(target_uv / pixel_size) + vec2(0.5)) * pixel_size;
	return vertex_color * texture(image, texel);
}
