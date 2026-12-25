class_name Creature
extends Actor
## Dwellers of the dry sea floor. Feet step along the ground, knees follow from them.

var _kind := ""
var _legs: Array[Node3D] = [] # upper and lower part, leg by leg
var _hips: Array[Vector3] = []
var _feet: Array[Vector3] = [] # where a foot rests
var _offsets: Array[float] = [] # share of the step cycle
var _sizes := Vector2(0.3, 0.4)
var _trunk := Node3D.new() # everything above the legs
var _jaws: Array[Node3D] = []
var _frill: Node3D
var _time := randf() * 20.0
var _go := 0.0
var _steps := 0
var _bite := 0.0 # jaws or frill: -1 opened wide, 1 snapped

func _init(kind: String, material: Material) -> void:
	super()
	_kind = kind
	rotation.y = randf() * TAU
	body.add_child(_trunk)
	match kind:
		"spitter": _build_spitter(material)
		_: _build_gnawer(material)

func pace() -> float:
	return 6.5

## Salt gnawer: a low armoured scavenger with salt crystals growing out of its shell.
func _build_gnawer(material: Material) -> void:
	chest = 0.5
	var shell := Color("7d5a6b")
	var shape := Shapes.new().ball(0.40, Vector3(0, 0.36, -0.02), Color("c9a48c"), Vector3(0.9, 0.5, 1.35))
	# Overlapping plates, the widest in the middle, each with a pale worn edge.
	for i in 6:
		var z := 0.36 - i * 0.17
		var wide: float = [0.33, 0.42, 0.46, 0.44, 0.36, 0.25][i]
		var high: float = [0.22, 0.29, 0.33, 0.31, 0.25, 0.17][i]
		var tone := shell.lightened(0.05 * (i % 2)).darkened(0.03 * i)
		shape.loft([[-0.13, wide * 0.55, high * 0.55], [-0.11, wide * 0.93, high * 0.93], [0.0, wide, high], [0.10, wide * 0.86, high * 0.86], [0.13, wide * 0.4, high * 0.4]], tone, Vector3(0, 0.40, z), Vector3(82, 0, 0), 16)
		shape.loft([[-0.125, wide * 0.8, high * 0.8], [-0.12, wide * 0.96, high * 0.96], [-0.095, wide * 0.985, high * 0.985], [-0.09, wide * 0.8, high * 0.8]], tone.lightened(0.28), Vector3(0, 0.40, z), Vector3(82, 0, 0), 16)
		for side: float in [-1.0, 1.0]:
			shape.tube(0.045, 0.004, 0.17, Vector3(side * (wide + 0.03), 0.34, z - 0.05), tone.lightened(0.18), Vector3(-30, 0, side * -112.0), 5)
	for i in 9:
		var side: float = [-1.0, 1.0, 0.2][i % 3]
		var row := floorf(i / 3.0)
		var height: float = [0.34, 0.26, 0.42, 0.44, 0.36, 0.50, 0.24, 0.30, 0.34][i]
		shape.tube(0.062, 0.008, height, Vector3(side * 0.17, 0.66 + height * 0.36, 0.14 - row * 0.2), Color("f3dcd2", 0.86), Vector3(-10 - row * 9.0, i * 40.0, side * -20.0), 5)
	# Head: a wedge under a brow plate, eyes on short stalks, feelers.
	shape.loft([[-0.16, 0.13, 0.10], [0.0, 0.19, 0.14], [0.13, 0.155, 0.11], [0.20, 0.07, 0.05], [0.21, 0.01, 0.01]], shell.lightened(0.12), Vector3(0, 0.36, 0.58), Vector3(98, 0, 0), 12)
	shape.box(Vector3(0.26, 0.04, 0.16), Vector3(0, 0.49, 0.60), shell.darkened(0.15), Vector3(18, 0, 0))
	for side: float in [-1.0, 1.0]:
		shape.tube(0.022, 0.018, 0.10, Vector3(side * 0.12, 0.52, 0.66), shell.darkened(0.1), Vector3(25, 0, side * -20.0), 6)
		shape.ball(0.034, Vector3(side * 0.137, 0.575, 0.685), Color("ffd27a", 0.35))
		shape.tube(0.012, 0.004, 0.42, Vector3(side * 0.17, 0.58, 0.86), shell.darkened(0.3), Vector3(62, 0, side * -26.0), 4)
	part(shape.done(), Vector3.ZERO, material, _trunk)
	for side: float in [-1.0, 1.0]:
		var jaw := Shapes.new()
		for i in 4:
			var a := i * 0.42
			jaw.tube(0.040 - i * 0.008, 0.032 - i * 0.009, 0.11, Vector3(side * (0.055 - sin(a) * 0.075), 0, 0.03 + i * 0.075), Shapes.DARK.lightened(0.06 * i), Vector3(90, 0, side * rad_to_deg(a) * 0.7), 6)
		_jaws.append(part(jaw.done(), Vector3(side * 0.08, 0.31, 0.72), material, _trunk))
	_sizes = Vector2(0.30, 0.40)
	for i in 6:
		var side := -1.0 if i % 2 else 1.0
		var row := i / 2
		_add_leg(material, Vector3(side * 0.30, 0.34, 0.26 - row * 0.24), Vector3(side * (0.62 + 0.06 * (row % 2)), 0, 0.44 - row * 0.42), shell.darkened(0.18), 1.0, (i + row) % 2 * 0.5 + row * 0.06)

