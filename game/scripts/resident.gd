class_name Resident
extends Human
## A villager: one body plan, different clothes, build and habits.

const LOOKS := {
	"rada": { "coat": "8f4d5d", "skin": "9c6a4a", "hair": "3b2f33", "height": 1.0, "width": 0.98, "hem": 0.72, "wear": "shawl" },
	"osten": { "coat": "56707a", "skin": "c08d6d", "hair": "6b4a35", "height": 1.05, "width": 1.10, "hem": 0.20, "wear": "goggles" },
	"tavia": { "coat": "b98a52", "skin": "7d5139", "hair": "241d1f", "height": 0.95, "width": 1.18, "hem": 0.66, "wear": "apron" },
	"ilm": { "coat": "7b8a86", "skin": "b98468", "hair": "e4ded4", "height": 0.93, "width": 0.94, "hem": 0.58, "wear": "beard" },
}

var speaking := false
var home_yaw := 0.0

var _wear := ""
var _talk := 0.0 # eases between waiting and talking

func _init(id: String, yaw: float, material: Material) -> void:
	super()
	home_yaw = deg_to_rad(yaw)
	rotation.y = home_yaw
	var look: Dictionary = LOOKS.get(id, LOOKS["rada"])
	_wear = look["wear"]
	var coat := Color(look["coat"])
	var skin := Color(look["skin"])
	var hair := Color(look["hair"])
	var hem: float = look["hem"]
	var trunk := Shapes.new() \
		.loft([[-0.06, 0.15, 0.11], [0.0, 0.17, 0.13], [0.12, 0.165, 0.128], [0.28, 0.195, 0.14], [0.40, 0.21, 0.13], [0.49, 0.155, 0.105], [0.56, 0.065, 0.065]], coat) \
		.loft([[0.47, 0.08, 0.08], [0.49, 0.105, 0.10], [0.56, 0.085, 0.085], [0.565, 0.05, 0.05]], coat.darkened(0.25))
	var wide := 0.20 + hem * 0.10
	var tails := Shapes.new() \
		.loft([[0.05, 0.168, 0.128], [-0.10, 0.192, 0.158], [-hem * 0.6, wide * 0.92, wide * 0.82], [-hem, wide, wide * 0.9], [-hem - 0.005, wide * 0.7, wide * 0.6]], coat.darkened(0.06), Vector3.ZERO, Vector3.ZERO, 14) \
		.loft([[-0.03, 0.15, 0.11], [-0.032, 0.196, 0.160], [0.032, 0.190, 0.152], [0.03, 0.15, 0.11]], Shapes.DARK)
	var skull := face_shape(skin)
	if _wear != "beard":
		skull.loft([[0.04, 0.07, 0.07, -0.03], [0.10, 0.124, 0.12, -0.03], [0.22, 0.13, 0.14, -0.014], [0.30, 0.09, 0.10, -0.01], [0.33, 0.01, 0.01]], hair)
		skull.box(Vector3(0.18, 0.05, 0.05), Vector3(0, 0.255, 0.10), hair, Vector3(30, 0, 5))
	match _wear:
		"shawl":
			var shawl := Color("d9b77c")
			trunk.loft([[0.20, 0.20, 0.13], [0.21, 0.285, 0.185], [0.36, 0.265, 0.175], [0.50, 0.16, 0.13], [0.58, 0.09, 0.09]], shawl)
			trunk.loft([[0.205, 0.22, 0.14], [0.21, 0.29, 0.19], [0.235, 0.288, 0.188], [0.24, 0.22, 0.14]], Color("a8574a"))
			trunk.box(Vector3(0.10, 0.34, 0.03), Vector3(0.06, 0.16, 0.175), shawl.darkened(0.08), Vector3(-4, 0, 8))
			trunk.box(Vector3(0.10, 0.04, 0.032), Vector3(0.085, 0.02, 0.182), Color("a8574a"), Vector3(-4, 0, 8))
			skull.ball(0.075, Vector3(0, 0.27, -0.13), hair)
			skull.tube(0.012, 0.012, 0.24, Vector3(0, 0.29, -0.13), Shapes.COPPER, Vector3(0, 0, 72), 6)
			for side: float in [-1.0, 1.0]:
				skull.ball(0.018, Vector3(side * 0.125, 0.085, 0.0), Shapes.COPPER)
		"goggles":
			skull.loft([[0.215, 0.10, 0.10], [0.217, 0.134, 0.144], [0.24, 0.132, 0.142], [0.242, 0.1, 0.1]], Shapes.DARK)
			for side: float in [-1.0, 1.0]:
				skull.tube(0.042, 0.042, 0.05, Vector3(side * 0.05, 0.232, 0.138), Shapes.COPPER, Vector3(78, 0, 0), 11)
				skull.tube(0.032, 0.032, 0.012, Vector3(side * 0.05, 0.238, 0.165), Color("9fd8d0", 0.8), Vector3(78, 0, 0), 11)
				trunk.box(Vector3(0.045, 0.50, 0.012), Vector3(side * 0.09, 0.24, 0.138), Color("6b4f3c"), Vector3(-3, 0, side * -4.0))
			trunk.box(Vector3(0.24, 0.24, 0.02), Vector3(0, 0.12, 0.138), Color("6b4f3c"), Vector3(-3, 0, 0))
			trunk.box(Vector3(0.10, 0.07, 0.015), Vector3(0, 0.14, 0.152), Color("553d2f"), Vector3(-3, 0, 0))
			for i in 3:
				tails.box(Vector3(0.03, 0.11, 0.02), Vector3(0.17 - i * 0.01, -0.05, 0.06 - i * 0.05), Shapes.RUST if i % 2 else Shapes.COPPER)
		"apron":
			trunk.box(Vector3(0.24, 0.30, 0.02), Vector3(0, 0.18, 0.142), Shapes.BONE, Vector3(-3, 0, 0))
			tails.loft([[0.03, 0.12, 0.02], [0.0, 0.15, 0.03], [-0.3, 0.17, 0.035, 0.035], [-0.52, 0.18, 0.035, 0.07], [-0.53, 0.1, 0.01, 0.07]], Shapes.BONE, Vector3(0, 0, 0.145), Vector3.ZERO, 10)
			tails.box(Vector3(0.10, 0.09, 0.01), Vector3(0.05, -0.16, 0.195), Color("a8574a"), Vector3(-8, 0, 4))
			skull.loft([[0.20, 0.10, 0.10], [0.205, 0.142, 0.15], [0.27, 0.14, 0.148], [0.33, 0.10, 0.11], [0.355, 0.02, 0.02]], Color("a8574a"))
			skull.ball(0.04, Vector3(0.05, 0.22, -0.15), Color("a8574a"))
		"beard":
			skull.loft([[-0.12, 0.01, 0.01, 0.10], [-0.09, 0.05, 0.03, 0.10], [0.0, 0.092, 0.05, 0.085], [0.07, 0.108, 0.07, 0.055], [0.09, 0.09, 0.06, 0.05]], hair)
			skull.loft([[0.06, 0.09, 0.09, -0.02], [0.12, 0.126, 0.13, -0.02], [0.22, 0.124, 0.13, -0.014], [0.26, 0.1, 0.1]], hair)
			skull.loft([[0.222, 0.10, 0.10], [0.215, 0.245, 0.25], [0.228, 0.25, 0.255], [0.245, 0.135, 0.14], [0.34, 0.112, 0.118], [0.36, 0.05, 0.05], [0.362, 0.01, 0.01]], Color("a08a62"), Vector3.ZERO, Vector3.ZERO, 16)
			skull.loft([[0.248, 0.12, 0.12], [0.25, 0.139, 0.145], [0.28, 0.133, 0.139], [0.282, 0.11, 0.11]], Color("5d6f6c"), Vector3.ZERO, Vector3.ZERO, 16)
	part(trunk.done(), Vector3.ZERO, material, torso)
	part(tails.done(), Vector3.ZERO, material, skirt)
	part(skull.done(), Vector3.ZERO, material, head)
	build_limbs(material, Color("4d423e"), Color("382d2a"), coat.darkened(0.12), skin)
	match _wear:
		"goggles":
			var wrench := Shapes.new().tube(0.016, 0.016, 0.34, Vector3(0, 0.08, 0), Shapes.RUST, Vector3.ZERO, 6) \
				.box(Vector3(0.10, 0.05, 0.03), Vector3(0, 0.26, 0), Shapes.RUST).box(Vector3(0.03, 0.06, 0.03), Vector3(0.036, 0.30, 0), Shapes.RUST).box(Vector3(0.03, 0.06, 0.03), Vector3(-0.036, 0.30, 0), Shapes.RUST)
			# Held in the fist: the forearm hangs along -y, the tool points forward.
			part(wrench.done(), Vector3(0, -0.29, 0.03), material, _arms[1]).rotation.x = 1.75
		"beard":
			var staff := Shapes.new().tube(0.022, 0.018, 1.5, Vector3(0, 0.75, 0), Shapes.WOOD, Vector3.ZERO, 7) \
				.ball(0.035, Vector3(0, 1.5, 0), Shapes.COPPER)
			part(staff.done(), Vector3(-0.34, 0, 0.24), material)
	scale = Vector3(look["width"], look["height"], look["width"])

