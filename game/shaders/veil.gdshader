shader_type canvas_item;
// Blown salt between the camera and the ground: an even haze with streaks that run with the wind.
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(0.85, 0.75, 0.66, 1.0);
uniform float density = 0.0;
uniform vec2 shift; // follows the camera, so that the veil belongs to the world

void fragment() {
	vec2 uv = SCREEN_UV * vec2(1.7, 1.0) + shift;
	float slow = textureLod(grain, uv * vec2(0.22, 0.5) + TIME * vec2(-0.07, 0.015), 2.0).r;
	float fast = textureLod(grain, uv * vec2(0.4, 1.9) + TIME * vec2(-0.26, 0.04), 1.5).g;
	float thick = density * (0.55 + 0.9 * (slow - 0.5) + 0.7 * (fast - 0.5));
	// The middle of the picture, where the hero is, stays readable; the edges close in.
	vec2 off = (SCREEN_UV - 0.5) * vec2(1.7, 1.0);
	thick *= mix(0.6, 1.35, smoothstep(0.12, 0.85, length(off)));
	COLOR = vec4(tint.rgb, clamp(thick, 0.0, 0.85));
}
