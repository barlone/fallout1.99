shader_type spatial;
// Dried sea bed. The ground is the largest thing on screen, so every piece of it is compiled
// with only what it holds: ON_MAP, HAS_CLAY, HAS_FLOOR, HAS_BRINE are defined by world.gd.
// Lamps are fixed, their light on the ground comes baked from the core (see Map::lampLight).
render_mode diffuse_lambert, specular_schlick_ggx;

uniform sampler2D weights : filter_linear_mipmap, repeat_disable; // clay, boards, tile, brine; coarse levels tell how far the shore is
uniform sampler2D lamps_outside : filter_linear, repeat_disable; // sqrt of the light; alpha: darkness next to walls and props
uniform sampler2D lamps_inside : filter_linear, repeat_disable;
uniform sampler2D cracks : filter_linear_mipmap_anisotropic, repeat_enable; // slope x, slope z, height
uniform sampler2D grain : filter_linear_mipmap, repeat_enable; // two independent noises
uniform vec2 map_size; // metres covered by the weight texture

global uniform float wetness;
global uniform float cloudiness;
global uniform vec2 cloud_drift;
global uniform vec4 sky_light : source_color;
global uniform vec2 lamp_level; // outside, under roofs

varying vec3 world;
varying float cloud;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Cloud shadows are wide and soft, the one-metre grid of the mesh is enough for them.
	cloud = smoothstep(0.42, 0.62, textureLod(grain, (world.xz + cloud_drift) * 0.011, 1.0).g);
}

