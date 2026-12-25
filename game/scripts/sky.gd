class_name Sky3
extends Node3D
## Sun, haze, lamps and weather for a given hour, at a given quality.

const HOURS := [0.0, 5.0, 7.0, 12.0, 17.5, 19.5, 21.0, 24.0]
const SUN := [Color("6f8cc8"), Color("7a8fc4"), Color("ffd2ac"), Color("fff6ea"), Color("ffd9b4"), Color("ff9c74"), Color("6f8cc8"), Color("6f8cc8")]
const SUN_ENERGY := [0.40, 0.40, 0.90, 1.10, 1.08, 0.80, 0.40, 0.40]
const AMBIENT := [Color("6478a8"), Color("7082ac"), Color("a9a4ba"), Color("b9c8da"), Color("b0a8b8"), Color("9c86a8"), Color("687aa8"), Color("6478a8")]
const HAZE := [Color("1c2540"), Color("3a4668"), Color("d8b8a4"), Color("d8dcdc"), Color("e2bf9f"), Color("a06a6c"), Color("222c4a"), Color("1c2540")]

## Sunlight left, cloud shadows, blown salt, rain; how the light is tinted.
const WEATHER := {
	"ясно": { "sun": 1.0, "clouds": 0.16, "veil": 0.0, "rain": 0.0, "wind": 1.0, "tint": Color.WHITE },
	"ветер": { "sun": 0.85, "clouds": 0.34, "veil": 0.30, "rain": 0.0, "wind": 2.2, "tint": Color("fff2e2") },
	"соляная буря": { "sun": 0.45, "clouds": 0.1, "veil": 0.62, "rain": 0.0, "wind": 4.0, "tint": Color("ffdcb8") },
	"дождь": { "sun": 0.5, "clouds": 0.1, "veil": 0.0, "rain": 1.0, "wind": 1.6, "tint": Color("ccd8e4") },
}
const ORDER := ["ясно", "ветер", "соляная буря", "ясно", "дождь"]

var hour := 17.0
var quality := 1
var weather := "ясно"
var changing := true # the weather changes on its own
var sun := DirectionalLight3D.new()
var environment := Environment.new()
var dust := CPUParticles3D.new()
var rain := CPUParticles3D.new()

var _now := {} # current values, easing towards those of the chosen weather
var _wet := 0.0
var _drift := Vector2.ZERO
var _step := 0
var _left := 100.0 # seconds until the next change
var _veil := ColorRect.new()
var _halos: Array[Sprite3D] = []

func _init() -> void:
	_now = (WEATHER[weather] as Dictionary).duplicate()
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.0
	add_child(sun)
	environment.background_mode = Environment.BG_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# Light is cut at white before any tone curve here, so the energies above keep white salt below it.
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.glow_intensity = 0.5
	environment.glow_hdr_threshold = 0.9
	var node := WorldEnvironment.new()
	node.environment = environment
	add_child(node)
	_particles(dust, Vector2(0.35, 0.03), Color(1, 0.97, 0.92, 0.16), 220, 5.0)
	dust.emission_box_extents = Vector3(24, 2.2, 18)
	dust.direction = Vector3(1, 0.03, 0.25)
	dust.spread = 6.0
	dust.initial_velocity_min = 3.0
	dust.initial_velocity_max = 6.0
	_particles(rain, Vector2(0.022, 0.75), Color(0.80, 0.88, 0.96, 0.30), 700, 0.7)
	rain.emission_box_extents = Vector3(26, 1.0, 22)
	rain.direction = Vector3(0.12, -1, 0.03)
	rain.spread = 1.0
	rain.initial_velocity_min = 17.0
	rain.initial_velocity_max = 21.0

func _particles(node: CPUParticles3D, size: Vector2, color: Color, amount: int, lifetime: float) -> void:
	var quad := QuadMesh.new()
	quad.size = size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.albedo_color = color
	quad.material = material
	node.mesh = quad
	node.amount = amount
	node.lifetime = lifetime
	node.preprocess = lifetime
	node.local_coords = false
	node.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	node.gravity = Vector3.ZERO
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

## The veil and the lamp halos need things that the world has made.
func setup(world: World) -> void:
	var layer := CanvasLayer.new()
	layer.layer = -1 # above the scene, below every window
	add_child(layer)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/veil.gdshader")
	material.set_shader_parameter("grain", world.grain)
	_veil.material = material
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_veil)
	var glow := GradientTexture2D.new()
	glow.gradient = Gradient.new()
	glow.gradient.offsets = PackedFloat32Array([0.0, 0.12, 0.45, 1.0])
	glow.gradient.colors = PackedColorArray([Color(1, 1, 1, 0.95), Color(1, 1, 1, 0.42), Color(1, 1, 1, 0.10), Color(1, 1, 1, 0)])
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	glow.width = 128
	glow.height = 128
	for lamp in world.lamps:
		if lamp.get_meta("indoor"):
			continue
		var halo := Sprite3D.new()
		halo.texture = glow
		halo.pixel_size = 0.022
		halo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		halo.position = lamp.position
		halo.modulate = lamp.light_color
		add_child(halo)
		_halos.append(halo)

func set_weather(kind: String, at_once := false) -> void:
	weather = kind
	_left = randf_range(80.0, 150.0)
	if at_once:
		_now = (WEATHER[kind] as Dictionary).duplicate()
		_wet = _now["rain"]

