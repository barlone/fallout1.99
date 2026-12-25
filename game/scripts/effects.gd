class_name Effects
extends Node3D
## Small passing things: footprints, dust under the feet, chimney smoke, bursts of a hit.

const PRINTS := 140
const PRINT_ALPHA := 0.85

var _world: World
var _sky: Sky3
var _hero: Walker
var _weights: Dictionary
var _prints := MultiMeshInstance3D.new()
var _places: Array[Transform3D] = []
var _next := 0
var _made := 0
var _dust := CPUParticles3D.new()
var _smoke: Array[CPUParticles3D] = []
static var _soft: GradientTexture2D

static func soft_dot() -> GradientTexture2D:
	if _soft == null:
		_soft = GradientTexture2D.new()
		_soft.gradient = Gradient.new()
		_soft.gradient.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		_soft.gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.65), Color(1, 1, 1, 0)])
		_soft.fill = GradientTexture2D.FILL_RADIAL
		_soft.fill_from = Vector2(0.5, 0.5)
		_soft.fill_to = Vector2(1.0, 0.5)
		_soft.width = 64
		_soft.height = 64
	return _soft

static func _soft_material(color: Color, flat: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = soft_dot()
	material.albedo_color = color
	material.vertex_color_use_as_albedo = true
	if not flat:
		material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		# Specks that have not started yet have no size; without this they show as a black disc.
		material.billboard_keep_scale = true
	return material

func setup(world: World, sky: Sky3, fight: Fight) -> void:
	_world = world
	_sky = sky
	_hero = fight.hero()
	_weights = world.map.ground_weights(1)
	fight.effects = self
	var plane := PlaneMesh.new()
	plane.size = Vector2(0.23, 0.44)
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.mesh = plane
	many.instance_count = PRINTS
	many.visible_instance_count = 0
	_prints.multimesh = many
	_prints.material_override = _soft_material(Color(0.10, 0.06, 0.05), true)
	_prints.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_prints)
	_places.resize(PRINTS)
	_hero.stepped.connect(_step)
	_cloud(_dust, 0.34, 26, 0.9)
	_dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_dust.emission_sphere_radius = 0.12
	_dust.direction = Vector3.UP
	_dust.spread = 70.0
	_dust.initial_velocity_min = 0.2
	_dust.initial_velocity_max = 0.7
	_dust.emitting = false
	for prop: Dictionary in world.map.props():
		if prop["kind"] == "chimney":
			var smoke := CPUParticles3D.new()
			_cloud(smoke, 0.75, 22, 5.0)
			smoke.position = Vector3(prop["at"].x, 4.0, prop["at"].y)
			smoke.direction = Vector3.UP
			smoke.spread = 10.0
			smoke.initial_velocity_min = 0.55
			smoke.initial_velocity_max = 0.85
			smoke.preprocess = 5.0
			_smoke.append(smoke)

func _cloud(node: CPUParticles3D, size: float, amount: int, lifetime: float) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = _soft_material(Color.WHITE, false)
	node.mesh = quad
	node.amount = amount
	node.lifetime = lifetime
	node.local_coords = false
	node.gravity = Vector3.ZERO
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var grow := Curve.new()
	grow.max_value = 3.0
	grow.add_point(Vector2(0, 0.6))
	grow.add_point(Vector2(1, 1.5))
	node.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.42), Color(1, 1, 1, 0)])
	node.color_ramp = fade
	add_child(node)

## What lies under a point: salt, clay, wood, tile or brine.
func surface(at: Vector2) -> String:
	var x := clampi(int(at.x + 0.5), 0, int(_weights["width"]) - 1)
	var y := clampi(int(at.y + 0.5), 0, int(_weights["height"]) - 1)
	var pixel := (y * int(_weights["width"]) + x) * 4
	var pixels: PackedByteArray = _weights["pixels"]
	for k in [1, 2, 3, 0]:
		if pixels[pixel + k] > 127:
			return ["clay", "wood", "tile", "brine"][k]
	return "salt"

func _bare(at: Vector2) -> bool:
	return surface(at) in ["salt", "clay"]

## Places covered with brine, one per metre.
func brine() -> PackedVector2Array:
	var out := PackedVector2Array()
	var pixels: PackedByteArray = _weights["pixels"]
	for i in range(3, pixels.size(), 4):
		if pixels[i] > 127:
			out.append(Vector2((i / 4) % int(_weights["width"]), (i / 4) / int(_weights["width"])))
	return out

func _step(actor: Actor, side: float) -> void:
	var place := actor.global_transform * Transform3D(Basis.IDENTITY, Vector3(side * 0.09, 0.015, 0.2))
	if not _bare(Vector2(place.origin.x, place.origin.z)):
		return
	_places[_next] = place
	_prints.multimesh.set_instance_transform(_next, place)
	_next = (_next + 1) % PRINTS
	_made = mini(_made + 1, PRINTS)
	_prints.multimesh.visible_instance_count = _made
	# Older prints are fainter.
	for i in _made:
		var age := posmod(_next - 1 - i, PRINTS)
		_prints.multimesh.set_instance_color(i, Color(1, 1, 1, PRINT_ALPHA * pow(1.0 - float(age) / PRINTS, 0.8)))
	if _sky.wetness() > 0.4:
		burst(place.origin, Color("a9c0cc"), 5, 1.1)

func _process(_delta: float) -> void:
	if _hero == null:
		return
	_dust.position = _hero.position + Vector3(0, 0.08, 0)
	_dust.emitting = _hero.is_walking() and _hero.running and _sky.wetness() < 0.3 and _bare(_hero.ground_position())
	var haze := _sky.haze()
	(_dust.mesh as QuadMesh).material.albedo_color = haze.lerp(Color("cdb49c") * haze, 0.5)
	for smoke in _smoke:
		(smoke.mesh as QuadMesh).material.albedo_color = haze * Color(0.78, 0.77, 0.78)
		smoke.gravity = Vector3(0.16, 0.02, 0.04) * _sky.wind()

## A handful of specks that fly apart and fall.
func burst(at: Vector3, color: Color, amount: int, speed: float) -> void:
	var node := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	quad.material = _soft_material(color, false)
	node.mesh = quad
	node.amount = amount
	node.lifetime = 0.45
	node.one_shot = true
	node.explosiveness = 1.0
	node.direction = Vector3.UP
	node.spread = 75.0
	node.initial_velocity_min = speed * 0.4
	node.initial_velocity_max = speed
	node.gravity = Vector3(0, -6, 0)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	add_child(node)
	node.emitting = true
	node.finished.connect(node.queue_free)