void fragment() {
	vec2 p = world.xz;
	vec2 broad = texture(grain, p * 0.043).rg;
	float fine = texture(grain, p * 0.61).r;
	// Natural ground gets a wandering edge, floors stay straight.
	vec2 wander = (texture(grain, p * 0.21).rg - 0.5) * 1.6;
	float open = 1.0;
	float clay = 0.0;
	float brine = 0.0;
#ifdef ON_MAP
	vec2 at = (p + 0.5) / map_size;
#endif
#if defined(HAS_CLAY) || defined(HAS_BRINE)
	vec4 soft = textureLod(weights, at + wander / map_size, 0.0);
	clay = soft.r;
	brine = soft.a;
#endif
#ifdef HAS_FLOOR
	vec4 sharp = textureLod(weights, at, 0.0);
	open = 1.0 - max(sharp.g, sharp.b);
	clay *= open;
	brine *= open;
#endif

	// Salt plates with worn rims; wind-blown powder fills the cracks in places.
	vec3 relief = texture(cracks, p * 0.045 + wander * 0.004).rgb;
	float powder = smoothstep(0.50, 0.68, broad.g + (fine - 0.5) * 0.16);
	float bare = 1.0 - max(powder * 0.88, clay * 0.8);
	float crack = mix(1.0, smoothstep(0.02, 0.24, relief.b), bare);
	vec3 color = mix(vec3(0.66, 0.62, 0.59), vec3(0.77, 0.75, 0.72), broad.r);
	color = mix(color, vec3(0.83, 0.82, 0.80), powder * 0.8);
	color *= mix(0.70, 1.0, crack) * (0.93 + 0.14 * fine);
#ifdef HAS_CLAY
	vec3 mud = mix(vec3(0.50, 0.42, 0.37), vec3(0.64, 0.56, 0.49), broad.r * 0.5 + fine * 0.5) * mix(0.88, 1.0, crack);
	color = mix(color, mud, clay);
#endif
	vec2 slope = (relief.rg * 2.0 - 1.0) * bare * open * 0.75;
	float rough = 0.95;
	float shine = 0.2;
	float mirror = 0.0;

#ifdef HAS_FLOOR
	if (sharp.g > 0.0) {
		vec2 plank = vec2(p.x / 2.4 + floor(p.y / 0.28) * 0.37, p.y / 0.28);
		vec2 plank_edge = min(fract(plank), 1.0 - fract(plank)) * vec2(2.4, 0.28);
		float plank_tone = fract(sin(dot(floor(plank), vec2(12.9898, 78.233))) * 43758.5);
		vec3 boards = mix(vec3(0.54, 0.45, 0.38), vec3(0.69, 0.60, 0.51), plank_tone) * (0.85 + 0.3 * fine);
		boards *= smoothstep(0.0, 0.018, min(plank_edge.x, plank_edge.y)) * 0.5 + 0.5;
		color = mix(color, boards, sharp.g);
	}
	if (sharp.b > 0.0) {
		vec2 cell = p / 0.6;
		vec2 cell_edge = min(fract(cell), 1.0 - fract(cell)) * 0.6;
		float check = mod(floor(cell.x) + floor(cell.y), 2.0);
		vec3 tile = mix(vec3(0.54, 0.58, 0.55), vec3(0.38, 0.45, 0.45), check) * (0.85 + 0.3 * broad.r);
		tile *= smoothstep(0.0, 0.015, min(cell_edge.x, cell_edge.y)) * 0.4 + 0.6;
		color = mix(color, tile, sharp.b);
		rough = mix(rough, 0.55, sharp.b);
	}
#endif

	// Rain darkens the ground, stands in the low spots and draws rings on standing water.
	vec2 rings = vec2(0.0);
	if (wetness > 0.01) {
		float wet = wetness * open;
		float puddle = wet * smoothstep(0.56, 0.64, 1.0 - broad.g + (0.5 - crack) * 0.1);
		color *= 1.0 - 0.16 * wet;
		color = mix(color, color * 0.55 + vec3(0.10, 0.12, 0.14), puddle);
		rough = mix(rough, 0.35, wet * 0.6);
		rough = mix(rough, 0.06, puddle);
		shine = mix(shine, 0.6, puddle);
		slope *= 1.0 - puddle;
		mirror = puddle * 0.30 + wet * 0.03;
		if (max(puddle, brine) > 0.2) {
			vec2 q = p * 2.6;
			vec2 cell_id = floor(q);
			vec2 dice = fract(sin(vec2(dot(cell_id, vec2(127.1, 311.7)), dot(cell_id, vec2(269.5, 183.3)))) * 43758.5);
			float age = fract(TIME * 1.1 + dice.x * 7.0);
			vec2 off = fract(q) - 0.3 - 0.4 * dice;
			float far = length(off);
			rings = off / max(far, 0.01) * sin((far - age * 0.45) * 40.0) * smoothstep(0.09, 0.0, abs(far - age * 0.45)) * (1.0 - age) * wetness;
			slope += rings * puddle * 0.8;
			mirror += max(rings.x + rings.y, 0.0) * 0.35 * puddle;
		}
	}

#ifdef HAS_BRINE
	// Brine: a white crust on the rim, then clear shallows and a deeper middle.
	color = mix(color, vec3(0.88, 0.87, 0.85), smoothstep(0.06, 0.36, brine));
	float water = smoothstep(0.45, 0.60, brine);
	if (water > 0.0) {
		vec2 w1 = textureLod(grain, p * 0.17 + TIME * vec2(0.012, 0.007), 1.0).rg - 0.5;
		vec2 w2 = textureLod(grain, p * 0.31 - TIME * vec2(0.009, 0.014), 1.0).gr - 0.5;
		// From the shore inwards: pale salt under a hand of water, then turquoise.
		float inland = textureLod(weights, at + wander * 0.5 / map_size, 4.0).a;
		float depth = smoothstep(0.35, 1.0, inland + (w1.x + w2.y) * 0.10);
		vec3 sea = mix(vec3(0.74, 0.80, 0.75), vec3(0.36, 0.58, 0.60), depth);
		sea *= 1.0 + (w1.y + w2.x) * 0.22;
		color = mix(color, sea, water);
		slope = mix(slope, (w1 + w2) * 0.35, water);
		rough = mix(rough, 0.12, water);
		shine = mix(shine, 0.6, water);
		mirror = mix(mirror, 0.10 + 0.25 * max(w1.x + w2.y, 0.0) + max(rings.x + rings.y, 0.0) * 0.3, water);
	}
#endif

	color *= 1.0 - cloudiness * cloud * open;
	vec3 glow = sky_light.rgb * mirror;
#ifdef ON_MAP
	vec4 lit = textureLod(lamps_outside, at, 0.0);
	vec3 lit_inside = textureLod(lamps_inside, at, 0.0).rgb;
	color *= 1.0 - mix(0.32, 0.55, open) * lit.a;
	vec3 lamp = (lit.rgb * lit.rgb * lamp_level.x + lit_inside * lit_inside * lamp_level.y) * 1.5;
	glow += lamp * (color * color + mirror * 0.35);
#endif

	NORMAL = normalize((VIEW_MATRIX * vec4(-slope.x, 1.0, -slope.y, 0.0)).xyz);
	EMISSION = glow;
	ALBEDO = color * color; // authored by eye in sRGB
	ROUGHNESS = rough;
	SPECULAR = shine;
}
