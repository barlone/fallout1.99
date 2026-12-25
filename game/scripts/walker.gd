class_name Walker
extends Human
## The hero: a salt worker in a long canvas coat, a wide copper hat and a water flask at the belt.

var armed := false

var _material: Material
var _vest: Node3D
var _tools: Array[Node3D] = [null, null] # by weapon slot
var _ids: Array[String] = ["", ""]
var _drawn: Array[float] = [0.0, 0.0] # 0 on the back, 1 in the hands
var _active := 0
var _guard := 0.0 # raised fists
var _swing := 0.0 # -1 wound up, 1 struck
var _aim := 0.0
var _kick := 0.0

func _init(material: Material) -> void:
	super()
	_material = material
	var coat := Color("c79a5f")
	var skin := Color("a8714f")
	var scarf := Color("3f8f8a")
	var trunk := Shapes.new() \
		.loft([[-0.06, 0.15, 0.11], [0.0, 0.17, 0.125], [0.12, 0.165, 0.122], [0.28, 0.198, 0.138], [0.40, 0.212, 0.13], [0.49, 0.16, 0.105], [0.55, 0.07, 0.07]], coat) \
		.loft([[0.45, 0.10, 0.09], [0.48, 0.145, 0.135, 0.01], [0.55, 0.13, 0.125, 0.01], [0.60, 0.085, 0.085]], scarf) \
		.box(Vector3(0.09, 0.26, 0.03), Vector3(0.07, 0.36, 0.145), scarf.darkened(0.1), Vector3(6, 0, 10)) \
		.box(Vector3(0.018, 0.40, 0.012), Vector3(0, 0.20, 0.136), coat.darkened(0.35), Vector3(-3, 0, 0)) \
		.box(Vector3(0.09, 0.075, 0.02), Vector3(-0.105, 0.33, 0.125), coat.darkened(0.14), Vector3(-6, -22, 0)) \
		.box(Vector3(0.045, 0.62, 0.012), Vector3(0.0, 0.24, 0.142), Shapes.DARK, Vector3(-3, 0, 38))
	part(trunk.done(), Vector3.ZERO, material, torso)
	var tails := Shapes.new() \
		.loft([[0.06, 0.168, 0.122], [-0.08, 0.195, 0.155], [-0.36, 0.25, 0.215], [-0.42, 0.262, 0.226], [-0.425, 0.20, 0.17], [-0.3, 0.12, 0.1]], coat.darkened(0.05), Vector3.ZERO, Vector3.ZERO, 14) \
		.loft([[-0.375, 0.2, 0.17], [-0.378, 0.258, 0.222], [-0.40, 0.264, 0.228], [-0.403, 0.2, 0.17]], coat.darkened(0.3), Vector3.ZERO, Vector3.ZERO, 14) \
		.loft([[-0.03, 0.15, 0.11], [-0.032, 0.196, 0.152], [0.032, 0.190, 0.146], [0.03, 0.15, 0.11]], Shapes.DARK) \
		.box(Vector3(0.06, 0.05, 0.02), Vector3(0, 0.0, 0.142), Shapes.COPPER) \
		.box(Vector3(0.08, 0.11, 0.06), Vector3(-0.175, -0.06, 0.05), Color("6b4f3c"), Vector3(0, -70, 0)) \
		.box(Vector3(0.09, 0.02, 0.068), Vector3(-0.178, -0.02, 0.05), Color("513a2d"), Vector3(0, -70, 0)) \
		.loft([[-0.15, 0.03, 0.03], [-0.14, 0.062, 0.062], [0.14, 0.062, 0.062], [0.15, 0.03, 0.03]], Shapes.COPPER, Vector3(0, -0.02, -0.215), Vector3(0, 0, 90), 11) \
		.tube(0.022, 0.022, 0.05, Vector3(0.17, -0.02, -0.215), Shapes.RUST, Vector3(0, 0, 90), 7)
	part(tails.done(), Vector3.ZERO, material, skirt)
	var skull := face_shape(skin) \
		.loft([[0.05, 0.08, 0.08, -0.03], [0.12, 0.124, 0.13, -0.02], [0.22, 0.12, 0.13, -0.012], [0.27, 0.09, 0.1]], Color("3a2a24"), Vector3(0, 0, -0.012)) \
		.loft([[0.205, 0.10, 0.10], [0.195, 0.325, 0.325], [0.207, 0.328, 0.328], [0.262, 0.185, 0.185], [0.35, 0.115, 0.115], [0.385, 0.05, 0.05], [0.39, 0.004, 0.004]], Shapes.COPPER, Vector3.ZERO, Vector3(-3, 0, 0), 20) \
		.loft([[0.255, 0.18, 0.18], [0.258, 0.215, 0.215], [0.285, 0.178, 0.178], [0.288, 0.14, 0.14]], Shapes.RUST, Vector3.ZERO, Vector3(-3, 0, 0), 20)
	part(skull.done(), Vector3.ZERO, material, head)
	build_limbs(material, Color("5a4a44"), Color("3d302b"), coat.darkened(0.10), Color("6b4f3c"))
	var vest := Shapes.new()
	for i in 3:
		for side: float in [-1.0, 0.0, 1.0]:
			var y := 0.36 - i * 0.115
			vest.loft([[-0.065, 0.045, 0.012], [-0.055, 0.075, 0.022], [0.05, 0.082, 0.026], [0.062, 0.05, 0.012]], Color("8d6679").lightened(0.12 * absf(side) + 0.05 * i), Vector3(side * 0.12, y, 0.150 - absf(side) * 0.035), Vector3(-6, side * 38.0, 0), 8)
	for side: float in [-1.0, 1.0]:
		vest.loft([[-0.05, 0.10, 0.10], [0.0, 0.098, 0.1], [0.05, 0.06, 0.06], [0.06, 0.01, 0.01]], Color("9b7487"), Vector3(side * 0.225, 0.47, 0), Vector3(0, 0, side * -28.0), 9)
	vest.loft([[0.045, 0.16, 0.12], [0.05, 0.186, 0.146], [0.09, 0.184, 0.144], [0.095, 0.15, 0.12]], Shapes.DARK)
	_vest = part(vest.done(), Vector3.ZERO, material, torso)
	_vest.visible = false

