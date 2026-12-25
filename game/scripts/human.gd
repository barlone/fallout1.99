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

## The two gaits. A foot touches down `ahead` of the hips and stays on the ground for the share `duty`
## of the cycle, during which the body passes over it. `swing` leads it back to the front:
## [share of the swing, forward, height of the ankle, pitch of the foot].
const WALKING := { "stride": 1.26, "duty": 0.62, "ahead": 0.34, "land": -0.30, "rise_from": 0.66, "push": 0.80,
	"swing": [[0.30, -0.20, 0.165, 0.70], [0.62, 0.13, 0.115, 0.10], [0.86, 0.335, 0.108, -0.25]] }
## Less than half a cycle on the ground: between two steps both feet are in the air.
const RUNNING := { "stride": 3.10, "duty": 0.25, "ahead": 0.255, "land": -0.06, "rise_from": 0.42, "push": 1.0,
	"swing": [[0.18, -0.455, 0.34, 1.35], [0.42, -0.17, 0.37, 1.05], [0.68, 0.11, 0.25, 0.35], [0.88, 0.305, 0.165, -0.05]] }
const ANKLE := 0.08 # above the sole
const HEEL := -0.06 # where the foot rolls over, measured from the ankle
const BALL := 0.125

func pace() -> float:
	# The first and the last step are shorter, so the cycle turns faster for the same way.
	return TAU / (lerpf(WALKING["stride"], RUNNING["stride"], _run) * maxf(_go, 0.45))

func animate(moving: bool, delta: float) -> void:
	_time += delta
	var ease_in := 1.0 - exp(-13.0 * delta)
	if moving and _go < 0.05:
		# Set off from the middle of a step, where the legs are almost as in standing.
		_phase = floorf(_phase / PI) * PI + 0.31 * TAU
		_steps = int(_phase / PI)
	_go = lerpf(_go, clampf(_speed / 1.2, 0.0, 1.0), ease_in)
	_run = lerpf(_run, smoothstep(1.9, 3.6, _speed), ease_in)
	if moving and int(_phase / PI) != _steps:
		_steps = int(_phase / PI)
		stepped.emit(self, side_of(_steps % 2))
	pose()

## Puts the whole body where the phase of the gait wants it. At phase 0 the right foot touches down.
func pose() -> void:
	var breath := sin(_time * 1.7)
	hips.position = Vector3(-sin(_phase) * lerpf(0.020, 0.008, _run) * _go, lerpf(HIP - 0.005 + breath * 0.004, lerpf(_walking_height(), _running_height(), _run), _go), 0)
	# The pelvis follows the leg in front and sinks a little on the free side, the shoulders turn against it.
	hips.rotation = Vector3(0, cos(_phase) * lerpf(0.10, 0.16, _run), -sin(_phase) * lerpf(0.035, 0.05, _run)) * _go
	torso.rotation = Vector3(0.02 + (0.02 + 0.13 * _run) * _go, -cos(_phase) * lerpf(0.20, 0.38, _run) * _go, sin(_phase) * lerpf(0.04, 0.05, _run) * _go) + lean()
	torso.scale.z = 1.0 + breath * 0.015
	for i in 2:
		_place_leg(i)
	_drape()
	place_arms()

## The body rides over a nearly straight leg: highest above the standing foot, lowest with both feet down.
func _walking_height() -> float:
	return 0.9255 - 0.0225 * cos(2.0 * (_phase - 0.04 * TAU))

## The body gives way over the foot and is thrown up between the steps.
func _running_height() -> float:
	var u := fposmod(_phase, PI) / PI
	var ground: float = RUNNING["duty"] * 2.0
	return 0.913 - 0.018 * sin(u / ground * PI) if u < ground else 0.913 + 0.036 * sin((u - ground) / (1.0 - ground) * PI)

func _place_leg(i: int) -> void:
	var side := side_of(i)
	var p := fposmod(_phase / TAU + i * 0.5, 1.0)
	var foot := _foot(WALKING, p).lerp(_foot(RUNNING, p), _run)
	var rest := Vector3(side * 0.115, ANKLE, side * 0.035)
	set_leg(i, rest.lerp(Vector3(side * lerpf(0.075, 0.05, _run), foot.y, foot.x), _go), foot.z * _go)

