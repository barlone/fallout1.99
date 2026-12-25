class_name Human
extends Actor
## A jointed body. Clothes are up to the subclasses; elbows and knees follow from where
## the hands and feet have to be, so any tool and any stride use the same code.
## The figure looks along +z, its right hand is on the -x side (index 0).

const HIP := 0.95
const THIGH := 0.44
const SHIN := 0.42
const UPPER := 0.28
const LOWER := 0.30
const SHOULDER := Vector3(0.198, 0.46, 0.0) # in the space of the chest

var hips := Node3D.new()
var torso := Node3D.new() # turns and leans above the hips
var head := Node3D.new()
var skirt := Node3D.new()

var _legs: Array[Node3D] = [] # thigh, shin, foot for the right side, then for the left
var _arms: Array[Node3D] = [] # upper arm, forearm
var _go := 0.0 # eases between standing and walking
var _run := 0.0
var _time := randf() * 20.0
var _steps := 0

func _init() -> void:
	super()
	hips.position.y = HIP
	body.add_child(hips)
	hips.add_child(torso)
	hips.add_child(skirt)
	head.position = Vector3(0, 0.56, 0)
	torso.add_child(head)

func build_limbs(material: Material, trousers: Color, boots: Color, sleeve: Color, hand: Color) -> void:
	var thigh := Shapes.new().loft([[0.06, 0.04, 0.05], [0.0, 0.085, 0.09], [-0.2, 0.08, 0.085], [-0.44, 0.058, 0.062]], trousers).done()
	var shin := Shapes.new() \
		.loft([[0.05, 0.03, 0.03], [0.0, 0.06, 0.064], [-0.14, 0.062, 0.07, -0.01], [-0.24, 0.055, 0.06]], trousers) \
		.loft([[-0.19, 0.05, 0.055], [-0.2, 0.074, 0.08], [-0.3, 0.062, 0.066], [-0.42, 0.055, 0.06]], boots).done()
	var foot := Shapes.new().ball(0.065, Vector3(0, -0.015, 0.045), boots, Vector3(0.95, 0.75, 1.95)) \
		.box(Vector3(0.11, 0.03, 0.24), Vector3(0, -0.065, 0.045), boots.darkened(0.35)).done()
	var upper := Shapes.new().loft([[0.06, 0.02, 0.02], [0.035, 0.06, 0.06], [-0.02, 0.08, 0.08], [-0.15, 0.068, 0.068], [-0.29, 0.056, 0.056]], sleeve).done()
	var lower := Shapes.new() \
		.loft([[0.045, 0.02, 0.02], [0.0, 0.056, 0.056], [-0.12, 0.054, 0.054], [-0.2, 0.05, 0.05]], sleeve) \
		.loft([[-0.18, 0.05, 0.05], [-0.19, 0.065, 0.065], [-0.24, 0.062, 0.062], [-0.245, 0.02, 0.02]], sleeve.darkened(0.25)) \
		.ball(0.048, Vector3(0, -0.29, 0.005), hand, Vector3(0.85, 1.25, 1.0)).done()
	for i in 2:
		_legs.append(part(thigh, Vector3.ZERO, material))
		_legs.append(part(shin, Vector3.ZERO, material))
		_legs.append(part(foot, Vector3.ZERO, material))
		_arms.append(part(upper, Vector3.ZERO, material, torso))
		_arms.append(part(lower, Vector3.ZERO, material, torso))

## Skull, nose, eyes and ears; hair and hats come on top.
static func face_shape(skin: Color) -> Shapes:
	var shape := Shapes.new() \
		.tube(0.06, 0.055, 0.14, Vector3(0, 0.0, 0), skin.darkened(0.12), Vector3.ZERO, 9) \
		.loft([[0.0, 0.02, 0.03, 0.04], [0.02, 0.062, 0.07, 0.03], [0.08, 0.10, 0.112, 0.012], [0.16, 0.118, 0.13], [0.23, 0.112, 0.125], [0.29, 0.07, 0.08], [0.31, 0.01, 0.01]], skin) \
		.ball(0.024, Vector3(0, 0.125, 0.138), skin.darkened(0.08), Vector3(0.9, 1.2, 1.0)) \
		.box(Vector3(0.05, 0.012, 0.012), Vector3(0, 0.068, 0.116), skin.darkened(0.4))
	for side: float in [-1.0, 1.0]:
		shape.ball(0.017, Vector3(side * 0.045, 0.158, 0.118), Color("231c1c"))
		shape.box(Vector3(0.05, 0.014, 0.02), Vector3(side * 0.046, 0.19, 0.118), skin.darkened(0.55), Vector3(0, side * 14.0, side * -6.0))
		shape.ball(0.028, Vector3(side * 0.118, 0.14, 0.0), skin.darkened(0.06), Vector3(0.5, 1.2, 0.9))
	return shape

func side_of(i: int) -> float:
	return -1.0 if i == 0 else 1.0

func pace() -> float:
	return lerpf(4.2, 2.7, _run)