func wear_vest(on: bool) -> void:
	_vest.visible = on

## Shows the weapons of both slots; the active one is drawn in a fight.
func hold(ids: Array[String], active: int) -> void:
	_active = active
	for slot in 2:
		if ids[slot] == _ids[slot]:
			continue
		_ids[slot] = ids[slot]
		if _tools[slot]:
			_tools[slot].queue_free()
			_tools[slot] = null
		if Tools.known(ids[slot]):
			_tools[slot] = part(Tools.model(ids[slot]), Vector3.ZERO, _material, torso)
			_drawn[slot] = 0.0

func animate(moving: bool, delta: float) -> void:
	for slot in 2:
		var wanted := armed and slot == _active
		_drawn[slot] = move_toward(_drawn[slot], 1.0 if wanted else 0.0, delta * 4.5)
		if _tools[slot]:
			_tools[slot].transform = Tools.stowed(_ids[slot], slot).interpolate_with(_in_hands(_ids[slot]), smoothstep(0.0, 1.0, _drawn[slot]))
	_guard = move_toward(_guard, 1.0 if armed and _tools[_active] == null else 0.0, delta * 4.5)
	head.rotation.y = lerpf(head.rotation.y, 0.0 if moving or armed else sin(_time * 0.4) * 0.45, 0.05)
	head.rotation.x = -0.18 * _run
	super(moving, delta)

func _in_hands(id: String) -> Transform3D:
	var place := Tools.ready(id)
	if Tools.is_gun(id):
		place = place.interpolate_with(Tools.aimed(), _aim)
		place.origin += Vector3(0, 0.02, -0.09) * _kick
		return place.rotated_local(Vector3.RIGHT, -0.22 * _kick)
	# A blow turns the tool and both hands about the shoulders.
	var pivot := Vector3(0, SHOULDER.y, 0)
	var turn := Basis(Vector3.RIGHT, _swing * (1.05 if _swing < 0.0 else 0.95))
	return Transform3D(turn, pivot - turn * pivot + Vector3(0, 0, 0.10 * maxf(_swing, 0.0))) * place

func lean() -> Vector3:
	return Vector3(0.18 * _swing, 0.35 * _swing + 0.12 * _guard, 0) if armed else Vector3.ZERO

func hand_goal(i: int) -> Vector3:
	var goal := free_hand(i)
	var fist := Vector3(side_of(i) * 0.13, 0.36, 0.30 + (0.24 * _swing if i == 0 else 0.0))
	goal = goal.lerp(fist, _guard)
	var tool := _tools[_active]
	if tool and (i == 0 or Tools.two_handed(_ids[_active])):
		goal = goal.lerp(tool.transform * Tools.grip(_ids[_active], i), smoothstep(0.35, 0.8, _drawn[_active]))
	return goal

func _has_gun() -> bool:
	return _tools[_active] != null and Tools.is_gun(_ids[_active])

func prepare() -> void:
	if _has_gun():
		await create_tween().tween_property(self, "_aim", 1.0, 0.18).finished

func muzzle() -> Vector3:
	return _tools[_active].global_transform * Vector3(0, 0.085, 0.8) if _has_gun() else chest_position()

func strike(reach: float) -> void:
	var tween := create_tween()
	if _has_gun():
		tween.tween_property(self, "_kick", 1.0, 0.04)
		tween.tween_property(self, "_kick", 0.0, 0.28)
		tween.tween_property(self, "_aim", 0.0, 0.3)
	else:
		tween.tween_property(self, "_swing", -1.0, 0.12)
		tween.tween_property(self, "_swing", 1.0, 0.08)
		tween.tween_property(self, "_swing", 0.0, 0.3).set_delay(0.06)
	await super(reach)
