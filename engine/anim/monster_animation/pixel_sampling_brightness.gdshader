shader_type canvas_item;

#include "res://engine/anim/monster_animation/pixel_sampling.gdshaderinc"
#include "res://engine/anim/monster_animation/ani_brightness.gdshaderinc"

void fragment() {
	COLOR = ani_brightness_color(aligned_texture(TEXTURE, UV, TEXTURE_PIXEL_SIZE, FRAGCOORD.xy));
}
