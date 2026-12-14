// All layers choose a pixel in the same actor space before sampling their own texture.
uniform vec4 actor_basis;
uniform vec2 actor_origin;
uniform vec4 layer_basis;
uniform vec2 layer_origin;
uniform vec4 layer_bounds;
uniform vec4 clip_bounds;
uniform vec2 uv_direction;
varying flat vec2 screen_inverse_x;
varying flat vec2 screen_inverse_y;
varying flat vec2 screen_origin;
varying flat vec2 screen_basis_x;
varying flat vec2 screen_basis_y;
varying flat vec2 layer_inverse_x;
varying flat vec2 layer_inverse_y;
varying flat vec2 layer_inverse_t;
varying flat vec2 layer_basis_x;
varying flat vec2 layer_basis_y;
varying flat vec2 layer_grid_origin;
varying vec4 vertex_color;

void vertex() {
	vertex_color = COLOR;
	mat4 actor = mat4(
		vec4(actor_basis.xy, 0.0, 0.0),
		vec4(actor_basis.zw, 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0),
		vec4(actor_origin, 0.0, 1.0));
	mat4 screen_actor = CANVAS_MATRIX * actor;
	mat4 inverse_screen_actor = inverse(screen_actor);
	screen_inverse_x = inverse_screen_actor[0].xy;
	screen_inverse_y = inverse_screen_actor[1].xy;
	screen_origin = screen_actor[3].xy;
	screen_basis_x = screen_actor[0].xy;
	screen_basis_y = screen_actor[1].xy;
	mat4 actor_layer = mat4(
		vec4(layer_basis.xy, 0.0, 0.0),
		vec4(layer_basis.zw, 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0),
		vec4(layer_origin, 0.0, 1.0));
	mat4 inverse_layer = inverse(actor_layer);
	layer_inverse_x = inverse_layer[0].xy;
	layer_inverse_y = inverse_layer[1].xy;
	layer_inverse_t = inverse_layer[3].xy;
	layer_basis_x = actor_layer[0].xy;
	layer_basis_y = actor_layer[1].xy;
	layer_grid_origin = (actor_layer * vec4(layer_bounds.xy, 0.0, 1.0)).xy;
	mat4 inverse_screen_layer = inverse(CANVAS_MATRIX * MODEL_MATRIX);
	// Cover the actor pixel footprint and a screen pixel, then clip to the original region.
	vec2 margin = (abs(inverse_layer[0].xy) + abs(inverse_layer[1].xy)) * 0.5 +
		abs(inverse_screen_layer[0].xy) + abs(inverse_screen_layer[1].xy);
	vec2 extension = sign(VERTEX - (clip_bounds.xy + clip_bounds.zw * 0.5)) * margin;
	VERTEX += extension;
	UV += extension * TEXTURE_PIXEL_SIZE * uv_direction;
}

float cross2(vec2 a, vec2 b) {
	return a.x * b.y - a.y * b.x;
}

vec4 aligned_texture(sampler2D image, vec2 uv, vec2 pixel_size, vec2 fragment_position) {
	vec2 screen_offset = fragment_position - screen_origin;
	vec2 actor_pos = screen_inverse_x * screen_offset.x + screen_inverse_y * screen_offset.y;
	vec2 logical_index = floor(actor_pos);
	float direction = sign(cross2(screen_basis_x, screen_basis_y));
	if (cross2(screen_offset - screen_basis_x * logical_index.x, screen_basis_y) * direction < 0.0) {
		logical_index.x -= 1.0;
	} else if (cross2(screen_offset - screen_basis_x * (logical_index.x + 1.0), screen_basis_y) * direction >= 0.0) {
		logical_index.x += 1.0;
	}
	if (cross2(screen_basis_x, screen_offset - screen_basis_y * logical_index.y) * direction < 0.0) {
		logical_index.y -= 1.0;
	} else if (cross2(screen_basis_x, screen_offset - screen_basis_y * (logical_index.y + 1.0)) * direction >= 0.0) {
		logical_index.y += 1.0;
	}
	vec2 logical_pixel = logical_index + vec2(0.5);
	vec2 layer_pos = layer_inverse_x * actor_pos.x + layer_inverse_y * actor_pos.y + layer_inverse_t;
	vec2 logical_layer_pos = layer_inverse_x * logical_pixel.x +
		layer_inverse_y * logical_pixel.y + layer_inverse_t;
	vec2 layer_index = floor(logical_layer_pos - layer_bounds.xy);
	vec2 layer_offset = logical_pixel - layer_grid_origin;
	float layer_direction = sign(cross2(layer_basis_x, layer_basis_y));
	if (cross2(layer_offset - layer_basis_x * layer_index.x, layer_basis_y) * layer_direction < 0.0) {
		layer_index.x -= 1.0;
	} else if (cross2(layer_offset - layer_basis_x * (layer_index.x + 1.0), layer_basis_y) * layer_direction >= 0.0) {
		layer_index.x += 1.0;
	}
	if (cross2(layer_basis_x, layer_offset - layer_basis_y * layer_index.y) * layer_direction < 0.0) {
		layer_index.y -= 1.0;
	} else if (cross2(layer_basis_x, layer_offset - layer_basis_y * (layer_index.y + 1.0)) * layer_direction >= 0.0) {
		layer_index.y += 1.0;
	}
	vec2 layer_pixel = layer_index + layer_bounds.xy + vec2(0.5);
	vec2 delta = layer_pixel - layer_pos;
	vec2 layer_dx = dFdx(layer_pos);
	vec2 layer_dy = dFdy(layer_pos);
	float determinant = layer_dx.x * layer_dy.y - layer_dy.x * layer_dx.y;
	vec2 screen_delta = vec2(layer_dy.y * delta.x - layer_dy.x * delta.y,
		-layer_dx.y * delta.x + layer_dx.x * delta.y) / determinant;
	vec2 target_uv = uv + dFdx(uv) * screen_delta.x + dFdy(uv) * screen_delta.y;
	// Transparent coverage preserves every blend mode without discard in the sampling helper:
	// ANGLE's D3D11 pixel-program specialization can fail and lose the WebGL context with discard.
	float coverage = float(all(greaterThanEqual(layer_pixel, clip_bounds.xy)) &&
		all(lessThan(layer_pixel, clip_bounds.xy + clip_bounds.zw)));
	vec2 texel = (floor(target_uv / pixel_size) + vec2(0.5)) * pixel_size;
	vec4 source = vertex_color * texture(image, texel);
	source.a *= coverage;
	return source;
}
