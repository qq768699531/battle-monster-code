shader_type canvas_item;

#include "res://engine/anim/monster_animation/pixel_sampling.gdshaderinc"

void fragment() {
	COLOR = aligned_texture(TEXTURE, UV, TEXTURE_PIXEL_SIZE, FRAGCOORD.xy);
}