func animate(moving: bool, delta: float) -> void:
	_time += delta
	var ease_in := 1.0 - exp(-11.0 * delta)
	_go = lerpf(_go, 1.0 if moving else 0.0, ease_in)
	_run = lerpf(_run, 1.0 if moving and running else 0.0, ease_in)
	if moving and int(_phase / PI) != _steps:
		_steps = int(_phase / PI)
		stepped.emit(self, side_of(_steps % 2))
	var breath := sin(_time * 1.7)
	hips.position.y = HIP - 0.005 - 0.075 * _go + cos(_phase * 2.0) * lerpf(0.02, 0.045, _run) * _go + breath * 0.004
	hips.rotation.y = -cos(_phase) * 0.12 * _go
	torso.rotation = Vector3(0.03 + 0.05 * _go + 0.24 * _run, cos(_phase) * 0.28 * _go, sin(_phase) * 0.03 * _go) + lean()
	torso.scale.z = 1.0 + breath * 0.015
	skirt.scale.z = 1.0 + (0.10 + 0.22 * absf(cos(_phase)) + 0.15 * _run) * _go
	skirt.rotation.x = 0.10 * _run
	for i in 2:
		_place_leg(i)
	place_arms()

func _place_leg(i: int) -> void:
	var side := side_of(i)
	var p := fposmod(_phase + i * PI, TAU) / TAU
	var stance := lerpf(0.52, 0.36, _run)
	var stride := lerpf(0.30, 0.42, _run)
	var along := 0.0
	var lift := 0.0
	var pitch := 0.0
	if p < stance:
		var t := p / stance
		along = lerpf(stride, -stride, t)
		pitch = lerpf(-0.25, 0.0, minf(t * 5.0, 1.0)) + smoothstep(0.65, 1.0, t) * 0.6
		lift = smoothstep(0.65, 1.0, t) * 0.05
	else:
		var t := (p - stance) / (1.0 - stance)
		along = lerpf(-stride, stride, smoothstep(0.0, 1.0, t))
		lift = sin(t * PI) * lerpf(0.13, 0.30, _run) + (1.0 - t) * 0.05
		pitch = lerpf(0.75, -0.25, t)
	var rest := Vector3(side * 0.115, 0.08, side * 0.035)
	var ankle := rest.lerp(Vector3(side * 0.085, 0.08 + lift, along), _go)
	set_leg(i, ankle, pitch * _go)

func set_leg(i: int, ankle: Vector3, pitch: float) -> void:
	var side := side_of(i)
	bend(_legs[i * 3], _legs[i * 3 + 1], hips.position + Vector3(side * 0.095, -0.02, 0), ankle, Vector3(side * 0.18, 0, 1), THIGH, SHIN)
	_legs[i * 3 + 2].transform = Transform3D(Basis.from_euler(Vector3(pitch, side * 0.15, 0)), ankle)

func place_arms() -> void:
	for i in 2:
		var side := side_of(i)
		bend(_arms[i * 2], _arms[i * 2 + 1], SHOULDER * Vector3(side, 1, 1), hand_goal(i), elbow_side(i), UPPER, LOWER)

## Extra turn of the torso.
func lean() -> Vector3:
	return Vector3.ZERO

## Where the hand has to be, in the space of the torso.
func hand_goal(i: int) -> Vector3:
	return free_hand(i)

func elbow_side(i: int) -> Vector3:
	return Vector3(side_of(i) * 0.45, -0.25, -1.0)

## Hands that hold nothing hang down and swing against the legs.
func free_hand(i: int) -> Vector3:
	var side := side_of(i)
	var swing := -cos(_phase + i * PI) * _go
	var walk := Vector3(side * 0.27, -0.07 + absf(swing) * 0.05, 0.05 + swing * 0.24)
	var run := Vector3(side * 0.23, 0.13 + swing * 0.10, 0.17 + swing * 0.24)
	return walk.lerp(run, _run)

func collapse() -> void:
	alive = false
	create_tween().tween_method(_fall, 0.0, 1.0, 0.6).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)

## Knees give way, then the body lands on its back.
func _fall(t: float) -> void:
	body.rotation.x = -1.48 * t
	body.position = Vector3(0, 0.14 * t, 0.75 * t)
	hips.position.y = HIP - 0.25 * sin(t * PI) - 0.03
	torso.rotation = Vector3(-0.1 * t, 0.25 * t, 0)
	head.rotation = Vector3(0.1, 0.5 * t, 0.2 * t)
	for i in 2:
		set_leg(i, Vector3(side_of(i) * (0.115 + 0.12 * t), 0.08 + 0.16 * t * i, 0.10 * t * i), 0.5 * t)
		var side := side_of(i)
		bend(_arms[i * 2], _arms[i * 2 + 1], SHOULDER * Vector3(side, 1, 1), free_hand(i).lerp(Vector3(side * (0.55 - 0.15 * i), 0.38 + 0.2 * i, -0.02), t), elbow_side(i), UPPER, LOWER)
