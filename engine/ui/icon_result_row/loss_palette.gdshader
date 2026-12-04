shader_type canvas_item;

varying vec4 vertex_color;

void vertex() {
	vertex_color = COLOR;
}

void fragment() {
	vec4 pixel = texture(TEXTURE, UV);
	if (distance(pixel.rgb, vec3(4.0, 190.0, 4.0) / 255.0) < 0.003) {
		pixel.rgb = vec3(190.0, 3.0, 3.0) / 255.0;
	} else if (distance(pixel.rgb, vec3(4.0, 221.0, 4.0) / 255.0) < 0.003) {
		pixel.rgb = vec3(220.0, 3.0, 3.0) / 255.0;
	} else if (distance(pixel.rgb, vec3(0.0, 1.0, 0.0)) < 0.003) {
		pixel.rgb = vec3(1.0, 0.0, 0.0);
	}
	COLOR = pixel * vertex_color;
}
