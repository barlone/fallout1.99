shader_type spatial;
// Tall props (awnings, windmills, ship ribs): a small soft window opens in front of the hero.
render_mode diffuse_lambert, specular_schlick_ggx;

global uniform float wetness;
uniform vec3 hero;
uniform vec3 to_camera;
uniform float cut_radius = 1.7;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 d = world - hero;
	float nearer = dot(d, to_camera);
	if (nearer > 0.3 && world.y > 0.9) {
		float hidden = 1.0 - smoothstep(cut_radius * 0.6, cut_radius, length(d - to_camera * nearer));
		if (hidden > 0.001 && hidden >= fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) * 0.998) {
			discard;
		}
	}
	ALBEDO = pow(COLOR.rgb, vec3(1.6)) * (1.0 - 0.25 * wetness);
	ROUGHNESS = 0.85;
}
