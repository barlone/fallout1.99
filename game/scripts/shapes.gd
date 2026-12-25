class_name Shapes
extends RefCounted
## Small modelling kit: every object in the world is assembled here from primitives.
## Colours are written in sRGB and stored per vertex, so all props share one material.

const COPPER := Color("7fa39b")
const RUST := Color("8d5f4c")
const WOOD := Color("87705a")
const DARK := Color("3a3230")
const CANVAS := Color("c07a5e")
const BONE := Color("e6ddcf")

var _tool := SurfaceTool.new()

func _init() -> void:
	_tool.begin(Mesh.PRIMITIVE_TRIANGLES)

func add(mesh: PrimitiveMesh, at: Vector3, color: Color, turn := Vector3.ZERO, stretch := Vector3.ONE) -> Shapes:
	var basis := Basis.from_euler(turn * PI / 180.0).scaled_local(stretch)
	var normal_basis := basis.inverse().transposed()
	var arrays := mesh.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		_tool.set_color(color)
		_tool.set_normal((normal_basis * normals[i]).normalized())
		_tool.add_vertex(basis * vertices[i] + at)
	return self

func box(size: Vector3, at: Vector3, color: Color, turn := Vector3.ZERO) -> Shapes:
	var mesh := BoxMesh.new()
	mesh.size = size
	return add(mesh, at, color, turn)

func tube(bottom: float, top: float, height: float, at: Vector3, color: Color, turn := Vector3.ZERO, sides := 12) -> Shapes:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	return add(mesh, at, color, turn)

func ball(radius: float, at: Vector3, color: Color, stretch := Vector3.ONE) -> Shapes:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 14
	mesh.rings = 7
	return add(mesh, at, color, Vector3.ZERO, stretch)

## A smooth body through oval rings [y, half width, half depth, shift along z], from any end to the other.
func loft(rings: Array, color: Color, at := Vector3.ZERO, turn := Vector3.ZERO, sides := 12) -> Shapes:
	var basis := Basis.from_euler(turn * PI / 180.0)
	if rings[0][0] > rings[-1][0]:
		rings = rings.duplicate()
		rings.reverse()
	var points: Array[PackedVector3Array] = []
	for ring: Array in rings:
		var row := PackedVector3Array()
		for i in sides:
			var a := TAU * i / sides
			row.append(Vector3(cos(a) * ring[1], ring[0], sin(a) * ring[2] + (ring[3] if ring.size() > 3 else 0.0)))
		points.append(row)
	var normals: Array[PackedVector3Array] = []
	for r in points.size():
		var row := PackedVector3Array()
		for i in sides:
			var a := TAU * i / sides
			var along := points[mini(r + 1, points.size() - 1)][i] - points[maxi(r - 1, 0)][i]
			var around := Vector3(-sin(a) * maxf(rings[r][1], 0.01), 0, cos(a) * maxf(rings[r][2], 0.01))
			var normal := along.cross(around)
			row.append(normal.normalized() if normal.length() > 1e-7 else Vector3(cos(a), 0, sin(a)))
		normals.append(row)
	# Flat lids, so that open ends never show a hole.
	for end in 2:
		var row := points[0 if end == 0 else -1]
		var up := basis * (Vector3.DOWN if end == 0 else Vector3.UP)
		for i in range(1, sides - 1):
			for corner: int in ([0, i + 1, i] if end == 0 else [0, i, i + 1]):
				_tool.set_color(color)
				_tool.set_normal(up)
				_tool.add_vertex(basis * row[corner] + at)
	for r in points.size() - 1:
		for i in sides:
			var j := (i + 1) % sides
			for corner: Vector2i in [Vector2i(r, i), Vector2i(r, j), Vector2i(r + 1, j), Vector2i(r, i), Vector2i(r + 1, j), Vector2i(r + 1, i)]:
				_tool.set_color(color)
				_tool.set_normal(basis * normals[corner.x][corner.y])
				_tool.add_vertex(basis * points[corner.x][corner.y] + at)
	return self

func done() -> ArrayMesh:
	_tool.index()
	return _tool.commit()