## Brine spitter: a swaying stalk on five feet with a glowing sac of caustic brine and a frilled mouth.
func _build_spitter(material: Material) -> void:
	chest = 1.15
	var skin := Color("5f8f8a")
	var shape := Shapes.new() \
		.loft([[0.36, 0.05, 0.05], [0.40, 0.20, 0.20], [0.56, 0.30, 0.30], [0.72, 0.27, 0.27], [0.86, 0.15, 0.15], [0.92, 0.08, 0.08]], Color("a5e3c4", 0.90), Vector3(0, 0, -0.03), Vector3.ZERO, 14) \
		.loft([[0.80, 0.10, 0.10, -0.03], [0.84, 0.155, 0.155, -0.02], [0.98, 0.105, 0.105, 0.0], [1.14, 0.085, 0.085, 0.03], [1.24, 0.11, 0.11, 0.06], [1.33, 0.10, 0.12, 0.09], [1.39, 0.03, 0.05, 0.09]], skin) \
		.loft([[0.0, 0.05, 0.05], [0.12, 0.095, 0.095], [0.21, 0.105, 0.105], [0.22, 0.06, 0.06], [0.16, 0.05, 0.05]].slice(0, 4), skin.lightened(0.12), Vector3(0, 1.27, 0.10), Vector3(84, 0, 0)) \
		.tube(0.062, 0.05, 0.01, Vector3(0, 1.25, 0.323), Color("2b2024"), Vector3(84, 0, 0), 10)
	for i in 5:
		# Straps of skin hold the sac.
		var a := i * TAU / 5.0 + 0.6
		for k in 4:
			var h := 0.42 + k * 0.12
			var r: float = [0.225, 0.300, 0.297, 0.235][k]
			shape.box(Vector3(0.045, 0.14, 0.02), Vector3(sin(a) * r, h, cos(a) * r - 0.03), skin.darkened(0.12), Vector3([26, 10, -8, -32][k], rad_to_deg(a), 0))
	for i in 6:
		shape.ball(0.022 + 0.008 * (i % 3), Vector3(sin(i * 1.9) * 0.09, 0.95 + i * 0.06, cos(i * 1.9) * 0.09 + i * 0.01), Color("e7f7c9", 0.6))
	part(shape.done(), Vector3.ZERO, material, _trunk)
	var frill := Shapes.new()
	for i in 11:
		var a := i * TAU / 11.0
		var tone := Color("e08a78") if i % 2 else Color("f0c3a6")
		var turn := Vector3(0, 0, -rad_to_deg(a))
		frill.loft([[0.07, 0.02, 0.012], [0.12, 0.045, 0.014, -0.005], [0.24, 0.055, 0.010, -0.03], [0.31, 0.012, 0.006, -0.055]], tone, Vector3.ZERO, turn, 6)
		frill.ball(0.016, Vector3(sin(a) * 0.31, cos(a) * 0.31, -0.055), Color("fff0b8", 0.4))
	_frill = part(frill.done(), Vector3(0, 1.28, 0.13), material, _trunk)
	_sizes = Vector2(0.30, 0.36)
	for i in 5:
		var a := i * TAU / 5.0
		var out := Vector3(sin(a), 0, cos(a))
		_add_leg(material, out * 0.13 + Vector3(0, 0.44, -0.03), out * 0.46, skin.darkened(0.22), 1.25, fmod(i * 0.4, 1.0))