func wetness() -> float:
	return _wet

func rainfall() -> float:
	return _now["rain"]

## 0 by day, 1 in the dark.
func night() -> float:
	return maxf(smoothstep(20.0, 21.5, hour), 1.0 - smoothstep(4.5, 5.8, hour))

func wind() -> float:
	return _now["wind"]

## Colour of the air, for smoke and dust.
func haze() -> Color:
	return _mix_color(HAZE) * (_now["tint"] as Color)

func next_weather() -> void:
	_step = (_step + 1) % ORDER.size()
	set_weather(ORDER[_step])

func _process(delta: float) -> void:
	if changing:
		_left -= delta
		if _left <= 0.0:
			next_weather()
	var goal: Dictionary = WEATHER[weather]
	var ease_in := 1.0 - exp(-0.45 * delta)
	for key: String in goal:
		_now[key] = lerp(_now[key], goal[key], ease_in)
	# The ground soaks quickly and dries slowly.
	_wet = move_toward(_wet, _now["rain"], delta * (0.12 if _now["rain"] > _wet else 0.025))
	_drift -= Vector2(1.0, 0.25) * _now["wind"] * delta * 0.9
	RenderingServer.global_shader_parameter_set("wetness", _wet)
	RenderingServer.global_shader_parameter_set("cloudiness", _now["clouds"])
	RenderingServer.global_shader_parameter_set("cloud_drift", _drift)

func _mix_color(table: Array) -> Color:
	var i := _slot()
	return (table[i] as Color).lerp(table[i + 1], _blend(i))

func _slot() -> int:
	var i := 0
	while i < HOURS.size() - 2 and hour >= HOURS[i + 1]:
		i += 1
	return i

func _blend(i: int) -> float:
	return (hour - HOURS[i]) / (HOURS[i + 1] - HOURS[i])

func apply(lamps: Array[OmniLight3D], center: Vector3, zoom: float, camera: Camera3D) -> void:
	hour = fposmod(hour, 24.0)
	var i := _slot()
	var bright := lerpf(SUN_ENERGY[i], SUN_ENERGY[i + 1], _blend(i))
	sun.light_color = _mix_color(SUN) * (_now["tint"] as Color)
	sun.light_energy = bright * _now["sun"]
	# By day the sun crosses the sky; at night a high moon takes over.
	var day := clampf((hour - 5.5) / 14.5, 0.0, 1.0)
	var is_day := hour > 5.5 and hour < 20.0
	var height := 18.0 + 40.0 * sin(day * PI) if is_day else 55.0
	sun.rotation_degrees = Vector3(-height, lerpf(-100.0, 60.0, day) if is_day else -30.0, 0)
	environment.ambient_light_color = _mix_color(AMBIENT) * (_now["tint"] as Color)
	# Light lost by the sun partly comes back from the whole sky.
	environment.ambient_light_energy = 0.62 + 1.0 * (1.0 - float(_now["sun"]))
	environment.background_color = _mix_color(HAZE)
	# Still water and puddles mirror the haze; the renderer has no sky to reflect.
	RenderingServer.global_shader_parameter_set("sky_light", _mix_color(HAZE) * (_now["tint"] as Color))
	var dark := maxf(1.0 - smoothstep(0.45, 0.95, bright), (1.0 - float(_now["sun"])) * 0.6)
	var level := Vector2(lerpf(0.1, 1.5, dark), 1.9) # in the open, under roofs
	for lamp in lamps:
		lamp.light_energy = float(lamp.get_meta("energy")) * (level.y if lamp.get_meta("indoor") else level.x)
	RenderingServer.global_shader_parameter_set("lamp_level", level)
	for halo in _halos:
		halo.modulate.a = dark * 0.8
		halo.visible = dark > 0.05
	sun.directional_shadow_max_distance = 60.0 + zoom * 1.6
	dust.position = center + Vector3(-8, 1.5, 0)
	dust.speed_scale = 0.7 + 0.4 * float(_now["wind"])
	rain.position = center + Vector3(0, 12, 0)
	rain.emitting = _now["rain"] > 0.15
	rain.visible = _now["rain"] > 0.02
	var veil: float = _now["veil"]
	_veil.visible = veil > 0.02
	if _veil.visible:
		var tint := _mix_color(HAZE).lerp(Color("d9c3ab"), 0.35) * clampf(bright, 0.25, 1.0)
		var material := _veil.material as ShaderMaterial
		material.set_shader_parameter("density", veil)
		material.set_shader_parameter("tint", Color(tint, 1.0))
		material.set_shader_parameter("shift", Vector2(center.dot(camera.basis.x), center.dot(camera.basis.z)) / zoom)

## 0 low, 1 medium, 2 high, 3 everything the renderer can do.
func set_quality(level: int, viewport: Viewport) -> void:
	quality = level
	dust.emitting = level >= 1
	dust.visible = level >= 1
	rain.amount = [350, 700, 1000, 1400][level]
	environment.ssao_enabled = level >= 3
	environment.glow_enabled = level >= 2
	viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X, Viewport.MSAA_4X][level]
	viewport.scaling_3d_scale = [0.75, 0.9, 1.0, 1.0][level]
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 2048, 4096][level], true)