static func prop(kind: String) -> ArrayMesh:
	var s := Shapes.new()
	match kind:
		"crate":
			s.box(Vector3(0.8, 0.7, 0.8), Vector3(0, 0.35, 0), WOOD)
			for y: float in [0.08, 0.62]:
				s.box(Vector3(0.86, 0.08, 0.86), Vector3(0, y, 0), RUST)
		"table":
			s.box(Vector3(1.5, 0.07, 0.8), Vector3(0, 0.76, 0), WOOD)
			for x: float in [-0.65, 0.65]:
				s.box(Vector3(0.08, 0.74, 0.6), Vector3(x, 0.37, 0), DARK)
			for z: float in [-0.75, 0.75]:
				s.box(Vector3(1.2, 0.06, 0.28), Vector3(0, 0.45, z), WOOD.darkened(0.15))
				s.box(Vector3(0.9, 0.42, 0.06), Vector3(0, 0.21, z), DARK)
			s.tube(0.09, 0.07, 0.2, Vector3(0.3, 0.9, 0.1), COPPER)
		"bench":
			s.box(Vector3(1.8, 0.1, 0.7), Vector3(0, 0.9, 0), WOOD)
			s.box(Vector3(1.7, 0.85, 0.55), Vector3(0, 0.43, 0), DARK)
			s.tube(0.16, 0.16, 0.3, Vector3(-0.5, 1.1, 0), COPPER)
			s.box(Vector3(0.4, 0.16, 0.3), Vector3(0.35, 1.03, 0.05), RUST, Vector3(0, 25, 0))
		"tank":
			s.tube(0.95, 0.95, 1.9, Vector3(0, 1.15, 0), COPPER, Vector3.ZERO, 20)
			s.ball(0.95, Vector3(0, 2.1, 0), COPPER, Vector3(1, 0.4, 1))
			for y: float in [0.4, 1.15, 1.9]:
				s.tube(1.0, 1.0, 0.08, Vector3(0, y, 0), RUST, Vector3.ZERO, 20)
			s.tube(0.12, 0.12, 1.4, Vector3(0.7, 0.35, 0.7), RUST, Vector3(90, 45, 0))
			s.tube(1.05, 1.05, 0.2, Vector3(0, 0.1, 0), DARK, Vector3.ZERO, 20)
		"windmill":
			for a in 3:
				var dir := Vector3(cos(a * TAU / 3.0), 0, sin(a * TAU / 3.0))
				s.tube(0.07, 0.05, 6.1, dir * 0.45 + Vector3(0, 3.0, 0), WOOD, Vector3(-dir.z * 8.0, 0, dir.x * 8.0), 6)
			s.tube(0.7, 0.7, 0.25, Vector3(0, 0.12, 0), DARK)
			s.tube(0.3, 0.3, 0.12, Vector3(0, 2.4, 0), RUST)
			s.box(Vector3(0.25, 0.25, 0.9), Vector3(0, 6.1, 0), RUST)
			s.box(Vector3(0.05, 0.7, 0.9), Vector3(0, 6.2, -0.9), CANVAS)
		"awning":
			for x: float in [-1.6, 1.6]:
				s.tube(0.05, 0.05, 2.5, Vector3(x, 1.25, -1.0), WOOD, Vector3.ZERO, 6)
				s.tube(0.05, 0.05, 2.0, Vector3(x, 1.0, 1.0), WOOD, Vector3.ZERO, 6)
			for i in 8:
				s.box(Vector3(0.46, 0.04, 2.4), Vector3(-1.61 + i * 0.46, 2.27, 0), CANVAS if i % 2 == 0 else BONE, Vector3(14, 0, 0))
		"saltpile":
			s.tube(1.25, 0.12, 1.3, Vector3(0, 0.65, 0), Color("c2bcb4"), Vector3.ZERO, 14)
			s.tube(0.7, 0.08, 0.7, Vector3(0.9, 0.35, 0.4), Color("beb8af"), Vector3.ZERO, 11)
		"crystal":
			for i in 7:
				var a := i * 2.4
				var r := 0.12 * i
				var h := 1.7 - i * 0.17
				s.tube(0.24 - i * 0.015, 0.05, h, Vector3(cos(a) * r, h * 0.42, sin(a) * r), Color("e7b6a4").lerp(Color("f7e9e1"), i / 7.0), Vector3(sin(a) * i * 6.0, i * 31.0, -cos(a) * i * 6.0), 5)
		"rib":
			for side: float in [-1.0, 1.0]:
				for i in 7:
					var a := i / 7.0 * PI * 0.5
					var b := (i + 1) / 7.0 * PI * 0.5
					var p := Vector3(0, 4.0 - cos(a) * 4.0, side * sin(a) * 3.0)
					var q := Vector3(0, 4.0 - cos(b) * 4.0, side * sin(b) * 3.0)
					var d := q - p
					s.box(Vector3(0.26, 0.24, d.length() + 0.12), (p + q) * 0.5, RUST.darkened(0.1 * (i % 2)), Vector3(rad_to_deg(-atan2(d.y, d.z)), 0, 0))
		"keel":
			s.box(Vector3(14.5, 0.35, 0.4), Vector3(0, 0.12, 0), RUST.darkened(0.25))
			for z: float in [-2.55, 2.55]:
				s.box(Vector3(9.5, 0.16, 0.12), Vector3(0, 2.0, z), RUST)
		"chest":
			s.box(Vector3(1.0, 0.42, 0.6), Vector3(0, 0.21, 0), WOOD.darkened(0.2))
			s.tube(0.3, 0.3, 1.0, Vector3(0, 0.42, 0), WOOD, Vector3(0, 0, 90), 12)
			for x: float in [-0.36, 0.36]:
				s.box(Vector3(0.08, 0.46, 0.64), Vector3(x, 0.22, 0), RUST)
				s.tube(0.315, 0.315, 0.08, Vector3(x, 0.42, 0), RUST, Vector3(0, 0, 90), 12)
			s.box(Vector3(0.14, 0.16, 0.06), Vector3(0, 0.42, 0.32), COPPER)
		"pack":
			s.ball(0.3, Vector3(0, 0.26, 0), CANVAS, Vector3(0.9, 1.0, 0.65))
			s.box(Vector3(0.44, 0.06, 0.34), Vector3(0, 0.46, 0.02), CANVAS.darkened(0.25), Vector3(8, 0, 0))
			s.tube(0.08, 0.08, 0.5, Vector3(0, 0.58, 0), BONE, Vector3(0, 0, 90), 9)
			s.box(Vector3(0.05, 0.34, 0.03), Vector3(0.1, 0.3, 0.19), DARK)
		"chimney":
			s.tube(0.13, 0.13, 3.7, Vector3(0, 1.85, 0), RUST, Vector3.ZERO, 10)
			for y: float in [0.5, 1.9, 3.2]:
				s.tube(0.15, 0.15, 0.07, Vector3(0, y, 0), RUST.darkened(0.25), Vector3.ZERO, 10)
			s.tube(0.24, 0.05, 0.14, Vector3(0, 3.92, 0), COPPER, Vector3.ZERO, 10)
		"pebbles":
			for i in 4:
				var a := i * 1.9
				s.tube(0.09 - i * 0.012, 0.05 - i * 0.008, 0.07, Vector3(cos(a) * 0.09 * i, 0.03, sin(a) * 0.09 * i), Color("8f827a").lerp(Color("b9aea4"), i / 4.0), Vector3(0, i * 40.0, 0), 5)
		"shell":
			s.tube(0.13, 0.03, 0.06, Vector3(0, 0.03, 0), Color("cdb3a4"), Vector3(12, 0, 0), 7)
			s.tube(0.07, 0.02, 0.05, Vector3(0.19, 0.025, 0.08), Color("b99b93"), Vector3(-10, 0, 0), 6)
		"weed":
			for i in 6:
				var a := i * 1.047 + 0.3 * (i % 2)
				var height := 0.24 + 0.08 * (i % 3)
				s.tube(0.022, 0.0, height, Vector3(cos(a) * 0.09, height * 0.45, sin(a) * 0.09), Color("8a7a52").lerp(Color("6f7a58"), i / 6.0), Vector3(sin(a) * 28.0, 0, -cos(a) * 28.0), 3)
		"shard":
			for i in 3:
				var h := 0.26 - i * 0.06
				s.tube(0.055, 0.01, h, Vector3(i * 0.07 - 0.06, h * 0.4, (i % 2) * 0.06), Color("d9bdb0"), Vector3(i * 14.0 - 10.0, i * 50.0, 18.0 - i * 20.0), 5)
		"lamp":
			s.tube(0.16, 0.12, 0.3, Vector3(0, 0.15, 0), DARK)
			s.tube(0.04, 0.04, 2.6, Vector3(0, 1.4, 0), COPPER, Vector3.ZERO, 8)
			s.tube(0.28, 0.1, 0.16, Vector3(0, 2.75, 0), COPPER)
			s.ball(0.13, Vector3(0, 2.6, 0), Color("fff0c8"))
		_:
			push_warning("Unknown prop: " + kind)
			s.box(Vector3.ONE, Vector3(0, 0.5, 0), Color.MAGENTA)
	return s.done()

static func sail_wheel() -> ArrayMesh:
	var s := Shapes.new()
	s.tube(0.14, 0.14, 0.3, Vector3.ZERO, RUST, Vector3(90, 0, 0))
	for i in 6:
		var a := i * 60.0
		var dir := Vector3(-sin(deg_to_rad(a)), cos(deg_to_rad(a)), 0)
		s.box(Vector3(0.06, 1.9, 0.05), dir * 0.95, WOOD, Vector3(0, 0, a))
		s.box(Vector3(0.5, 1.2, 0.03), dir * 1.2 + dir.rotated(Vector3.BACK, PI / 2.0) * 0.25, BONE if i % 2 else CANVAS, Vector3(0, 14, a))
	return s.done()
