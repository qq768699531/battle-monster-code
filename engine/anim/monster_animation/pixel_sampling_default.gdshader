shader_type canvas_item;
render_mode unshaded;

#include "res://engine/anim/monster_animation/pixel_sampling.gdshaderinc"

void fragment() {
	COLOR = aligned_texture(TEXTURE, UV, TEXTURE_PIXEL_SIZE, FRAGCOORD.xy);
}