func _add_leg(material: Material, hip: Vector3, foot: Vector3, color: Color, thick: float, offset: float) -> void:
	var a := _sizes.x
	var b := _sizes.y
	var upper := Shapes.new().loft([[0.03, 0.02 * thick, 0.02 * thick], [0.0, 0.05 * thick, 0.05 * thick], [-a * 0.5, 0.045 * thick, 0.05 * thick], [-a, 0.034 * thick, 0.034 * thick]], color, Vector3.ZERO, Vector3.ZERO, 7)
	var lower := Shapes.new().loft([[0.03, 0.02 * thick, 0.02 * thick], [0.0, 0.044 * thick, 0.044 * thick], [-b * 0.5, 0.028 * thick, 0.03 * thick], [-b, 0.008, 0.008]], color.lightened(0.10), Vector3.ZERO, Vector3.ZERO, 7)
	_legs.append(part(upper.done(), Vector3.ZERO, material))
	_legs.append(part(lower.done(), Vector3.ZERO, material))
	_hips.append(hip)
	_feet.append(foot)
	_offsets.append(offset)

func animate(moving: bool, delta: float) -> void:
	_time += delta
	_go = lerpf(_go, 1.0 if moving else 0.0, 1.0 - exp(-14.0 * delta))
	if moving and int(_phase / PI) != _steps:
		_steps = int(_phase / PI)
		stepped.emit(self, 0.0)
	var breath := sin(_time * 2.2)
	_trunk.position.y = breath * 0.012 + sin(_phase * 2.0) * 0.02 * _go
	if _kind == "spitter":
		_trunk.rotation = Vector3(sin(_time * 0.9) * 0.05 + 0.14 * _go - 0.22 * minf(_bite, 0.0) * -1.0 + 0.30 * maxf(_bite, 0.0), 0, sin(_time * 1.3) * 0.05)
		_trunk.scale = Vector3(1.0 + breath * 0.025, 1.0, 1.0 + breath * 0.025)
		_frill.scale = Vector3.ONE * (1.0 + sin(_time * 2.6) * 0.04 - 0.35 * _bite - 0.15 * _go)
	else:
		_trunk.rotation = Vector3(-0.16 * maxf(-_bite, 0.0) + 0.10 * maxf(_bite, 0.0), sin(_phase) * 0.05 * _go, sin(_phase) * 0.03 * _go)
		for i in 2:
			_jaws[i].rotation.y = (-1.0 if i == 0 else 1.0) * (0.10 + maxf(sin(_time * 1.7) * 0.10, 0.0) - 0.55 * minf(_bite, 0.0) - 0.20 * maxf(_bite, 0.0))
	for i in _feet.size():
		var t := fposmod(_phase / TAU + _offsets[i], 1.0)
		var step := Vector3.ZERO
		if t < 0.55:
			step.z = lerpf(0.22, -0.22, t / 0.55)
		else:
			step = Vector3(0, sin((t - 0.55) / 0.45 * PI) * 0.16, lerpf(-0.22, 0.22, (t - 0.55) / 0.45))
		_place_leg(i, _feet[i] + step * _go, _trunk.position.y)

func _place_leg(i: int, foot: Vector3, lift: float) -> void:
	bend(_legs[i * 2], _legs[i * 2 + 1], _hips[i] + Vector3(0, lift, 0), foot, Vector3(_feet[i].x, 1.4, _feet[i].z), _sizes.x, _sizes.y)

func prepare() -> void:
	await create_tween().tween_property(self, "_bite", -1.0, 0.25).finished

func muzzle() -> Vector3:
	return _trunk.global_transform * Vector3(0, 1.27, 0.34) if _kind == "spitter" else chest_position()

func strike(reach: float) -> void:
	var tween := create_tween()
	tween.tween_property(self, "_bite", -1.0, 0.12)
	tween.tween_property(self, "_bite", 1.0, 0.07)
	tween.tween_property(self, "_bite", 0.0, 0.3).set_delay(0.08)
	await super(reach)

func collapse() -> void:
	alive = false
	create_tween().tween_method(_fall, 0.0, 1.0, 0.55).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)

## The gnawer rolls over with its legs curled, the spitter folds down to the side.
func _fall(t: float) -> void:
	if _kind == "spitter":
		# Tips over where the legs join the sac.
		var joint := Vector3(0, 0.46, 0)
		_trunk.rotation = Vector3(0.25 * t, 0, 1.45 * t)
		_trunk.position = joint - _trunk.basis * joint - Vector3(0, 0.20 * t, 0)
		_frill.scale = Vector3.ONE * (1.0 - 0.45 * t)
	else:
		body.rotation.z = 2.85 * t
		body.position.y = 0.70 * t
		_trunk.rotation = Vector3.ZERO
	for i in _feet.size():
		var curled := Vector3(_feet[i].x * 0.45, -0.10, _feet[i].z * 0.6) if _kind != "spitter" else _feet[i] * 1.25
		_place_leg(i, _feet[i].lerp(curled, t), _trunk.position.y)
