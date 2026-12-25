class_name Tools
extends RefCounted
## What the hero can hold: the model, how it is carried and where the hands go.
## A gun is modelled along +z, everything with a shaft along +y; the right hand is at the origin.

static func known(id: String) -> bool:
	return id in ["gun", "scraper", "hook"]

static func model(id: String) -> ArrayMesh:
	var s := Shapes.new()
	match id:
		"gun":
			s.box(Vector3(0.05, 0.13, 0.09), Vector3(0, -0.02, -0.02), Shapes.WOOD, Vector3(20, 0, 0))
			s.loft([[-0.34, 0.03, 0.075, 0.03], [-0.32, 0.036, 0.085, 0.03], [-0.1, 0.034, 0.05, -0.03], [0.24, 0.034, 0.04, -0.045]], Shapes.WOOD, Vector3.ZERO, Vector3(90, 0, 0), 8)
			s.tube(0.034, 0.034, 0.66, Vector3(0, 0.085, 0.36), Shapes.COPPER, Vector3(90, 0, 0), 9)
			s.tube(0.046, 0.046, 0.05, Vector3(0, 0.085, 0.68), Shapes.RUST, Vector3(90, 0, 0), 9)
			s.loft([[-0.02, 0.02, 0.02], [0.0, 0.06, 0.06], [0.2, 0.06, 0.06], [0.23, 0.03, 0.03]], Shapes.RUST, Vector3(0, -0.02, 0.12), Vector3(90, 0, 0), 10)
			s.tube(0.035, 0.035, 0.02, Vector3(0.045, 0.09, 0.05), Shapes.BONE, Vector3(0, 0, 90), 9)
			s.tube(0.03, 0.0, 0.14, Vector3(0, 0.085, 0.8), Shapes.BONE, Vector3(90, 0, 0), 6)
		"scraper":
			s.tube(0.02, 0.022, 0.78, Vector3(0, 0.2, 0), Shapes.WOOD, Vector3.ZERO, 7)
			s.tube(0.03, 0.03, 0.09, Vector3(0, 0.56, 0), Shapes.RUST, Vector3.ZERO, 8)
			s.box(Vector3(0.24, 0.17, 0.018), Vector3(0, 0.68, 0.01), Shapes.COPPER, Vector3(12, 0, 0))
			s.box(Vector3(0.26, 0.03, 0.012), Vector3(0, 0.77, 0.03), Shapes.BONE, Vector3(12, 0, 0))
		"hook":
			s.tube(0.022, 0.022, 1.5, Vector3(0, 0.12, 0), Shapes.WOOD, Vector3.ZERO, 7)
			s.tube(0.034, 0.03, 0.14, Vector3(0, 0.82, 0), Shapes.RUST, Vector3.ZERO, 8)
			s.tube(0.03, 0.0, 0.24, Vector3(0, 1.0, 0), Shapes.COPPER, Vector3.ZERO, 6)
			for i in 5:
				var a := i * 0.62
				s.tube(0.026 - i * 0.004, 0.022 - i * 0.004, 0.09, Vector3(0, 0.86 + sin(a) * 0.12, 0.13 - cos(a) * 0.12), Shapes.COPPER, Vector3(rad_to_deg(a) * 1.0, 0, 0), 6)
	return s.done()

static func is_gun(id: String) -> bool:
	return id == "gun"

static func grip(id: String, hand: int) -> Vector3:
	if id == "gun":
		return Vector3(0, -0.05, 0.0) if hand == 0 else Vector3(0, 0.0, 0.27)
	return Vector3.ZERO if hand == 0 else Vector3(0, 0.36, 0)

static func two_handed(id: String) -> bool:
	return id != "scraper"

static func ready(id: String) -> Transform3D:
	match id:
		"gun": return _place(Vector3(-0.10, 0.20, 0.17), 24, 24, 0)
		"hook": return _place(Vector3(-0.13, 0.12, 0.28), 32, 0, -24)
	return _place(Vector3(-0.27, 0.14, 0.30), 30, 0, 8)

static func aimed() -> Transform3D:
	return _place(Vector3(-0.10, 0.40, 0.20), 0, 4, 0)

## On the back; the two slots lie crosswise.
static func stowed(id: String, slot: int) -> Transform3D:
	var tilt := deg_to_rad(32.0 if slot == 0 else -32.0)
	var turn := Basis(Vector3.BACK, tilt)
	var middle := 0.12 # of the shaft, which has to lie between the shoulder blades
	if id == "gun":
		turn = turn * Basis(Vector3.RIGHT, -PI / 2.0)
		return Transform3D(turn, Vector3(0, 0.26, -0.19 - slot * 0.05) - turn * Vector3(0, 0, middle))
	return Transform3D(turn, Vector3(0, 0.26, -0.18 - slot * 0.05) - turn * Vector3(0, middle, 0))

static func _place(at: Vector3, pitch: float, yaw: float, roll: float) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), deg_to_rad(roll))), at)
