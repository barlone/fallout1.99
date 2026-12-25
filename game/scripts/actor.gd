class_name Actor
extends Node3D
## Anyone who walks the hexes: movement along a path plus the gestures combat needs.
## Subclasses build the body and animate the gait.

signal arrived
signal stepped(actor: Actor, side: float)

const WALK := 1.45 # metres per second, an unhurried step
const RUN := 4.6
const GAIN := 11.0 # how quickly speed is picked up and lost

var running := false
var alive := true
var chest := 1.1 # height where projectiles leave and land
var body := Node3D.new()

var _path: PackedVector2Array
var _phase := 0.0
var _speed := 0.0
static var _spot_material: StandardMaterial3D

func _init() -> void:
	add_child(body)
	# A soft spot under the feet keeps figures on the ground when there is no sun.
	var spot := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.15, 1.15)
	spot.mesh = plane
	if _spot_material == null:
		_spot_material = Effects._soft_material(Color(0.05, 0.03, 0.04, 0.5), true)
	spot.material_override = _spot_material
	spot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spot.position.y = 0.012
	add_child(spot)

func part(mesh: Mesh, at: Vector3, material: Material, parent: Node3D = body) -> Node3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	parent.add_child(node)
	return node

## Index of the actor drawn closest to a screen point, or -1.
static func pick(actors: Array[Actor], camera: Camera3D, screen: Vector2, allowed: Callable) -> int:
	var best := -1
	var closest := 0.75 * camera.get_viewport().get_visible_rect().size.y / camera.size
	for i in actors.size():
		if not allowed.call(i):
			continue
		var gap := camera.unproject_position(actors[i].position + Vector3(0, actors[i].chest * 0.6, 0)).distance_to(screen)
		if gap < closest:
			closest = gap
			best = i
	return best

func ground_position() -> Vector2:
	return Vector2(position.x, position.z)

func chest_position() -> Vector3:
	return position + Vector3(0, chest, 0)

## Where a new route has to start: the hex the actor is already stepping onto.
func next_stop() -> Vector2:
	return ground_position() if _path.is_empty() else _path[0]

func is_walking() -> bool:
	return not _path.is_empty()

func follow(path: PackedVector2Array) -> void:
	_path = path
	if _path.size() > 1 and _path[0].distance_to(ground_position()) < 0.05:
		_path.remove_at(0)

## Finish the current step and stop there.
func halt() -> void:
	if _path.size() > 1:
		_path.resize(1)

func _process(delta: float) -> void:
	var moving := is_walking()
	# Nobody starts or stops at full speed.
	_speed = minf(move_toward(_speed, RUN if running else WALK, GAIN * delta), sqrt(2.0 * GAIN * _rest_of_path(1.2)) + 0.35) if moving else 0.0
	var left := _speed * delta
	var before := position
	while left > 0.0 and not _path.is_empty():
		var to := _path[0] - ground_position()
		var gap := to.length()
		if gap > 0.001:
			rotation.y = lerp_angle(rotation.y, atan2(to.x, to.y), 1.0 - exp(-14.0 * delta))
		if gap <= left:
			position = Vector3(_path[0].x, 0, _path[0].y)
			left -= gap
			_path.remove_at(0)
			if _path.is_empty():
				arrived.emit()
		else:
			position += Vector3(to.x, 0, to.y) * (left / gap)
			left = 0.0
	if moving:
		_phase += position.distance_to(before) * pace()
	if alive:
		animate(moving, delta)

## Length of the path ahead, not measured beyond `enough`.
func _rest_of_path(enough: float) -> float:
	var sum := 0.0
	var from := ground_position()
	for point in _path:
		sum += from.distance_to(point)
		if sum >= enough:
			return enough
		from = point
	return sum

## Radians of the gait per metre, so that feet do not slide.
func pace() -> float:
	return 4.2

## Puts a two-part limb between a fixed root and a goal; the joint points to the given side.
## Both parts are modelled hanging down from their origin.
static func bend(upper: Node3D, lower: Node3D, root: Vector3, goal: Vector3, joint_side: Vector3, a: float, b: float) -> void:
	var way := goal - root
	var far := clampf(way.length(), absf(a - b) + 0.01, a + b - 0.002)
	var ahead := way.normalized()
	var x := (a * a - b * b + far * far) / (2.0 * far)
	var out := (joint_side - ahead * joint_side.dot(ahead)).normalized()
	var joint := root + ahead * x + out * sqrt(maxf(a * a - x * x, 0.0))
	upper.transform = _along(root, joint, joint_side)
	lower.transform = _along(joint, root + ahead * far, joint_side)

static func _along(from: Vector3, to: Vector3, front: Vector3) -> Transform3D:
	var y := (from - to).normalized()
	var z := (front - y * front.dot(y)).normalized()
	return Transform3D(Basis(y.cross(z), y, z), from)

func animate(_moving: bool, _delta: float) -> void:
	pass

func face(point: Vector2) -> void:
	var to := point - ground_position()
	var goal := rotation.y + angle_difference(rotation.y, atan2(to.x, to.y))
	await create_tween().tween_property(self, "rotation:y", goal, 0.15).finished

## Takes aim before a shot.
func prepare() -> void:
	await get_tree().process_frame

## Where a shot leaves the actor.
func muzzle() -> Vector3:
	return chest_position()

## Quick lunge; returns at the moment of the blow, the way back plays on its own.
func strike(reach: float) -> void:
	var tween := create_tween()
	tween.tween_property(body, "position:z", -0.15, 0.12)
	tween.tween_property(body, "position:z", reach, 0.08)
	tween.tween_property(body, "position:z", 0.0, 0.25)
	await get_tree().create_timer(0.2).timeout

func flinch() -> void:
	var tween := create_tween()
	tween.tween_property(body, "position:z", -0.22, 0.06)
	tween.tween_property(body, "position:z", 0.0, 0.2)

func collapse() -> void:
	alive = false
	var tween := create_tween().set_parallel()
	tween.tween_property(body, "rotation:z", PI * 0.48, 0.5).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(body, "position:y", 0.2, 0.5)
