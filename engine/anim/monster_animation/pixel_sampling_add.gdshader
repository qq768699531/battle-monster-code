shader_type canvas_item;
render_mode unshaded, blend_add;

#include "res://engine/anim/monster_animation/pixel_sampling.gdshaderinc"
#include "res://engine/anim/native_blend/native_blend.gdshaderinc"

void fragment() {
	COLOR = native_blend_add_color(aligned_texture(TEXTURE, UV, TEXTURE_PIXEL_SIZE, FRAGCOORD.xy));
}