## Forward, height of the ankle and pitch of a foot at a share of the cycle.
func _foot(gait: Dictionary, p: float) -> Vector3:
	var duty: float = gait["duty"]
	if p < duty:
		return _standing_foot(gait, p / duty)
	var s := (p - duty) / (1.0 - duty)
	# The foot leaves and meets the ground with the speed it has there, so nothing jerks.
	var rate := (1.0 - duty) / duty / 0.02
	var leave := (_standing_foot(gait, 1.0) - _standing_foot(gait, 0.98)) * rate
	var meet := (_standing_foot(gait, 0.02) - _standing_foot(gait, 0.0)) * rate
	var times: Array[float] = [0.0]
	var spots: Array[Vector3] = [_standing_foot(gait, 1.0)]
	for key: Array in gait["swing"]:
		times.append(key[0])
		spots.append(Vector3(key[1], key[2], key[3]))
	times.append(1.0)
	spots.append(_standing_foot(gait, 0.0))
	var k := 0
	while s > times[k + 1]:
		k += 1
	var last := times.size() - 1
	var length := times[k + 1] - times[k]
	var from := leave if k == 0 else (spots[k + 1] - spots[k - 1]) / (times[k + 1] - times[k - 1])
	var to := meet if k + 1 == last else (spots[k + 2] - spots[k]) / (times[k + 2] - times[k])
	return _hermite(spots[k], spots[k + 1], from * length, to * length, (s - times[k]) / length)

static func _hermite(a: Vector3, b: Vector3, from: Vector3, to: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return a * (2.0 * t3 - 3.0 * t2 + 1.0) + from * (t3 - 2.0 * t2 + t) + b * (3.0 * t2 - 2.0 * t3) + to * (t3 - t2)

## A foot on the ground lands on the heel, lies flat and rolls off over the ball.
func _standing_foot(gait: Dictionary, t: float) -> Vector3:
	var flat: float = gait["ahead"] - gait["stride"] * gait["duty"] * t
	var pitch: float = gait["land"] * (1.0 - smoothstep(0.0, 0.16, t)) + gait["push"] * pow(clampf((t - gait["rise_from"]) / (1.0 - gait["rise_from"]), 0.0, 1.0), 1.6)
	var pivot := BALL if pitch > 0.0 else HEEL
	return Vector3(flat + pivot + ANKLE * sin(pitch) - pivot * cos(pitch), ANKLE * cos(pitch) + pivot * sin(pitch), pitch)

## Long clothes give way to the knees, in front and behind.
func _drape() -> void:
	var front := 0.0
	var back := 0.0
	for i in 2:
		var knee := _legs[i * 3 + 1].position
		# A raised knee pushes higher on the cloth, where it is narrower.
		var high := maxf(0.42 - (hips.position.y - knee.y), 0.0) * 0.5
		front = maxf(front, knee.z + 0.125 + high)
		back = maxf(back, 0.10 - knee.z)
	front = maxf(front, 0.215)
	back = maxf(back, 0.215)
	skirt.scale.z = clampf((front + back) / 0.43, 1.0, 1.75)
	skirt.scale.x = lerpf(1.0, 1.15, _run * _go)
	skirt.rotation.x = -atan((front - back) * 0.5 / 0.42)

func set_leg(i: int, ankle: Vector3, pitch: float) -> void:
	var side := side_of(i)
	bend(_legs[i * 3], _legs[i * 3 + 1], hips.transform * Vector3(side * 0.095, -0.02, 0), ankle, Vector3(side * 0.12, 0, 1), THIGH, SHIN)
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
	# Walking, the arm is a pendulum with a barely bent elbow.
	var angle := 0.06 + 0.36 * swing
	var length := 0.572 - 0.018 * maxf(swing, 0.0)
	var walk := SHOULDER * Vector3(side, 1, 1) + Vector3(side * 0.07, -cos(angle) * length, sin(angle) * length)
	# Running, it is folded and drives from the hip to the chest; the elbow opens a little at both ends.
	var run := Vector3(side * 0.25, 0.05, -0.05).lerp(Vector3(side * 0.14, 0.31, 0.33), 0.5 + 0.5 * swing)
	var shoulder := SHOULDER * Vector3(side, 1, 1)
	var fold := deg_to_rad(lerpf(92.0, 72.0, swing * swing))
	run = shoulder + (run - shoulder).normalized() * sqrt(UPPER * UPPER + LOWER * LOWER + 2.0 * UPPER * LOWER * cos(fold))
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
