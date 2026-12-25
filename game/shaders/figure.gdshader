shader_type spatial;
// People and creatures. Vertex alpha below one means that the spot glows by itself.
render_mode diffuse_lambert, specular_schlick_ggx;

uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
global uniform float wetness;
global uniform vec4 sky_light : source_color;

varying vec3 local;
varying float height;

void vertex() {
	local = VERTEX;
	height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	// Softer than a full sRGB decode: the palette is tuned for the pale props around.
	vec3 color = pow(COLOR.rgb, vec3(1.4));
	color *= 0.80 + 0.40 * texture(grain, local.xy * 1.7 + local.zx * 1.1).r; // worn cloth, uneven shell
	color *= mix(0.72, 1.0, smoothstep(0.0, 0.7, height)) * (1.0 - 0.18 * wetness);
	// A bright outline from the sky lifts small figures off the ground.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = color * (1.0 - COLOR.a) * 2.2 + sky_light.rgb * rim * 0.14;
	ALBEDO = color;
	ROUGHNESS = mix(0.82, 0.45, wetness);
	SPECULAR = 0.35;
}