func animate(moving: bool, delta: float) -> void:
	_talk = move_toward(_talk, 1.0 if speaking else 0.0, delta * 2.5)
	# Slow glances around; a nodding head in conversation.
	head.rotation.y = lerpf(head.rotation.y, 0.0 if speaking else sin(_time * 0.45) * 0.55, 0.06)
	head.rotation.x = sin(_time * 3.1) * 0.06 * _talk
	head.rotation.z = sin(_time * 1.3) * 0.05 * _talk
	super(moving, delta)

func lean() -> Vector3:
	return Vector3(0.05 * _talk, sin(_time * 0.8) * 0.05, sin(_time * 0.55) * 0.02)

func hand_goal(i: int) -> Vector3:
	var side := side_of(i)
	var quiet := free_hand(i)
	match _wear:
		"shawl":
			if i == 0:
				quiet = Vector3(-0.20, 0.03, 0.05) # on the hip
		"apron":
			quiet = Vector3(side * 0.05, 0.04 + sin(_time * 2.2 + i * 2.0) * 0.012, 0.22) # wiping her hands
		"goggles":
			if i == 0:
				quiet = Vector3(-0.25, 0.06, 0.24)
		"beard":
			if i == 0:
				# The staff stands on the ground, whatever the torso does.
				return torso.transform.affine_inverse() * (hips.transform.affine_inverse() * Vector3(-0.34, 1.12, 0.24))
	var lively := Vector3(side * 0.20, 0.20 + sin(_time * (2.7 - i * 0.8) + i) * 0.08, 0.30 + sin(_time * (1.9 + i * 0.5)) * 0.05)
	return quiet.lerp(lively, _talk * (1.0 if i == 0 else 0.75))

func elbow_side(i: int) -> Vector3:
	if _wear == "shawl" and i == 0 and _talk < 0.5:
		return Vector3(-1.0, 0.0, -0.5)
	return super(i)
