shader_type spatial;
// Walls and roofs. Everything that hides the hero is cut away inside a soft round window.
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;

uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 hero;
uniform vec3 to_camera; // unit vector from the scene to the orthographic camera
uniform float cut_radius = 3.4;
uniform float cut_height = 0.55;
global uniform float wetness;
global uniform float cloudiness;
global uniform vec2 cloud_drift;
uniform float fade = 0.0; // 1 hides the whole piece (roof above the hero)

varying vec3 world;
varying vec3 normal_world;

float dither(vec2 pixel) {
	return fract(52.9829189 * fract(dot(floor(pixel), vec2(0.06711056, 0.00583715))));
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	normal_world = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 d = world - hero;
	float nearer = dot(d, to_camera);
	float off_axis = length(d - to_camera * nearer);
	float hidden = 0.0;
	float in_front = dot(d.xz, to_camera.xz);
	if (world.y > cut_height && in_front > 0.0) {
		// A wall beside the hero hides little, so the window opens fully only further in front.
		float radius = mix(0.7, cut_radius, smoothstep(0.0, 1.6, in_front));
		hidden = 1.0 - smoothstep(radius * 0.75, radius, off_axis);
	}
	hidden = max(hidden, fade);
	if (hidden > 0.001 && hidden >= dither(FRAGCOORD.xy) * 0.998) {
		discard;
	}

	vec3 n = abs(normal_world);
	bool top = n.y > 0.6;
	vec2 tilt = vec2(0.0); // slope along uv
	vec2 uv = n.y > 0.6 ? world.xz : (n.x > n.z ? world.zy : world.xy);
	float big = texture(grain, uv * 0.11).r;
	float fine = texture(grain, uv * 0.7).r;
	vec3 color = COLOR.rgb;
	float seam = 1.0;
	float rough = 0.92;
	if (COLOR.a > 0.75) { // salt brick
		vec2 brick = vec2(uv.x / 0.62 + floor(uv.y / 0.26) * 0.5, uv.y / 0.26);
		vec2 e = min(fract(brick), 1.0 - fract(brick)) * vec2(0.62, 0.26);
		seam = smoothstep(0.0, 0.022, min(e.x, e.y)) * 0.3 + 0.7;
		// Rounded edges catch the light.
		vec2 side = sign(fract(brick) - 0.5);
		tilt = side * smoothstep(vec2(0.055), vec2(0.0), e) * 0.6;
		color *= 0.9 + 0.2 * fract(sin(dot(floor(brick), vec2(41.3, 17.7))) * 9375.5);
	} else if (COLOR.a > 0.45) { // sheet copper with green patina
		vec2 panel = uv / vec2(1.1, 1.4);
		vec2 e = min(fract(panel), 1.0 - fract(panel)) * vec2(1.1, 1.4);
		seam = smoothstep(0.0, 0.03, min(e.x, e.y)) * 0.45 + 0.55;
		color = mix(vec3(0.54, 0.41, 0.34), color, smoothstep(0.24, 0.5, big + (fine - 0.5) * 0.4));
		tilt.x = cos(uv.x * 12.0) * 0.22; // shallow ribs
		rough = 0.5;
	} else { // stretched canvas
		float stripe = step(0.5, fract(uv.x / 1.8));
		color = mix(color, color * vec3(1.10, 1.08, 1.04) + 0.09, stripe);
		// The cloth sags between its seams and bleaches in the sun.
		tilt.x = sin(uv.x * 6.9813) * 0.20 + (fine - 0.5) * 0.35;
		color = mix(color, vec3(dot(color, vec3(0.4)) + 0.12), smoothstep(0.45, 0.8, big) * 0.55);
	}
	color *= seam * (0.82 + 0.25 * big + 0.12 * fine);
	// Salt creeps up the walls and settles on the roofs.
	float crust = top ? smoothstep(0.56, 0.78, big * 0.7 + fine * 0.35) * 0.55 : smoothstep(0.75, 0.0, world.y + (fine - 0.5) * 0.9) * 0.6;
	color = mix(color, vec3(0.80, 0.78, 0.75), crust);
	if (top) {
		float cloud = smoothstep(0.42, 0.62, textureLod(grain, (world.xz + cloud_drift) * 0.011, 1.0).g);
		color *= 1.0 - cloudiness * cloud;
	}
	color *= 1.0 - 0.2 * wetness;
	rough = mix(rough, 0.3, wetness * 0.7);
	if (FRONT_FACING) {
		vec3 along = top ? vec3(1.0, 0.0, 0.0) : (n.x > n.z ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0));
		vec3 across = top ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
		NORMAL = normalize((VIEW_MATRIX * vec4(normal_world + along * tilt.x + across * tilt.y, 0.0)).xyz);
	} else {
		color = vec3(0.50, 0.41, 0.35) * (0.85 + 0.3 * fine); // the cut shows plain clay
	}
	ALBEDO = color * color;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
}
